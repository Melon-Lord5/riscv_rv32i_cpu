# Verification Report — 5-Stage Pipelined RV32I Processor & 2-Way L1 Cache

## 1. Verification Methodology

Verification was executed using a **three-layer, zero-trust flow** with **Verilator 5.032** (`--binary --timing --assert -Wall`):

1. **Layer 1 — Cycle-Independent Golden Reference Model (ISS) & Lockstep Scoreboard:**
   - [rv32i_iss.py](../sw/rv32i_iss.py) executes the exact 32-bit `.hex` memory image from reset (`PC = 0x0000_0000`) until `EBREAK` (`0x0010_0073`) and emits both a canonical per-retired-instruction trace (`SEQ PC INSTR RD_WE RD RD_VAL MEM_WE MEM_ADDR MEM_WSTRB MEM_WDATA`) and a full 64 KB (`16,384`-word) post-execution `.golden.mem` RAM image.
   - Both [tb_core_ideal.sv](../tb/tb_core_ideal.sv) (1-cycle ideal memory) and [tb_cpu_top.sv](../tb/tb_cpu_top.sv) (full split L1 I/D caches + AXI4-Lite arbiter + backing RAM) capture the RTL retirement signals (`commit_*_o`) and compare 100% line-by-line via [verify_trace.py](../sw/verify_trace.py).
2. **Layer 2 — Standalone 2-Way Write-Back L1 D-Cache Verification + AXI4-Lite SVA:**
   - [tb_dcache_2way.sv](../tb/tb_dcache_2way.sv) drives targeted and 600-op randomized set-conflict workloads against [dcache_2way.sv](../rtl/dcache_2way.sv) backed by [axi_lite_ram.sv](../tb/axi_lite_ram.sv) (`RD_LAT=4, WR_LAT=5, RAND_BP=1`) and shadow memory, followed by a full dirty-line `flush_req_i` and word-by-word comparison of all 16,384 RAM words.
   - [axi_lite_sva.sv](../tb/axi_lite_sva.sv) asserts AXI4-Lite channel stability (`AW`, `W`, `B`, `AR`, `R` held stable whenever `VALID && !READY`) and post-reset `VALID == 0` on every clock edge.
3. **Layer 3 — Compiled RV32I C Benchmarks, Post-Flush SoC RAM Audit & Multi-Latency Regression:**
   - Three C benchmarks (`bm01_fib.c`, `bm02_bubble_sort.c`, `bm03_matmul4x4.c`) were compiled with `riscv64-unknown-elf-gcc 14.2.0` (`-march=rv32i -mabi=ilp32 -O2 -nostdlib -nostartfiles`) and audited via `riscv64-unknown-elf-objdump -d` (`0` compressed `c.*` instructions and `0` `__mulsi3` library calls).
   - Every program (6 assembly tests + 3 C benchmarks = **9 programs**) was verified at both **Low-Latency (`RD_LAT=2, WR_LAT=2, RAND_BP=0`)** and **High-Latency + Random Backpressure (`RD_LAT=8, WR_LAT=8, RAND_BP=1`)**. After `halted_o`, [tb_cpu_top.sv](../tb/tb_cpu_top.sv) triggers `dcache_flush_req_i` until `dcache_flush_done_o`, dumps all `16,384` words of backing RAM (`+MEMDUMP`), and [run_regression.py](../sw/run_regression.py) verifies **16,384/16,384 words match `.golden.mem`** on every single SoC run.

---

## 2. RV32I ISA & Microarchitectural Feature Coverage

| Category | Instructions / Features Covered | Primary Test(s) |
|---|---|---|
| **R-Type ALU** | `ADD`, `SUB`, `SLL`, `SLT`, `SLTU`, `XOR`, `SRL`, `SRA`, `OR`, `AND`, `rs2[4:0]` shift masking | `t01_alu_imm`, `bm01..bm03` |
| **I-Type ALU** | `ADDI`, `SLTI`, `SLTIU`, `XORI`, `ORI`, `ANDI`, `SLLI`, `SRLI`, `SRAI` | `t01_alu_imm`, `bm01..bm03` |
| **Upper Imm & System** | `LUI`, `AUIPC`, `x0` write immutability, `EBREAK` halt, `FENCE` (NOP) | `t01_alu_imm`, `t04`, `t06`, all |
| **Branches** | `BEQ`, `BNE`, `BLT`, `BGE`, `BLTU`, `BGEU` (signed/unsigned min/max & equal edge cases) | `t02_branches_jumps`, `t05` |
| **Jumps** | `JAL`, `JALR` (including unaligned `LSB = 1` masking per RV32I spec), nested calls/`ret` | `t02_branches_jumps`, `t05` |
| **Loads & Stores** | `LB`, `LH`, `LW`, `LBU`, `LHU`, `SB`, `SH`, `SW` across all byte offsets `0..3` & negative sign-ext | `t03_loads_stores`, `t05` |
| **Forwarding & Hazards** | EX->EX (`ALU` & `JAL` link), MEM->EX, EX-over-MEM priority, WB->ID regfile bypass, Load-Use 1-cycle stall (into ALU, branch, store addr/data), `x0` non-stall | `t04_hazards_forwarding` |
| **Branch Predictor & Cache Overlap** | 2-bit BHT saturation/hysteresis, BTB hit/mispredict, indirect `JALR` alternating targets, 3-way Set 0 conflict dirty eviction (`0x8000`/`0x8800`/`0x9000`), branch mispredict adjacent to cache miss | `t05_branch_cache_stress` |
| **Speculative Squash & Unread Dirty Flush** | Taken branch flushing speculative `EBREAK`, post-`EBREAK` speculative `SW` suppression, unread dirty store verified via 64 KB post-flush RAM dump | `t06_ebreak_spec_store` |

---

## 3. Standalone 2-Way D-Cache Corner-Case Results (`tb_dcache_2way`)

- **Command:** `make unit_cache` (Verilator 5.032 `--binary --timing --assert`, `$finish at 182us`)
- **Result:** **7/7 Test Cases PASSED**, **0 AXI4-Lite SVA errors**

| Test Case | Scenario Verified | Observed Result |
|---|---|---|
| **TC1** | Cold read miss (`0x8000`) + 3 spatial-locality hits (`0x8004`, `0x8008`, `0x800C`) | PASS (`1` miss, `3` hits) |
| **TC2** | Write hit dirty isolation (`0x8004 <- 0xDEAD_BEEF`) | PASS (backing RAM untouched on hit) |
| **TC3** | 2-way same-set residency (`0x8000` Way 0, `0x8800` Way 1) | PASS (`0` evictions) |
| **TC4** | LRU victim selection + dirty 4-beat write-back (`0x9000` evicts `0x8000` line) | PASS (backing RAM receives `0xDEAD_BEEF`) |
| **TC5** | Write-allocate partial strobe (`SB` byte-lane `4'b0010` merge on cold line `0x9804`) | PASS (read-back matches merged word) |
| **TC6** | 600-op 4-way set-conflict thrashing (`RD_LAT=4, WR_LAT=5, RAND_BP=1`) | PASS (`283` hits, `327` misses, `207` writebacks) |
| **TC7** | Full dirty-line `flush_req_i` scan + backing RAM audit | PASS (`16,384/16,384` RAM words match shadow) |
| **Totals** | Cumulative standalone run telemetry | `hits=284`, `misses=327`, `wb=213`, `axi_ar=1,308` (`327×4`), `axi_aw=852` (`213×4`) |

---

## 4. Ideal-Memory vs. Full SoC Lockstep Results & Benchmark Telemetry

### 4.1 Ideal 1-Cycle Memory (`tb_core_ideal`) — 9/9 PASS

| Program | Retired Insns | Cycles | CPI | Branch Accuracy | Load-Use Stalls | `a0` Result | Lockstep |
|---|---:|---:|---:|---:|---:|---|---|
| `t01_alu_imm` | 49 | 53 | 1.082 | 100.00% (`0/0`) | 0 | `0x8d7dd35a` | EXACT MATCH |
| `t02_branches_jumps` | 47 | 77 | 1.638 | 31.58% (`6/19`) | 0 | `0x000001ff` (`511`) | EXACT MATCH |
| `t03_loads_stores` | 64 | 71 | 1.109 | 100.00% (`0/0`) | 3 | `0xd0501859` | EXACT MATCH |
| `t04_hazards_forwarding` | 50 | 65 | 1.300 | 25.00% (`1/4`) | 5 | `0x336655b0` | EXACT MATCH |
| `t05_branch_cache_stress` | 174 | 230 | 1.322 | 50.00% (`24/48`) | 4 | `0x77aa9a3a` | EXACT MATCH |
| `t06_ebreak_spec_store` | 13 | 19 | 1.462 | 0.00% (`0/1`) | 0 | `0x00000064` (`100`) | EXACT MATCH |
| **`bm01_fib`** | **4,134** | **4,496** | **1.088** | **65.97% (`347/526`)** | **0** | **`0x00002b51` (`11089`)** | **EXACT MATCH** |
| **`bm02_bubble_sort`** | **7,057** | **7,597** | **1.077** | **79.92% (`943/1180`)** | **62** | **`0xffffff42` (`-190`)** | **EXACT MATCH** |
| **`bm03_matmul4x4`** | **3,063** | **3,549** | **1.159** | **60.56% (`370/611`)** | **0** | **`0xef085a40` (`-284665280`)** | **EXACT MATCH** |

### 4.2 Full SoC (`cpu_top`: Pipeline + L1 I/D Caches + AXI4-Lite Arbiter) — `RD_LAT=2, WR_LAT=2, RAND_BP=0` (9/9 PASS)

| Program | Retired Insns | Cycles | CPI | IPC | I-Cache Hit Rate | D-Cache Hit Rate | Dirty WB | Branch Acc. | LU Stalls | AXI AR / AW | Trace & 64 KB RAM |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|---|
| `t01_alu_imm` | 49 | 339 | 6.918 | 0.145 | 74.51% (`38/51`) | 100.00% (`0/0`) | 0 | 100.00% (`0/0`) | 0 | `52 / 0` | EXACT & 16384/16384 |
| `t02_branches_jumps` | 47 | 427 | 9.085 | 0.110 | 75.81% (`47/62`) | 50.00% (`1/2`) | 1 | 31.58% (`6/19`) | 0 | `64 / 4` | EXACT & 16384/16384 |
| `t03_loads_stores` | 64 | 452 | 7.062 | 0.142 | 73.85% (`48/65`) | 96.43% (`27/28`) | 1 | 100.00% (`0/0`) | 3 | `72 / 4` | EXACT & 16384/16384 |
| `t04_hazards_forwarding` | 50 | 414 | 8.280 | 0.121 | 75.00% (`42/56`) | 84.62% (`11/13`) | 2 | 25.00% (`1/4`) | 2 | `64 / 8` | EXACT & 16384/16384 |
| `t05_branch_cache_stress` | 174 | 878 | 5.046 | 0.198 | 90.10% (`182/202`) | 60.00% (`9/15`) | 5 | 50.00% (`24/48`) | 4 | `104 / 20` | EXACT & 16384/16384 |
| `t06_ebreak_spec_store` | 13 | 130 | 10.000 | 0.100 | 68.75% (`11/16`) | 50.00% (`1/2`) | 1 | 0.00% (`0/1`) | 0 | `24 / 4` | EXACT & 16384/16384 |
| **`bm01_fib`** | **4,134** | **7,357** | **1.780** | **0.562** | **98.01% (`4237/4323`)** | **97.04% (`622/641`)** | **19** | **65.97% (`347/526`)** | **0** | **`420 / 76`** | **EXACT & 16384/16384** |
| **`bm02_bubble_sort`** | **7,057** | **9,816** | **1.391** | **0.719** | **99.71% (`7280/7301`)** | **99.43% (`1563/1572`)** | **9** | **79.92% (`943/1180`)** | **62** | **`120 / 36`** | **EXACT & 16384/16384** |
| **`bm03_matmul4x4`** | **3,063** | **4,600** | **1.502** | **0.666** | **99.19% (`3286/3313`)** | **93.23% (`179/192`)** | **13** | **60.56% (`370/611`)** | **0** | **`160 / 52`** | **EXACT & 16384/16384** |

### 4.3 High-Latency + Random AXI4-Lite Backpressure Stress (`RD_LAT=8, WR_LAT=8, RAND_BP=1`) — 9/9 PASS

| Program | Retired Insns | Cycles | CPI | IPC | I-Cache Hit Rate | D-Cache Hit Rate | Trace, 64 KB RAM & SVA |
|---|---:|---:|---:|---:|---:|---|---|
| `t01_alu_imm` | 49 | 699 | 14.265 | 0.070 | 74.51% (`38/51`) | 100.00% (`0/0`) | EXACT, 16384/16384, 0 SVA err |
| `t02_branches_jumps` | 47 | 869 | 18.489 | 0.054 | 75.81% (`47/62`) | 50.00% (`1/2`) | EXACT, 16384/16384, 0 SVA err |
| `t03_loads_stores` | 64 | 912 | 14.250 | 0.070 | 73.85% (`48/65`) | 96.43% (`27/28`) | EXACT, 16384/16384, 0 SVA err |
| `t04_hazards_forwarding` | 50 | 850 | 17.000 | 0.059 | 75.00% (`42/56`) | 84.62% (`11/13`) | EXACT, 16384/16384, 0 SVA err |
| `t05_branch_cache_stress` | 174 | 1,728 | 9.931 | 0.101 | 90.10% (`182/202`) | 60.00% (`9/15`) | EXACT, 16384/16384, 0 SVA err |
| `t06_ebreak_spec_store` | 13 | 263 | 20.231 | 0.049 | 68.75% (`11/16`) | 50.00% (`1/2`) | EXACT, 16384/16384, 0 SVA err |
| **`bm01_fib`** | **4,134** | **10,286** | **2.488** | **0.402** | **98.01% (`4237/4323`)** | **97.04% (`622/641`)** | **EXACT, 16384/16384, 0 SVA err** |
| **`bm02_bubble_sort`** | **7,057** | **10,651** | **1.509** | **0.663** | **99.71% (`7280/7301`)** | **99.43% (`1563/1572`)** | **EXACT, 16384/16384, 0 SVA err** |
| **`bm03_matmul4x4`** | **3,063** | **5,719** | **1.867** | **0.536** | **99.19% (`3286/3313`)** | **93.23% (`179/192`)** | **EXACT, 16384/16384, 0 SVA err** |

> **Latency-Invariant Cache Counters:** Notice that after gating `icache_dm` hits with `imem_consume_o` and `just_refilled_q`, I-Cache hit/miss counts are **100% identical** between `RD_LAT=2` and `RD_LAT=8` (e.g., `bm01_fib` stays `4,237/4,323` = `98.01%` in both configurations). Furthermore, when memory latency quadruples (`2 -> 8` cycles) with random AXI4-Lite backpressure (`RAND_BP=1`), `bm02_bubble_sort` CPI degrades by only **+8.5%** (`1.391 -> 1.509`) because the 2-way write-back D-Cache (`99.43%` hit rate) and 2 KB I-Cache (`99.71%` hit rate) absorb almost all memory traffic.
