#!/usr/bin/env python3
"""
Runs RTL simulation binary across all compiled programs in sw/build/*.hex
and verifies 100% lockstep commit-trace match against Golden ISS.
"""

import argparse
import subprocess
import sys
from pathlib import Path

from verify_trace import compare_traces

ROOT = Path(__file__).resolve().parent
BUILD = ROOT / "build"


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--mode", choices=["ideal", "soc"], required=True)
    ap.add_argument("--bin", type=Path, required=True)
    ap.add_argument("--rd-lat", type=int, default=2)
    ap.add_argument("--wr-lat", type=int, default=2)
    ap.add_argument("--rand-bp", type=int, default=0)
    ap.add_argument("--vcd-dir", type=Path, default=None)
    args = ap.parse_args()

    hex_files = sorted(BUILD.glob("*.hex"))
    if not hex_files:
        print("[FAIL] No .hex files found in sw/build/", file=sys.stderr)
        sys.exit(1)

    all_ok = True
    for hex_path in hex_files:
        name = hex_path.stem
        golden_trace = BUILD / f"{name}.golden.trace"
        golden_mem = BUILD / f"{name}.golden.mem"
        tag = f"{args.mode}_l{args.rd_lat}_bp{args.rand_bp}"
        rtl_trace = BUILD / f"{name}.{tag}.rtl.trace"
        rtl_mem = BUILD / f"{name}.{tag}.rtl.mem"

        cmd = [str(args.bin), f"+HEX={hex_path}", f"+TRACE={rtl_trace}"]
        if args.mode == "soc":
            cmd.extend([
                f"+RD_LAT={args.rd_lat}",
                f"+WR_LAT={args.wr_lat}",
                f"+RAND_BP={args.rand_bp}",
                f"+MEMDUMP={rtl_mem}",
            ])
            if args.vcd_dir is not None and name in ("t05_branch_cache_stress", "bm03_matmul4x4"):
                args.vcd_dir.mkdir(parents=True, exist_ok=True)
                cmd.append(f"+VCD={args.vcd_dir / (name + '.vcd')}")

        res = subprocess.run(cmd, capture_output=True, text=True)
        if res.returncode != 0:
            print(f"[FAIL] {name} simulation exited with {res.returncode}")
            print(res.stdout)
            print(res.stderr)
            all_ok = False
            continue

        ok, insns, msg = compare_traces(golden_trace, rtl_trace)
        ram_msg = ""
        if args.mode == "soc":
            g_mem = [l.strip() for l in golden_mem.read_text(encoding="utf-8").splitlines() if l.strip()]
            r_mem = [l.strip() for l in rtl_mem.read_text(encoding="utf-8").splitlines() if l.strip()]
            if len(g_mem) != len(r_mem):
                ok = False
                ram_msg = f" | RAM len mismatch {len(r_mem)}!={len(g_mem)}"
            else:
                bad = next(((idx, g_mem[idx], r_mem[idx]) for idx in range(len(g_mem)) if g_mem[idx] != r_mem[idx]), None)
                if bad is not None:
                    ok = False
                    ram_msg = f" | RAM MISMATCH @0x{bad[0]*4:04x}: exp={bad[1]} got={bad[2]}"
                else:
                    ram_msg = f" | RAM {len(r_mem)}/{len(r_mem)} OK"
        for line in res.stdout.splitlines():
            if line.startswith("[STAT]") or line.startswith("[PASS]") or line.startswith("[FAIL]"):
                print(f"  {line}")
        print(f"  [{'PASS' if ok else 'FAIL'}] {name:24s} ({tag}): {msg}{ram_msg}")
        if not ok:
            all_ok = False

    if not all_ok:
        sys.exit(1)
    print(f"[PASS] All {len(hex_files)}/{len(hex_files)} programs matched Golden ISS 100% ({args.mode}, rd_lat={args.rd_lat}, rand_bp={args.rand_bp}).")


if __name__ == "__main__":
    main()
