"""Merge Verilator coverage.dat files that come from different TBs (hierarchy prefix differs) and report RTL-only
line / branch / toggle percentages. Usage: vl_cov_summary.py [--list] a.dat b.dat ..."""
import sys, re, collections
files = [a for a in sys.argv[1:] if not a.startswith("--")]; want_list = "--list" in sys.argv
pts = collections.Counter()
for fn in files:
    for ln in open(fn):
        if not ln.startswith("C '"): continue
        body, cnt = ln[3:].rsplit("' ", 1)
        kv = dict(p.split("\x02", 1) for p in body.split("\x01") if "\x02" in p)
        if "/rtl/" not in kv.get("f", ""): continue
        h = re.sub(r"^TOP\.[^.]+", "TOP.tb", kv.get("h", ""))
        pts[(kv["f"].split("/rtl/")[1], kv["l"], kv.get("n", ""), kv["page"], kv.get("o", ""), h)] += int(cnt)
by = collections.defaultdict(lambda: [0, 0]); miss = collections.defaultdict(list)
for k, c in pts.items():
    t = k[3].replace("v_", "").split("/")[0]; by[t][0] += 1; by[t][1] += c > 0
    if c == 0: miss[t].append(k)
for t in ("line", "branch", "toggle"):
    if t in by: print("%-7s %5d points  %5d covered  %.1f%%" % (t, by[t][0], by[t][1], 100.0 * by[t][1] / by[t][0]))
if want_list:
    for t in miss:
        for k in sorted(miss[t]): print("MISS", t, k[0], "line", k[1], k[4], k[5])
# SPDX-License-Identifier: Apache-2.0
