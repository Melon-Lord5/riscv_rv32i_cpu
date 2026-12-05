#!/usr/bin/env python3
"""
RV32I Assembler (rv32i_asm.py)
Supports all 37 RV32I base integer instructions + ebreak/ecall/fence + standard pseudo-ops.
Outputs 32-bit little-endian hex words (one word per line) for $readmemh and rv32i_iss.py.
"""

import argparse
import re
from pathlib import Path
from typing import Dict, List, Tuple

REG_ALIASES: Dict[str, int] = {
    "zero": 0, "ra": 1, "sp": 2, "gp": 3, "tp": 4,
    "t0": 5, "t1": 6, "t2": 7,
    "s0": 8, "fp": 8, "s1": 9,
    "a0": 10, "a1": 11, "a2": 12, "a3": 13, "a4": 14, "a5": 15, "a6": 16, "a7": 17,
    "s2": 18, "s3": 19, "s4": 20, "s5": 21, "s6": 22, "s7": 23,
    "s8": 24, "s9": 25, "s10": 26, "s11": 27,
    "t3": 28, "t4": 29, "t5": 30, "t6": 31,
}
for _i in range(32):
    REG_ALIASES[f"x{_i}"] = _i


def parse_reg(tok: str) -> int:
    t = tok.strip().lower()
    if t not in REG_ALIASES:
        raise ValueError(f"Unknown register: {tok}")
    return REG_ALIASES[t]


def parse_int(tok: str, labels: Dict[str, int], pc: int) -> int:
    t = tok.strip()
    if t in labels:
        return labels[t]
    # Support %hi(label) and %lo(label)
    m = re.fullmatch(r"%hi\(([^)]+)\)", t)
    if m:
        val = parse_int(m.group(1), labels, pc)
        return ((val + 0x800) >> 12) & 0xFFFFF
    m = re.fullmatch(r"%lo\(([^)]+)\)", t)
    if m:
        val = parse_int(m.group(1), labels, pc)
        lo = val & 0xFFF
        return lo - 0x1000 if (lo & 0x800) else lo
    return int(t, 0)


def check_signed(val: int, bits: int, ctx: str) -> int:
    lo = -(1 << (bits - 1))
    hi = (1 << (bits - 1)) - 1
    if not (lo <= val <= hi):
        raise ValueError(f"Immediate {val} out of {bits}-bit signed range [{lo}, {hi}] for {ctx}")
    return val & ((1 << bits) - 1)


def enc_r(opcode: int, rd: int, funct3: int, rs1: int, rs2: int, funct7: int) -> int:
    return ((funct7 & 0x7F) << 25) | ((rs2 & 0x1F) << 20) | ((rs1 & 0x1F) << 15) | ((funct3 & 0x7) << 12) | ((rd & 0x1F) << 7) | (opcode & 0x7F)


def enc_i(opcode: int, rd: int, funct3: int, rs1: int, imm12: int) -> int:
    return ((imm12 & 0xFFF) << 20) | ((rs1 & 0x1F) << 15) | ((funct3 & 0x7) << 12) | ((rd & 0x1F) << 7) | (opcode & 0x7F)


def enc_s(opcode: int, funct3: int, rs1: int, rs2: int, imm12: int) -> int:
    imm = imm12 & 0xFFF
    return (((imm >> 5) & 0x7F) << 25) | ((rs2 & 0x1F) << 20) | ((rs1 & 0x1F) << 15) | ((funct3 & 0x7) << 12) | ((imm & 0x1F) << 7) | (opcode & 0x7F)


def enc_b(opcode: int, funct3: int, rs1: int, rs2: int, offset: int) -> int:
    if offset & 1:
        raise ValueError(f"Branch offset {offset} not 2-byte aligned")
    imm = check_signed(offset, 13, "branch")
    b12 = (imm >> 12) & 1
    b11 = (imm >> 11) & 1
    b10_5 = (imm >> 5) & 0x3F
    b4_1 = (imm >> 1) & 0xF
    return (b12 << 31) | (b10_5 << 25) | ((rs2 & 0x1F) << 20) | ((rs1 & 0x1F) << 15) | ((funct3 & 0x7) << 12) | (b4_1 << 8) | (b11 << 7) | (opcode & 0x7F)


def enc_u(opcode: int, rd: int, imm20: int) -> int:
    return ((imm20 & 0xFFFFF) << 12) | ((rd & 0x1F) << 7) | (opcode & 0x7F)


def enc_j(opcode: int, rd: int, offset: int) -> int:
    if offset & 1:
        raise ValueError(f"JAL offset {offset} not 2-byte aligned")
    imm = check_signed(offset, 21, "jal")
    b20 = (imm >> 20) & 1
    b19_12 = (imm >> 12) & 0xFF
    b11 = (imm >> 11) & 1
    b10_1 = (imm >> 1) & 0x3FF
    return (b20 << 31) | (b10_1 << 21) | (b11 << 20) | (b19_12 << 12) | ((rd & 0x1F) << 7) | (opcode & 0x7F)


def split_operands(op_str: str) -> List[str]:
    return [x.strip() for x in op_str.split(",") if x.strip()]


def parse_mem_op(tok: str) -> Tuple[str, str]:
    m = re.fullmatch(r"(.+?)\(([^)]+)\)", tok.strip())
    if not m:
        raise ValueError(f"Invalid memory operand: {tok}")
    return m.group(1).strip(), m.group(2).strip()


def expand_line(mnem: str, ops: List[str], pc: int, labels: Dict[str, int] | None, pass1: bool) -> List[Tuple[str, List[str]]]:
    m = mnem.lower()
    if m == "nop":
        return [("addi", ["x0", "x0", "0"])]
    if m == "mv":
        return [("addi", [ops[0], ops[1], "0"])]
    if m == "not":
        return [("xori", [ops[0], ops[1], "-1"])]
    if m == "neg":
        return [("sub", [ops[0], "x0", ops[1]])]
    if m == "seqz":
        return [("sltiu", [ops[0], ops[1], "1"])]
    if m == "snez":
        return [("sltu", [ops[0], "x0", ops[1]])]
    if m == "sltz":
        return [("slt", [ops[0], ops[1], "x0"])]
    if m == "sgtz":
        return [("slt", [ops[0], "x0", ops[1]])]
    if m == "j":
        return [("jal", ["x0", ops[0]])]
    if m == "jr":
        return [("jalr", ["x0", f"0({ops[0]})"])]
    if m == "ret":
        return [("jalr", ["x0", "0(ra)"])]
    if m == "jal" and len(ops) == 1:
        return [("jal", ["ra", ops[0]])]
    if m == "jalr" and len(ops) == 1:
        return [("jalr", ["ra", f"0({ops[0]})"])]
    if m == "beqz":
        return [("beq", [ops[0], "x0", ops[1]])]
    if m == "bnez":
        return [("bne", [ops[0], "x0", ops[1]])]
    if m == "blez":
        return [("bge", ["x0", ops[0], ops[1]])]
    if m == "bgez":
        return [("bge", [ops[0], "x0", ops[1]])]
    if m == "bltz":
        return [("blt", [ops[0], "x0", ops[1]])]
    if m == "bgtz":
        return [("blt", ["x0", ops[0], ops[1]])]
    if m == "bgt":
        return [("blt", [ops[1], ops[0], ops[2]])]
    if m == "ble":
        return [("bge", [ops[1], ops[0], ops[2]])]
    if m == "bgtu":
        return [("bltu", [ops[1], ops[0], ops[2]])]
    if m == "bleu":
        return [("bgeu", [ops[1], ops[0], ops[2]])]
    if m == "li":
        if pass1:
            try:
                v = int(ops[1], 0) & 0xFFFFFFFF
                sv = v - 0x100000000 if (v & 0x80000000) else v
                if -2048 <= sv <= 2047:
                    return [("addi", [ops[0], "x0", str(sv)])]
            except ValueError:
                pass
            return [("lui", [ops[0], "0"]), ("addi", [ops[0], ops[0], "0"])]
        else:
            assert labels is not None
            v = parse_int(ops[1], labels, pc) & 0xFFFFFFFF
            sv = v - 0x100000000 if (v & 0x80000000) else v
            if -2048 <= sv <= 2047:
                return [("addi", [ops[0], "x0", str(sv)])]
            hi = ((v + 0x800) >> 12) & 0xFFFFF
            lo = v & 0xFFF
            if lo & 0x800:
                lo -= 0x1000
            return [("lui", [ops[0], str(hi)]), ("addi", [ops[0], ops[0], str(lo)])]
    if m == "la":
        if pass1:
            return [("auipc", [ops[0], "0"]), ("addi", [ops[0], ops[0], "0"])]
        assert labels is not None
        target = parse_int(ops[1], labels, pc)
        rel = target - pc
        hi = ((rel + 0x800) >> 12) & 0xFFFFF
        lo = rel & 0xFFF
        if lo & 0x800:
            lo -= 0x1000
        return [("auipc", [ops[0], str(hi)]), ("addi", [ops[0], ops[0], str(lo)])]
    return [(m, ops)]


R_MAP = {
    "add": (0b000, 0b0000000),
    "sub": (0b000, 0b0100000),
    "sll": (0b001, 0b0000000),
    "slt": (0b010, 0b0000000),
    "sltu": (0b011, 0b0000000),
    "xor": (0b100, 0b0000000),
    "srl": (0b101, 0b0000000),
    "sra": (0b101, 0b0100000),
    "or": (0b110, 0b0000000),
    "and": (0b111, 0b0000000),
}
I_ALU_MAP = {
    "addi": 0b000,
    "slti": 0b010,
    "sltiu": 0b011,
    "xori": 0b100,
    "ori": 0b110,
    "andi": 0b111,
}
I_SHIFT_MAP = {
    "slli": (0b001, 0b0000000),
    "srli": (0b101, 0b0000000),
    "srai": (0b101, 0b0100000),
}
LOAD_MAP = {"lb": 0b000, "lh": 0b001, "lw": 0b010, "lbu": 0b100, "lhu": 0b101}
STORE_MAP = {"sb": 0b000, "sh": 0b001, "sw": 0b010}
BR_MAP = {"beq": 0b000, "bne": 0b001, "blt": 0b100, "bge": 0b101, "bltu": 0b110, "bgeu": 0b111}


def encode_insn(mnem: str, ops: List[str], pc: int, labels: Dict[str, int]) -> int:
    m = mnem.lower()
    if m == ".word":
        return parse_int(ops[0], labels, pc) & 0xFFFFFFFF
    if m in R_MAP:
        f3, f7 = R_MAP[m]
        return enc_r(0x33, parse_reg(ops[0]), f3, parse_reg(ops[1]), parse_reg(ops[2]), f7)
    if m in I_ALU_MAP:
        imm = check_signed(parse_int(ops[2], labels, pc), 12, m)
        return enc_i(0x13, parse_reg(ops[0]), I_ALU_MAP[m], parse_reg(ops[1]), imm)
    if m in I_SHIFT_MAP:
        f3, f7 = I_SHIFT_MAP[m]
        shamt = parse_int(ops[2], labels, pc)
        if not (0 <= shamt <= 31):
            raise ValueError(f"Shift amount {shamt} out of range 0..31")
        return enc_i(0x13, parse_reg(ops[0]), f3, parse_reg(ops[1]), (f7 << 5) | shamt)
    if m in LOAD_MAP:
        imm_s, rs1_s = parse_mem_op(ops[1])
        imm = check_signed(parse_int(imm_s, labels, pc), 12, m)
        return enc_i(0x03, parse_reg(ops[0]), LOAD_MAP[m], parse_reg(rs1_s), imm)
    if m in STORE_MAP:
        imm_s, rs1_s = parse_mem_op(ops[1])
        imm = check_signed(parse_int(imm_s, labels, pc), 12, m)
        return enc_s(0x23, STORE_MAP[m], parse_reg(rs1_s), parse_reg(ops[0]), imm)
    if m in BR_MAP:
        target = parse_int(ops[2], labels, pc)
        offset = target - pc if ops[2].strip() in labels else target
        return enc_b(0x63, BR_MAP[m], parse_reg(ops[0]), parse_reg(ops[1]), offset)
    if m == "jal":
        target = parse_int(ops[1], labels, pc)
        offset = target - pc if ops[1].strip() in labels else target
        return enc_j(0x6F, parse_reg(ops[0]), offset)
    if m == "jalr":
        if len(ops) == 2 and "(" in ops[1]:
            imm_s, rs1_s = parse_mem_op(ops[1])
        elif len(ops) == 3:
            rs1_s, imm_s = ops[1], ops[2]
        else:
            raise ValueError(f"Unsupported jalr syntax: {ops}")
        imm = check_signed(parse_int(imm_s, labels, pc), 12, "jalr")
        return enc_i(0x67, parse_reg(ops[0]), 0b000, parse_reg(rs1_s), imm)
    if m == "lui":
        imm20 = parse_int(ops[1], labels, pc)
        return enc_u(0x37, parse_reg(ops[0]), imm20)
    if m == "auipc":
        imm20 = parse_int(ops[1], labels, pc)
        return enc_u(0x17, parse_reg(ops[0]), imm20)
    if m == "ecall":
        return 0x00000073
    if m == "ebreak":
        return 0x00100073
    if m == "fence":
        return 0x0FF0000F
    raise ValueError(f"Unsupported instruction '{mnem}' with operands {ops}")


def strip_comment(line: str) -> str:
    for delim in ("#", "//", ";"):
        idx = line.find(delim)
        if idx != -1:
            line = line[:idx]
    return line.strip()


def assemble(src: str) -> Tuple[Dict[int, int], Dict[str, int]]:
    labels: Dict[str, int] = {}
    parsed_items: List[Tuple[int, str, List[str], int]] = []

    # Pass 1: label positions
    pc = 0
    for lineno, raw in enumerate(src.splitlines(), 1):
        line = strip_comment(raw)
        if not line:
            continue
        while ":" in line:
            lbl, rest = line.split(":", 1)
            lbl = lbl.strip()
            if not re.fullmatch(r"[A-Za-z_.$][A-Za-z0-9_.$]*", lbl):
                raise ValueError(f"Line {lineno}: invalid label '{lbl}'")
            if lbl in labels:
                raise ValueError(f"Line {lineno}: duplicate label '{lbl}'")
            labels[lbl] = pc
            line = rest.strip()
        if not line:
            continue
        parts = line.split(None, 1)
        mnem = parts[0]
        ops = split_operands(parts[1]) if len(parts) > 1 else []
        if mnem.lower() == ".org":
            pc = int(ops[0], 0)
            continue
        if mnem.lower() in (".text", ".data", ".globl", ".global", ".align"):
            if mnem.lower() == ".align":
                align = 1 << int(ops[0], 0)
                pc = (pc + align - 1) & ~(align - 1)
            continue
        expanded = expand_line(mnem, ops, pc, None, pass1=True)
        parsed_items.append((pc, mnem, ops, lineno))
        pc += 4 * len(expanded)

    # Pass 2: encode words
    mem_words: Dict[int, int] = {}
    for base_pc, mnem, ops, lineno in parsed_items:
        expanded = expand_line(mnem, ops, base_pc, labels, pass1=False)
        cur_pc = base_pc
        for em, eops in expanded:
            try:
                word = encode_insn(em, eops, cur_pc, labels)
            except Exception as exc:
                raise ValueError(f"Line {lineno} (PC=0x{cur_pc:08x}): {exc}") from exc
            mem_words[cur_pc] = word & 0xFFFFFFFF
            cur_pc += 4
    return mem_words, labels


def write_hex(mem_words: Dict[int, int], out_path: Path, total_words: int = 16384) -> None:
    if not mem_words:
        max_word_idx = 0
    else:
        max_word_idx = max(k >> 2 for k in mem_words)
    n_words = max(total_words, max_word_idx + 1)
    lines = [f"{mem_words.get(i * 4, 0):08x}" for i in range(n_words)]
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def main() -> None:
    ap = argparse.ArgumentParser(description="Assemble RV32I .s file to 32-bit Verilog $readmemh .hex")
    ap.add_argument("input", type=Path)
    ap.add_argument("-o", "--output", type=Path, required=True)
    ap.add_argument("--words", type=int, default=16384, help="Total 32-bit words in hex image (default 16384 = 64 KB)")
    args = ap.parse_args()
    words, _ = assemble(args.input.read_text(encoding="utf-8"))
    write_hex(words, args.output, args.words)


if __name__ == "__main__":
    main()
