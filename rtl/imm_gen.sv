`timescale 1ns/1ps
`include "rv32i_defs.svh"

module imm_gen (
  input  logic [31:0] instr_i,
  input  imm_type_e   imm_type_i,
  output logic [31:0] imm_o
);

  logic _unused_opc;
  assign _unused_opc = &{1'b0, instr_i[6:0]};

  always_comb begin
    unique case (imm_type_i)
      IMM_I:   imm_o = {{20{instr_i[31]}}, instr_i[31:20]};
      IMM_S:   imm_o = {{20{instr_i[31]}}, instr_i[31:25], instr_i[11:7]};
      IMM_B:   imm_o = {{19{instr_i[31]}}, instr_i[31], instr_i[7], instr_i[30:25], instr_i[11:8], 1'b0};
      IMM_U:   imm_o = {instr_i[31:12], 12'b0};
      IMM_J:   imm_o = {{11{instr_i[31]}}, instr_i[31], instr_i[19:12], instr_i[20], instr_i[30:21], 1'b0};
      default: imm_o = 32'd0;
    endcase
  end

endmodule
