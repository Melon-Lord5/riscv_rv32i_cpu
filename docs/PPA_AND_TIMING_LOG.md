# PPA & Timing Closure Study — Baseline vs. Optimized `cpu_top`

> **Note:** All cell counts, carry chains, memory macros, and critical-path logic depths (`ltp -noff`) below are measured directly from **Yosys 0.52** (`synth_xilinx -family xc7`, `synth + abc -g cmos2`, and `synth + abc -lut 6`).

---

## 1. Synthesis Methodology

Three reproducible Yosys 0.52 scripts target `cpu_top` (full 5-stage RV32I core + 2 KB I-Cache + 4 KB 2-way D-Cache + AXI4-Lite arbiter):

1. **Generic ASIC CMOS2 (`sim/synth_generic.ys`):** Blackboxes `sram_sp` *before* `hierarchy -check -top cpu_top`, synthesizes flattened logic to 2-input CMOS primitives (`abc -g cmos2`), removes `t:*sram_sp*` right before `ltp -noff` so synchronous SRAM pins act as register-like timing boundaries, and measures exact CMOS2 gate depth.
2. **6-LUT Technology-Independent Depth (`sim/synth_lut6.ys`):** Same SRAM boundary methodology with `abc -lut 6` to measure longest topological 6-LUT depth.
3. **Xilinx 7-Series FPGA (`sim/synth_xilinx.ys`):** Full flattened `cpu_top` (including `sram_sp` inference) mapped via `synth_xilinx -family xc7 -top cpu_top -flatten` to measure LUTs, FFs, `CARRY4` chains, `MUXF7/8`, `RAM128X1S`, and `RAMB18E1` Block RAMs.

---

## 2. Baseline Critical-Path Diagnosis (`sim/baseline_synth_*.log`)

Running Yosys `ltp -noff` on the baseline RTL exposed **two real bottlenecks**:

- **Generic CMOS2 (`ltp -noff = 93` gate levels):**
  ```
  u_core.mem_wb_rd_q[3]              (Level 0 — WB stage register)
    -> commit_rd_we_o (rd != 0)      (Level 6 — 5-bit zero-detect inside EX forwarding)
    -> forwarding_unit -> ex_fwd_rs1
    -> ex_jalr_target[31]            (Level 80 — dedicated 32-bit ripple-carry JALR adder)
    -> ex_actual_target != pred_tgt  (30-bit target mismatch comparator)
    -> ex_redirect -> pc_next
    -> imem_next_pc[3]               (Level 91)
    -> u_icache.data_addr[1]         (Level 93 — I-Cache SRAM address setup)
  ```
- **6-LUT (`ltp -noff = 19` LUT levels):**
  ```
  u_core.mem_wb_reg_write_q          (Level 0)
    -> commit_rd_we_o                (Level 1)
    -> forwarding mux -> 32-bit ripple-carry ALU adder/subtractor
    -> u_core.ex_mem_alu_result_q[31](Level 19)
  ```

### Root Causes Identified
1. **Redundant `rd != 0` comparison on the EX forwarding launch path:** `forwarding_unit` evaluated `(rd != 5'd0)` combinationally in EX using `mem_wb_rd_q` and `ex_mem_rd_q`.
2. **Three separate 32-bit ripple-carry adders in EX:** `alu` (`ADD`/`SUB`), `ex_pc_plus_imm` (branch/JAL target), and `ex_jalr_target` (`ex_fwd_rs1 + imm`), plus a separate 32-bit branch comparator (`<`, `>=`, `<u`, `>=u`), all synthesized to `O(N)` ripple-carry chains.

---

## 3. Microarchitectural Timing Closure Optimization Applied

Without adding any pipeline stage (preserving **0.00% CPI penalty**):

1. **Pre-decoded `reg_we_eff` in ID (`rv32i_core.sv`, `forwarding_unit.sv`):**
   - Computed `id_reg_we_eff = id_reg_write && (id_rd != 5'd0)` in ID and pipelined `ex_mem_reg_we_eff_q` and `mem_wb_reg_we_eff_q` to EX/WB. Removed the `rd != 0` reduction tree from `forwarding_unit.sv` (and removed unused `ex_mem_reg_write_q` / `mem_wb_reg_write_q` FFs).
2. **Static `pc + imm` target calculation hoisted to ID (`rv32i_core.sv`):**
   - Computed `id_branch_target = if_id_pc_q + id_imm` in ID and registered `id_ex_branch_target_q` into `ID/EX`, removing the EX-stage `ex_pc_plus_imm` adder completely.
3. **Shared 32-bit Kogge-Stone Parallel-Prefix Adder (`kogge_stone_adder32.sv`, `alu.sv`, `decoder.sv`):**
   - Implemented a 5-stage `O(log2 N)` Kogge-Stone parallel-prefix adder/subtractor (`u_ks_add` in `alu.sv`, plus `u_id_target_add` in ID for `id_branch_target`).
   - Unified `ADD`, `SUB`, `SLT`, `SLTU`, `JALR` (`ALU_ADD` on `ex_fwd_rs1 + imm`), and all 4 inequality branches (`BLT`, `BGE`, `BLTU`, `BGEU` via `ALU_SUB` borrow/sign flags) onto the single shared EX Kogge-Stone unit.

---

## 4. Before vs. After Synthesis & Performance Comparison

### 4.1 Critical Path & Area (Generic CMOS2 & 6-LUT, `sram_sp` Blackboxed)

| Metric | Baseline (`sim/baseline_synth_*`) | Optimized (`sim/opt_synth_*`) | Delta |
|---|---:|---:|---:|
| **CMOS2 Critical Path (`ltp -noff`)** | **93 gate levels** | **74 gate levels** | **-20.4%** (-19 levels) |
| **6-LUT Critical Path (`ltp -noff`)** | **19 LUT levels** | **17 LUT levels** | **-10.5%** (-2 levels) |
| **CMOS2 Total Cells** | 31,402 | 31,178 | **-0.71%** (-224 cells) |
| **CMOS2 Combinational Gates (`NAND`/`NOR`/`NOT`)** | 26,396 | 26,137 | **-0.98%** (-259 gates) |
| **CMOS2 Flip-Flops** | 4,989 | 5,022 | +33 FFs (+0.66%) |
| **6-LUT `$lut` Count** | 6,478 | 6,687 | +209 LUTs (+3.23%) |
| **Latches** | **0** | **0** | **0** |

### 4.2 Xilinx 7-Series (`synth_xilinx -family xc7 -top cpu_top -flatten`)

| Primitive / Resource | Baseline | Optimized | Delta |
|---|---:|---:|---:|
| **`CARRY4` Carry Chains** | **149** | **99** | **-33.6%** (-50) |
| **LUT1–6 Total** | 6,376 | 6,540 | +2.57% (+164) |
| **`MUXF7` / `MUXF8`** | 222 / 80 | 393 / 128 | +171 / +48 |
| **Flip-Flops (`FDCE`+`FDPE`+`FDRE`)** | 5,055 | 5,088 | +33 (+0.65%) |
| **`RAMB18E1` (Block RAM 18 Kb)** | **3** | **3** | 0 (I-Cache + 2× D-Cache Data) |
| **`RAM128X1S` (Distributed RAM)** | **63** | **63** | 0 (I-Cache + 2× D-Cache Tag) |
| **`LDCE` Latches** | **0** | **0** | **0** |
| **Estimated LCs** | 4,831 | 4,933 | +2.11% (+102) |

### 4.3 ASIC vs. FPGA Trade-Off Analysis (Kogge-Stone vs. `CARRY4`)

- **ASIC Standard-Cell Target (Generic CMOS2):** Replacing ripple-carry adders with an explicit 5-stage `O(log2 N)` Kogge-Stone tree is a decisive win on standard-cell ASICs—cutting critical-path depth by **20.4% (`93 -> 74` levels)** while reducing total CMOS2 gate count by **259 gates** because sharing one prefix tree eliminated duplicate EX adders (`ex_pc_plus_imm`, `ex_jalr_target`, and the branch `<`/`>=` comparator).
- **FPGA Target (Xilinx 7-Series):** Notice that on `xc7`, Kogge-Stone replaced dedicated hard-silicon `CARRY4` fast-carry chains (`149 -> 99`, `-33.6%`) with general LUT routing (`6,376 -> 6,540` LUTs, `+164`), `MUXF7/8` (`+171 / +48`), and `+102` LCs. On real Xilinx Artix-7/Kintex-7 silicon, hard `CARRY4` chains run in ~50–100 ps for 4 bits—significantly faster than 5 levels of general LUT interconnect! In a multi-target production RTL codebase, an explicit parallel-prefix adder should be gated behind `` `ifdef TARGET_ASIC `` so FPGA synthesis keeps native `+`/`-` (`CARRY4`) inference while ASIC synthesis gets the `O(log2 N)` prefix tree.

### 4.4 Post-Optimization Critical Path & CPI Verification

- **New CMOS2 Critical Path (`74` levels):**
  `u_core.id_ex_instr_q[24]` -> forwarding -> shared EX `kogge_stone_adder32` -> `u_core.ex_actual_target[4]` (lvl 57) -> 30-bit target mismatch -> `ex_redirect` -> `imem_next_pc[2]` (lvl 72) -> `u_icache.data_addr[0]` (lvl 74).
- **New 6-LUT Critical Path (`17` levels):**
  `u_core.if_id_instr_q[6]` -> `decoder` -> `imm_gen` -> `u_id_target_add` -> `u_core.id_ex_branch_target_q[31]` (lvl 17).
- **CPI Impact (`RD_LAT=2, RAND_BP=0`):**
  - `bm01_fib`: `7,357` -> **`7,357`** cycles (`CPI = 1.780`, **0.00% delta**)
  - `bm02_bubble_sort`: `9,816` -> **`9,816`** cycles (`CPI = 1.391`, **0.00% delta**)
  - `bm03_matmul4x4`: `4,600` -> **`4,600`** cycles (`CPI = 1.502`, **0.00% delta**)
- **Further Opportunity (Residual 17-Level EX->IF Tail):** Levels `57..74` in CMOS2 are the `JALR` 30-bit target mismatch comparator and `ex_redirect` mux driving `imem_next_pc` to the synchronous I-Cache SRAM address pins in the same cycle. Registering `ex_redirect` (1-cycle mispredict penalty trade-off) would break that remaining path cleanly for higher clock targets.
