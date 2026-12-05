`timescale 1ns/1ps

module icache_dm (
  input  logic        clk,
  input  logic        rst_n,

  // CPU IF Stage Look-Ahead Interface
  input  logic        req_i,
  input  logic        consume_i,
  input  logic        pc_advance_i,
  input  logic [31:0] pc_i,
  input  logic [31:0] next_pc_i,
  output logic [31:0] rdata_o,
  output logic        stall_o,

  // AXI4-Lite Read-Only Master Interface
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
  output logic        perf_miss_o
);

  // Geometry: 2 KB, direct-mapped, 16B (4-word) line => 128 sets
  localparam int NUM_SETS = 128;
  localparam int IDX_W    = 7;
  localparam int TAG_W    = 21; // pc[31:11]
  localparam int DATA_AW  = 9;  // {set[6:0], word[1:0]}

  typedef enum logic [1:0] {
    ST_IDLE        = 2'd0,
    ST_ALLOCATE    = 2'd1,
    ST_REFILL_DONE = 2'd2
  } state_e;

  state_e state_q;

  logic [NUM_SETS-1:0] valid_q;
  logic [31:0]         miss_pc_q;
  logic [1:0]          beat_q;
  logic                ar_sent_q;
  logic                just_refilled_q;

  logic perf_hit_q;
  logic perf_miss_q;

  logic _unused_bits;
  assign _unused_bits = &{1'b0, pc_i[3:0], next_pc_i[31:11], next_pc_i[1:0], miss_pc_q[3:0], m_axi_rresp_i};

  logic [TAG_W-1:0] pc_tag;
  logic [IDX_W-1:0] pc_idx;
  logic [IDX_W-1:0] next_idx;
  logic [1:0]       next_word;
  logic [TAG_W-1:0] miss_tag;
  logic [IDX_W-1:0] miss_idx;

  assign pc_tag    = pc_i[31:11];
  assign pc_idx    = pc_i[10:4];
  assign next_idx  = next_pc_i[10:4];
  assign next_word = next_pc_i[3:2];
  assign miss_tag  = miss_pc_q[31:11];
  assign miss_idx  = miss_pc_q[10:4];

  // SRAM Signals
  logic               tag_we;
  logic [IDX_W-1:0]   tag_addr;
  logic [TAG_W-1:0]   tag_wdata;
  logic [TAG_W-1:0]   tag_rdata;

  logic               data_we;
  logic [DATA_AW-1:0] data_addr;
  logic [31:0]        data_wdata;
  logic [31:0]        data_rdata;

  sram_sp #(
    .DEPTH   (NUM_SETS),
    .DATA_W  (TAG_W),
    .BYTE_EN (0)
  ) u_tag (
    .clk     (clk),
    .en_i    (1'b1),
    .we_i    (tag_we),
    .addr_i  (tag_addr),
    .wdata_i (tag_wdata),
    .rdata_o (tag_rdata)
  );

  sram_sp #(
    .DEPTH   (NUM_SETS * 4),
    .DATA_W  (32),
    .BYTE_EN (0)
  ) u_data (
    .clk     (clk),
    .en_i    (1'b1),
    .we_i    (data_we),
    .addr_i  (data_addr),
    .wdata_i (data_wdata),
    .rdata_o (data_rdata)
  );

  logic hit;
  assign hit = valid_q[pc_idx] && (tag_rdata == pc_tag);

  always_comb begin
    tag_we     = 1'b0;
    tag_addr   = next_idx;
    tag_wdata  = miss_tag;

    data_we    = 1'b0;
    data_addr  = {next_idx, next_word};
    data_wdata = m_axi_rdata_i;

    if (state_q == ST_IDLE) begin
      if (req_i && !hit) begin
        // Keep reading current pc_idx while entering miss
        tag_addr  = pc_idx;
        data_addr = {pc_idx, pc_i[3:2]};
      end else begin
        tag_addr  = next_idx;
        data_addr = {next_idx, next_word};
      end
    end else if (state_q == ST_ALLOCATE) begin
      tag_addr   = miss_idx;
      tag_wdata  = miss_tag;
      data_addr  = {miss_idx, beat_q};
      data_wdata = m_axi_rdata_i;
      if (m_axi_rvalid_i && ar_sent_q) begin
        data_we = 1'b1;
        if (beat_q == 2'd3) begin
          tag_we = 1'b1;
        end
      end
    end else begin
      // ST_REFILL_DONE: read SRAM at next_pc_i so ST_IDLE has valid instruction immediately
      tag_addr  = next_idx;
      data_addr = {next_idx, next_word};
    end
  end

  assign stall_o = (state_q != ST_IDLE) || (req_i && !hit);
  assign rdata_o = data_rdata;

  assign m_axi_arvalid_o = (state_q == ST_ALLOCATE) && !ar_sent_q;
  assign m_axi_araddr_o  = {miss_tag, miss_idx, beat_q, 2'b00};
  assign m_axi_arprot_o  = 3'b100; // Instruction access
  assign m_axi_rready_o  = (state_q == ST_ALLOCATE) && ar_sent_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state_q         <= ST_IDLE;
      valid_q         <= '0;
      miss_pc_q       <= 32'd0;
      beat_q          <= 2'd0;
      ar_sent_q       <= 1'b0;
      just_refilled_q <= 1'b0;
      perf_hit_q      <= 1'b0;
      perf_miss_q     <= 1'b0;
    end else begin
      perf_hit_q  <= 1'b0;
      perf_miss_q <= 1'b0;

      case (state_q)
        ST_IDLE: begin
          if (req_i) begin
            if (hit) begin
              if (consume_i && !just_refilled_q) begin
                perf_hit_q <= 1'b1;
              end
              if (consume_i || pc_advance_i) begin
                just_refilled_q <= 1'b0;
              end
            end else begin
              just_refilled_q <= 1'b0;
              perf_miss_q     <= 1'b1;
              miss_pc_q       <= pc_i;
              beat_q          <= 2'd0;
              ar_sent_q       <= 1'b0;
              state_q         <= ST_ALLOCATE;
            end
          end
        end

        ST_ALLOCATE: begin
          if (m_axi_arvalid_o && m_axi_arready_i) begin
            ar_sent_q <= 1'b1;
          end
          if (m_axi_rvalid_i && m_axi_rready_o) begin
            ar_sent_q <= 1'b0;
            if (beat_q != 2'd3) begin
              beat_q <= beat_q + 2'd1;
            end else begin
              beat_q           <= 2'd0;
              valid_q[miss_idx] <= 1'b1;
              state_q          <= ST_REFILL_DONE;
            end
          end
        end

        ST_REFILL_DONE: begin
          just_refilled_q <= 1'b1;
          state_q         <= ST_IDLE;
        end

        default: begin
          state_q <= ST_IDLE;
        end
      endcase
    end
  end

  assign perf_hit_o  = perf_hit_q;
  assign perf_miss_o = perf_miss_q;

endmodule
