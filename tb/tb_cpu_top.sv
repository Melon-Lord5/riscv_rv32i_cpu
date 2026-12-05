`timescale 1ns/1ps

module tb_cpu_top;

  localparam int MEM_WORDS  = 16384; // 64 KB
  localparam int MAX_CYCLES = 2000000;

  logic        clk;
  logic        rst_n;

  logic        dcache_flush_req;
  logic        dcache_flush_done;

  logic        awvalid, awready, wvalid, wready, bvalid, bready;
  logic [31:0] awaddr, wdata;
  logic [2:0]  awprot, arprot;
  logic [3:0]  wstrb;
  logic [1:0]  bresp, rresp;
  logic        arvalid, arready, rvalid, rready;
  logic [31:0] araddr, rdata;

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
  logic [31:0] perf_ic_hits;
  logic [31:0] perf_ic_misses;
  logic [31:0] perf_dc_hits;
  logic [31:0] perf_dc_misses;
  logic [31:0] perf_dc_wb;
  logic [31:0] perf_br_total;
  logic [31:0] perf_br_mispred;
  logic [31:0] perf_lu_stalls;

  int unsigned rd_lat_cfg;
  int unsigned wr_lat_cfg;
  logic        rand_bp_cfg;

  int unsigned sva_ar, sva_r, sva_aw, sva_w, sva_b;

  string hex_file;
  string trace_file;
  string vcd_file;
  string memdump_file;
  integer trace_fd;
  integer mem_fd;
  integer seq_num;
  integer cyc;
  integer flush_cyc;

  logic unused_bits;
  assign unused_bits = &{1'b0, commit_is_ebreak, sva_r, sva_w, sva_b};

  cpu_top dut (
    .clk                    (clk),
    .rst_n                  (rst_n),
    .dcache_flush_req_i     (dcache_flush_req),
    .dcache_flush_done_o    (dcache_flush_done),
    .m_axi_awvalid_o        (awvalid),
    .m_axi_awready_i        (awready),
    .m_axi_awaddr_o         (awaddr),
    .m_axi_awprot_o         (awprot),
    .m_axi_wvalid_o         (wvalid),
    .m_axi_wready_i         (wready),
    .m_axi_wdata_o          (wdata),
    .m_axi_wstrb_o          (wstrb),
    .m_axi_bvalid_i         (bvalid),
    .m_axi_bready_o         (bready),
    .m_axi_bresp_i          (bresp),
    .m_axi_arvalid_o        (arvalid),
    .m_axi_arready_i        (arready),
    .m_axi_araddr_o         (araddr),
    .m_axi_arprot_o         (arprot),
    .m_axi_rvalid_i         (rvalid),
    .m_axi_rready_o         (rready),
    .m_axi_rdata_i          (rdata),
    .m_axi_rresp_i          (rresp),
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
    .perf_icache_hits_o     (perf_ic_hits),
    .perf_icache_misses_o   (perf_ic_misses),
    .perf_dcache_hits_o     (perf_dc_hits),
    .perf_dcache_misses_o   (perf_dc_misses),
    .perf_dcache_wb_o       (perf_dc_wb),
    .perf_br_total_o        (perf_br_total),
    .perf_br_mispred_o      (perf_br_mispred),
    .perf_load_use_stalls_o (perf_lu_stalls)
  );

  axi_lite_ram #(.MEM_WORDS(MEM_WORDS)) u_ram (
    .clk             (clk),
    .rst_n           (rst_n),
    .rd_lat_i        (rd_lat_cfg),
    .wr_lat_i        (wr_lat_cfg),
    .rand_bp_i       (rand_bp_cfg),
    .s_axi_awvalid_i (awvalid),
    .s_axi_awready_o (awready),
    .s_axi_awaddr_i  (awaddr),
    .s_axi_awprot_i  (awprot),
    .s_axi_wvalid_i  (wvalid),
    .s_axi_wready_o  (wready),
    .s_axi_wdata_i   (wdata),
    .s_axi_wstrb_i   (wstrb),
    .s_axi_bvalid_o  (bvalid),
    .s_axi_bready_i  (bready),
    .s_axi_bresp_o   (bresp),
    .s_axi_arvalid_i (arvalid),
    .s_axi_arready_o (arready),
    .s_axi_araddr_i  (araddr),
    .s_axi_arprot_i  (arprot),
    .s_axi_rvalid_o  (rvalid),
    .s_axi_rready_i  (rready),
    .s_axi_rdata_o   (rdata),
    .s_axi_rresp_o   (rresp)
  );

  axi_lite_sva u_sva (
    .clk       (clk),
    .rst_n     (rst_n),
    .awvalid_i (awvalid),
    .awready_i (awready),
    .awaddr_i  (awaddr),
    .awprot_i  (awprot),
    .wvalid_i  (wvalid),
    .wready_i  (wready),
    .wdata_i   (wdata),
    .wstrb_i   (wstrb),
    .bvalid_i  (bvalid),
    .bready_i  (bready),
    .bresp_i   (bresp),
    .arvalid_i (arvalid),
    .arready_i (arready),
    .araddr_i  (araddr),
    .arprot_i  (arprot),
    .rvalid_i  (rvalid),
    .rready_i  (rready),
    .rdata_i   (rdata),
    .rresp_i   (rresp),
    .cnt_ar_o  (sva_ar),
    .cnt_r_o   (sva_r),
    .cnt_aw_o  (sva_aw),
    .cnt_w_o   (sva_w),
    .cnt_b_o   (sva_b)
  );

  initial begin
    clk = 1'b0;
    forever #5 clk = ~clk;
  end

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
    int unsigned tmp_int;
    real cpi, ipc, ic_rate, dc_rate, br_acc;

    if (!$value$plusargs("HEX=%s", hex_file)) begin
      $fatal(1, "Missing +HEX=<path>");
    end
    if (!$value$plusargs("TRACE=%s", trace_file)) begin
      $fatal(1, "Missing +TRACE=<path>");
    end

    rd_lat_cfg  = 2;
    wr_lat_cfg  = 2;
    rand_bp_cfg = 1'b0;
    if ($value$plusargs("RD_LAT=%d", tmp_int))  rd_lat_cfg  = tmp_int;
    if ($value$plusargs("WR_LAT=%d", tmp_int))  wr_lat_cfg  = tmp_int;
    if ($value$plusargs("RAND_BP=%d", tmp_int)) rand_bp_cfg = (tmp_int != 0);

    if ($value$plusargs("VCD=%s", vcd_file)) begin
      $dumpfile(vcd_file);
      $dumpvars(0, tb_cpu_top);
    end

    for (i = 0; i < MEM_WORDS; i = i + 1) begin
      u_ram.mem[i] = 32'd0;
    end
    $readmemh(hex_file, u_ram.mem);

    trace_fd = $fopen(trace_file, "w");
    if (trace_fd == 0) begin
      $fatal(1, "Cannot open trace file %s", trace_file);
    end

    dcache_flush_req = 1'b0;
    rst_n            = 1'b0;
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
      $display("[FAIL] SoC timeout after %0d cycles on %s", MAX_CYCLES, hex_file);
      $fatal(1, "Timeout");
    end

    // Flush dirty D-Cache lines back to AXI4-Lite RAM
    @(negedge clk);
    dcache_flush_req = 1'b1;
    @(posedge clk);
    @(negedge clk);
    dcache_flush_req = 1'b0;
    flush_cyc = 0;
    while (!dcache_flush_done && flush_cyc < 20000) begin
      @(posedge clk);
      flush_cyc = flush_cyc + 1;
    end
    if (!dcache_flush_done) begin
      $fatal(1, "D-Cache flush timeout");
    end

    if ($value$plusargs("MEMDUMP=%s", memdump_file)) begin
      mem_fd = $fopen(memdump_file, "w");
      if (mem_fd == 0) $fatal(1, "Cannot open memdump file %s", memdump_file);
      for (i = 0; i < MEM_WORDS; i = i + 1) begin
        $fwrite(mem_fd, "%08x\n", u_ram.mem[i]);
      end
      $fclose(mem_fd);
    end

    cpi     = (perf_instret != 0) ? ($itor(perf_cycles) / $itor(perf_instret)) : 0.0;
    ipc     = (perf_cycles  != 0) ? ($itor(perf_instret) / $itor(perf_cycles)) : 0.0;
    ic_rate = ((perf_ic_hits + perf_ic_misses) != 0)
              ? (100.0 * $itor(perf_ic_hits) / $itor(perf_ic_hits + perf_ic_misses)) : 100.0;
    dc_rate = ((perf_dc_hits + perf_dc_misses) != 0)
              ? (100.0 * $itor(perf_dc_hits) / $itor(perf_dc_hits + perf_dc_misses)) : 100.0;
    br_acc  = (perf_br_total != 0)
              ? (100.0 * $itor(perf_br_total - perf_br_mispred) / $itor(perf_br_total)) : 100.0;

    $display("[STAT] soc rd_lat=%0d bp=%0d cycles=%0d instret=%0d cpi=%0.3f ipc=%0.3f ic=%0d/%0d(%0.2f%%) dc=%0d/%0d(%0.2f%%) wb=%0d br=%0d/%0d(%0.2f%%) lu=%0d axi_ar=%0d axi_aw=%0d a0=0x%08x",
             rd_lat_cfg, rand_bp_cfg, perf_cycles, perf_instret, cpi, ipc,
             perf_ic_hits, perf_ic_hits + perf_ic_misses, ic_rate,
             perf_dc_hits, perf_dc_hits + perf_dc_misses, dc_rate,
             perf_dc_wb, perf_br_total - perf_br_mispred, perf_br_total, br_acc,
             perf_lu_stalls, sva_ar, sva_aw, dut.u_core.u_regfile.regs_q[10]);
    $finish;
  end

endmodule
