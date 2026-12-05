# Makefile for 5-Stage Pipelined RV32I Processor + 2-Way L1 Cache
# Uses space-free /tmp/riscv_rv32i_build for Verilator Mdir.

VERILATOR ?= verilator
YOSYS     ?= yosys
PYTHON    ?= python3
BUILD_DIR := /tmp/riscv_rv32i_build

VFLAGS_LINT := --lint-only -Wall -Werror-DECLFILENAME -Werror-UNUSED -Werror-UNDRIVEN -Werror-LATCH -Werror-WIDTH -Werror-COMBDLY -Werror-BLKSEQ -Irtl
VFLAGS_SIM  := --binary --timing --assert --build-jobs 0 -Wall -Wno-DECLFILENAME -Irtl

CORE_RTL  := rtl/regfile.sv rtl/imm_gen.sv rtl/decoder.sv rtl/kogge_stone_adder32.sv rtl/alu.sv rtl/forwarding_unit.sv rtl/hazard_unit.sv rtl/branch_predictor.sv rtl/rv32i_core.sv
CACHE_RTL := rtl/sram_sp.sv rtl/dcache_2way.sv rtl/icache_dm.sv rtl/axi_lite_arbiter.sv
TOP_RTL   := $(CORE_RTL) $(CACHE_RTL) rtl/cpu_top.sv

.PHONY: all sw lint_core lint_cache lint elab_check sim_ideal unit_cache sim_soc synth clean

all: sw lint elab_check sim_ideal unit_cache sim_soc synth

sw:
	$(PYTHON) sw/build_sw.py

lint_core:
	$(VERILATOR) $(VFLAGS_LINT) --top-module rv32i_core $(CORE_RTL)
	@echo "[PASS] Core RTL linted with 0 warnings/errors."

lint_cache:
	$(VERILATOR) $(VFLAGS_LINT) --top-module dcache_2way rtl/sram_sp.sv rtl/dcache_2way.sv
	$(VERILATOR) $(VFLAGS_LINT) --top-module icache_dm rtl/sram_sp.sv rtl/icache_dm.sv
	$(VERILATOR) $(VFLAGS_LINT) --top-module axi_lite_arbiter rtl/axi_lite_arbiter.sv
	@echo "[PASS] Cache & Arbiter RTL linted with 0 warnings/errors."

lint: lint_core lint_cache
	$(VERILATOR) $(VFLAGS_LINT) --top-module cpu_top $(TOP_RTL)
	@echo "[PASS] Top-level cpu_top RTL linted with 0 warnings/errors."

elab_check:
	$(YOSYS) -q -p "read_verilog -sv -Irtl $(TOP_RTL); hierarchy -check -top cpu_top; proc"
	@echo "[PASS] Yosys elaboration check (hierarchy + proc) passed with 0 errors."

sim_ideal: sw lint_core
	mkdir -p $(BUILD_DIR)
	$(VERILATOR) $(VFLAGS_SIM) --Mdir $(BUILD_DIR)/tb_core_ideal --top-module tb_core_ideal $(CORE_RTL) tb/tb_core_ideal.sv
	$(PYTHON) sw/run_regression.py --mode ideal --bin $(BUILD_DIR)/tb_core_ideal/Vtb_core_ideal

unit_cache: lint_cache
	mkdir -p $(BUILD_DIR)
	$(VERILATOR) $(VFLAGS_SIM) --Mdir $(BUILD_DIR)/tb_dcache_2way --top-module tb_dcache_2way rtl/sram_sp.sv rtl/dcache_2way.sv tb/axi_lite_ram.sv tb/axi_lite_sva.sv tb/tb_dcache_2way.sv
	$(BUILD_DIR)/tb_dcache_2way/Vtb_dcache_2way
	@echo "[PASS] Standalone 2-way D-Cache verification passed."

sim_soc: sw lint
	mkdir -p $(BUILD_DIR) sim
	$(VERILATOR) $(VFLAGS_SIM) --trace --Mdir $(BUILD_DIR)/tb_cpu_top --top-module tb_cpu_top $(TOP_RTL) tb/axi_lite_ram.sv tb/axi_lite_sva.sv tb/tb_cpu_top.sv
	$(PYTHON) sw/run_regression.py --mode soc --bin $(BUILD_DIR)/tb_cpu_top/Vtb_cpu_top --rd-lat 2 --wr-lat 2 --rand-bp 0 --vcd-dir sim
	$(PYTHON) sw/run_regression.py --mode soc --bin $(BUILD_DIR)/tb_cpu_top/Vtb_cpu_top --rd-lat 8 --wr-lat 8 --rand-bp 1

synth:
	mkdir -p $(BUILD_DIR) sim
	$(YOSYS) -s sim/synth_xilinx.ys | tee $(BUILD_DIR)/synth_xilinx.log
	$(YOSYS) -s sim/synth_generic.ys | tee $(BUILD_DIR)/synth_generic.log
	$(YOSYS) -s sim/synth_lut6.ys | tee $(BUILD_DIR)/synth_lut6.log
	@echo "[PASS] Yosys Xilinx xc7, Generic CMOS2, and 6-LUT synthesis completed."

clean:
	rm -rf $(BUILD_DIR) sim/*.vcd sw/build
