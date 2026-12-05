#!/usr/bin/env python3
"""Lockstep trace comparator between Golden RV32I ISS trace and RTL commit trace."""

import argparse
import sys
from pathlib import Path


def compare_traces(golden_path: Path, rtl_path: Path) -> Tuple[bool, int, str]:  # type: ignore[name-defined]
    g_lines = [l.strip() for l in golden_path.read_text(encoding="utf-8").splitlines() if l.strip()]
    r_lines = [l.strip() for l in rtl_path.read_text(encoding="utf-8").splitlines() if l.strip()]

    n_min = min(len(g_lines), len(r_lines))
    for i in range(n_min):
        if g_lines[i] != r_lines[i]:
            return (
                False,
                i,
                f"Mismatch at retired insn #{i}:\n  GOLDEN: {g_lines[i]}\n  RTL   : {r_lines[i]}",
            )
    if len(g_lines) != len(r_lines):
        return (
            False,
            n_min,
            f"Length mismatch: golden={len(g_lines)} insns, rtl={len(r_lines)} insns",
        )
    return True, len(g_lines), f"EXACT MATCH ({len(g_lines)} retired instructions)"


def main() -> None:
    ap = argparse.ArgumentParser(description="Verify RTL commit trace against Golden ISS trace")
    ap.add_argument("golden", type=Path)
    ap.add_argument("rtl", type=Path)
    args = ap.parse_args()
    ok, _, msg = compare_traces(args.golden, args.rtl)
    print(f"[{'PASS' if ok else 'FAIL'}] {args.rtl.name}: {msg}")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    from typing import Tuple
    main()
