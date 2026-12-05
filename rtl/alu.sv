`timescale 1ns/1ps
`include "rv32i_defs.svh"

module alu (
  input  logic [31:0] op_a_i,
  input  logic [31:0] op_b_i,
  input  alu_op_e     alu_op_i,
  input  br_op_e      br_op_i,
  output logic [31:0] alu_res_o,
  output logic        br_taken_o
);

  logic [4:0]  shamt;
  logic        is_sub;
  logic [31:0] ks_sum;
  logic        ks_cout;
  logic        eq_flag;
  logic        lt_signed;
  logic        lt_unsigned;

  assign shamt = op_b_i[4:0];
  assign is_sub = (alu_op_i == ALU_SUB) || (alu_op_i == ALU_SLT) || (alu_op_i == ALU_SLTU);

  // Shared 32-bit Kogge-Stone parallel-prefix adder/subtractor for ADD/SUB/SLT/SLTU/JALR/Branches
  kogge_stone_adder32 u_ks_add (
    .a_i    (op_a_i),
    .b_i    (op_b_i),
    .sub_i  (is_sub),
    .sum_o  (ks_sum),
    .cout_o (ks_cout)
  );

  assign eq_flag     = (op_a_i == op_b_i);
  assign lt_unsigned = !ks_cout;
  assign lt_signed   = (op_a_i[31] != op_b_i[31]) ? op_a_i[31] : ks_sum[31];

  always_comb begin
    case (alu_op_i)
      ALU_ADD:    alu_res_o = ks_sum;
      ALU_SUB:    alu_res_o = ks_sum;
      ALU_SLL:    alu_res_o = op_a_i << shamt;
      ALU_SLT:    alu_res_o = {31'd0, lt_signed};
      ALU_SLTU:   alu_res_o = {31'd0, lt_unsigned};
      ALU_XOR:    alu_res_o = op_a_i ^ op_b_i;
      ALU_SRL:    alu_res_o = op_a_i >> shamt;
      ALU_SRA:    alu_res_o = $unsigned($signed(op_a_i) >>> shamt);
      ALU_OR:     alu_res_o = op_a_i | op_b_i;
      ALU_AND:    alu_res_o = op_a_i & op_b_i;
      ALU_PASS_B: alu_res_o = op_b_i;
      default:    alu_res_o = 32'd0;
    endcase
  end

  always_comb begin
    case (br_op_i)
      BR_EQ:   br_taken_o = eq_flag;
      BR_NE:   br_taken_o = !eq_flag;
      BR_LT:   br_taken_o = lt_signed;
      BR_GE:   br_taken_o = !lt_signed;
      BR_LTU:  br_taken_o = lt_unsigned;
      BR_GEU:  br_taken_o = !lt_unsigned;
      default: br_taken_o = 1'b0;
    endcase
  end

endmodule
