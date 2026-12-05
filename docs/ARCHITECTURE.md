# Microarchitecture Specification — 5-Stage Pipelined RV32I Processor with 2-Way Write-Back L1 Cache

## 1. High-Level System Overview

This project implements a synthesizable **RISC-V RV32I 5-stage in-order pipelined processor** (`rv32i_core`) coupled to a **split L1 Harvard cache subsystem** (`icache_dm` + `dcache_2way`) and a **2-to-1 AXI4-Lite Master arbiter** (`axi_lite_arbiter`).

```
                      +-----------------------------------------------------------------+
                      |                            cpu_top                              |
                      |                                                                 |
                      |   +---------------------------------------------------------+   |
                      |   |                       rv32i_core                        |   |
                      |   |   IF  --->  ID  --->  EX  --->  MEM  --->  WB           |   |
                      |   |   |  ^               | |        |          |            |   |
                      |   |   |  |  BHT/BTB      | +---FWD--+----------+            |   |
                      |   |   |  +--Mispredict---+          |                       |   |
                      |   +---|-----------------------------|-----------------------+   |
                      |       | imem_*                      | dmem_*                    |
                      |       v                             v                           |
                      |  +------------------+      +-----------------------+            |
                      |  |    icache_dm     |      |      dcache_2way      |            |
                      |  |  2 KB, Direct-   |      |  4 KB, 2-Way Set-     |            |
                      |  |  Mapped, 16B Line|      |  Assoc, WB/WA, LRU    |            |
                      |  +--------+---------+      +-----------+-----------+            |
                      |           | AXI4-Lite RO               | AXI4-Lite RW           |
                      |           +------------+  +------------+                        |
                      |                        |  |                                     |
                      |                        v  v                                     |
                      |               +--------------------+                            |
                      |               |  axi_lite_arbiter  | (D-Cache Priority 0)       |
                      |               +---------+----------+                            |
                      +-------------------------|---------------------------------------+
                                                | Single 32-bit AXI4-Lite Master Bus
                                                v
                                      +--------------------+
                                      |   Backing Memory   | (64 KB Simulation RAM)
                                      +--------------------+
```

---

## 2. 5-Stage Pipeline (`IF -> ID -> EX -> MEM -> WB`)

### 2.1 Stage Responsibilities

1. **IF (Instruction Fetch):**
   - Drives `pc_q` and `next_pc` look-ahead (`imem_next_pc_o`) to the synchronous I-Cache SRAM so that an I-Cache hit returns `imem_rdata_i` in the same cycle `pc_q` is presented (0-stall hit).
   - Queries the **Dynamic Branch Predictor** (`branch_predictor`) using `pc_q`:
     - On BTB hit where `is_uncond || bht_taken`, predicts `pred_taken = 1` and steers `next_pc = btb_target`.
     - Otherwise `next_pc = pc_q + 4`.
   - Captures `{valid, pc, instr, pred_taken, pred_target}` into `IF/ID`.

2. **ID (Instruction Decode & Register Read):**
   - `decoder` generates control signals (`alu_op`, `alu_src_a`, `alu_src_b`, `br_op`, `is_branch`, `is_jal`, `is_jalr`, `mem_read`, `mem_write`, `mem_size`, `mem_unsigned`, `wb_sel`, `reg_write`, `is_ebreak`).
   - Pre-computes `id_reg_we_eff = id_reg_write && (id_rd != 5'd0)` so downstream forwarding avoids `rd != 0` combinational reduction in EX.
   - `imm_gen` extracts sign-extended I, S, B, U, and J immediates; `u_id_target_add` (`kogge_stone_adder32`) pre-computes static `if_id_pc_q + id_imm` branch/JAL targets in ID and latches `id_ex_branch_target_q`.
   - `regfile` (32 × 32-bit, `x0` hardwired to `0`) reads `rs1_data` and `rs2_data` with **internal WB-to-ID write-first bypass** (if WB writes `rd == rs1/rs2` in the same cycle, ID observes the new value directly).
   - `hazard_unit` detects **load-use hazards** (`id_ex_mem_read_q && id_ex_rd_q != 0 && (id_ex_rd_q == id_rs1 || id_ex_rd_q == id_rs2)`).

3. **EX (Execute, Forwarding & Branch Resolution):**
   - `forwarding_unit` overrides stale `id_ex_rs1_data_q` / `id_ex_rs2_data_q` using pre-decoded `ex_mem_reg_we_eff_q` (EX-to-EX) or `mem_wb_reg_we_eff_q` (MEM-to-EX).
   - `alu` shares a single 32-bit **Kogge-Stone parallel-prefix adder/subtractor** (`kogge_stone_adder32`) across `ADD`, `SUB`, `SLT`, `SLTU`, `JALR` target (`ex_fwd_rs1 + id_ex_imm_q`), and all 6 branch comparisons (`BEQ`, `BNE`, `BLT`, `BGE`, `BLTU`, `BGEU`).
   - Computes actual control-flow outcome (`actual_taken`, `actual_target`):
     - `JAL`: pre-computed `id_ex_branch_target_q`
     - `JALR`: `{ex_alu_res[31:1], 1'b0}`
     - `Branch`: `ex_br_taken ? id_ex_branch_target_q : id_ex_pc_plus4_q`
   - Compares actual outcome against `{pred_taken, pred_target}`:
     - **Mispredict** if `(actual_taken != pred_taken)` or `(actual_taken && actual_target != pred_target)`.
     - Asserts `ex_redirect` to flush `IF/ID` and `ID/EX` and steer `PC` to `actual_target`.
   - Updates BHT and BTB on branch/jump resolution (when not stalled in MEM).

4. **MEM (Memory Access):**
   - Interfaces with `dcache_2way`:
     - Drives `dmem_req_o = ex_mem_q.valid && (ex_mem_q.mem_read || ex_mem_q.mem_write)`.
     - Formats byte-lane `dmem_wstrb_o` and aligned store data (`SB` replicated/shifted, `SH` shifted by `addr[1]`, `SW` full 32-bit).
     - On D-Cache miss, `dmem_stall_i` holds the entire pipeline (`IF`, `ID`, `EX`, `MEM`, `WB`) frozen until refill/write-back completes.
   - Extracts and zero/sign-extends loaded byte/halfword/word data (`LB`, `LH`, `LW`, `LBU`, `LHU`) based on `addr[1:0]`.

5. **WB (Write-Back & Retirement):**
   - Selects `wb_data` (`alu_result`, `mem_rdata_ext`, or `pc_plus4`).
   - Writes `regfile` when `mem_wb_q.valid && mem_wb_q.reg_write && mem_wb_q.rd != 0`.
   - Emits `commit_o` architectural retirement trace (`valid`, `pc`, `instr`, `rd_we`, `rd`, `rd_val`, `mem_we`, `mem_addr`, `mem_wstrb`, `mem_wdata`, `is_ebreak`) for lockstep Golden ISS comparison.
   - Latches `halted_o` when an `EBREAK` retires in `WB`.

### 2.2 Pipeline Registers (`rtl/rv32i_core.sv`, `rtl/rv32i_defs.svh`)

*(Implemented as discrete `*_q` registers in `rv32i_core.sv` for full Yosys 0.52 / Verilator 5.032 / Vivado portability.)*

| Stage Boundary | Key Registered Fields |
|---|---|
| **IF/ID** (`if_id_*_q`) | `valid`, `pc[31:0]`, `pc_plus4[31:0]`, `instr[31:0]`, `pred_taken`, `pred_target[31:0]` |
| **ID/EX** (`id_ex_*_q`) | `valid`, `pc[31:0]`, `pc_plus4[31:0]`, `instr[31:0]`, `rs1_data[31:0]`, `rs2_data[31:0]`, `imm[31:0]`, `rs1[4:0]`, `rs2[4:0]`, `rd[4:0]`, `alu_op`, `alu_src_a_pc`, `alu_src_b_imm`, `br_op`, `is_branch`, `is_jal`, `is_jalr`, `mem_read`, `mem_write`, `mem_size`, `mem_unsigned`, `wb_sel`, `reg_write`, `is_ebreak`, `pred_taken`, `pred_target[31:0]` |
| **EX/MEM** (`ex_mem_*_q`) | `valid`, `pc[31:0]`, `pc_plus4[31:0]`, `instr[31:0]`, `alu_result[31:0]`, `store_data[31:0]`, `rd[4:0]`, `mem_read`, `mem_write`, `mem_size`, `mem_unsigned`, `wb_sel`, `reg_write`, `is_ebreak` |
| **MEM/WB** (`mem_wb_*_q`) | `valid`, `pc[31:0]`, `instr[31:0]`, `wb_data[31:0]`, `rd[4:0]`, `reg_write`, `mem_we`, `mem_addr[31:0]`, `mem_wstrb[3:0]`, `mem_wdata[31:0]`, `is_ebreak` |

---

## 3. Hazard, Forwarding & Stall/Flush Priority Matrix

### 3.1 Data Forwarding Table

| Hazard Type | Condition | Forwarded Value | Priority |
|---|---|---|---|
| **EX -> EX** | `ex_mem.valid && ex_mem.reg_write && !ex_mem.mem_read && ex_mem.rd != 0 && ex_mem.rd == id_ex.rsX` | `ex_mem.alu_result` (or `ex_mem.pc_plus4` if `wb_sel == WB_PC4`) | **1 (Highest)** |
| **MEM -> EX** | `mem_wb.valid && mem_wb.reg_write && mem_wb.rd != 0 && mem_wb.rd == id_ex.rsX` (and EX->EX false) | `mem_wb.wb_data` | **2** |
| **WB -> ID** | `mem_wb.valid && mem_wb.reg_write && mem_wb.rd != 0 && mem_wb.rd == if_id.rsX` | `mem_wb.wb_data` (internal `regfile` bypass) | **3** |
| **Load-Use** | `id_ex.valid && id_ex.mem_read && id_ex.rd != 0 && (id_ex.rd == if_id.rs1 \|\| id_ex.rd == if_id.rs2)` | Hold `PC`, hold `IF/ID`, bubble `ID/EX` (1 cycle) | **Stall** |

> Note: If `EX/MEM` is a `JAL`/`JALR` (`wb_sel == WB_PC4`), EX->EX forwarding forwards `ex_mem.pc_plus4` rather than the unused ALU output so back-to-back link-register (`ra`) dependencies resolve without stalls.

### 3.2 Stall & Flush Priority Matrix

| Priority | Condition | `PC` | `IF/ID` | `ID/EX` | `EX/MEM` | `MEM/WB` | Notes |
|---|---|---|---|---|---|---|---|
| **1 (Highest)** | `halted_q` | Hold | Flush | Flush | Flush | Flush | `EBREAK` retired in WB (`!dmem_stall_i`) |
| **2** | `dcache_stall` | Hold | Hold | Hold | Hold | Hold | Entire pipeline freezes until D-Cache completes |
| **3** | `ex_redirect` | Load `actual_target` (or latch `pending_redirect_q` if `icache_stall`) | Flush | Flush | Advance | Advance | Branch/Jump mispredict recovery |
| **3b** | `ex_ebreak` | Hold | Flush | Advance | Advance | Advance | Squashes speculative instructions behind `EBREAK` before EX/MEM |
| **4** | `load_use_stall` | Hold | Hold | Flush (bubble) | Advance | Advance | 1-cycle load-use interlock |
| **5** | `icache_stall` | Hold | Flush (bubble) | Advance | Advance | Advance | Downstream `ID->EX->MEM->WB` drains freely while IF refills |

#### Corner Case: `ex_redirect` Simultaneous with `icache_stall`
If a branch in `EX` mispredicts during a cycle when `IF` is stalled on an I-Cache miss (`icache_stall_i == 1`):
1. `IF/ID` and `ID/EX` are flushed immediately.
2. `pending_redirect_q` latches `{1'b1, actual_target}` so the redirect target is not lost while `icache_dm` finishes its current AXI4-Lite refill burst.
3. Once `icache_stall_i` deasserts, `PC` jumps directly to `pending_redirect_target_q` and discards the stale refilled instruction (injecting 1 clean bubble into `IF/ID` if needed).

---

## 4. Dynamic Branch Predictor (`branch_predictor.sv`)

```
                    +-------------------------------------------+
   IF: pc_q ------> |  BTB (32-entry Direct-Mapped, idx=pc[6:2]) |
                    |  tag = pc[31:7] | target[31:2] | is_uncond|
                    +---------------------+---------------------+
                                          | btb_hit
                                          v
                    +---------------------+---------------------+
   IF: pc_q ------> |  BHT (64-entry 2-bit Sat, idx=pc[7:2])    | ---> pred_taken = btb_hit &&
                    |  Reset = 2'b01 (Weakly Not Taken)         |      (is_uncond || bht_cnt[1])
                    +-------------------------------------------+
```

### 2-Bit Saturating Counter State Machine (BHT)

```mermaid
stateDiagram-v2
    [*] --> SNT : Reset (01=WNT)
    SNT : 00 Strongly Not Taken
    WNT : 01 Weakly Not Taken
    WT  : 10 Weakly Taken
    ST  : 11 Strongly Taken

    SNT --> WNT : Taken
    SNT --> SNT : Not Taken
    WNT --> WT  : Taken
    WNT --> SNT : Not Taken
    WT  --> ST  : Taken
    WT  --> WNT : Not Taken
    ST  --> ST  : Taken
    ST  --> WT  : Not Taken
```

- **Prediction (IF):** Combinational read of `BTB[pc[6:2]]` and `BHT[pc[7:2]]`. Predicts taken if `btb_valid && btb_tag == pc[31:7] && (btb_is_uncond || bht_msb)`.
- **Update (EX):** On every retiring branch/jump in `EX` (gated by `!dcache_stall`):
  - Conditional branch: update `BHT[ex_pc[7:2]]` (+1 if taken, -1 if not taken). If `actual_taken`, allocate/update `BTB[ex_pc[6:2]]` with `actual_target`.
  - Unconditional jump (`JAL` / `JALR`): allocate/update `BTB[ex_pc[6:2]]` with `is_uncond = 1` and `actual_target`. (Indirect `JALR` target changes are automatically caught in EX by `actual_target != pred_target`.)

---

## 5. L1 Cache Subsystem

### 5.1 Address Decomposition (Shared 16-Byte Line Geometry)

```
  31                            11 10         4 3    2 1    0
 +--------------------------------+------------+------+------+
 |          Tag (21 bits)         | Index (7b) | Word | Byte |
 |           addr[31:11]          | addr[10:4] | [3:2]| [1:0]|
 +--------------------------------+------------+------+------+
```

### 5.2 L1 Data Cache (`dcache_2way.sv`) — 4 KB, 2-Way Set-Associative, Write-Back + Write-Allocate

- **Total Capacity:** `128 sets × 2 ways × 16 bytes/line = 4,096 bytes (4 KB)`
- **Tag Arrays:** 2 × `sram_sp` (`128 × 21-bit`), 1 per way
- **Data Arrays:** 2 × `sram_sp` (`512 × 32-bit`, `BYTE_EN = 1`, addressed by `{set_idx[6:0], word_off[1:0]}`), 1 per way
- **Hit Latency Trade-Off (2-Cycle Hit):** Because `sram_sp` is synchronous (1-cycle read latency for Xilinx `RAMB18E1` / ASIC SRAM compatibility) and indexed from the registered `MEM` stage (`ex_mem_alu_result_q`), every D-Cache hit takes **2 cycles (`ST_IDLE -> ST_COMPARE_TAG`, 1 stall cycle per load/store hit)**. Indexing D-Cache SRAMs look-ahead from `EX` (`ex_alu_res`) could enable 1-cycle (0-stall) hits, but would place the EX forwarding + Kogge-Stone adder directly in series with Data/Tag SRAM setup time and still require tag comparison before byte-write commitment.
- **Metadata Flip-Flops (packed 128-bit vectors for 1-cycle reset):**
  - `valid_w0_q[127:0]`, `valid_w1_q[127:0]`
  - `dirty_w0_q[127:0]`, `dirty_w1_q[127:0]`
  - `lru_q[127:0]` (`0` = Way 0 is LRU victim; `1` = Way 1 is LRU victim. Updated to `!hit_way` on every hit or refill)

```mermaid
stateDiagram-v2
    [*] --> ST_IDLE
    ST_IDLE --> ST_COMPARE_TAG : req_i (latch addr/wdata/wstrb, read Tag+Data SRAMs)
    ST_IDLE --> ST_FLUSH_SCAN  : flush_req_i
    ST_COMPARE_TAG --> ST_IDLE : Tag Hit (Read returns rdata; Write updates Data SRAM + dirty=1, lru=!hit_way)
    ST_COMPARE_TAG --> ST_WRITEBACK : Miss & victim valid && dirty (select Way via !valid or lru_q)
    ST_COMPARE_TAG --> ST_ALLOCATE  : Miss & victim clean/invalid
    ST_WRITEBACK --> ST_ALLOCATE    : 4-beat AW/W/B writeback complete (dirty_victim=0)
    ST_ALLOCATE  --> ST_REFILL_DONE : 4-beat AR/R refill complete (write Tag+Data SRAM; merge store if WA)
    ST_REFILL_DONE --> ST_IDLE      : Return rdata / complete write, update LRU & valid/dirty
    ST_FLUSH_SCAN --> ST_WRITEBACK  : Found valid && dirty line during flush scan
    ST_FLUSH_SCAN --> ST_IDLE       : All 128×2 lines clean (assert flush_done_o)
```

### 5.3 L1 Instruction Cache (`icache_dm.sv`) — 2 KB, Direct-Mapped

- **Total Capacity:** `128 sets × 1 way × 16 bytes/line = 2,048 bytes (2 KB)`
- **Hit Timing:** Look-ahead `next_pc_i` indexes `tag_sram` (`128 × 21-bit`) and `data_sram` (`512 × 32-bit`) on the posedge where `pc_q` updates, so on the next cycle `tag_rdata` and `data_rdata` are immediately valid for `pc_q` — achieving **0-stall I-Cache hits**.
- **Accurate Event Counting (`consume_i`, `pc_advance_i`, `just_refilled_q`):** `perf_hit_q` increments only when `req_i && hit && consume_i && !just_refilled_q` (`imem_consume_o = if_id_en && !if_id_flush`), preventing frozen cycles (`dmem_stall_i`, `load_use_stall`, or refill completion) from double-counting hits.
- **FSM:** `ST_IDLE -> ST_ALLOCATE (4-beat AXI read burst, tag written on beat 3) -> ST_REFILL_DONE (SRAM reads next_pc_i) -> ST_IDLE`.

### 5.4 AXI4-Lite 2-to-1 Arbiter (`axi_lite_arbiter.sv`)

- Strict **D-Cache priority (Port 0)** over **I-Cache (Port 1)** when both request simultaneously in `ARB_IDLE`.
- Locks grant (`ARB_DCACHE_RD`, `ARB_DCACHE_WR`, `ARB_ICACHE_RD`) through full AXI4-Lite handshake completion (`RVALID && RREADY` or `BVALID && BREADY`) so masters never interleave mid-transaction.

---

## 6. Simulation Memory Map (64 KB Unified Backing RAM)

| Address Range | Size | Purpose |
|---|---|---|
| `0x0000_0000 – 0x0000_7FFF` | 32 KB | `.text` (instructions) + `.rodata` (Reset PC = `0x0000_0000`) |
| `0x0000_8000 – 0x0000_EFFF` | 28 KB | `.data` + `.bss` + downward-growing Stack (`sp` init = `0x0000_EFFC`) |
| `0x0000_F000 – 0x0000_FFFF` | 4 KB | Scratch / signature / cache-conflict stress region |
| Halt Mechanism | — | `EBREAK` (`32'h0010_0073`) retiring in WB sets `halted_o = 1` |
