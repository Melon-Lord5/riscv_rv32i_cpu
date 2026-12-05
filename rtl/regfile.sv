`timescale 1ns/1ps

module regfile (
  input  logic        clk,
  input  logic        rst_n,
  input  logic [4:0]  rs1_addr_i,
  input  logic [4:0]  rs2_addr_i,
  output logic [31:0] rs1_data_o,
  output logic [31:0] rs2_data_o,
  input  logic        we_i,
  input  logic [4:0]  rd_addr_i,
  input  logic [31:0] rd_data_i
);

  logic [31:0] regs_q [0:31];
  integer idx;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (idx = 0; idx < 32; idx = idx + 1) begin
        regs_q[idx] <= 32'd0;
      end
    end else if (we_i && (rd_addr_i != 5'd0)) begin
      regs_q[rd_addr_i] <= rd_data_i;
    end
  end

  // Combinational read with WB->ID internal write-first bypass; x0 hardwired to 0
  always_comb begin
    if (rs1_addr_i == 5'd0) begin
      rs1_data_o = 32'd0;
    end else if (we_i && (rd_addr_i == rs1_addr_i)) begin
      rs1_data_o = rd_data_i;
    end else begin
      rs1_data_o = regs_q[rs1_addr_i];
    end

    if (rs2_addr_i == 5'd0) begin
      rs2_data_o = 32'd0;
    end else if (we_i && (rd_addr_i == rs2_addr_i)) begin
      rs2_data_o = rd_data_i;
    end else begin
      rs2_data_o = regs_q[rs2_addr_i];
    end
  end

endmodule
