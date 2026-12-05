`timescale 1ns/1ps
`include "rv32i_defs.svh"

module decoder (
  input  logic [31:0] instr_i,
  output imm_type_e   imm_type_o,
  output alu_op_e     alu_op_o,
  output logic        alu_src_a_pc_o,
  output logic        alu_src_b_imm_o,
  output br_op_e      br_op_o,
  output logic        is_branch_o,
  output logic        is_jal_o,
  output logic        is_jalr_o,
  output logic        mem_read_o,
  output logic        mem_write_o,
  output mem_size_e   mem_size_o,
  output logic        mem_unsigned_o,
  output wb_sel_e     wb_sel_o,
  output logic        reg_write_o,
  output logic        uses_rs1_o,
  output logic        uses_rs2_o,
  output logic        is_ebreak_o
);

  logic [6:0] opcode;
  logic [2:0] funct3;
  logic       bit30;

  assign opcode = instr_i[6:0];
  assign funct3 = instr_i[14:12];
  assign bit30  = instr_i[30];

  always_comb begin
    imm_type_o     = IMM_I;
    alu_op_o       = ALU_ADD;
    alu_src_a_pc_o = 1'b0;
    alu_src_b_imm_o = 1'b0;
    br_op_o        = BR_EQ;
    is_branch_o    = 1'b0;
    is_jal_o       = 1'b0;
    is_jalr_o      = 1'b0;
    mem_read_o     = 1'b0;
    mem_write_o    = 1'b0;
    mem_size_o     = MSIZE_W;
    mem_unsigned_o = 1'b0;
    wb_sel_o       = WB_ALU;
    reg_write_o    = 1'b0;
    uses_rs1_o     = 1'b0;
    uses_rs2_o     = 1'b0;
    is_ebreak_o    = 1'b0;

    case (opcode)
      OPC_LUI: begin
        imm_type_o      = IMM_U;
        alu_op_o        = ALU_PASS_B;
        alu_src_b_imm_o = 1'b1;
        wb_sel_o        = WB_ALU;
        reg_write_o     = 1'b1;
      end

      OPC_AUIPC: begin
        imm_type_o      = IMM_U;
        alu_op_o        = ALU_ADD;
        alu_src_a_pc_o  = 1'b1;
        alu_src_b_imm_o = 1'b1;
        wb_sel_o        = WB_ALU;
        reg_write_o     = 1'b1;
      end

      OPC_JAL: begin
        imm_type_o  = IMM_J;
        is_jal_o    = 1'b1;
        wb_sel_o    = WB_PC4;
        reg_write_o = 1'b1;
      end

      OPC_JALR: begin
        imm_type_o      = IMM_I;
        alu_op_o        = ALU_ADD;
        alu_src_a_pc_o  = 1'b0;
        alu_src_b_imm_o = 1'b1;
        is_jalr_o       = 1'b1;
        wb_sel_o        = WB_PC4;
        reg_write_o     = 1'b1;
        uses_rs1_o      = 1'b1;
      end

      OPC_BRANCH: begin
        imm_type_o      = IMM_B;
        alu_op_o        = ALU_SUB;
        alu_src_a_pc_o  = 1'b0;
        alu_src_b_imm_o = 1'b0;
        is_branch_o     = 1'b1;
        uses_rs1_o      = 1'b1;
        uses_rs2_o      = 1'b1;
        case (funct3)
          3'b000:  br_op_o = BR_EQ;
          3'b001:  br_op_o = BR_NE;
          3'b100:  br_op_o = BR_LT;
          3'b101:  br_op_o = BR_GE;
          3'b110:  br_op_o = BR_LTU;
          3'b111:  br_op_o = BR_GEU;
          default: br_op_o = BR_EQ;
        endcase
      end

      OPC_LOAD: begin
        imm_type_o      = IMM_I;
        alu_op_o        = ALU_ADD;
        alu_src_b_imm_o = 1'b1;
        mem_read_o      = 1'b1;
        wb_sel_o        = WB_MEM;
        reg_write_o     = 1'b1;
        uses_rs1_o      = 1'b1;
        case (funct3)
          3'b000: begin mem_size_o = MSIZE_B; mem_unsigned_o = 1'b0; end
          3'b001: begin mem_size_o = MSIZE_H; mem_unsigned_o = 1'b0; end
          3'b010: begin mem_size_o = MSIZE_W; mem_unsigned_o = 1'b0; end
          3'b100: begin mem_size_o = MSIZE_B; mem_unsigned_o = 1'b1; end
          3'b101: begin mem_size_o = MSIZE_H; mem_unsigned_o = 1'b1; end
          default: begin mem_size_o = MSIZE_W; mem_unsigned_o = 1'b0; end
        endcase
      end

      OPC_STORE: begin
        imm_type_o      = IMM_S;
        alu_op_o        = ALU_ADD;
        alu_src_b_imm_o = 1'b1;
        mem_write_o     = 1'b1;
        uses_rs1_o      = 1'b1;
        uses_rs2_o      = 1'b1;
        case (funct3)
          3'b000:  mem_size_o = MSIZE_B;
          3'b001:  mem_size_o = MSIZE_H;
          3'b010:  mem_size_o = MSIZE_W;
          default: mem_size_o = MSIZE_W;
        endcase
      end

      OPC_OP_IMM: begin
        imm_type_o      = IMM_I;
        alu_src_b_imm_o = 1'b1;
        wb_sel_o        = WB_ALU;
        reg_write_o     = 1'b1;
        uses_rs1_o      = 1'b1;
        case (funct3)
          3'b000: alu_op_o = ALU_ADD;
          3'b010: alu_op_o = ALU_SLT;
          3'b011: alu_op_o = ALU_SLTU;
          3'b100: alu_op_o = ALU_XOR;
          3'b110: alu_op_o = ALU_OR;
          3'b111: alu_op_o = ALU_AND;
          3'b001: alu_op_o = ALU_SLL;
          3'b101: alu_op_o = bit30 ? ALU_SRA : ALU_SRL;
          default: alu_op_o = ALU_ADD;
        endcase
      end

      OPC_OP: begin
        wb_sel_o    = WB_ALU;
        reg_write_o = 1'b1;
        uses_rs1_o  = 1'b1;
        uses_rs2_o  = 1'b1;
        case (funct3)
          3'b000: alu_op_o = bit30 ? ALU_SUB : ALU_ADD;
          3'b001: alu_op_o = ALU_SLL;
          3'b010: alu_op_o = ALU_SLT;
          3'b011: alu_op_o = ALU_SLTU;
          3'b100: alu_op_o = ALU_XOR;
          3'b101: alu_op_o = bit30 ? ALU_SRA : ALU_SRL;
          3'b110: alu_op_o = ALU_OR;
          3'b111: alu_op_o = ALU_AND;
          default: alu_op_o = ALU_ADD;
        endcase
      end

      OPC_MISC: begin
        // FENCE treated as architectural NOP
      end

      OPC_SYSTEM: begin
        if ((instr_i == 32'h0010_0073) || (instr_i == 32'h0000_0073)) begin
          is_ebreak_o = 1'b1;
        end
      end

      default: begin
      end
    endcase
  end

endmodule
