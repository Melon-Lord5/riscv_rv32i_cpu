`timescale 1ns/1ps

module dcache_2way (
  input  logic        clk,
  input  logic        rst_n,

  // CPU MEM Stage Interface
  input  logic        req_i,
  input  logic        we_i,
  input  logic [31:0] addr_i,
  input  logic [31:0] wdata_i,
  input  logic [3:0]  wstrb_i,
  output logic [31:0] rdata_o,
  output logic        stall_o,

  // Dirty-Line Flush Interface (for clean verification & SoC coherency)
  input  logic        flush_req_i,
  output logic        flush_done_o,

  // AXI4-Lite Master Interface
  output logic        m_axi_awvalid_o,
  input  logic        m_axi_awready_i,
  output logic [31:0] m_axi_awaddr_o,
  output logic [2:0]  m_axi_awprot_o,
  output logic        m_axi_wvalid_o,
  input  logic        m_axi_wready_i,
  output logic [31:0] m_axi_wdata_o,
  output logic [3:0]  m_axi_wstrb_o,
  input  logic        m_axi_bvalid_i,
  output logic        m_axi_bready_o,
  input  logic [1:0]  m_axi_bresp_i,

  output logic        m_axi_arvalid_o,
  input  logic        m_axi_arready_i,
  output logic [31:0] m_axi_araddr_o,
  output logic [2:0]  m_axi_arprot_o,
  input  logic        m_axi_rvalid_i,
  output logic        m_axi_rready_o,
  input  logic [31:0] m_axi_rdata_i,
  input  logic [1:0]  m_axi_rresp_i,

  // Performance Counter Pulses
  output logic        perf_hit_o,
  output logic        perf_miss_o,
  output logic        perf_wb_o
);

  // Geometry: 4 KB, 2-way, 16B (4-word) line => 128 sets
  localparam int NUM_SETS = 128;
  localparam int IDX_W    = 7;
  localparam int TAG_W    = 21; // addr[31:11]
  localparam int DATA_AW  = 9;  // {set[6:0], word[1:0]}

  typedef enum logic [2:0] {
    ST_IDLE        = 3'd0,
    ST_COMPARE_TAG = 3'd1,
    ST_WRITEBACK   = 3'd2,
    ST_ALLOCATE    = 3'd3,
    ST_REFILL_DONE = 3'd4,
    ST_FLUSH_SCAN  = 3'd5,
    ST_FLUSH_PREP  = 3'd6
  } state_e;

  state_e state_q;

  // Metadata Flip-Flops (packed vectors for clean single-cycle reset)
  logic [NUM_SETS-1:0] valid_w0_q;
  logic [NUM_SETS-1:0] valid_w1_q;
  logic [NUM_SETS-1:0] dirty_w0_q;
  logic [NUM_SETS-1:0] dirty_w1_q;
  logic [NUM_SETS-1:0] lru_q; // 0 => Way 0 is LRU, 1 => Way 1 is LRU

  // Latched CPU request
  logic [31:0] req_addr_q;
  logic        req_we_q;
  logic [31:0] req_wdata_q;
  logic [3:0]  req_wstrb_q;
  logic [31:0] refill_rdata_q;

  // Miss / Writeback / Flush state
  logic               vic_way_q;
  logic [TAG_W-1:0]   vic_tag_q;
  logic [1:0]         beat_q;
  logic               aw_sent_q;
  logic               w_sent_q;
  logic               ar_sent_q;
  logic               flush_active_q;
  logic [IDX_W-1:0]   flush_set_q;
  logic               flush_way_q;
  logic               flush_done_q;

  // Performance pulses
  logic perf_hit_q;
  logic perf_miss_q;
  logic perf_wb_q;

  // Unused AXI response / sub-word addr bits
  logic _unused_bits;
  assign _unused_bits = &{1'b0, addr_i[1:0], req_addr_q[1:0], m_axi_bresp_i, m_axi_rresp_i};

  // Address slices
  logic [IDX_W-1:0] req_idx_in;
  logic [1:0]       req_word_in;
  logic [TAG_W-1:0] req_tag_q;
  logic [IDX_W-1:0] req_idx_q;
  logic [1:0]       req_word_q;
  logic [IDX_W-1:0] active_set;

  assign req_idx_in  = addr_i[10:4];
  assign req_word_in = addr_i[3:2];

  assign req_tag_q   = req_addr_q[31:11];
  assign req_idx_q   = req_addr_q[10:4];
  assign req_word_q  = req_addr_q[3:2];
  assign active_set  = flush_active_q ? flush_set_q : req_idx_q;

  // SRAM signals
  logic               tag_we_w0;
  logic               tag_we_w1;
  logic [IDX_W-1:0]   tag_addr;
  logic [TAG_W-1:0]   tag_wdata;
  logic [TAG_W-1:0]   tag_rdata_w0;
  logic [TAG_W-1:0]   tag_rdata_w1;

  logic [3:0]         data_we_w0;
  logic [3:0]         data_we_w1;
  logic [DATA_AW-1:0] data_addr;
  logic [31:0]        data_wdata;
  logic [31:0]        data_rdata_w0;
  logic [31:0]        data_rdata_w1;

  sram_sp #(
    .DEPTH   (NUM_SETS),
    .DATA_W  (TAG_W),
    .BYTE_EN (0)
  ) u_tag_w0 (
    .clk     (clk),
    .en_i    (1'b1),
    .we_i    (tag_we_w0),
    .addr_i  (tag_addr),
    .wdata_i (tag_wdata),
    .rdata_o (tag_rdata_w0)
  );

  sram_sp #(
    .DEPTH   (NUM_SETS),
    .DATA_W  (TAG_W),
    .BYTE_EN (0)
  ) u_tag_w1 (
    .clk     (clk),
    .en_i    (1'b1),
    .we_i    (tag_we_w1),
    .addr_i  (tag_addr),
    .wdata_i (tag_wdata),
    .rdata_o (tag_rdata_w1)
  );

  sram_sp #(
    .DEPTH   (NUM_SETS * 4),
    .DATA_W  (32),
    .BYTE_EN (1)
  ) u_data_w0 (
    .clk     (clk),
    .en_i    (1'b1),
    .we_i    (data_we_w0),
    .addr_i  (data_addr),
    .wdata_i (data_wdata),
    .rdata_o (data_rdata_w0)
  );

  sram_sp #(
    .DEPTH   (NUM_SETS * 4),
    .DATA_W  (32),
    .BYTE_EN (1)
  ) u_data_w1 (
    .clk     (clk),
    .en_i    (1'b1),
    .we_i    (data_we_w1),
    .addr_i  (data_addr),
    .wdata_i (data_wdata),
    .rdata_o (data_rdata_w1)
  );

  // Hit & Victim combinational logic
  logic             hit_w0;
  logic             hit_w1;
  logic             hit;
  logic             vic_way_comb;
  logic             vic_dirty_comb;
  logic [TAG_W-1:0] vic_tag_comb;
  logic             flush_cur_dirty;
  logic [31:0]      alloc_merged_wdata;
  logic [1:0]       next_wb_beat;

  assign next_wb_beat = beat_q + 2'd1;

  always_comb begin
    hit_w0 = valid_w0_q[req_idx_q] && (tag_rdata_w0 == req_tag_q);
    hit_w1 = valid_w1_q[req_idx_q] && (tag_rdata_w1 == req_tag_q);
    hit    = hit_w0 || hit_w1;

    if (!valid_w0_q[req_idx_q]) begin
      vic_way_comb = 1'b0;
    end else if (!valid_w1_q[req_idx_q]) begin
      vic_way_comb = 1'b1;
    end else begin
      vic_way_comb = lru_q[req_idx_q];
    end

    vic_dirty_comb = vic_way_comb ? (valid_w1_q[req_idx_q] && dirty_w1_q[req_idx_q])
                                  : (valid_w0_q[req_idx_q] && dirty_w0_q[req_idx_q]);
    vic_tag_comb   = vic_way_comb ? tag_rdata_w1 : tag_rdata_w0;

    flush_cur_dirty = flush_way_q ? (valid_w1_q[flush_set_q] && dirty_w1_q[flush_set_q])
                                  : (valid_w0_q[flush_set_q] && dirty_w0_q[flush_set_q]);

    // Merge incoming store bytes on write-allocate matching beat
    alloc_merged_wdata = m_axi_rdata_i;
    if (req_we_q && (beat_q == req_word_q)) begin
      alloc_merged_wdata[7:0]   = req_wstrb_q[0] ? req_wdata_q[7:0]   : m_axi_rdata_i[7:0];
      alloc_merged_wdata[15:8]  = req_wstrb_q[1] ? req_wdata_q[15:8]  : m_axi_rdata_i[15:8];
      alloc_merged_wdata[23:16] = req_wstrb_q[2] ? req_wdata_q[23:16] : m_axi_rdata_i[23:16];
      alloc_merged_wdata[31:24] = req_wstrb_q[3] ? req_wdata_q[31:24] : m_axi_rdata_i[31:24];
    end
  end

  // SRAM Address & Write Enable Muxing
  always_comb begin
    tag_we_w0  = 1'b0;
    tag_we_w1  = 1'b0;
    tag_addr   = req_idx_in;
    tag_wdata  = req_tag_q;

    data_we_w0 = 4'b0000;
    data_we_w1 = 4'b0000;
    data_addr  = {req_idx_in, req_word_in};
    data_wdata = req_wdata_q;

    case (state_q)
      ST_IDLE: begin
        tag_addr  = req_idx_in;
        data_addr = {req_idx_in, req_word_in};
      end

      ST_COMPARE_TAG: begin
        tag_addr = req_idx_q;
        if (hit) begin
          data_addr = {req_idx_q, req_word_q};
          if (req_we_q) begin
            data_wdata = req_wdata_q;
            if (hit_w0) begin
              data_we_w0 = req_wstrb_q;
            end else begin
              data_we_w1 = req_wstrb_q;
            end
          end
        end else begin
          // Pre-read beat 0 of victim line in case dirty writeback is needed
          data_addr = {req_idx_q, 2'd0};
        end
      end

      ST_WRITEBACK: begin
        tag_addr  = active_set;
        // During beat k, read next beat k+1 when B handshake completes
        data_addr = (m_axi_bvalid_i && (beat_q != 2'd3)) ? {active_set, next_wb_beat} : {active_set, beat_q};
      end

      ST_ALLOCATE: begin
        tag_addr   = req_idx_q;
        tag_wdata  = req_tag_q;
        data_addr  = {req_idx_q, beat_q};
        data_wdata = alloc_merged_wdata;
        if (m_axi_rvalid_i && ar_sent_q) begin
          if (!vic_way_q) begin
            data_we_w0 = 4'b1111;
            if (beat_q == 2'd3) tag_we_w0 = 1'b1;
          end else begin
            data_we_w1 = 4'b1111;
            if (beat_q == 2'd3) tag_we_w1 = 1'b1;
          end
        end
      end

      ST_FLUSH_SCAN: begin
        tag_addr  = flush_set_q;
        data_addr = {flush_set_q, 2'd0};
      end

      ST_FLUSH_PREP: begin
        tag_addr  = flush_set_q;
        data_addr = {flush_set_q, 2'd0};
      end

      default: begin
        tag_addr  = req_idx_in;
        data_addr = {req_idx_in, req_word_in};
      end
    endcase
  end

  // CPU Stall & Read Data Outputs
  always_comb begin
    stall_o = 1'b0;
    rdata_o = 32'd0;

    case (state_q)
      ST_IDLE: begin
        stall_o = req_i || flush_req_i;
      end
      ST_COMPARE_TAG: begin
        stall_o = !hit;
        if (hit && !req_we_q) begin
          rdata_o = hit_w0 ? data_rdata_w0 : data_rdata_w1;
        end
      end
      ST_REFILL_DONE: begin
        stall_o = 1'b0;
        rdata_o = req_we_q ? 32'd0 : refill_rdata_q;
      end
      default: begin
        stall_o = 1'b1;
      end
    endcase
  end

  // AXI4-Lite Master Outputs
  assign m_axi_awprot_o  = 3'b000;
  assign m_axi_arprot_o  = 3'b000;

  assign m_axi_awvalid_o = (state_q == ST_WRITEBACK) && !aw_sent_q;
  assign m_axi_awaddr_o  = {vic_tag_q, active_set, beat_q, 2'b00};
  assign m_axi_wvalid_o  = (state_q == ST_WRITEBACK) && !w_sent_q;
  assign m_axi_wdata_o   = vic_way_q ? data_rdata_w1 : data_rdata_w0;
  assign m_axi_wstrb_o   = 4'b1111;
  assign m_axi_bready_o  = (state_q == ST_WRITEBACK) && aw_sent_q && w_sent_q;

  assign m_axi_arvalid_o = (state_q == ST_ALLOCATE) && !ar_sent_q;
  assign m_axi_araddr_o  = {req_tag_q, req_idx_q, beat_q, 2'b00};
  assign m_axi_rready_o  = (state_q == ST_ALLOCATE) && ar_sent_q;

  // Sequential FSM & Metadata
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state_q        <= ST_IDLE;
      valid_w0_q     <= '0;
      valid_w1_q     <= '0;
      dirty_w0_q     <= '0;
      dirty_w1_q     <= '0;
      lru_q          <= '0;
      req_addr_q     <= 32'd0;
      req_we_q       <= 1'b0;
      req_wdata_q    <= 32'd0;
      req_wstrb_q    <= 4'd0;
      refill_rdata_q <= 32'd0;
      vic_way_q      <= 1'b0;
      vic_tag_q      <= '0;
      beat_q         <= 2'd0;
      aw_sent_q      <= 1'b0;
      w_sent_q       <= 1'b0;
      ar_sent_q      <= 1'b0;
      flush_active_q <= 1'b0;
      flush_set_q    <= '0;
      flush_way_q    <= 1'b0;
      flush_done_q   <= 1'b0;
      perf_hit_q     <= 1'b0;
      perf_miss_q    <= 1'b0;
      perf_wb_q      <= 1'b0;
    end else begin
      perf_hit_q   <= 1'b0;
      perf_miss_q  <= 1'b0;
      perf_wb_q    <= 1'b0;
      flush_done_q <= 1'b0;

      case (state_q)
        ST_IDLE: begin
          if (flush_req_i) begin
            flush_active_q <= 1'b1;
            flush_set_q    <= 7'd0;
            flush_way_q    <= 1'b0;
            state_q        <= ST_FLUSH_SCAN;
          end else if (req_i) begin
            req_addr_q  <= addr_i;
            req_we_q    <= we_i;
            req_wdata_q <= wdata_i;
            req_wstrb_q <= wstrb_i;
            state_q     <= ST_COMPARE_TAG;
          end
        end

        ST_COMPARE_TAG: begin
          if (hit) begin
            perf_hit_q <= 1'b1;
            if (hit_w0) begin
              lru_q[req_idx_q] <= 1'b1;
              if (req_we_q) dirty_w0_q[req_idx_q] <= 1'b1;
            end else begin
              lru_q[req_idx_q] <= 1'b0;
              if (req_we_q) dirty_w1_q[req_idx_q] <= 1'b1;
            end
            state_q <= ST_IDLE;
          end else begin
            perf_miss_q <= 1'b1;
            vic_way_q   <= vic_way_comb;
            vic_tag_q   <= vic_tag_comb;
            beat_q      <= 2'd0;
            aw_sent_q   <= 1'b0;
            w_sent_q    <= 1'b0;
            ar_sent_q   <= 1'b0;
            if (vic_dirty_comb) begin
              perf_wb_q <= 1'b1;
              state_q   <= ST_WRITEBACK;
            end else begin
              state_q   <= ST_ALLOCATE;
            end
          end
        end

        ST_WRITEBACK: begin
          if (m_axi_awvalid_o && m_axi_awready_i) begin
            aw_sent_q <= 1'b1;
          end
          if (m_axi_wvalid_o && m_axi_wready_i) begin
            w_sent_q <= 1'b1;
          end
          if (m_axi_bvalid_i && m_axi_bready_o) begin
            aw_sent_q <= 1'b0;
            w_sent_q  <= 1'b0;
            if (beat_q != 2'd3) begin
              beat_q <= next_wb_beat;
            end else begin
              beat_q <= 2'd0;
              if (!vic_way_q) begin
                dirty_w0_q[active_set] <= 1'b0;
              end else begin
                dirty_w1_q[active_set] <= 1'b0;
              end

              if (flush_active_q) begin
                if (flush_way_q == 1'b0) begin
                  flush_way_q <= 1'b1;
                  state_q     <= ST_FLUSH_SCAN;
                end else if (flush_set_q != 7'd127) begin
                  flush_way_q <= 1'b0;
                  flush_set_q <= flush_set_q + 7'd1;
                  state_q     <= ST_FLUSH_SCAN;
                end else begin
                  flush_active_q <= 1'b0;
                  flush_done_q   <= 1'b1;
                  state_q        <= ST_IDLE;
                end
              end else begin
                ar_sent_q <= 1'b0;
                state_q   <= ST_ALLOCATE;
              end
            end
          end
        end

        ST_ALLOCATE: begin
          if (m_axi_arvalid_o && m_axi_arready_i) begin
            ar_sent_q <= 1'b1;
          end
          if (m_axi_rvalid_i && m_axi_rready_o) begin
            ar_sent_q <= 1'b0;
            if (!req_we_q && (beat_q == req_word_q)) begin
              refill_rdata_q <= m_axi_rdata_i;
            end
            if (beat_q != 2'd3) begin
              beat_q <= beat_q + 2'd1;
            end else begin
              beat_q <= 2'd0;
              if (!vic_way_q) begin
                valid_w0_q[req_idx_q] <= 1'b1;
                dirty_w0_q[req_idx_q] <= req_we_q;
                lru_q[req_idx_q]      <= 1'b1;
              end else begin
                valid_w1_q[req_idx_q] <= 1'b1;
                dirty_w1_q[req_idx_q] <= req_we_q;
                lru_q[req_idx_q]      <= 1'b0;
              end
              state_q <= ST_REFILL_DONE;
            end
          end
        end

        ST_REFILL_DONE: begin
          state_q <= ST_IDLE;
        end

        ST_FLUSH_SCAN: begin
          if (flush_cur_dirty) begin
            state_q <= ST_FLUSH_PREP;
          end else if (flush_way_q == 1'b0) begin
            flush_way_q <= 1'b1;
          end else if (flush_set_q != 7'd127) begin
            flush_way_q <= 1'b0;
            flush_set_q <= flush_set_q + 7'd1;
          end else begin
            flush_active_q <= 1'b0;
            flush_done_q   <= 1'b1;
            state_q        <= ST_IDLE;
          end
        end

        ST_FLUSH_PREP: begin
          vic_way_q <= flush_way_q;
          vic_tag_q <= flush_way_q ? tag_rdata_w1 : tag_rdata_w0;
          beat_q    <= 2'd0;
          aw_sent_q <= 1'b0;
          w_sent_q  <= 1'b0;
          perf_wb_q <= 1'b1;
          state_q   <= ST_WRITEBACK;
        end

        default: begin
          state_q <= ST_IDLE;
        end
      endcase
    end
  end

  assign flush_done_o = flush_done_q;
  assign perf_hit_o   = perf_hit_q;
  assign perf_miss_o  = perf_miss_q;
  assign perf_wb_o    = perf_wb_q;

endmodule
