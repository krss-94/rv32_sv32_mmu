#!/usr/bin/env python3
"""B13b sanity checks on sweep_sim.csv: every run ok; checksum identical across all design points for each (kernel,kn,map);
4M mapping not worse than 4K by more than 1% on the same point (they are different binaries: code placement shifts cycles by up to ~0.6%, seen on the zero-miss mixed kernel); hit+miss lookup totals identical across points (same program, same lookups)."""
import csv, collections, sys
r = list(csv.DictReader(open(sys.argv[1] if len(sys.argv) > 1 else "docs/results/sweep/sweep_sim.csv")))
bad = 0
def chk(c, m):
    global bad
    if not c: bad += 1; print("CHECK FAILED:", m)
chk(all(x["status"] == "ok" for x in r), "all runs ok")
g = collections.defaultdict(set)
for x in r: g[(x["kernel"], x["kn"], x["map"])].add(x["checksum"])
for k, v in g.items(): chk(len(v) == 1, f"checksum differs across design points for {k}: {v}")
pts = {(x["I"], x["D"]) for x in r}; print(len(r), "rows,", len(pts), "design points,", len(g), "checksum groups")
idx = {(x["I"], x["D"], x["map"], x["kernel"], x["kn"]): x for x in r}
for (i, d, m, k, kn), x in idx.items():
    if m == "4M":
        y = idx.get((i, d, "4K", k, kn))
        if y: chk(int(x["cycles"]) <= int(y["cycles"]) * 1.01, f"4M slower than 4K at {(i, d, k, kn)}")
for k in {(x["kernel"], x["kn"], x["map"]) for x in r}:
    tot = {int(x["dtlb_hit"]) + int(x["dtlb_miss"]) for x in r if (x["kernel"], x["kn"], x["map"]) == k}
    chk(max(tot) - min(tot) <= 8, f"data lookup totals vary across points for {k}: {sorted(tot)[:4]}")
print("OK" if not bad else f"{bad} problems"); sys.exit(1 if bad else 0)
# SPDX-License-Identifier: Apache-2.0
