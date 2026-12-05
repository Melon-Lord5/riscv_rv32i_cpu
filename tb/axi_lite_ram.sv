`timescale 1ns/1ps

module axi_lite_ram #(
  parameter int MEM_WORDS = 16384 // 64 KB
) (
  input  logic        clk,
  input  logic        rst_n,

  // Runtime configurable latency & backpressure
  input  int unsigned rd_lat_i,
  input  int unsigned wr_lat_i,
  input  logic        rand_bp_i,

  // AXI4-Lite Slave Interface
  input  logic        s_axi_awvalid_i,
  output logic        s_axi_awready_o,
  input  logic [31:0] s_axi_awaddr_i,
  input  logic [2:0]  s_axi_awprot_i,
  input  logic        s_axi_wvalid_i,
  output logic        s_axi_wready_o,
  input  logic [31:0] s_axi_wdata_i,
  input  logic [3:0]  s_axi_wstrb_i,
  output logic        s_axi_bvalid_o,
  input  logic        s_axi_bready_i,
  output logic [1:0]  s_axi_bresp_o,

  input  logic        s_axi_arvalid_i,
  output logic        s_axi_arready_o,
  input  logic [31:0] s_axi_araddr_i,
  input  logic [2:0]  s_axi_arprot_i,
  output logic        s_axi_rvalid_o,
  input  logic        s_axi_rready_i,
  output logic [31:0] s_axi_rdata_o,
  output logic [1:0]  s_axi_rresp_o
);

  logic [31:0] mem [0:MEM_WORDS-1];

  // LFSR for deterministic pseudo-random backpressure
  logic [15:0] lfsr_q;
  logic        lfsr_fb;
  logic        bp_allow_aw;
  logic        bp_allow_w;
  logic        bp_allow_ar;

  // Read FSM
  logic        rd_busy_q;
  logic [31:0] rd_addr_q;
  int unsigned rd_cnt_q;
  logic        rvalid_q;
  logic [31:0] rdata_q;

  // Write FSM
  logic        aw_seen_q;
  logic [31:0] aw_addr_q;
  logic        w_seen_q;
  logic [31:0] w_data_q;
  logic [3:0]  w_strb_q;
  logic        wr_pending_q;
  int unsigned wr_cnt_q;
  logic        bvalid_q;

  logic _unused_bits;
  assign _unused_bits = &{1'b0, s_axi_awprot_i, s_axi_arprot_i, s_axi_awaddr_i[31:16], s_axi_awaddr_i[1:0],
                          s_axi_araddr_i[31:16], s_axi_araddr_i[1:0], rd_addr_q[31:16], rd_addr_q[1:0],
                          aw_addr_q[31:16], aw_addr_q[1:0]};

  assign lfsr_fb     = lfsr_q[15] ^ lfsr_q[13] ^ lfsr_q[12] ^ lfsr_q[10];
  assign bp_allow_aw = !rand_bp_i || lfsr_q[0];
  assign bp_allow_w  = !rand_bp_i || lfsr_q[1];
  assign bp_allow_ar = !rand_bp_i || lfsr_q[2];

  assign s_axi_arready_o = !rd_busy_q && !rvalid_q && bp_allow_ar;
  assign s_axi_rvalid_o  = rvalid_q;
  assign s_axi_rdata_o   = rdata_q;
  assign s_axi_rresp_o   = 2'b00; // OKAY

  assign s_axi_awready_o = !aw_seen_q && !wr_pending_q && !bvalid_q && bp_allow_aw;
  assign s_axi_wready_o  = !w_seen_q && !wr_pending_q && !bvalid_q && bp_allow_w;
  assign s_axi_bvalid_o  = bvalid_q;
  assign s_axi_bresp_o   = 2'b00; // OKAY

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      lfsr_q       <= 16'hACE1;
      rd_busy_q    <= 1'b0;
      rd_addr_q    <= 32'd0;
      rd_cnt_q     <= 0;
      rvalid_q     <= 1'b0;
      rdata_q      <= 32'd0;
      aw_seen_q    <= 1'b0;
      aw_addr_q    <= 32'd0;
      w_seen_q     <= 1'b0;
      w_data_q     <= 32'd0;
      w_strb_q     <= 4'd0;
      wr_pending_q <= 1'b0;
      wr_cnt_q     <= 0;
      bvalid_q     <= 1'b0;
    end else begin
      lfsr_q <= {lfsr_q[14:0], lfsr_fb};

      // ---- Read Channel ----
      if (rvalid_q && s_axi_rready_i) begin
        rvalid_q <= 1'b0;
      end

      if (s_axi_arvalid_i && s_axi_arready_o) begin
        if (rd_lat_i == 0) begin
          rvalid_q <= 1'b1;
          rdata_q  <= mem[s_axi_araddr_i[15:2]];
        end else begin
          rd_busy_q <= 1'b1;
          rd_addr_q <= s_axi_araddr_i;
          rd_cnt_q  <= rd_lat_i - 1;
        end
      end else if (rd_busy_q) begin
        if (rd_cnt_q == 0) begin
          rd_busy_q <= 1'b0;
          rvalid_q  <= 1'b1;
          rdata_q   <= mem[rd_addr_q[15:2]];
        end else begin
          rd_cnt_q <= rd_cnt_q - 1;
        end
      end

      // ---- Write Channel ----
      if (bvalid_q && s_axi_bready_i) begin
        bvalid_q <= 1'b0;
      end

      if (s_axi_awvalid_i && s_axi_awready_o) begin
        aw_seen_q <= 1'b1;
        aw_addr_q <= s_axi_awaddr_i;
      end
      if (s_axi_wvalid_i && s_axi_wready_o) begin
        w_seen_q <= 1'b1;
        w_data_q <= s_axi_wdata_i;
        w_strb_q <= s_axi_wstrb_i;
      end

      // Commit write once both AW and W have been accepted
      if ((aw_seen_q || (s_axi_awvalid_i && s_axi_awready_o)) &&
          (w_seen_q  || (s_axi_wvalid_i  && s_axi_wready_o)) &&
          !wr_pending_q && !bvalid_q) begin
        aw_seen_q <= 1'b0;
        w_seen_q  <= 1'b0;
        if (wr_lat_i == 0) begin
          if ((s_axi_wvalid_i && s_axi_wready_o ? s_axi_wstrb_i[0] : w_strb_q[0]))
            mem[(s_axi_awvalid_i && s_axi_awready_o ? s_axi_awaddr_i[15:2] : aw_addr_q[15:2])][7:0]
              <= (s_axi_wvalid_i && s_axi_wready_o ? s_axi_wdata_i[7:0] : w_data_q[7:0]);
          if ((s_axi_wvalid_i && s_axi_wready_o ? s_axi_wstrb_i[1] : w_strb_q[1]))
            mem[(s_axi_awvalid_i && s_axi_awready_o ? s_axi_awaddr_i[15:2] : aw_addr_q[15:2])][15:8]
              <= (s_axi_wvalid_i && s_axi_wready_o ? s_axi_wdata_i[15:8] : w_data_q[15:8]);
          if ((s_axi_wvalid_i && s_axi_wready_o ? s_axi_wstrb_i[2] : w_strb_q[2]))
            mem[(s_axi_awvalid_i && s_axi_awready_o ? s_axi_awaddr_i[15:2] : aw_addr_q[15:2])][23:16]
              <= (s_axi_wvalid_i && s_axi_wready_o ? s_axi_wdata_i[23:16] : w_data_q[23:16]);
          if ((s_axi_wvalid_i && s_axi_wready_o ? s_axi_wstrb_i[3] : w_strb_q[3]))
            mem[(s_axi_awvalid_i && s_axi_awready_o ? s_axi_awaddr_i[15:2] : aw_addr_q[15:2])][31:24]
              <= (s_axi_wvalid_i && s_axi_wready_o ? s_axi_wdata_i[31:24] : w_data_q[31:24]);
          bvalid_q <= 1'b1;
        end else begin
          // Latch final addr/data/strb if arriving this cycle
          if (s_axi_awvalid_i && s_axi_awready_o) aw_addr_q <= s_axi_awaddr_i;
          if (s_axi_wvalid_i  && s_axi_wready_o)  begin w_data_q <= s_axi_wdata_i; w_strb_q <= s_axi_wstrb_i; end
          wr_pending_q <= 1'b1;
          wr_cnt_q     <= wr_lat_i - 1;
        end
      end else if (wr_pending_q) begin
        if (wr_cnt_q == 0) begin
          wr_pending_q <= 1'b0;
          if (w_strb_q[0]) mem[aw_addr_q[15:2]][7:0]   <= w_data_q[7:0];
          if (w_strb_q[1]) mem[aw_addr_q[15:2]][15:8]  <= w_data_q[15:8];
          if (w_strb_q[2]) mem[aw_addr_q[15:2]][23:16] <= w_data_q[23:16];
          if (w_strb_q[3]) mem[aw_addr_q[15:2]][31:24] <= w_data_q[31:24];
          bvalid_q <= 1'b1;
        end else begin
          wr_cnt_q <= wr_cnt_q - 1;
        end
      end
    end
  end

endmodule
