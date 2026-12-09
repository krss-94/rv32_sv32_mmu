#!/usr/bin/env python3
"""B13b: turn Vivado run dirs (fpga/runs/run_*/summary.txt + util.rpt) into sweep_vivado.csv. Reads only files that exist; prints what is missing.
usage: parse_vivado.py <runs dir> <out.csv>   (stage=mmu rows only: standalone sv32_mmu_top, out-of-context)
LUT/FF = post-route 'Slice LUTs' / 'Slice Registers' from util.rpt. fmax_est_ns = period - WNS (router-estimated, single seed)."""
import csv, glob, os, re, sys
runs, out = sys.argv[1], sys.argv[2]; rows = []
for d in sorted(glob.glob(os.path.join(runs, "run_*"))):
    sp = os.path.join(d, "summary.txt")
    if not os.path.exists(sp): continue
    s = open(sp).read(); kv = dict(re.findall(r"([\w/(),]+)=(\S+)", s))
    if kv.get("stage") != "mmu": continue
    ie, de, arb = kv["ie/de/arb"].split("/"); lut = ff = ""
    up = os.path.join(d, "util.rpt")
    if os.path.exists(up):
        u = open(up).read(); m = re.search(r"\| Slice LUTs\s+\|\s+(\d+)", u); n = re.search(r"\| Slice Registers\s+\|\s+(\d+)", u)
        lut = m.group(1) if m else ""; ff = n.group(1) if n else ""
    per, wns = float(kv["period"]), float(kv["wns"])
    rows.append(dict(run=os.path.basename(d), I=ie, D=de, arb=arb, period_ns=per, wns=wns, whs=kv["whs"], fmax_est_ns=round(per - wns, 3), fmax_est_mhz=round(1000 / (per - wns), 1), lut_postroute=lut, ff_postroute=ff))
w = csv.DictWriter(open(out, "w", newline=""), list(rows[0].keys()) if rows else ["run"]); w.writeheader(); w.writerows(rows)
have = {(r["I"], r["D"]) for r in rows}
miss = [f"{i}x{d}" for i in (2, 4, 8) for d in (2, 4, 8, 16) if (str(i), str(d)) not in have]
print(len(rows), "mmu runs;", "missing design points:", ",".join(miss) or "none")
# SPDX-License-Identifier: Apache-2.0
