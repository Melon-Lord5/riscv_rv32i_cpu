`timescale 1ns/1ps

module axi_lite_sva (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        awvalid_i,
  input  logic        awready_i,
  input  logic [31:0] awaddr_i,
  input  logic [2:0]  awprot_i,
  input  logic        wvalid_i,
  input  logic        wready_i,
  input  logic [31:0] wdata_i,
  input  logic [3:0]  wstrb_i,
  input  logic        bvalid_i,
  input  logic        bready_i,
  input  logic [1:0]  bresp_i,
  input  logic        arvalid_i,
  input  logic        arready_i,
  input  logic [31:0] araddr_i,
  input  logic [2:0]  arprot_i,
  input  logic        rvalid_i,
  input  logic        rready_i,
  input  logic [31:0] rdata_i,
  input  logic [1:0]  rresp_i,

  output int unsigned cnt_ar_o,
  output int unsigned cnt_r_o,
  output int unsigned cnt_aw_o,
  output int unsigned cnt_w_o,
  output int unsigned cnt_b_o
);

  logic        prev_rst_n_q;
  logic        aw_hold_q;
  logic [31:0] awaddr_q;
  logic [2:0]  awprot_q;
  logic        w_hold_q;
  logic [31:0] wdata_q;
  logic [3:0]  wstrb_q;
  logic        b_hold_q;
  logic [1:0]  bresp_q;
  logic        ar_hold_q;
  logic [31:0] araddr_q;
  logic [2:0]  arprot_q;
  logic        r_hold_q;
  logic [31:0] rdata_q;
  logic [1:0]  rresp_q;

  int unsigned cnt_ar_q, cnt_r_q, cnt_aw_q, cnt_w_q, cnt_b_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      prev_rst_n_q <= 1'b0;
      aw_hold_q    <= 1'b0;
      awaddr_q     <= 32'd0;
      awprot_q     <= 3'd0;
      w_hold_q     <= 1'b0;
      wdata_q      <= 32'd0;
      wstrb_q      <= 4'd0;
      b_hold_q     <= 1'b0;
      bresp_q      <= 2'd0;
      ar_hold_q    <= 1'b0;
      araddr_q     <= 32'd0;
      arprot_q     <= 3'd0;
      r_hold_q     <= 1'b0;
      rdata_q      <= 32'd0;
      rresp_q      <= 2'd0;
      cnt_ar_q     <= 0;
      cnt_r_q      <= 0;
      cnt_aw_q     <= 0;
      cnt_w_q      <= 0;
      cnt_b_q      <= 0;
    end else begin
      prev_rst_n_q <= 1'b1;

      if (prev_rst_n_q) begin
        // AXI4-Lite Stability Rules: VALID & payload must remain stable until READY
        assert (!aw_hold_q || (awvalid_i && (awaddr_i == awaddr_q) && (awprot_i == awprot_q)))
          else $fatal(1, "SVA FAIL: AW channel unstable while !AWREADY");
        assert (!w_hold_q || (wvalid_i && (wdata_i == wdata_q) && (wstrb_i == wstrb_q)))
          else $fatal(1, "SVA FAIL: W channel unstable while !WREADY");
        assert (!b_hold_q || (bvalid_i && (bresp_i == bresp_q)))
          else $fatal(1, "SVA FAIL: B channel unstable while !BREADY");
        assert (!ar_hold_q || (arvalid_i && (araddr_i == araddr_q) && (arprot_i == arprot_q)))
          else $fatal(1, "SVA FAIL: AR channel unstable while !ARREADY");
        assert (!r_hold_q || (rvalid_i && (rdata_i == rdata_q) && (rresp_i == rresp_q)))
          else $fatal(1, "SVA FAIL: R channel unstable while !RREADY");
      end else begin
        assert (!awvalid_i && !wvalid_i && !bvalid_i && !arvalid_i && !rvalid_i)
          else $fatal(1, "SVA FAIL: AXI VALID non-zero coming out of reset");
      end

      aw_hold_q <= awvalid_i && !awready_i;
      awaddr_q  <= awaddr_i;
      awprot_q  <= awprot_i;

      w_hold_q  <= wvalid_i && !wready_i;
      wdata_q   <= wdata_i;
      wstrb_q   <= wstrb_i;

      b_hold_q  <= bvalid_i && !bready_i;
      bresp_q   <= bresp_i;

      ar_hold_q <= arvalid_i && !arready_i;
      araddr_q  <= araddr_i;
      arprot_q  <= arprot_i;

      r_hold_q  <= rvalid_i && !rready_i;
      rdata_q   <= rdata_i;
      rresp_q   <= rresp_i;

      if (arvalid_i && arready_i) cnt_ar_q <= cnt_ar_q + 1;
      if (rvalid_i  && rready_i)  cnt_r_q  <= cnt_r_q  + 1;
      if (awvalid_i && awready_i) cnt_aw_q <= cnt_aw_q + 1;
      if (wvalid_i  && wready_i)  cnt_w_q  <= cnt_w_q  + 1;
      if (bvalid_i  && bready_i)  cnt_b_q  <= cnt_b_q  + 1;
    end
  end

  assign cnt_ar_o = cnt_ar_q;
  assign cnt_r_o  = cnt_r_q;
  assign cnt_aw_o = cnt_aw_q;
  assign cnt_w_o  = cnt_w_q;
  assign cnt_b_o  = cnt_b_q;

endmodule
