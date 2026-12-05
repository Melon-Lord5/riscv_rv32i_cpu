#!/usr/bin/env python3
"""
Golden RV32I Instruction Set Simulator (ISS)
Loads a 32-bit word hex image into a 64 KB byte-addressable memory and executes
from PC = 0x0000_0000 until EBREAK (0x0010_0073) retires.
Emits a canonical per-retired-instruction trace for lockstep RTL verification.
"""

import argparse
from pathlib import Path
from typing import List, Optional, Tuple


def sext(val: int, bits: int) -> int:
    sign = 1 << (bits - 1)
    mask = (1 << bits) - 1
    v = val & mask
    return v - (1 << bits) if (v & sign) else v


def u32(val: int) -> int:
    return val & 0xFFFFFFFF


def s32(val: int) -> int:
    v = val & 0xFFFFFFFF
    return v - 0x100000000 if (v & 0x80000000) else v


class RV32IISS:
    def __init__(self, mem_bytes: int = 65536) -> None:
        self.mem = bytearray(mem_bytes)
        self.regs: List[int] = [0] * 32
        self.pc: int = 0

    def load_hex(self, hex_path: Path) -> None:
        addr = 0
        for line in hex_path.read_text(encoding="utf-8").splitlines():
            s = line.strip()
            if not s or s.startswith("//") or s.startswith("#"):
                continue
            if s.startswith("@"):
                addr = int(s[1:], 16) * 4
                continue
            word = int(s, 16)
            if addr + 4 <= len(self.mem):
                self.mem[addr + 0] = word & 0xFF
                self.mem[addr + 1] = (word >> 8) & 0xFF
                self.mem[addr + 2] = (word >> 16) & 0xFF
                self.mem[addr + 3] = (word >> 24) & 0xFF
            addr += 4

    def read_u8(self, addr: int) -> int:
        return self.mem[addr % len(self.mem)]

    def read_u16(self, addr: int) -> int:
        a = addr % len(self.mem)
        return self.mem[a] | (self.mem[(a + 1) % len(self.mem)] << 8)

    def read_u32(self, addr: int) -> int:
        a = addr % len(self.mem)
        return (
            self.mem[a]
            | (self.mem[(a + 1) % len(self.mem)] << 8)
            | (self.mem[(a + 2) % len(self.mem)] << 16)
            | (self.mem[(a + 3) % len(self.mem)] << 24)
        )

    def write_u8(self, addr: int, val: int) -> None:
        self.mem[addr % len(self.mem)] = val & 0xFF

    def step(self) -> Tuple[str, bool]:
        pc = self.pc
        instr = self.read_u32(pc)
        opcode = instr & 0x7F
        rd = (instr >> 7) & 0x1F
        funct3 = (instr >> 12) & 0x7
        rs1 = (instr >> 15) & 0x1F
        rs2 = (instr >> 20) & 0x1F
        funct7 = (instr >> 25) & 0x7F

        imm_i = sext((instr >> 20) & 0xFFF, 12)
        imm_s = sext((((instr >> 25) & 0x7F) << 5) | ((instr >> 7) & 0x1F), 12)
        imm_b = sext(
            (((instr >> 31) & 1) << 12)
            | (((instr >> 7) & 1) << 11)
            | (((instr >> 25) & 0x3F) << 5)
            | (((instr >> 8) & 0xF) << 1),
            13,
        )
        imm_u = u32(instr & 0xFFFFF000)
        imm_j = sext(
            (((instr >> 31) & 1) << 20)
            | (((instr >> 12) & 0xFF) << 12)
            | (((instr >> 20) & 1) << 11)
            | (((instr >> 21) & 0x3FF) << 1),
            21,
        )

        v1 = self.regs[rs1]
        v2 = self.regs[rs2]
        next_pc = u32(pc + 4)

        rd_we = 0
        rd_val = 0
        mem_we = 0
        mem_addr = 0
        mem_wstrb = 0
        mem_wdata = 0
        halted = False

        if opcode == 0x37:  # LUI
            rd_we, rd_val = 1, imm_u
        elif opcode == 0x17:  # AUIPC
            rd_we, rd_val = 1, u32(pc + imm_u)
        elif opcode == 0x6F:  # JAL
            rd_we, rd_val = 1, u32(pc + 4)
            next_pc = u32(pc + imm_j)
        elif opcode == 0x67:  # JALR
            rd_we, rd_val = 1, u32(pc + 4)
            next_pc = u32(v1 + imm_i) & ~1
        elif opcode == 0x63:  # BRANCH
            take = False
            if funct3 == 0:
                take = v1 == v2
            elif funct3 == 1:
                take = v1 != v2
            elif funct3 == 4:
                take = s32(v1) < s32(v2)
            elif funct3 == 5:
                take = s32(v1) >= s32(v2)
            elif funct3 == 6:
                take = v1 < v2
            elif funct3 == 7:
                take = v1 >= v2
            else:
                raise RuntimeError(f"Illegal branch funct3={funct3} at PC=0x{pc:08x}")
            if take:
                next_pc = u32(pc + imm_b)
        elif opcode == 0x03:  # LOAD
            addr = u32(v1 + imm_i)
            rd_we = 1
            if funct3 == 0:
                rd_val = u32(sext(self.read_u8(addr), 8))
            elif funct3 == 1:
                rd_val = u32(sext(self.read_u16(addr), 16))
            elif funct3 == 2:
                rd_val = self.read_u32(addr)
            elif funct3 == 4:
                rd_val = self.read_u8(addr)
            elif funct3 == 5:
                rd_val = self.read_u16(addr)
            else:
                raise RuntimeError(f"Illegal load funct3={funct3} at PC=0x{pc:08x}")
        elif opcode == 0x23:  # STORE
            addr = u32(v1 + imm_s)
            lane = addr & 0x3
            mem_we = 1
            mem_addr = addr & ~0x3
            if funct3 == 0:  # SB
                b = v2 & 0xFF
                self.write_u8(addr, b)
                mem_wstrb = 1 << lane
                mem_wdata = b << (8 * lane)
            elif funct3 == 1:  # SH
                h = v2 & 0xFFFF
                self.write_u8(addr, h & 0xFF)
                self.write_u8(addr + 1, (h >> 8) & 0xFF)
                mem_wstrb = 0x3 << (lane & 0x2)
                mem_wdata = h << (8 * (lane & 0x2))
            elif funct3 == 2:  # SW
                for i in range(4):
                    self.write_u8(mem_addr + i, (v2 >> (8 * i)) & 0xFF)
                mem_wstrb = 0xF
                mem_wdata = v2
            else:
                raise RuntimeError(f"Illegal store funct3={funct3} at PC=0x{pc:08x}")
        elif opcode == 0x13:  # OP-IMM
            rd_we = 1
            shamt = (instr >> 20) & 0x1F
            if funct3 == 0:
                rd_val = u32(v1 + imm_i)
            elif funct3 == 1:
                rd_val = u32(v1 << shamt)
            elif funct3 == 2:
                rd_val = 1 if s32(v1) < imm_i else 0
            elif funct3 == 3:
                rd_val = 1 if v1 < u32(imm_i) else 0
            elif funct3 == 4:
                rd_val = u32(v1 ^ u32(imm_i))
            elif funct3 == 5:
                if funct7 == 0x20:
                    rd_val = u32(s32(v1) >> shamt)
                else:
                    rd_val = u32(v1 >> shamt)
            elif funct3 == 6:
                rd_val = u32(v1 | u32(imm_i))
            elif funct3 == 7:
                rd_val = u32(v1 & u32(imm_i))
        elif opcode == 0x33:  # OP
            rd_we = 1
            shamt = v2 & 0x1F
            if funct3 == 0:
                rd_val = u32(v1 - v2) if funct7 == 0x20 else u32(v1 + v2)
            elif funct3 == 1:
                rd_val = u32(v1 << shamt)
            elif funct3 == 2:
                rd_val = 1 if s32(v1) < s32(v2) else 0
            elif funct3 == 3:
                rd_val = 1 if v1 < v2 else 0
            elif funct3 == 4:
                rd_val = u32(v1 ^ v2)
            elif funct3 == 5:
                rd_val = u32(s32(v1) >> shamt) if funct7 == 0x20 else u32(v1 >> shamt)
            elif funct3 == 6:
                rd_val = u32(v1 | v2)
            elif funct3 == 7:
                rd_val = u32(v1 & v2)
        elif opcode == 0x0F:  # FENCE -> NOP
            pass
        elif opcode == 0x73:  # SYSTEM
            if instr == 0x00100073 or instr == 0x00000073:  # EBREAK / ECALL
                halted = True
            else:
                raise RuntimeError(f"Unsupported SYSTEM instr=0x{instr:08x} at PC=0x{pc:08x}")
        else:
            raise RuntimeError(f"Illegal opcode=0x{opcode:02x} instr=0x{instr:08x} at PC=0x{pc:08x}")

        if rd_we and rd != 0:
            self.regs[rd] = u32(rd_val)
            out_rd_we, out_rd, out_rd_val = 1, rd, u32(rd_val)
        else:
            out_rd_we, out_rd, out_rd_val = 0, 0, 0

        self.pc = next_pc
        line = (
            f"{pc:08x} {instr:08x} "
            f"{out_rd_we} {out_rd:02d} {out_rd_val:08x} "
            f"{mem_we} {mem_addr:08x} {mem_wstrb:x} {mem_wdata:08x}"
        )
        return line, halted

    def run(self, max_steps: int = 200000) -> Tuple[List[str], bool]:
        trace: List[str] = []
        for seq in range(max_steps):
            body, halted = self.step()
            trace.append(f"{seq:06d} {body}")
            if halted:
                return trace, True
        return trace, False

    def dump_mem_hex(self, out_path: Path) -> None:
        n_words = len(self.mem) // 4
        lines = [f"{self.read_u32(i * 4):08x}" for i in range(n_words)]
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def main() -> None:
    ap = argparse.ArgumentParser(description="Golden RV32I ISS")
    ap.add_argument("hex_file", type=Path)
    ap.add_argument("-t", "--trace", type=Path, required=True)
    ap.add_argument("-m", "--mem-dump", type=Path, default=None)
    ap.add_argument("--max-steps", type=int, default=200000)
    args = ap.parse_args()

    iss = RV32IISS()
    iss.load_hex(args.hex_file)
    trace, ok = iss.run(args.max_steps)
    args.trace.parent.mkdir(parents=True, exist_ok=True)
    args.trace.write_text("\n".join(trace) + "\n", encoding="utf-8")
    if args.mem_dump is not None:
        iss.dump_mem_hex(args.mem_dump)
    if not ok:
        raise SystemExit(f"[FAIL] Golden ISS hit max_steps={args.max_steps} without EBREAK on {args.hex_file}")
    print(f"[ISS] {args.hex_file.name}: retired={len(trace)} a0=0x{iss.regs[10]:08x} ({s32(iss.regs[10])})")


if __name__ == "__main__":
    main()
