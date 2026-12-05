`timescale 1ns/1ps
`include "rv32i_defs.svh"

module forwarding_unit (
  input  logic [4:0] ex_rs1_i,
  input  logic [4:0] ex_rs2_i,
  input  logic       mem_reg_we_eff_i,
  input  logic       mem_is_load_i,
  input  logic [4:0] mem_rd_i,
  input  logic       wb_reg_we_eff_i,
  input  logic [4:0] wb_rd_i,
  output fwd_sel_e   fwd_a_o,
  output fwd_sel_e   fwd_b_o
);

  always_comb begin
    fwd_a_o = FWD_NONE;
    if (mem_reg_we_eff_i && !mem_is_load_i && (mem_rd_i == ex_rs1_i)) begin
      fwd_a_o = FWD_EX;
    end else if (wb_reg_we_eff_i && (wb_rd_i == ex_rs1_i)) begin
      fwd_a_o = FWD_MEM;
    end

    fwd_b_o = FWD_NONE;
    if (mem_reg_we_eff_i && !mem_is_load_i && (mem_rd_i == ex_rs2_i)) begin
      fwd_b_o = FWD_EX;
    end else if (wb_reg_we_eff_i && (wb_rd_i == ex_rs2_i)) begin
      fwd_b_o = FWD_MEM;
    end
  end

endmodule
