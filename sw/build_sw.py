#!/usr/bin/env python3
"""
Builds all RV32I assembly tests (sw/tests/*.s) and C benchmarks (sw/benchmarks/*.c, if present)
into 32-bit .hex images and Golden ISS .trace files inside sw/build/.
"""

import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
BUILD = ROOT / "build"
TESTS_DIR = ROOT / "tests"
BM_DIR = ROOT / "benchmarks"

from rv32i_asm import assemble, write_hex
from rv32i_iss import RV32IISS, s32


def run_iss(hex_path: Path, trace_path: Path, mem_path: Path) -> None:
    iss = RV32IISS()
    iss.load_hex(hex_path)
    trace, ok = iss.run(max_steps=200000)
    trace_path.write_text("\n".join(trace) + "\n", encoding="utf-8")
    iss.dump_mem_hex(mem_path)
    if not ok:
        raise RuntimeError(f"Golden ISS did not halt on {hex_path}")
    print(f"  [ISS] {hex_path.stem:24s} -> retired={len(trace):6d}, a0=0x{iss.regs[10]:08x} ({s32(iss.regs[10])})")


def elf_to_hex(elf_path: Path, hex_path: Path, total_words: int = 16384) -> None:
    bin_path = elf_path.with_suffix(".bin")
    subprocess.run(
        ["riscv64-unknown-elf-objcopy", "-O", "binary", str(elf_path), str(bin_path)],
        check=True,
    )
    raw = bin_path.read_bytes()
    if len(raw) > total_words * 4:
        raise RuntimeError(f"Binary {elf_path} ({len(raw)} B) exceeds {total_words * 4} B RAM")
    # Pad to 4-byte boundary and write full 64 KB image
    padded = raw + b"\x00" * (total_words * 4 - len(raw))
    lines = []
    for i in range(total_words):
        w = int.from_bytes(padded[i * 4 : i * 4 + 4], "little")
        lines.append(f"{w:08x}")
    hex_path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def main() -> None:
    BUILD.mkdir(parents=True, exist_ok=True)

    # 1. Assembly tests
    for asm_file in sorted(TESTS_DIR.glob("*.s")):
        name = asm_file.stem
        hex_path = BUILD / f"{name}.hex"
        trace_path = BUILD / f"{name}.golden.trace"
        mem_path = BUILD / f"{name}.golden.mem"
        words, _ = assemble(asm_file.read_text(encoding="utf-8"))
        write_hex(words, hex_path)
        run_iss(hex_path, trace_path, mem_path)

    # 2. Compiled C benchmarks (if crt0.S + link.ld exist)
    crt0 = BM_DIR / "crt0.S"
    link_ld = BM_DIR / "link.ld"
    if crt0.exists() and link_ld.exists():
        for c_file in sorted(BM_DIR.glob("*.c")):
            name = c_file.stem
            elf_path = BUILD / f"{name}.elf"
            hex_path = BUILD / f"{name}.hex"
            trace_path = BUILD / f"{name}.golden.trace"
            mem_path = BUILD / f"{name}.golden.mem"
            cmd = [
                "riscv64-unknown-elf-gcc",
                "-march=rv32i",
                "-mabi=ilp32",
                "-O2",
                "-nostdlib",
                "-nostartfiles",
                "-T",
                str(link_ld),
                str(crt0),
                str(c_file),
                "-o",
                str(elf_path),
            ]
            subprocess.run(cmd, check=True)
            elf_to_hex(elf_path, hex_path)
            run_iss(hex_path, trace_path, mem_path)

    print("[PASS] Software build & Golden ISS trace generation complete.")


if __name__ == "__main__":
    main()
