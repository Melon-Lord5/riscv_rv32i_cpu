`timescale 1ns/1ps

module cpu_top (
  input  logic        clk,
  input  logic        rst_n,

  // D-Cache Dirty-Line Flush Control
  input  logic        dcache_flush_req_i,
  output logic        dcache_flush_done_o,

  // Unified AXI4-Lite Master Bus
  output logic        m_axi_awvalid_o,
  input  logic        m_axi_awready_i,
  output logic [31:0] m_axi_awaddr_o,
  output logic [2:0]  m_axi_awprot_o,
  output logic        m_axi_wvalid_o,
  input  logic        m_axi_wready_i,
  output logic [31:0] m_axi_wdata_o,
  output logic [3:0]  m_axi_wstrb_o,
  input  logic        m_axi_bvalid_i,
  output logic        m_axi_bready_o,
  input  logic [1:0]  m_axi_bresp_i,

  output logic        m_axi_arvalid_o,
  input  logic        m_axi_arready_i,
  output logic [31:0] m_axi_araddr_o,
  output logic [2:0]  m_axi_arprot_o,
  input  logic        m_axi_rvalid_i,
  output logic        m_axi_rready_o,
  input  logic [31:0] m_axi_rdata_i,
  input  logic [1:0]  m_axi_rresp_i,

  // Status, Lockstep Retirement & Performance Telemetry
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
  output logic [31:0] perf_icache_hits_o,
  output logic [31:0] perf_icache_misses_o,
  output logic [31:0] perf_dcache_hits_o,
  output logic [31:0] perf_dcache_misses_o,
  output logic [31:0] perf_dcache_wb_o,
  output logic [31:0] perf_br_total_o,
  output logic [31:0] perf_br_mispred_o,
  output logic [31:0] perf_load_use_stalls_o
);

  // Core <-> I-Cache
  logic        imem_req;
  logic        imem_consume;
  logic        imem_pc_advance;
  logic [31:0] imem_pc;
  logic [31:0] imem_next_pc;
  logic [31:0] imem_rdata;
  logic        imem_stall;

  // Core <-> D-Cache
  logic        dmem_req;
  logic        dmem_we;
  logic [31:0] dmem_addr;
  logic [31:0] dmem_wdata;
  logic [3:0]  dmem_wstrb;
  logic [31:0] dmem_rdata;
  logic        dmem_stall;

  // D-Cache <-> Arbiter
  logic        dc_awvalid, dc_awready, dc_wvalid, dc_wready, dc_bvalid, dc_bready;
  logic [31:0] dc_awaddr, dc_wdata;
  logic [2:0]  dc_awprot, dc_arprot;
  logic [3:0]  dc_wstrb;
  logic [1:0]  dc_bresp, dc_rresp;
  logic        dc_arvalid, dc_arready, dc_rvalid, dc_rready;
  logic [31:0] dc_araddr, dc_rdata;

  // I-Cache <-> Arbiter
  logic        ic_arvalid, ic_arready, ic_rvalid, ic_rready;
  logic [31:0] ic_araddr, ic_rdata;
  logic [2:0]  ic_arprot;
  logic [1:0]  ic_rresp;

  // Cache Event Pulses & Accumulators
  logic        ic_hit_pulse, ic_miss_pulse;
  logic        dc_hit_pulse, dc_miss_pulse, dc_wb_pulse;
  logic [31:0] perf_ic_hits_q, perf_ic_misses_q;
  logic [31:0] perf_dc_hits_q, perf_dc_misses_q, perf_dc_wb_q;
  logic        halted_w;

  rv32i_core u_core (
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
    .halted_o               (halted_w),
    .commit_valid_o         (commit_valid_o),
    .commit_pc_o            (commit_pc_o),
    .commit_instr_o         (commit_instr_o),
    .commit_rd_we_o         (commit_rd_we_o),
    .commit_rd_o            (commit_rd_o),
    .commit_rd_val_o        (commit_rd_val_o),
    .commit_mem_we_o        (commit_mem_we_o),
    .commit_mem_addr_o      (commit_mem_addr_o),
    .commit_mem_wstrb_o     (commit_mem_wstrb_o),
    .commit_mem_wdata_o     (commit_mem_wdata_o),
    .commit_is_ebreak_o     (commit_is_ebreak_o),
    .perf_cycles_o          (perf_cycles_o),
    .perf_instret_o         (perf_instret_o),
    .perf_br_total_o        (perf_br_total_o),
    .perf_br_mispred_o      (perf_br_mispred_o),
    .perf_load_use_stalls_o (perf_load_use_stalls_o)
  );

  icache_dm u_icache (
    .clk             (clk),
    .rst_n           (rst_n),
    .req_i           (imem_req),
    .consume_i       (imem_consume),
    .pc_advance_i    (imem_pc_advance),
    .pc_i            (imem_pc),
    .next_pc_i       (imem_next_pc),
    .rdata_o         (imem_rdata),
    .stall_o         (imem_stall),
    .m_axi_arvalid_o (ic_arvalid),
    .m_axi_arready_i (ic_arready),
    .m_axi_araddr_o  (ic_araddr),
    .m_axi_arprot_o  (ic_arprot),
    .m_axi_rvalid_i  (ic_rvalid),
    .m_axi_rready_o  (ic_rready),
    .m_axi_rdata_i   (ic_rdata),
    .m_axi_rresp_i   (ic_rresp),
    .perf_hit_o      (ic_hit_pulse),
    .perf_miss_o     (ic_miss_pulse)
  );

  dcache_2way u_dcache (
    .clk             (clk),
    .rst_n           (rst_n),
    .req_i           (dmem_req),
    .we_i            (dmem_we),
    .addr_i          (dmem_addr),
    .wdata_i         (dmem_wdata),
    .wstrb_i         (dmem_wstrb),
    .rdata_o         (dmem_rdata),
    .stall_o         (dmem_stall),
    .flush_req_i     (dcache_flush_req_i),
    .flush_done_o    (dcache_flush_done_o),
    .m_axi_awvalid_o (dc_awvalid),
    .m_axi_awready_i (dc_awready),
    .m_axi_awaddr_o  (dc_awaddr),
    .m_axi_awprot_o  (dc_awprot),
    .m_axi_wvalid_o  (dc_wvalid),
    .m_axi_wready_i  (dc_wready),
    .m_axi_wdata_o   (dc_wdata),
    .m_axi_wstrb_o   (dc_wstrb),
    .m_axi_bvalid_i  (dc_bvalid),
    .m_axi_bready_o  (dc_bready),
    .m_axi_bresp_i   (dc_bresp),
    .m_axi_arvalid_o (dc_arvalid),
    .m_axi_arready_i (dc_arready),
    .m_axi_araddr_o  (dc_araddr),
    .m_axi_arprot_o  (dc_arprot),
    .m_axi_rvalid_i  (dc_rvalid),
    .m_axi_rready_o  (dc_rready),
    .m_axi_rdata_i   (dc_rdata),
    .m_axi_rresp_i   (dc_rresp),
    .perf_hit_o      (dc_hit_pulse),
    .perf_miss_o     (dc_miss_pulse),
    .perf_wb_o       (dc_wb_pulse)
  );

  axi_lite_arbiter u_arbiter (
    .clk             (clk),
    .rst_n           (rst_n),
    .s0_awvalid_i    (dc_awvalid),
    .s0_awready_o    (dc_awready),
    .s0_awaddr_i     (dc_awaddr),
    .s0_awprot_i     (dc_awprot),
    .s0_wvalid_i     (dc_wvalid),
    .s0_wready_o     (dc_wready),
    .s0_wdata_i      (dc_wdata),
    .s0_wstrb_i      (dc_wstrb),
    .s0_bvalid_o     (dc_bvalid),
    .s0_bready_i     (dc_bready),
    .s0_bresp_o      (dc_bresp),
    .s0_arvalid_i    (dc_arvalid),
    .s0_arready_o    (dc_arready),
    .s0_araddr_i     (dc_araddr),
    .s0_arprot_i     (dc_arprot),
    .s0_rvalid_o     (dc_rvalid),
    .s0_rready_i     (dc_rready),
    .s0_rdata_o      (dc_rdata),
    .s0_rresp_o      (dc_rresp),
    .s1_arvalid_i    (ic_arvalid),
    .s1_arready_o    (ic_arready),
    .s1_araddr_i     (ic_araddr),
    .s1_arprot_i     (ic_arprot),
    .s1_rvalid_o     (ic_rvalid),
    .s1_rready_i     (ic_rready),
    .s1_rdata_o      (ic_rdata),
    .s1_rresp_o      (ic_rresp),
    .m_axi_awvalid_o (m_axi_awvalid_o),
    .m_axi_awready_i (m_axi_awready_i),
    .m_axi_awaddr_o  (m_axi_awaddr_o),
    .m_axi_awprot_o  (m_axi_awprot_o),
    .m_axi_wvalid_o  (m_axi_wvalid_o),
    .m_axi_wready_i  (m_axi_wready_i),
    .m_axi_wdata_o   (m_axi_wdata_o),
    .m_axi_wstrb_o   (m_axi_wstrb_o),
    .m_axi_bvalid_i  (m_axi_bvalid_i),
    .m_axi_bready_o  (m_axi_bready_o),
    .m_axi_bresp_i   (m_axi_bresp_i),
    .m_axi_arvalid_o (m_axi_arvalid_o),
    .m_axi_arready_i (m_axi_arready_i),
    .m_axi_araddr_o  (m_axi_araddr_o),
    .m_axi_arprot_o  (m_axi_arprot_o),
    .m_axi_rvalid_i  (m_axi_rvalid_i),
    .m_axi_rready_o  (m_axi_rready_o),
    .m_axi_rdata_i   (m_axi_rdata_i),
    .m_axi_rresp_i   (m_axi_rresp_i)
  );

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      perf_ic_hits_q   <= 32'd0;
      perf_ic_misses_q <= 32'd0;
      perf_dc_hits_q   <= 32'd0;
      perf_dc_misses_q <= 32'd0;
      perf_dc_wb_q     <= 32'd0;
    end else begin
      if (!halted_w) begin
        if (ic_hit_pulse)  perf_ic_hits_q   <= perf_ic_hits_q + 32'd1;
        if (ic_miss_pulse) perf_ic_misses_q <= perf_ic_misses_q + 32'd1;
        if (dc_hit_pulse)  perf_dc_hits_q   <= perf_dc_hits_q + 32'd1;
        if (dc_miss_pulse) perf_dc_misses_q <= perf_dc_misses_q + 32'd1;
      end
      if (dc_wb_pulse) perf_dc_wb_q <= perf_dc_wb_q + 32'd1;
    end
  end

  assign halted_o             = halted_w;
  assign perf_icache_hits_o   = perf_ic_hits_q;
  assign perf_icache_misses_o = perf_ic_misses_q;
  assign perf_dcache_hits_o   = perf_dc_hits_q;
  assign perf_dcache_misses_o = perf_dc_misses_q;
  assign perf_dcache_wb_o     = perf_dc_wb_q;

endmodule
