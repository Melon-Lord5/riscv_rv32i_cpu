`timescale 1ns/1ps
`include "rv32i_defs.svh"

module rv32i_core (
  input  logic        clk,
  input  logic        rst_n,

  // Instruction Memory / I-Cache Interface
  output logic        imem_req_o,
  output logic        imem_consume_o,
  output logic        imem_pc_advance_o,
  output logic [31:0] imem_pc_o,
  output logic [31:0] imem_next_pc_o,
  input  logic [31:0] imem_rdata_i,
  input  logic        imem_stall_i,

  // Data Memory / D-Cache Interface
  output logic        dmem_req_o,
  output logic        dmem_we_o,
  output logic [31:0] dmem_addr_o,
  output logic [31:0] dmem_wdata_o,
  output logic [3:0]  dmem_wstrb_o,
  input  logic [31:0] dmem_rdata_i,
  input  logic        dmem_stall_i,

  // Status, Lockstep Retirement & Performance Counters
  output logic        halted_o,
  output logic        commit_valid_o,
  output logic [31:0] commit_pc_o,
  output logic [31:0] commit_instr_o,
  output logic        commit_rd_we_o,
  output logic [4:0]  commit_rd_o,
  output logic [31:0] commit_rd_val_o,
  output logic        commit_mem_we_o,
  output logic [31:0] commit_mem_addr_o,
  output logic [3:0]  commit_mem_wstrb_o,
  output logic [31:0] commit_mem_wdata_o,
  output logic        commit_is_ebreak_o,
  output logic [31:0] perf_cycles_o,
  output logic [31:0] perf_instret_o,
  output logic [31:0] perf_br_total_o,
  output logic [31:0] perf_br_mispred_o,
  output logic [31:0] perf_load_use_stalls_o
);

  // --------------------------------------------------------------------------
  // IF State & IF/ID Pipeline Registers
  // --------------------------------------------------------------------------
  logic [31:0] pc_q;
  logic        pending_redirect_q;
  logic [31:0] pending_target_q;
  logic        halted_q;

  logic        if_id_valid_q;
  logic [31:0] if_id_pc_q;
  logic [31:0] if_id_pc_plus4_q;
  logic [31:0] if_id_instr_q;
  logic        if_id_pred_taken_q;
  logic [31:0] if_id_pred_target_q;

  // --------------------------------------------------------------------------
  // ID/EX Pipeline Registers
  // --------------------------------------------------------------------------
  logic        id_ex_valid_q;
  logic [31:0] id_ex_pc_q;
  logic [31:0] id_ex_pc_plus4_q;
  logic [31:0] id_ex_instr_q;
  logic [31:0] id_ex_rs1_data_q;
  logic [31:0] id_ex_rs2_data_q;
  logic [31:0] id_ex_imm_q;
  logic [4:0]  id_ex_rs1_q;
  logic [4:0]  id_ex_rs2_q;
  logic [4:0]  id_ex_rd_q;
  alu_op_e     id_ex_alu_op_q;
  logic        id_ex_alu_src_a_pc_q;
  logic        id_ex_alu_src_b_imm_q;
  br_op_e      id_ex_br_op_q;
  logic        id_ex_is_branch_q;
  logic        id_ex_is_jal_q;
  logic        id_ex_is_jalr_q;
  logic        id_ex_mem_read_q;
  logic        id_ex_mem_write_q;
  mem_size_e   id_ex_mem_size_q;
  logic        id_ex_mem_unsigned_q;
  wb_sel_e     id_ex_wb_sel_q;
  logic        id_ex_reg_write_q;
  logic        id_ex_is_ebreak_q;
  logic        id_ex_pred_taken_q;
  logic [31:0] id_ex_pred_target_q;
  logic [31:0] id_ex_branch_target_q;

  // --------------------------------------------------------------------------
  // EX/MEM Pipeline Registers
  // --------------------------------------------------------------------------
  logic        ex_mem_valid_q;
  logic [31:0] ex_mem_pc_q;
  logic [31:0] ex_mem_pc_plus4_q;
  logic [31:0] ex_mem_instr_q;
  logic [31:0] ex_mem_alu_result_q;
  logic [31:0] ex_mem_store_data_q;
  logic [4:0]  ex_mem_rd_q;
  logic        ex_mem_mem_read_q;
  logic        ex_mem_mem_write_q;
  mem_size_e   ex_mem_mem_size_q;
  logic        ex_mem_mem_unsigned_q;
  wb_sel_e     ex_mem_wb_sel_q;
  logic        ex_mem_reg_we_eff_q;
  logic        ex_mem_is_ebreak_q;

  // --------------------------------------------------------------------------
  // MEM/WB Pipeline Registers
  // --------------------------------------------------------------------------
  logic        mem_wb_valid_q;
  logic [31:0] mem_wb_pc_q;
  logic [31:0] mem_wb_instr_q;
  logic [31:0] mem_wb_wb_data_q;
  logic [4:0]  mem_wb_rd_q;
  logic        mem_wb_reg_we_eff_q;
  logic        mem_wb_mem_we_q;
  logic [31:0] mem_wb_mem_addr_q;
  logic [3:0]  mem_wb_mem_wstrb_q;
  logic [31:0] mem_wb_mem_wdata_q;
  logic        mem_wb_is_ebreak_q;

  // Performance counters
  logic [31:0] perf_cycles_q;
  logic [31:0] perf_instret_q;
  logic [31:0] perf_br_total_q;
  logic [31:0] perf_br_mispred_q;
  logic [31:0] perf_load_use_stalls_q;

  // --------------------------------------------------------------------------
  // Hazard & Control Wires
  // --------------------------------------------------------------------------
  logic load_use_stall;
  logic pc_en;
  logic if_id_en;
  logic if_id_flush;
  logic id_ex_en;
  logic id_ex_flush;
  logic ex_mem_en;
  logic ex_mem_flush;
  logic mem_wb_en;
  logic mem_wb_flush;

  // --------------------------------------------------------------------------
  // IF Stage Signals
  // --------------------------------------------------------------------------
  logic        bp_pred_taken;
  logic [31:0] bp_pred_target;
  logic [31:0] pc_plus4_if;
  logic [31:0] if_seq_next_pc;
  logic [31:0] pc_next;

  // --------------------------------------------------------------------------
  // ID Stage Signals
  // --------------------------------------------------------------------------
  logic [4:0]  id_rs1;
  logic [4:0]  id_rs2;
  logic [4:0]  id_rd;
  logic [31:0] id_rs1_data;
  logic [31:0] id_rs2_data;
  logic [31:0] id_imm;
  imm_type_e   id_imm_type;
  alu_op_e     id_alu_op;
  logic        id_alu_src_a_pc;
  logic        id_alu_src_b_imm;
  br_op_e      id_br_op;
  logic        id_is_branch;
  logic        id_is_jal;
  logic        id_is_jalr;
  logic        id_mem_read;
  logic        id_mem_write;
  mem_size_e   id_mem_size;
  logic        id_mem_unsigned;
  wb_sel_e     id_wb_sel;
  logic        id_reg_write;
  logic        id_uses_rs1;
  logic        id_uses_rs2;
  logic        id_is_ebreak;
  logic [31:0] id_branch_target;
  logic        id_reg_we_eff;

  // --------------------------------------------------------------------------
  // EX Stage Signals
  // --------------------------------------------------------------------------
  fwd_sel_e    fwd_a;
  fwd_sel_e    fwd_b;
  logic [31:0] ex_mem_fwd_val;
  logic [31:0] ex_fwd_rs1;
  logic [31:0] ex_fwd_rs2;
  logic [31:0] ex_alu_op_a;
  logic [31:0] ex_alu_op_b;
  logic [31:0] ex_alu_res;
  logic        ex_br_taken;
  logic [31:0] ex_jalr_target;
  logic        ex_is_ctrl;
  logic        ex_actual_taken;
  logic [31:0] ex_actual_target;
  logic        ex_mispred;
  logic        ex_redirect;
  logic        bp_upd_en;

  // --------------------------------------------------------------------------
  // MEM Stage Signals
  // --------------------------------------------------------------------------
  logic [31:0] mem_word_addr;
  logic [1:0]  mem_byte_off;
  logic [3:0]  mem_wstrb;
  logic [31:0] mem_wdata_aligned;
  logic [31:0] mem_wdata_masked;
  logic [31:0] mem_rdata_ext;
  logic [7:0]  mem_byte_sel;
  logic [15:0] mem_half_sel;
  logic [31:0] mem_wb_val;

  // --------------------------------------------------------------------------
  // Submodule Instantiations
  // --------------------------------------------------------------------------
  branch_predictor u_bp (
    .clk             (clk),
    .rst_n           (rst_n),
    .if_pc_i         (pc_q),
    .pred_taken_o    (bp_pred_taken),
    .pred_target_o   (bp_pred_target),
    .upd_en_i        (bp_upd_en),
    .upd_is_cond_i   (id_ex_is_branch_q),
    .upd_is_uncond_i (id_ex_is_jal_q || id_ex_is_jalr_q),
    .upd_pc_i        (id_ex_pc_q),
    .upd_taken_i     (ex_actual_taken),
    .upd_target_i    (ex_actual_target)
  );

  regfile u_regfile (
    .clk        (clk),
    .rst_n      (rst_n),
    .rs1_addr_i (id_rs1),
    .rs2_addr_i (id_rs2),
    .rs1_data_o (id_rs1_data),
    .rs2_data_o (id_rs2_data),
    .we_i       (mem_wb_reg_we_eff_q && !dmem_stall_i && !halted_q),
    .rd_addr_i  (mem_wb_rd_q),
    .rd_data_i  (mem_wb_wb_data_q)
  );

  decoder u_decoder (
    .instr_i         (if_id_instr_q),
    .imm_type_o      (id_imm_type),
    .alu_op_o        (id_alu_op),
    .alu_src_a_pc_o  (id_alu_src_a_pc),
    .alu_src_b_imm_o (id_alu_src_b_imm),
    .br_op_o         (id_br_op),
    .is_branch_o     (id_is_branch),
    .is_jal_o        (id_is_jal),
    .is_jalr_o       (id_is_jalr),
    .mem_read_o      (id_mem_read),
    .mem_write_o     (id_mem_write),
    .mem_size_o      (id_mem_size),
    .mem_unsigned_o  (id_mem_unsigned),
    .wb_sel_o        (id_wb_sel),
    .reg_write_o     (id_reg_write),
    .uses_rs1_o      (id_uses_rs1),
    .uses_rs2_o      (id_uses_rs2),
    .is_ebreak_o     (id_is_ebreak)
  );

  imm_gen u_imm_gen (
    .instr_i    (if_id_instr_q),
    .imm_type_i (id_imm_type),
    .imm_o      (id_imm)
  );

  forwarding_unit u_fwd (
    .ex_rs1_i         (id_ex_rs1_q),
    .ex_rs2_i         (id_ex_rs2_q),
    .mem_reg_we_eff_i (ex_mem_reg_we_eff_q),
    .mem_is_load_i    (ex_mem_mem_read_q),
    .mem_rd_i         (ex_mem_rd_q),
    .wb_reg_we_eff_i  (mem_wb_reg_we_eff_q),
    .wb_rd_i          (mem_wb_rd_q),
    .fwd_a_o          (fwd_a),
    .fwd_b_o          (fwd_b)
  );

  hazard_unit u_hazard (
    .id_valid_i         (if_id_valid_q),
    .id_uses_rs1_i      (id_uses_rs1),
    .id_uses_rs2_i      (id_uses_rs2),
    .id_rs1_i           (id_rs1),
    .id_rs2_i           (id_rs2),
    .ex_valid_i         (id_ex_valid_q),
    .ex_mem_read_i      (id_ex_mem_read_q),
    .ex_rd_i            (id_ex_rd_q),
    .ex_redirect_i      (ex_redirect),
    .ex_ebreak_i        (id_ex_valid_q && id_ex_is_ebreak_q),
    .icache_stall_i     (imem_stall_i),
    .dcache_stall_i     (dmem_stall_i),
    .pending_redirect_i (pending_redirect_q),
    .halted_i           (halted_q),
    .load_use_stall_o   (load_use_stall),
    .pc_en_o            (pc_en),
    .if_id_en_o         (if_id_en),
    .if_id_flush_o      (if_id_flush),
    .id_ex_en_o         (id_ex_en),
    .id_ex_flush_o      (id_ex_flush),
    .ex_mem_en_o        (ex_mem_en),
    .ex_mem_flush_o     (ex_mem_flush),
    .mem_wb_en_o        (mem_wb_en),
    .mem_wb_flush_o     (mem_wb_flush)
  );

  alu u_alu (
    .op_a_i     (ex_alu_op_a),
    .op_b_i     (ex_alu_op_b),
    .alu_op_i   (id_ex_alu_op_q),
    .br_op_i    (id_ex_br_op_q),
    .alu_res_o  (ex_alu_res),
    .br_taken_o (ex_br_taken)
  );

  // --------------------------------------------------------------------------
  // IF Stage Combinational Logic
  // --------------------------------------------------------------------------
  assign pc_plus4_if    = pc_q + 32'd4;
  assign if_seq_next_pc = bp_pred_taken ? bp_pred_target : pc_plus4_if;

  always_comb begin
    if (pending_redirect_q) begin
      pc_next = pending_target_q;
    end else if (ex_redirect) begin
      pc_next = ex_actual_target;
    end else if (!pc_en) begin
      pc_next = pc_q;
    end else begin
      pc_next = if_seq_next_pc;
    end
  end

  assign imem_req_o        = !halted_q;
  assign imem_consume_o    = if_id_en && !if_id_flush;
  assign imem_pc_advance_o = pc_en;
  assign imem_pc_o         = pc_q;
  assign imem_next_pc_o    = pc_en ? pc_next : pc_q;

  // --------------------------------------------------------------------------
  // ID Stage Decode Assignments & Static Branch/JAL Target Pre-Computation
  // --------------------------------------------------------------------------
  logic _unused_id_tgt_cout;
  assign id_rs1        = if_id_instr_q[19:15];
  assign id_rs2        = if_id_instr_q[24:20];
  assign id_rd         = if_id_instr_q[11:7];
  assign id_reg_we_eff = id_reg_write && (id_rd != 5'd0);

  kogge_stone_adder32 u_id_target_add (
    .a_i    (if_id_pc_q),
    .b_i    (id_imm),
    .sub_i  (1'b0),
    .sum_o  (id_branch_target),
    .cout_o (_unused_id_tgt_cout)
  );

  // --------------------------------------------------------------------------
  // EX Stage Forwarding, ALU Muxes & Branch Resolution
  // --------------------------------------------------------------------------
  assign ex_mem_fwd_val = (ex_mem_wb_sel_q == WB_PC4) ? ex_mem_pc_plus4_q : ex_mem_alu_result_q;

  always_comb begin
    case (fwd_a)
      FWD_EX:  ex_fwd_rs1 = ex_mem_fwd_val;
      FWD_MEM: ex_fwd_rs1 = mem_wb_wb_data_q;
      default: ex_fwd_rs1 = id_ex_rs1_data_q;
    endcase

    case (fwd_b)
      FWD_EX:  ex_fwd_rs2 = ex_mem_fwd_val;
      FWD_MEM: ex_fwd_rs2 = mem_wb_wb_data_q;
      default: ex_fwd_rs2 = id_ex_rs2_data_q;
    endcase
  end

  assign ex_alu_op_a = id_ex_alu_src_a_pc_q  ? id_ex_pc_q  : ex_fwd_rs1;
  assign ex_alu_op_b = id_ex_alu_src_b_imm_q ? id_ex_imm_q : ex_fwd_rs2;

  // JALR uses the shared Kogge-Stone ALU result (ex_fwd_rs1 + id_ex_imm_q) with bit0 cleared
  assign ex_jalr_target = {ex_alu_res[31:1], 1'b0};
  assign ex_is_ctrl     = id_ex_valid_q && (id_ex_is_branch_q || id_ex_is_jal_q || id_ex_is_jalr_q);

  always_comb begin
    ex_actual_taken  = 1'b0;
    ex_actual_target = id_ex_pc_plus4_q;
    if (id_ex_is_jal_q) begin
      ex_actual_taken  = 1'b1;
      ex_actual_target = id_ex_branch_target_q;
    end else if (id_ex_is_jalr_q) begin
      ex_actual_taken  = 1'b1;
      ex_actual_target = ex_jalr_target;
    end else if (id_ex_is_branch_q) begin
      ex_actual_taken  = ex_br_taken;
      ex_actual_target = ex_br_taken ? id_ex_branch_target_q : id_ex_pc_plus4_q;
    end
  end

  assign ex_mispred  = ex_is_ctrl &&
                       ((ex_actual_taken != id_ex_pred_taken_q) ||
                        (ex_actual_taken && (ex_actual_target != id_ex_pred_target_q)));
  assign ex_redirect = ex_mispred && !dmem_stall_i && !halted_q;
  assign bp_upd_en   = ex_is_ctrl && !dmem_stall_i && !halted_q;

  // --------------------------------------------------------------------------
  // MEM Stage Store Formatting & Load Sign/Zero Extension
  // --------------------------------------------------------------------------
  assign mem_word_addr = {ex_mem_alu_result_q[31:2], 2'b00};
  assign mem_byte_off  = ex_mem_alu_result_q[1:0];

  always_comb begin
    mem_wstrb         = 4'b0000;
    mem_wdata_aligned = ex_mem_store_data_q;
    if (ex_mem_mem_write_q) begin
      case (ex_mem_mem_size_q)
        MSIZE_B: begin
          mem_wstrb         = 4'b0001 << mem_byte_off;
          mem_wdata_aligned = {4{ex_mem_store_data_q[7:0]}};
        end
        MSIZE_H: begin
          mem_wstrb         = mem_byte_off[1] ? 4'b1100 : 4'b0011;
          mem_wdata_aligned = {2{ex_mem_store_data_q[15:0]}};
        end
        MSIZE_W: begin
          mem_wstrb         = 4'b1111;
          mem_wdata_aligned = ex_mem_store_data_q;
        end
        default: begin
          mem_wstrb         = 4'b0000;
          mem_wdata_aligned = 32'd0;
        end
      endcase
    end
  end

  assign mem_wdata_masked = {
    mem_wstrb[3] ? mem_wdata_aligned[31:24] : 8'h00,
    mem_wstrb[2] ? mem_wdata_aligned[23:16] : 8'h00,
    mem_wstrb[1] ? mem_wdata_aligned[15:8]  : 8'h00,
    mem_wstrb[0] ? mem_wdata_aligned[7:0]   : 8'h00
  };

  assign dmem_req_o   = ex_mem_valid_q && (ex_mem_mem_read_q || ex_mem_mem_write_q) &&
                        !halted_q && !(mem_wb_valid_q && mem_wb_is_ebreak_q);
  assign dmem_we_o    = ex_mem_mem_write_q;
  assign dmem_addr_o  = mem_word_addr;
  assign dmem_wdata_o = mem_wdata_aligned;
  assign dmem_wstrb_o = mem_wstrb;

  always_comb begin
    case (mem_byte_off)
      2'd0: mem_byte_sel = dmem_rdata_i[7:0];
      2'd1: mem_byte_sel = dmem_rdata_i[15:8];
      2'd2: mem_byte_sel = dmem_rdata_i[23:16];
      2'd3: mem_byte_sel = dmem_rdata_i[31:24];
    endcase

    mem_half_sel = mem_byte_off[1] ? dmem_rdata_i[31:16] : dmem_rdata_i[15:0];

    case (ex_mem_mem_size_q)
      MSIZE_B: mem_rdata_ext = ex_mem_mem_unsigned_q ? {24'd0, mem_byte_sel} : {{24{mem_byte_sel[7]}}, mem_byte_sel};
      MSIZE_H: mem_rdata_ext = ex_mem_mem_unsigned_q ? {16'd0, mem_half_sel} : {{16{mem_half_sel[15]}}, mem_half_sel};
      MSIZE_W: mem_rdata_ext = dmem_rdata_i;
      default: mem_rdata_ext = dmem_rdata_i;
    endcase
  end

  always_comb begin
    case (ex_mem_wb_sel_q)
      WB_MEM:  mem_wb_val = mem_rdata_ext;
      WB_PC4:  mem_wb_val = ex_mem_pc_plus4_q;
      default: mem_wb_val = ex_mem_alu_result_q;
    endcase
  end

  // --------------------------------------------------------------------------
  // Sequential Pipeline Registers & Performance Counters
  // --------------------------------------------------------------------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      pc_q                   <= 32'd0;
      pending_redirect_q     <= 1'b0;
      pending_target_q       <= 32'd0;
      halted_q               <= 1'b0;

      if_id_valid_q          <= 1'b0;
      if_id_pc_q             <= 32'd0;
      if_id_pc_plus4_q       <= 32'd0;
      if_id_instr_q          <= 32'd0;
      if_id_pred_taken_q     <= 1'b0;
      if_id_pred_target_q    <= 32'd0;

      id_ex_valid_q          <= 1'b0;
      id_ex_pc_q             <= 32'd0;
      id_ex_pc_plus4_q       <= 32'd0;
      id_ex_instr_q          <= 32'd0;
      id_ex_rs1_data_q       <= 32'd0;
      id_ex_rs2_data_q       <= 32'd0;
      id_ex_imm_q            <= 32'd0;
      id_ex_rs1_q            <= 5'd0;
      id_ex_rs2_q            <= 5'd0;
      id_ex_rd_q             <= 5'd0;
      id_ex_alu_op_q         <= ALU_ADD;
      id_ex_alu_src_a_pc_q   <= 1'b0;
      id_ex_alu_src_b_imm_q  <= 1'b0;
      id_ex_br_op_q          <= BR_EQ;
      id_ex_is_branch_q      <= 1'b0;
      id_ex_is_jal_q         <= 1'b0;
      id_ex_is_jalr_q        <= 1'b0;
      id_ex_mem_read_q       <= 1'b0;
      id_ex_mem_write_q      <= 1'b0;
      id_ex_mem_size_q       <= MSIZE_W;
      id_ex_mem_unsigned_q   <= 1'b0;
      id_ex_wb_sel_q         <= WB_ALU;
      id_ex_reg_write_q      <= 1'b0;
      id_ex_is_ebreak_q      <= 1'b0;
      id_ex_pred_taken_q     <= 1'b0;
      id_ex_pred_target_q    <= 32'd0;
      id_ex_branch_target_q  <= 32'd0;

      ex_mem_valid_q         <= 1'b0;
      ex_mem_pc_q            <= 32'd0;
      ex_mem_pc_plus4_q      <= 32'd0;
      ex_mem_instr_q         <= 32'd0;
      ex_mem_alu_result_q    <= 32'd0;
      ex_mem_store_data_q    <= 32'd0;
      ex_mem_rd_q            <= 5'd0;
      ex_mem_mem_read_q      <= 1'b0;
      ex_mem_mem_write_q     <= 1'b0;
      ex_mem_mem_size_q      <= MSIZE_W;
      ex_mem_mem_unsigned_q  <= 1'b0;
      ex_mem_wb_sel_q        <= WB_ALU;
      ex_mem_reg_we_eff_q    <= 1'b0;
      ex_mem_is_ebreak_q     <= 1'b0;

      mem_wb_valid_q         <= 1'b0;
      mem_wb_pc_q            <= 32'd0;
      mem_wb_instr_q         <= 32'd0;
      mem_wb_wb_data_q       <= 32'd0;
      mem_wb_rd_q            <= 5'd0;
      mem_wb_reg_we_eff_q    <= 1'b0;
      mem_wb_mem_we_q        <= 1'b0;
      mem_wb_mem_addr_q      <= 32'd0;
      mem_wb_mem_wstrb_q     <= 4'd0;
      mem_wb_mem_wdata_q     <= 32'd0;
      mem_wb_is_ebreak_q     <= 1'b0;

      perf_cycles_q          <= 32'd0;
      perf_instret_q         <= 32'd0;
      perf_br_total_q        <= 32'd0;
      perf_br_mispred_q      <= 32'd0;
      perf_load_use_stalls_q <= 32'd0;
    end else begin
      if (mem_wb_valid_q && mem_wb_is_ebreak_q && !dmem_stall_i) begin
        halted_q <= 1'b1;
      end

      if (!halted_q && !dmem_stall_i) begin
        if (ex_redirect && imem_stall_i) begin
          pending_redirect_q <= 1'b1;
          pending_target_q   <= ex_actual_target;
        end else if (pending_redirect_q && !imem_stall_i) begin
          pending_redirect_q <= 1'b0;
        end
      end

      if (pc_en) begin
        pc_q <= pc_next;
      end

      if (if_id_flush) begin
        if_id_valid_q       <= 1'b0;
        if_id_pc_q          <= 32'd0;
        if_id_pc_plus4_q    <= 32'd0;
        if_id_instr_q       <= 32'd0;
        if_id_pred_taken_q  <= 1'b0;
        if_id_pred_target_q <= 32'd0;
      end else if (if_id_en) begin
        if_id_valid_q       <= 1'b1;
        if_id_pc_q          <= pc_q;
        if_id_pc_plus4_q    <= pc_plus4_if;
        if_id_instr_q       <= imem_rdata_i;
        if_id_pred_taken_q  <= bp_pred_taken;
        if_id_pred_target_q <= bp_pred_target;
      end

      if (id_ex_flush) begin
        id_ex_valid_q         <= 1'b0;
        id_ex_pc_q            <= 32'd0;
        id_ex_pc_plus4_q      <= 32'd0;
        id_ex_instr_q         <= 32'd0;
        id_ex_rs1_data_q      <= 32'd0;
        id_ex_rs2_data_q      <= 32'd0;
        id_ex_imm_q           <= 32'd0;
        id_ex_rs1_q           <= 5'd0;
        id_ex_rs2_q           <= 5'd0;
        id_ex_rd_q            <= 5'd0;
        id_ex_alu_op_q        <= ALU_ADD;
        id_ex_alu_src_a_pc_q  <= 1'b0;
        id_ex_alu_src_b_imm_q <= 1'b0;
        id_ex_br_op_q         <= BR_EQ;
        id_ex_is_branch_q     <= 1'b0;
        id_ex_is_jal_q        <= 1'b0;
        id_ex_is_jalr_q       <= 1'b0;
        id_ex_mem_read_q      <= 1'b0;
        id_ex_mem_write_q     <= 1'b0;
        id_ex_mem_size_q      <= MSIZE_W;
        id_ex_mem_unsigned_q  <= 1'b0;
        id_ex_wb_sel_q        <= WB_ALU;
        id_ex_reg_write_q     <= 1'b0;
        id_ex_is_ebreak_q     <= 1'b0;
        id_ex_pred_taken_q    <= 1'b0;
        id_ex_pred_target_q   <= 32'd0;
        id_ex_branch_target_q <= 32'd0;
      end else if (id_ex_en) begin
        id_ex_valid_q         <= if_id_valid_q;
        id_ex_pc_q            <= if_id_pc_q;
        id_ex_pc_plus4_q      <= if_id_pc_plus4_q;
        id_ex_instr_q         <= if_id_instr_q;
        id_ex_rs1_data_q      <= id_rs1_data;
        id_ex_rs2_data_q      <= id_rs2_data;
        id_ex_imm_q           <= id_imm;
        id_ex_rs1_q           <= id_rs1;
        id_ex_rs2_q           <= id_rs2;
        id_ex_rd_q            <= id_rd;
        id_ex_alu_op_q        <= id_alu_op;
        id_ex_alu_src_a_pc_q  <= id_alu_src_a_pc;
        id_ex_alu_src_b_imm_q <= id_alu_src_b_imm;
        id_ex_br_op_q         <= id_br_op;
        id_ex_is_branch_q     <= id_is_branch;
        id_ex_is_jal_q        <= id_is_jal;
        id_ex_is_jalr_q       <= id_is_jalr;
        id_ex_mem_read_q      <= id_mem_read;
        id_ex_mem_write_q     <= id_mem_write;
        id_ex_mem_size_q      <= id_mem_size;
        id_ex_mem_unsigned_q  <= id_mem_unsigned;
        id_ex_wb_sel_q        <= id_wb_sel;
        id_ex_reg_write_q     <= id_reg_we_eff;
        id_ex_is_ebreak_q     <= id_is_ebreak;
        id_ex_pred_taken_q    <= if_id_pred_taken_q;
        id_ex_pred_target_q   <= if_id_pred_target_q;
        id_ex_branch_target_q <= id_branch_target;
      end

      if (ex_mem_flush) begin
        ex_mem_valid_q        <= 1'b0;
        ex_mem_pc_q           <= 32'd0;
        ex_mem_pc_plus4_q     <= 32'd0;
        ex_mem_instr_q        <= 32'd0;
        ex_mem_alu_result_q   <= 32'd0;
        ex_mem_store_data_q   <= 32'd0;
        ex_mem_rd_q           <= 5'd0;
        ex_mem_mem_read_q     <= 1'b0;
        ex_mem_mem_write_q    <= 1'b0;
        ex_mem_mem_size_q     <= MSIZE_W;
        ex_mem_mem_unsigned_q <= 1'b0;
        ex_mem_wb_sel_q       <= WB_ALU;
        ex_mem_reg_we_eff_q   <= 1'b0;
        ex_mem_is_ebreak_q    <= 1'b0;
      end else if (ex_mem_en) begin
        ex_mem_valid_q        <= id_ex_valid_q;
        ex_mem_pc_q           <= id_ex_pc_q;
        ex_mem_pc_plus4_q     <= id_ex_pc_plus4_q;
        ex_mem_instr_q        <= id_ex_instr_q;
        ex_mem_alu_result_q   <= ex_alu_res;
        ex_mem_store_data_q   <= ex_fwd_rs2;
        ex_mem_rd_q           <= id_ex_rd_q;
        ex_mem_mem_read_q     <= id_ex_mem_read_q;
        ex_mem_mem_write_q    <= id_ex_mem_write_q;
        ex_mem_mem_size_q     <= id_ex_mem_size_q;
        ex_mem_mem_unsigned_q <= id_ex_mem_unsigned_q;
        ex_mem_wb_sel_q       <= id_ex_wb_sel_q;
        ex_mem_reg_we_eff_q   <= id_ex_valid_q && id_ex_reg_write_q;
        ex_mem_is_ebreak_q    <= id_ex_is_ebreak_q;
      end

      if (mem_wb_flush) begin
        mem_wb_valid_q     <= 1'b0;
        mem_wb_pc_q        <= 32'd0;
        mem_wb_instr_q     <= 32'd0;
        mem_wb_wb_data_q   <= 32'd0;
        mem_wb_rd_q         <= 5'd0;
        mem_wb_reg_we_eff_q <= 1'b0;
        mem_wb_mem_we_q     <= 1'b0;
        mem_wb_mem_addr_q   <= 32'd0;
        mem_wb_mem_wstrb_q  <= 4'd0;
        mem_wb_mem_wdata_q  <= 32'd0;
        mem_wb_is_ebreak_q  <= 1'b0;
      end else if (mem_wb_en) begin
        mem_wb_valid_q      <= ex_mem_valid_q;
        mem_wb_pc_q         <= ex_mem_pc_q;
        mem_wb_instr_q      <= ex_mem_instr_q;
        mem_wb_wb_data_q    <= mem_wb_val;
        mem_wb_rd_q         <= ex_mem_rd_q;
        mem_wb_reg_we_eff_q <= ex_mem_reg_we_eff_q;
        mem_wb_mem_we_q    <= ex_mem_valid_q && ex_mem_mem_write_q;
        mem_wb_mem_addr_q  <= mem_word_addr;
        mem_wb_mem_wstrb_q <= mem_wstrb;
        mem_wb_mem_wdata_q <= mem_wdata_masked;
        mem_wb_is_ebreak_q <= ex_mem_is_ebreak_q;
      end

      if (!halted_q) begin
        perf_cycles_q <= perf_cycles_q + 32'd1;
        if (mem_wb_valid_q && !dmem_stall_i) begin
          perf_instret_q <= perf_instret_q + 32'd1;
        end
        if (bp_upd_en) begin
          perf_br_total_q <= perf_br_total_q + 32'd1;
          if (ex_mispred) begin
            perf_br_mispred_q <= perf_br_mispred_q + 32'd1;
          end
        end
        if (load_use_stall && !dmem_stall_i && !ex_redirect) begin
          perf_load_use_stalls_q <= perf_load_use_stalls_q + 32'd1;
        end
      end
    end
  end

  // --------------------------------------------------------------------------
  // Outputs
  // --------------------------------------------------------------------------
  assign halted_o               = halted_q;
  assign commit_valid_o         = mem_wb_valid_q && !dmem_stall_i && !halted_q;
  assign commit_pc_o            = mem_wb_pc_q;
  assign commit_instr_o         = mem_wb_instr_q;
  assign commit_rd_we_o         = mem_wb_reg_we_eff_q;
  assign commit_rd_o            = mem_wb_reg_we_eff_q ? mem_wb_rd_q : 5'd0;
  assign commit_rd_val_o        = mem_wb_reg_we_eff_q ? mem_wb_wb_data_q : 32'd0;
  assign commit_mem_we_o        = mem_wb_mem_we_q;
  assign commit_mem_addr_o      = mem_wb_mem_we_q ? mem_wb_mem_addr_q : 32'd0;
  assign commit_mem_wstrb_o     = mem_wb_mem_we_q ? mem_wb_mem_wstrb_q : 4'd0;
  assign commit_mem_wdata_o     = mem_wb_mem_we_q ? mem_wb_mem_wdata_q : 32'd0;
  assign commit_is_ebreak_o     = mem_wb_is_ebreak_q;

  assign perf_cycles_o          = perf_cycles_q;
  assign perf_instret_o         = perf_instret_q;
  assign perf_br_total_o        = perf_br_total_q;
  assign perf_br_mispred_o      = perf_br_mispred_q;
  assign perf_load_use_stalls_o = perf_load_use_stalls_q;

endmodule
