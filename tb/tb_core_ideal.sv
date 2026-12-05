`timescale 1ns/1ps
`include "rv32i_defs.svh"

module tb_core_ideal;

  localparam int MEM_WORDS  = 16384; // 64 KB
  localparam int MAX_CYCLES = 500000;

  logic        clk;
  logic        rst_n;

  logic        imem_req;
  logic        imem_consume;
  logic        imem_pc_advance;
  logic [31:0] imem_pc;
  logic [31:0] imem_next_pc;
  logic [31:0] imem_rdata;
  logic        imem_stall;

  logic        dmem_req;
  logic        dmem_we;
  logic [31:0] dmem_addr;
  logic [31:0] dmem_wdata;
  logic [3:0]  dmem_wstrb;
  logic [31:0] dmem_rdata;
  logic        dmem_stall;

  logic        halted;
  logic        commit_valid;
  logic [31:0] commit_pc;
  logic [31:0] commit_instr;
  logic        commit_rd_we;
  logic [4:0]  commit_rd;
  logic [31:0] commit_rd_val;
  logic        commit_mem_we;
  logic [31:0] commit_mem_addr;
  logic [3:0]  commit_mem_wstrb;
  logic [31:0] commit_mem_wdata;
  logic        commit_is_ebreak;

  logic [31:0] perf_cycles;
  logic [31:0] perf_instret;
  logic [31:0] perf_br_total;
  logic [31:0] perf_br_mispred;
  logic [31:0] perf_load_use_stalls;

  logic [31:0] mem [0:MEM_WORDS-1];

  string hex_file;
  string trace_file;
  integer trace_fd;
  integer seq_num;
  integer cyc;
  logic unused_bits;
  assign unused_bits = &{1'b0, imem_pc[31:16], imem_pc[1:0], dmem_addr[31:16], dmem_addr[1:0],
                         imem_next_pc, imem_consume, imem_pc_advance, commit_is_ebreak};

  rv32i_core dut (
    .clk                    (clk),
    .rst_n                  (rst_n),
    .imem_req_o             (imem_req),
    .imem_consume_o         (imem_consume),
    .imem_pc_advance_o      (imem_pc_advance),
    .imem_pc_o              (imem_pc),
    .imem_next_pc_o         (imem_next_pc),
    .imem_rdata_i           (imem_rdata),
    .imem_stall_i           (imem_stall),
    .dmem_req_o             (dmem_req),
    .dmem_we_o              (dmem_we),
    .dmem_addr_o            (dmem_addr),
    .dmem_wdata_o           (dmem_wdata),
    .dmem_wstrb_o           (dmem_wstrb),
    .dmem_rdata_i           (dmem_rdata),
    .dmem_stall_i           (dmem_stall),
    .halted_o               (halted),
    .commit_valid_o         (commit_valid),
    .commit_pc_o            (commit_pc),
    .commit_instr_o         (commit_instr),
    .commit_rd_we_o         (commit_rd_we),
    .commit_rd_o            (commit_rd),
    .commit_rd_val_o        (commit_rd_val),
    .commit_mem_we_o        (commit_mem_we),
    .commit_mem_addr_o      (commit_mem_addr),
    .commit_mem_wstrb_o     (commit_mem_wstrb),
    .commit_mem_wdata_o     (commit_mem_wdata),
    .commit_is_ebreak_o     (commit_is_ebreak),
    .perf_cycles_o          (perf_cycles),
    .perf_instret_o         (perf_instret),
    .perf_br_total_o        (perf_br_total),
    .perf_br_mispred_o      (perf_br_mispred),
    .perf_load_use_stalls_o (perf_load_use_stalls)
  );

  // Ideal 1-cycle memory
  assign imem_stall = 1'b0;
  assign dmem_stall = 1'b0;
  assign imem_rdata = imem_req ? mem[imem_pc[15:2]] : 32'd0;
  assign dmem_rdata = (dmem_req && !dmem_we) ? mem[dmem_addr[15:2]] : 32'd0;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      // memory initialized in initial block
    end else if (dmem_req && dmem_we) begin
      if (dmem_wstrb[0]) mem[dmem_addr[15:2]][7:0]   <= dmem_wdata[7:0];
      if (dmem_wstrb[1]) mem[dmem_addr[15:2]][15:8]  <= dmem_wdata[15:8];
      if (dmem_wstrb[2]) mem[dmem_addr[15:2]][23:16] <= dmem_wdata[23:16];
      if (dmem_wstrb[3]) mem[dmem_addr[15:2]][31:24] <= dmem_wdata[31:24];
    end
  end

  initial begin
    clk = 1'b0;
    forever #5 clk = ~clk;
  end

  // Commit trace logger
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      seq_num <= 0;
    end else if (commit_valid) begin
      $fwrite(trace_fd, "%06d %08x %08x %0d %02d %08x %0d %08x %0x %08x\n",
              seq_num, commit_pc, commit_instr,
              commit_rd_we, commit_rd, commit_rd_val,
              commit_mem_we, commit_mem_addr, commit_mem_wstrb, commit_mem_wdata);
      seq_num <= seq_num + 1;
    end
  end

  initial begin
    integer i;
    real cpi;
    real br_acc;

    if (!$value$plusargs("HEX=%s", hex_file)) begin
      $fatal(1, "Missing +HEX=<path>");
    end
    if (!$value$plusargs("TRACE=%s", trace_file)) begin
      $fatal(1, "Missing +TRACE=<path>");
    end

    for (i = 0; i < MEM_WORDS; i = i + 1) begin
      mem[i] = 32'd0;
    end
    $readmemh(hex_file, mem);

    trace_fd = $fopen(trace_file, "w");
    if (trace_fd == 0) begin
      $fatal(1, "Cannot open trace file %s", trace_file);
    end

    rst_n = 1'b0;
    repeat (4) @(posedge clk);
    @(negedge clk);
    rst_n = 1'b1;

    cyc = 0;
    while (!halted && cyc < MAX_CYCLES) begin
      @(posedge clk);
      cyc = cyc + 1;
    end

    $fclose(trace_fd);

    if (!halted) begin
      $display("[FAIL] Ideal core timeout after %0d cycles on %s", MAX_CYCLES, hex_file);
      $fatal(1, "Timeout");
    end

    cpi = (perf_instret != 0) ? ($itor(perf_cycles) / $itor(perf_instret)) : 0.0;
    br_acc = (perf_br_total != 0) ? (100.0 * $itor(perf_br_total - perf_br_mispred) / $itor(perf_br_total)) : 100.0;
    $display("[STAT] ideal cycles=%0d instret=%0d cpi=%0.3f br_total=%0d br_mispred=%0d br_acc=%0.2f%% lu_stalls=%0d a0=0x%08x",
             perf_cycles, perf_instret, cpi, perf_br_total, perf_br_mispred, br_acc, perf_load_use_stalls,
             dut.u_regfile.regs_q[10]);
    $finish;
  end

endmodule
