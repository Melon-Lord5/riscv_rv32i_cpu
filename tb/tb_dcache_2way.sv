`timescale 1ns/1ps

module tb_dcache_2way;

  localparam int MEM_WORDS = 16384; // 64 KB

  logic        clk;
  logic        rst_n;

  logic        req;
  logic        we;
  logic [31:0] addr;
  logic [31:0] wdata;
  logic [3:0]  wstrb;
  logic [31:0] rdata;
  logic        stall;

  logic        flush_req;
  logic        flush_done;

  int unsigned rd_lat;
  int unsigned wr_lat;
  logic        rand_bp;

  logic        awvalid, awready, wvalid, wready, bvalid, bready;
  logic [31:0] awaddr, wdata_axi;
  logic [2:0]  awprot, arprot;
  logic [3:0]  wstrb_axi;
  logic [1:0]  bresp, rresp;
  logic        arvalid, arready, rvalid, rready;
  logic [31:0] araddr, rdata_axi;

  logic        perf_hit, perf_miss, perf_wb;
  int unsigned sva_ar, sva_r, sva_aw, sva_w, sva_b;

  logic [31:0] shadow [0:MEM_WORDS-1];
  int unsigned total_hits, total_misses, total_wbs;

  dcache_2way dut (
    .clk             (clk),
    .rst_n           (rst_n),
    .req_i           (req),
    .we_i            (we),
    .addr_i          (addr),
    .wdata_i         (wdata),
    .wstrb_i         (wstrb),
    .rdata_o         (rdata),
    .stall_o         (stall),
    .flush_req_i     (flush_req),
    .flush_done_o    (flush_done),
    .m_axi_awvalid_o (awvalid),
    .m_axi_awready_i (awready),
    .m_axi_awaddr_o  (awaddr),
    .m_axi_awprot_o  (awprot),
    .m_axi_wvalid_o  (wvalid),
    .m_axi_wready_i  (wready),
    .m_axi_wdata_o   (wdata_axi),
    .m_axi_wstrb_o   (wstrb_axi),
    .m_axi_bvalid_i  (bvalid),
    .m_axi_bready_o  (bready),
    .m_axi_bresp_i   (bresp),
    .m_axi_arvalid_o (arvalid),
    .m_axi_arready_i (arready),
    .m_axi_araddr_o  (araddr),
    .m_axi_arprot_o  (arprot),
    .m_axi_rvalid_i  (rvalid),
    .m_axi_rready_o  (rready),
    .m_axi_rdata_i   (rdata_axi),
    .m_axi_rresp_i   (rresp),
    .perf_hit_o      (perf_hit),
    .perf_miss_o     (perf_miss),
    .perf_wb_o       (perf_wb)
  );

  axi_lite_ram #(.MEM_WORDS(MEM_WORDS)) u_ram (
    .clk             (clk),
    .rst_n           (rst_n),
    .rd_lat_i        (rd_lat),
    .wr_lat_i        (wr_lat),
    .rand_bp_i       (rand_bp),
    .s_axi_awvalid_i (awvalid),
    .s_axi_awready_o (awready),
    .s_axi_awaddr_i  (awaddr),
    .s_axi_awprot_i  (awprot),
    .s_axi_wvalid_i  (wvalid),
    .s_axi_wready_o  (wready),
    .s_axi_wdata_i   (wdata_axi),
    .s_axi_wstrb_i   (wstrb_axi),
    .s_axi_bvalid_o  (bvalid),
    .s_axi_bready_i  (bready),
    .s_axi_bresp_o   (bresp),
    .s_axi_arvalid_i (arvalid),
    .s_axi_arready_o (arready),
    .s_axi_araddr_i  (araddr),
    .s_axi_arprot_i  (arprot),
    .s_axi_rvalid_o  (rvalid),
    .s_axi_rready_i  (rready),
    .s_axi_rdata_o   (rdata_axi),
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
    .wdata_i   (wdata_axi),
    .wstrb_i   (wstrb_axi),
    .bvalid_i  (bvalid),
    .bready_i  (bready),
    .bresp_i   (bresp),
    .arvalid_i (arvalid),
    .arready_i (arready),
    .araddr_i  (araddr),
    .arprot_i  (arprot),
    .rvalid_i  (rvalid),
    .rready_i  (rready),
    .rdata_i   (rdata_axi),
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
      total_hits   <= 0;
      total_misses <= 0;
      total_wbs    <= 0;
    end else begin
      if (perf_hit)  total_hits   <= total_hits + 1;
      if (perf_miss) total_misses <= total_misses + 1;
      if (perf_wb)   total_wbs    <= total_wbs + 1;
    end
  end

  task automatic cpu_read(input logic [31:0] a, output logic [31:0] d);
    integer guard;
    begin
      req   = 1'b1;
      we    = 1'b0;
      addr  = a;
      wdata = 32'd0;
      wstrb = 4'b0000;
      guard = 0;
      #1;
      while (stall && guard < 2000) begin
        @(posedge clk);
        #1;
        guard = guard + 1;
      end
      if (stall) $fatal(1, "Timeout on cpu_read(0x%08x)", a);
      d = rdata;
      if (d !== shadow[a[15:2]]) begin
        $fatal(1, "READ MISMATCH @0x%08x: got=0x%08x exp=0x%08x", a, d, shadow[a[15:2]]);
      end
      @(posedge clk);
      #1;
      req = 1'b0;
    end
  endtask

  task automatic cpu_write(input logic [31:0] a, input logic [31:0] d, input logic [3:0] strb);
    integer guard;
    begin
      req   = 1'b1;
      we    = 1'b1;
      addr  = a;
      wdata = d;
      wstrb = strb;
      guard = 0;
      #1;
      while (stall && guard < 2000) begin
        @(posedge clk);
        #1;
        guard = guard + 1;
      end
      if (stall) $fatal(1, "Timeout on cpu_write(0x%08x)", a);
      if (strb[0]) shadow[a[15:2]][7:0]   = d[7:0];
      if (strb[1]) shadow[a[15:2]][15:8]  = d[15:8];
      if (strb[2]) shadow[a[15:2]][23:16] = d[23:16];
      if (strb[3]) shadow[a[15:2]][31:24] = d[31:24];
      @(posedge clk);
      #1;
      req = 1'b0;
      we  = 1'b0;
    end
  endtask

  task automatic run_flush();
    integer guard;
    begin
      flush_req = 1'b1;
      @(posedge clk);
      #1;
      flush_req = 1'b0;
      guard = 0;
      while (!flush_done && guard < 10000) begin
        @(posedge clk);
        guard = guard + 1;
      end
      if (!flush_done) $fatal(1, "Timeout waiting for flush_done");
      @(posedge clk);
      #1;
    end
  endtask

  initial begin
    integer i, k;
    logic [31:0] rd_val;
    logic [31:0] rng;
    logic [31:0] raddr;
    logic [3:0]  rstrb;
    int unsigned idx_set;
    int unsigned pre_wb, pre_misses;
    logic [31:0] unused_sva;

    unused_sva = sva_ar + sva_r + sva_aw + sva_w + sva_b;
    if (unused_sva == 32'hFFFF_FFFF) $display("unreachable");

    for (i = 0; i < MEM_WORDS; i = i + 1) begin
      u_ram.mem[i] = 32'hA000_0000 + i;
      shadow[i]    = 32'hA000_0000 + i;
    end

    req       = 1'b0;
    we        = 1'b0;
    addr      = 32'd0;
    wdata     = 32'd0;
    wstrb     = 4'd0;
    flush_req = 1'b0;
    rd_lat    = 2;
    wr_lat    = 2;
    rand_bp   = 1'b0;

    rst_n = 1'b0;
    repeat (4) @(posedge clk);
    @(negedge clk);
    rst_n = 1'b1;
    @(posedge clk);
    #1;

    // TC1: Cold read miss + 3 spatial-locality hits in same 16B line
    cpu_read(32'h0000_8000, rd_val);
    cpu_read(32'h0000_8004, rd_val);
    cpu_read(32'h0000_8008, rd_val);
    cpu_read(32'h0000_800C, rd_val);
    @(posedge clk); #1;
    if (total_misses != 1 || total_hits != 3)
      $fatal(1, "TC1 expected 1 miss & 3 hits, got misses=%0d hits=%0d", total_misses, total_hits);
    $display("[PASS] TC1: Cold miss + spatial locality (1 miss, 3 hits)");

    // TC2: Write hit marks dirty WITHOUT touching backing RAM yet
    cpu_write(32'h0000_8004, 32'hDEAD_BEEF, 4'b1111);
    if (u_ram.mem[32'h8004 >> 2] == 32'hDEAD_BEEF)
      $fatal(1, "TC2 FAIL: Write-back cache prematurely wrote backing RAM on write hit!");
    $display("[PASS] TC2: Write-back dirty isolation verified (RAM untouched on hit)");

    // TC3: 2-Way Set Associativity (Set 0 Way 0 = 0x8000, Way 1 = 0x8800, 0 evictions)
    pre_wb = total_wbs;
    cpu_write(32'h0000_8800, 32'hCAFE_BABE, 4'b1111);
    cpu_read(32'h0000_8004, rd_val);
    cpu_read(32'h0000_8800, rd_val);
    @(posedge clk); #1;
    if (total_wbs != pre_wb)
      $fatal(1, "TC3 FAIL: 2-way residency caused unexpected writeback");
    $display("[PASS] TC3: 2-way same-set residency verified (0 evictions)");

    // TC4: LRU Dirty Eviction (Touch 0x8800 last => 0x8000 is LRU; 3rd tag 0x9000 evicts 0x8000!)
    pre_wb = total_wbs;
    cpu_write(32'h0000_9000, 32'h1234_5678, 4'b1111);
    @(posedge clk); #1;
    if (total_wbs != pre_wb + 1)
      $fatal(1, "TC4 FAIL: Expected 1 dirty writeback on 3rd-way conflict");
    if (u_ram.mem[32'h8004 >> 2] !== 32'hDEAD_BEEF)
      $fatal(1, "TC4 FAIL: Evicted dirty word 0x8004 not written back to RAM! got=0x%08x", u_ram.mem[32'h8004 >> 2]);
    $display("[PASS] TC4: LRU dirty writeback to backing RAM verified");

    // TC5: Write-Allocate partial byte/halfword store miss
    pre_misses = total_misses;
    cpu_write(32'h0000_9804, 32'h0000_7700, 4'b0010); // byte 1 only on cold line
    @(posedge clk); #1;
    if (total_misses != pre_misses + 1)
      $fatal(1, "TC5 FAIL: Expected write-allocate miss");
    cpu_read(32'h0000_9804, rd_val); // read hit verifies byte merge with RAM contents
    $display("[PASS] TC5: Partial-strobe write-allocate merge verified");

    // TC6: Randomized 600-op conflict + latency + AXI backpressure stress test
    rd_lat  = 4;
    wr_lat  = 5;
    rand_bp = 1'b1;
    rng     = 32'h1357_2468;
    for (k = 0; k < 600; k = k + 1) begin
      rng = {rng[30:0], rng[31] ^ rng[21] ^ rng[1] ^ rng[0]};
      // Concentrate into 4 sets (sets 0..3) and 4 tags (0x8000, 0x8800, 0x9000, 0x9800) to force heavy thrashing!
      idx_set = {30'd0, rng[3:2]};
      raddr = 32'h0000_8000 + ({26'd0, rng[5:4]} * 32'h800) + (idx_set * 32'h10) + {28'd0, rng[7:6], 2'b00};
      if (rng[8]) begin
        case (rng[10:9])
          2'd0: rstrb = 4'b0001 << rng[12:11];
          2'd1: rstrb = rng[11] ? 4'b1100 : 4'b0011;
          default: rstrb = 4'b1111;
        endcase
        cpu_write(raddr, rng ^ (k * 32'h0101_0101), rstrb);
      end else begin
        cpu_read(raddr, rd_val);
      end
    end
    $display("[PASS] TC6: 600-op thrashing + random AXI4-Lite backpressure passed (last_rd=0x%08x hits=%0d misses=%0d wb=%0d)",
             rd_val, total_hits, total_misses, total_wbs);

    // TC7: Full dirty flush & byte-for-byte RAM vs shadow comparison
    run_flush();
    for (i = 0; i < MEM_WORDS; i = i + 1) begin
      if (u_ram.mem[i] !== shadow[i]) begin
        $fatal(1, "TC7 FLUSH MISMATCH word %0d (addr 0x%08x): ram=0x%08x shadow=0x%08x",
               i, i * 4, u_ram.mem[i], shadow[i]);
      end
    end
    $display("[PASS] TC7: Full dirty-line flush verified — 16,384/16,384 RAM words match shadow 100%%");
    $display("[STAT] dcache_unit hits=%0d misses=%0d writebacks=%0d axi_ar=%0d axi_aw=%0d",
             total_hits, total_misses, total_wbs, sva_ar, sva_aw);
    $finish;
  end

endmodule
