`timescale 1ns/1ps

module hazard_unit (
  input  logic       id_valid_i,
  input  logic       id_uses_rs1_i,
  input  logic       id_uses_rs2_i,
  input  logic [4:0] id_rs1_i,
  input  logic [4:0] id_rs2_i,
  input  logic       ex_valid_i,
  input  logic       ex_mem_read_i,
  input  logic [4:0] ex_rd_i,
  input  logic       ex_redirect_i,
  input  logic       ex_ebreak_i,
  input  logic       icache_stall_i,
  input  logic       dcache_stall_i,
  input  logic       pending_redirect_i,
  input  logic       halted_i,
  output logic       load_use_stall_o,
  output logic       pc_en_o,
  output logic       if_id_en_o,
  output logic       if_id_flush_o,
  output logic       id_ex_en_o,
  output logic       id_ex_flush_o,
  output logic       ex_mem_en_o,
  output logic       ex_mem_flush_o,
  output logic       mem_wb_en_o,
  output logic       mem_wb_flush_o
);

  logic rs1_hazard;
  logic rs2_hazard;

  always_comb begin
    rs1_hazard = id_uses_rs1_i && (id_rs1_i != 5'd0) && (id_rs1_i == ex_rd_i);
    rs2_hazard = id_uses_rs2_i && (id_rs2_i != 5'd0) && (id_rs2_i == ex_rd_i);
    load_use_stall_o = id_valid_i && ex_valid_i && ex_mem_read_i && (ex_rd_i != 5'd0) && (rs1_hazard || rs2_hazard);

    // Default: all stages advance freely
    pc_en_o        = 1'b1;
    if_id_en_o     = 1'b1;
    if_id_flush_o  = 1'b0;
    id_ex_en_o     = 1'b1;
    id_ex_flush_o  = 1'b0;
    ex_mem_en_o    = 1'b1;
    ex_mem_flush_o = 1'b0;
    mem_wb_en_o    = 1'b1;
    mem_wb_flush_o = 1'b0;

    if (halted_i) begin
      pc_en_o        = 1'b0;
      if_id_en_o     = 1'b0;
      if_id_flush_o  = 1'b1;
      id_ex_en_o     = 1'b0;
      id_ex_flush_o  = 1'b1;
      ex_mem_en_o    = 1'b0;
      ex_mem_flush_o = 1'b1;
      mem_wb_en_o    = 1'b0;
      mem_wb_flush_o = 1'b1;
    end else if (dcache_stall_i) begin
      // Priority 2: D-Cache stall freezes entire pipeline
      pc_en_o     = 1'b0;
      if_id_en_o  = 1'b0;
      id_ex_en_o  = 1'b0;
      ex_mem_en_o = 1'b0;
      mem_wb_en_o = 1'b0;
    end else if (ex_redirect_i) begin
      // Priority 3: Mispredict / Jump redirect from EX
      if (icache_stall_i) begin
        // Wait for in-flight I-Cache refill to finish before updating pc_q
        pc_en_o = 1'b0;
      end else begin
        pc_en_o = 1'b1;
      end
      if_id_flush_o = 1'b1;
      id_ex_flush_o = 1'b1;
    end else if (ex_ebreak_i) begin
      // Priority 3b: EBREAK in EX — squash any speculative instruction fetched behind EBREAK
      pc_en_o       = 1'b0;
      if_id_flush_o = 1'b1;
    end else if (load_use_stall_o) begin
      // Priority 4: Load-Use 1-cycle stall (hold IF & ID, inject bubble into EX)
      pc_en_o       = 1'b0;
      if_id_en_o    = 1'b0;
      id_ex_flush_o = 1'b1;
    end else if (icache_stall_i) begin
      // Priority 5: I-Cache miss stalls IF only; downstream drains cleanly
      pc_en_o       = 1'b0;
      if_id_flush_o = 1'b1;
    end else if (pending_redirect_i) begin
      // Complete deferred redirect after I-Cache refill finished:
      // discard the stale refilled instruction at IF and update pc_q to pending_target
      pc_en_o       = 1'b1;
      if_id_flush_o = 1'b1;
    end
  end

endmodule
