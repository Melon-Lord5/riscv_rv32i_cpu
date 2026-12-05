`ifndef RV32I_DEFS_SVH
`define RV32I_DEFS_SVH

// RV32I Base Opcodes [6:0]
localparam logic [6:0] OPC_LOAD   = 7'b0000011;
localparam logic [6:0] OPC_MISC   = 7'b0001111; // FENCE
localparam logic [6:0] OPC_OP_IMM = 7'b0010011;
localparam logic [6:0] OPC_AUIPC  = 7'b0010111;
localparam logic [6:0] OPC_STORE  = 7'b0100011;
localparam logic [6:0] OPC_OP     = 7'b0110011;
localparam logic [6:0] OPC_LUI    = 7'b0110111;
localparam logic [6:0] OPC_BRANCH = 7'b1100011;
localparam logic [6:0] OPC_JALR   = 7'b1100111;
localparam logic [6:0] OPC_JAL    = 7'b1101111;
localparam logic [6:0] OPC_SYSTEM = 7'b1110011;

typedef logic [3:0] alu_op_e;
localparam alu_op_e ALU_ADD    = 4'd0;
localparam alu_op_e ALU_SUB    = 4'd1;
localparam alu_op_e ALU_SLL    = 4'd2;
localparam alu_op_e ALU_SLT    = 4'd3;
localparam alu_op_e ALU_SLTU   = 4'd4;
localparam alu_op_e ALU_XOR    = 4'd5;
localparam alu_op_e ALU_SRL    = 4'd6;
localparam alu_op_e ALU_SRA    = 4'd7;
localparam alu_op_e ALU_OR     = 4'd8;
localparam alu_op_e ALU_AND    = 4'd9;
localparam alu_op_e ALU_PASS_B = 4'd10;

typedef logic [2:0] br_op_e;
localparam br_op_e BR_EQ  = 3'b000;
localparam br_op_e BR_NE  = 3'b001;
localparam br_op_e BR_LT  = 3'b100;
localparam br_op_e BR_GE  = 3'b101;
localparam br_op_e BR_LTU = 3'b110;
localparam br_op_e BR_GEU = 3'b111;

typedef logic [1:0] mem_size_e;
localparam mem_size_e MSIZE_B = 2'd0;
localparam mem_size_e MSIZE_H = 2'd1;
localparam mem_size_e MSIZE_W = 2'd2;

typedef logic [1:0] wb_sel_e;
localparam wb_sel_e WB_ALU = 2'd0;
localparam wb_sel_e WB_MEM = 2'd1;
localparam wb_sel_e WB_PC4 = 2'd2;

typedef logic [2:0] imm_type_e;
localparam imm_type_e IMM_I = 3'd0;
localparam imm_type_e IMM_S = 3'd1;
localparam imm_type_e IMM_B = 3'd2;
localparam imm_type_e IMM_U = 3'd3;
localparam imm_type_e IMM_J = 3'd4;

typedef logic [1:0] fwd_sel_e;
localparam fwd_sel_e FWD_NONE = 2'd0;
localparam fwd_sel_e FWD_EX   = 2'd1;
localparam fwd_sel_e FWD_MEM  = 2'd2;

`endif
