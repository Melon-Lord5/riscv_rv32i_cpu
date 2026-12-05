# 5-Stage Pipelined RISC-V (RV32I) Processor with 2-Way Write-Back L1 Cache

A synthesizable, lint-clean SystemVerilog **5-stage in-order pipelined RV32I processor** paired with a **split Harvard L1 cache subsystem** (2 KB direct-mapped look-ahead I-Cache + 4 KB 2-way set-associative Write-Back / Write-Allocate D-Cache), **2-to-1 AXI4-Lite Master arbiter**, **Python RV32I Golden ISS lockstep verification**, and a **Yosys synthesis & critical-path timing closure study**.

---

## Key Features & Verified Metrics

- **Full RV32I 5-Stage Pipeline (`IF -> ID -> EX -> MEM -> WB`):**
  - EX->EX and MEM->EX data forwarding, WB->ID register-file internal bypass, 1-cycle load-use hazard interlock, and deferred mispredict recovery during I-Cache stalls.
  - **Dynamic Branch Predictor:** 64-entry 2-bit saturating BHT + 32-entry direct-mapped BTB (`JAL`/`JALR`/branch target mismatch recovery).
- **Split L1 Cache Subsystem & AXI4-Lite Bus:**
  - **L1 D-Cache (`dcache_2way.sv`):** 4 KB, 2-way set-associative, 16-byte (4-word) lines, 128 sets, LRU replacement, Write-Back + Write-Allocate with byte-lane write merging and dirty-line flush scan.
  - **L1 I-Cache (`icache_dm.sv`):** 2 KB direct-mapped, 16-byte lines, `next_pc_i` look-ahead synchronous SRAM indexing for 0-stall hits.
  - **Arbiter (`axi_lite_arbiter.sv`):** Strict D-Cache priority, transaction-locked 2-to-1 AXI4-Lite Master bus.
- **100% Lockstep Verification (`Verilator 5.032` + `riscv64-unknown-elf-gcc 14.2.0`):**
  - **0 warnings/errors** under `verilator --lint-only -Wall -Werror-*` and `yosys` elaboration.
  - **7/7 standalone D-Cache tests** passed (600-op set-conflict thrashing + full 16,384-word RAM flush check, **0 AXI4-Lite SVA errors**).
  - **9/9 ideal-memory programs** + **18/18 SoC runs** (6 assembly stress tests + 3 compiled C benchmarks across `RD_LAT=2` and `RD_LAT=8, RAND_BP=1`) matched the Python Golden ISS **100% instruction-for-instruction** AND matched **16,384/16,384 post-flush backing RAM words**:
    - `bm01_fib`: `4,134` insns, `CPI = 1.780`, I-Cache `98.01%`, D-Cache `97.04%`
    - `bm02_bubble_sort`: `7,057` insns, `CPI = 1.391`, I-Cache `99.71%`, D-Cache `99.43%`
    - `bm03_matmul4x4`: `3,063` insns, `CPI = 1.502`, I-Cache `99.19%`, D-Cache `93.23%`
- **Synthesis & Timing Closure (`Yosys 0.52`):**
  - Pre-decoded `reg_we_eff`, ID-stage target pre-computation, and shared 32-bit **Kogge-Stone parallel-prefix adder** (`kogge_stone_adder32.sv`) reduced Generic CMOS2 critical-path depth by **20.4%** (**93 -> 74** levels) and Xilinx `CARRY4` chains by **33.6%** (**149 -> 99**) with **0.00% CPI penalty**, inferring **3 `RAMB18E1` BRAMs**, **63 `RAM128X1S` DistRAMs**, and **0 latches**.

---

## Directory Structure

```
riscv_rv32i_cpu/
├── Makefile                  # Top-level build, lint, sim, and synthesis targets
├── README.md                 # Project overview and quickstart
├── rtl/                      # Synthesizable SystemVerilog RTL
│   ├── rv32i_defs.svh        # Shared opcodes and control encodings
│   ├── rv32i_core.sv         # 5-stage pipeline top
│   ├── regfile.sv            # 32x32 register file with WB->ID bypass
│   ├── imm_gen.sv            # I/S/B/U/J immediate extractor
│   ├── decoder.sv            # RV32I control decoder
│   ├── kogge_stone_adder32.sv# 32-bit 5-stage parallel-prefix adder/subtractor
│   ├── alu.sv                # Shared Kogge-Stone ALU & 6-way branch comparator
│   ├── forwarding_unit.sv    # EX->EX and MEM->EX hazard forwarding
│   ├── hazard_unit.sv        # Load-use stall & 5-level stall/flush priority
│   ├── branch_predictor.sv   # 64-entry 2-bit BHT + 32-entry BTB
│   ├── sram_sp.sv            # Synchronous single-port SRAM (infers xc7 BRAM)
│   ├── dcache_2way.sv        # 4 KB 2-way write-back L1 D-Cache + flush FSM
│   ├── icache_dm.sv          # 2 KB direct-mapped look-ahead L1 I-Cache
│   ├── axi_lite_arbiter.sv   # Priority-locked 2-to-1 AXI4-Lite arbiter
│   └── cpu_top.sv            # Full SoC integration + performance counters
├── tb/                       # Self-checking SystemVerilog testbenches & SVA
│   ├── tb_core_ideal.sv      # Ideal 1-cycle memory lockstep testbench
│   ├── tb_dcache_2way.sv     # Standalone 2-way D-Cache verification
│   ├── tb_cpu_top.sv         # Full SoC lockstep + flush + VCD testbench
│   ├── axi_lite_ram.sv       # Configurable-latency AXI4-Lite slave RAM
│   └── axi_lite_sva.sv       # AXI4-Lite protocol assertion checker
├── sw/                       # Python RV32I assembler, Golden ISS & C benchmarks
│   ├── rv32i_asm.py          # Full RV32I assembler
│   ├── rv32i_iss.py          # Cycle-independent Golden RV32I ISS
│   ├── verify_trace.py       # Lockstep trace comparator
│   ├── build_sw.py           # Builds .s tests & .c benchmarks + Golden traces
│   ├── run_regression.py     # Automated multi-latency lockstep runner
│   ├── tests/                # 6 targeted RV32I/hazard/cache/EBREAK assembly tests
│   └── benchmarks/           # crt0.S, link.ld, fib, bubble_sort, matmul4x4
├── sim/                      # Yosys synthesis scripts (CMOS2, 6-LUT, Xilinx xc7)
└── docs/                     # Engineering documentation
    ├── ARCHITECTURE.md       # Pipeline, hazard, branch predictor, cache & memory map
    ├── VERIFICATION_REPORT.md# Coverage, standalone cache & benchmark tables
    └── PPA_AND_TIMING_LOG.md # Before-vs-after synthesis & timing closure study
```

---

## Quickstart Commands

Run on Linux / WSL2 inside `riscv_rv32i_cpu/`:

```bash
make clean && make all   # Full from-scratch build: sw + lint + elab + ideal + cache + soc + synth
make lint                # Verilator --lint-only -Wall -Werror-* on all RTL
make sim_ideal           # 9/9 programs (6 asm + 3 C) on ideal 1-cycle memory vs Golden ISS
make unit_cache          # 7/7 standalone 2-way D-Cache + AXI4-Lite SVA suite
make sim_soc             # 9/9 programs on cpu_top (RD_LAT=2 & RD_LAT=8, RAND_BP=1) + 64 KB RAM audit
make synth               # Yosys Xilinx xc7, Generic CMOS2, and 6-LUT synthesis
```
