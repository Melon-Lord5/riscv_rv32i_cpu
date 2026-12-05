`timescale 1ns/1ps

module axi_lite_arbiter (
  input  logic        clk,
  input  logic        rst_n,

  // Master 0: D-Cache (Priority 0 - Read/Write)
  input  logic        s0_awvalid_i,
  output logic        s0_awready_o,
  input  logic [31:0] s0_awaddr_i,
  input  logic [2:0]  s0_awprot_i,
  input  logic        s0_wvalid_i,
  output logic        s0_wready_o,
  input  logic [31:0] s0_wdata_i,
  input  logic [3:0]  s0_wstrb_i,
  output logic        s0_bvalid_o,
  input  logic        s0_bready_i,
  output logic [1:0]  s0_bresp_o,

  input  logic        s0_arvalid_i,
  output logic        s0_arready_o,
  input  logic [31:0] s0_araddr_i,
  input  logic [2:0]  s0_arprot_i,
  output logic        s0_rvalid_o,
  input  logic        s0_rready_i,
  output logic [31:0] s0_rdata_o,
  output logic [1:0]  s0_rresp_o,

  // Master 1: I-Cache (Priority 1 - Read-Only)
  input  logic        s1_arvalid_i,
  output logic        s1_arready_o,
  input  logic [31:0] s1_araddr_i,
  input  logic [2:0]  s1_arprot_i,
  output logic        s1_rvalid_o,
  input  logic        s1_rready_i,
  output logic [31:0] s1_rdata_o,
  output logic [1:0]  s1_rresp_o,

  // Downstream Unified AXI4-Lite Master Port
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
  input  logic [1:0]  m_axi_rresp_i
);

  typedef enum logic [1:0] {
    ARB_IDLE  = 2'd0,
    ARB_M0_WR = 2'd1,
    ARB_M0_RD = 2'd2,
    ARB_M1_RD = 2'd3
  } arb_state_e;

  arb_state_e state_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state_q <= ARB_IDLE;
    end else begin
      case (state_q)
        ARB_IDLE: begin
          // D-Cache has strict priority over I-Cache
          if (s0_awvalid_i || s0_wvalid_i) begin
            state_q <= ARB_M0_WR;
          end else if (s0_arvalid_i) begin
            state_q <= ARB_M0_RD;
          end else if (s1_arvalid_i) begin
            state_q <= ARB_M1_RD;
          end
        end

        ARB_M0_WR: begin
          if (m_axi_bvalid_i && m_axi_bready_o) begin
            state_q <= ARB_IDLE;
          end
        end

        ARB_M0_RD: begin
          if (m_axi_rvalid_i && m_axi_rready_o) begin
            state_q <= ARB_IDLE;
          end
        end

        ARB_M1_RD: begin
          if (m_axi_rvalid_i && m_axi_rready_o) begin
            state_q <= ARB_IDLE;
          end
        end

        default: state_q <= ARB_IDLE;
      endcase
    end
  end

  // Combinational muxing strictly gated by locked grant state_q
  always_comb begin
    m_axi_awvalid_o = 1'b0;
    m_axi_awaddr_o  = s0_awaddr_i;
    m_axi_awprot_o  = s0_awprot_i;
    m_axi_wvalid_o  = 1'b0;
    m_axi_wdata_o   = s0_wdata_i;
    m_axi_wstrb_o   = s0_wstrb_i;
    m_axi_bready_o  = 1'b0;

    m_axi_arvalid_o = 1'b0;
    m_axi_araddr_o  = 32'd0;
    m_axi_arprot_o  = 3'd0;
    m_axi_rready_o  = 1'b0;

    s0_awready_o = 1'b0;
    s0_wready_o  = 1'b0;
    s0_bvalid_o  = 1'b0;
    s0_bresp_o   = m_axi_bresp_i;

    s0_arready_o = 1'b0;
    s0_rvalid_o  = 1'b0;
    s0_rdata_o   = m_axi_rdata_i;
    s0_rresp_o   = m_axi_rresp_i;

    s1_arready_o = 1'b0;
    s1_rvalid_o  = 1'b0;
    s1_rdata_o   = m_axi_rdata_i;
    s1_rresp_o   = m_axi_rresp_i;

    case (state_q)
      ARB_M0_WR: begin
        m_axi_awvalid_o = s0_awvalid_i;
        m_axi_awaddr_o  = s0_awaddr_i;
        m_axi_awprot_o  = s0_awprot_i;
        s0_awready_o    = m_axi_awready_i;

        m_axi_wvalid_o  = s0_wvalid_i;
        m_axi_wdata_o   = s0_wdata_i;
        m_axi_wstrb_o   = s0_wstrb_i;
        s0_wready_o     = m_axi_wready_i;

        s0_bvalid_o     = m_axi_bvalid_i;
        m_axi_bready_o  = s0_bready_i;
      end

      ARB_M0_RD: begin
        m_axi_arvalid_o = s0_arvalid_i;
        m_axi_araddr_o  = s0_araddr_i;
        m_axi_arprot_o  = s0_arprot_i;
        s0_arready_o    = m_axi_arready_i;

        s0_rvalid_o     = m_axi_rvalid_i;
        m_axi_rready_o  = s0_rready_i;
      end

      ARB_M1_RD: begin
        m_axi_arvalid_o = s1_arvalid_i;
        m_axi_araddr_o  = s1_araddr_i;
        m_axi_arprot_o  = s1_arprot_i;
        s1_arready_o    = m_axi_arready_i;

        s1_rvalid_o     = m_axi_rvalid_i;
        m_axi_rready_o  = s1_rready_i;
      end

      default: begin
      end
    endcase
  end

endmodule
