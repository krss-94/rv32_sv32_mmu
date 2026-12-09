#!/usr/bin/env python3
"""B13b: plots + summary table from sweep_sim.csv (cycles/misses: SIM ONLY) and sweep_vivado*.csv (area/Fmax: VIVADO ONLY, standalone MMU).
usage: make_plots.py <results/sweep dir> <out png>"""
import csv, sys, os, collections
import matplotlib; matplotlib.use("Agg"); import matplotlib.pyplot as plt
d, out = sys.argv[1], sys.argv[2]
r = list(csv.DictReader(open(os.path.join(d, "sweep_sim.csv"))))
def get(I, D, m, k, kn): return next(x for x in r if (x["I"], x["D"], x["map"], x["kernel"], x["kn"]) == (str(I), str(D), m, k, str(kn)))
fig, ax = plt.subplots(2, 3, figsize=(16, 9)); ax = ax.ravel()
Ds, Is = (2, 4, 8, 16), (2, 4, 8)
for kn in (2, 4, 6, 8, 12, 16):
    ax[0].plot(Ds, [100 * int(get(4, D, "4K", "data", kn)["dtlb_miss"]) / (int(get(4, D, "4K", "data", kn)["dtlb_miss"]) + int(get(4, D, "4K", "data", kn)["dtlb_hit"])) for D in Ds], "o-", label=f"{kn} pages")
    ax[1].plot(Ds, [int(get(4, D, "4K", "data", kn)["cycles"]) for D in Ds], "o-", label=f"{kn} pages")
for kn in (2, 4, 6, 8, 10):
    ax[2].plot(Is, [100 * int(get(I, 4, "4K", "code", kn)["itlb_miss"]) / (int(get(I, 4, "4K", "code", kn)["itlb_miss"]) + int(get(I, 4, "4K", "code", kn)["itlb_hit"])) for I in Is], "o-", label=f"{kn} code pages")
    ax[3].plot(Is, [int(get(I, 4, "4K", "code", kn)["cycles"]) for I in Is], "o-", label=f"{kn} code pages")
ax[0].set_title("DTLB miss rate, data page-hop kernel (4 KiB pages, I=4)"); ax[0].set_xlabel("D_ENTRIES"); ax[0].set_ylabel("% of DTLB lookups")
ax[1].set_title("Cycles, same kernel (4 KiB pages) -- 4 MiB mapping: 40.9k at 16 pages for every D"); ax[1].set_xlabel("D_ENTRIES"); ax[1].set_ylabel("cycles (sim)")
ax[2].set_title("ITLB miss rate, code page-hop kernel (4 KiB pages, D=4)"); ax[2].set_xlabel("I_ENTRIES"); ax[2].set_ylabel("% of fetch lookups")
ax[3].set_title("Cycles, code kernel (4 KiB pages)"); ax[3].set_xlabel("I_ENTRIES"); ax[3].set_ylabel("cycles (sim)")
for a in ax[:4]: a.set_xscale("log", base=2); a.set_xticks(Ds if a in ax[:2] else Is); a.set_xticklabels([str(x) for x in (Ds if a in ax[:2] else Is)]); a.grid(alpha=.3); a.legend(fontsize=7)
ax[1].title.set_fontsize(8)
# panel 5: 4K vs 4M, 16-page data kernel, 10-page code kernel, mixed (I=D=4)
labels = ["data 16p", "code 10p", "mixed"]; k4 = [get(4, 4, "4K", "data", 16), get(4, 4, "4K", "code", 10), get(4, 4, "4K", "mixed", 0)]; m4 = [get(4, 4, "4M", "data", 16), get(4, 4, "4M", "code", 10), get(4, 4, "4M", "mixed", 0)]
xs = range(3); ax[4].bar([x - .2 for x in xs], [int(k["cycles"]) / 1000 for k in k4], .4, label="4 KiB pages"); ax[4].bar([x + .2 for x in xs], [int(k["cycles"]) / 1000 for k in m4], .4, label="4 MiB superpage")
ax[4].set_xticks(list(xs)); ax[4].set_xticklabels(labels); ax[4].set_ylabel("kcycles (sim, I=D=4)"); ax[4].set_title("Mapping granularity"); ax[4].legend(fontsize=8)
# panel 6: Vivado
fp = os.path.join(d, "sweep_vivado.csv")
if os.path.exists(fp):
    vv = list(csv.DictReader(open(fp))); a2 = ax[5]
    for I in (2, 4, 8):
        pts = sorted((int(x["D"]), int(x["lut_postroute"])) for x in vv if int(x["I"]) == I)
        a2.plot([p[0] for p in pts], [p[1] for p in pts], "s-", label=f"I={I}")
    a2.set_title("Standalone MMU, Vivado post-route LUTs (12 points, one run each, 8.0 ns)", fontsize=9); a2.set_xlabel("D_ENTRIES"); a2.set_ylabel("LUTs")
    a2.set_xscale("log", base=2); a2.set_xticks([2, 4, 8, 16]); a2.set_xticklabels(["2", "4", "8", "16"]); a2.legend(fontsize=8); a2.grid(alpha=.3)
else:
        # old: only the points that existed
    vp = os.path.join(d, "sweep_vivado_from_pasted.csv"); v = list(csv.DictReader(open(vp))) if os.path.exists(vp) else []
    fm = {}; lut = {}
    for x in v:
        n = int(x["I"]); ns = float(x["fmax_est_ns"]); per = float(x["period_ns"])
        if n not in fm or per < fm[n][1]: fm[n] = (ns, per)          # tightest-constraint run per size = best Fmax estimate
        if x["lut_synth"]: lut[n] = int(x["lut_synth"])
    a2 = ax[5]; a2.set_title("Standalone MMU (I=D=n), Vivado: only 2 of 12 points exist"); a2.set_xlabel("entries per TLB (I=D)")
    a2.plot(sorted(lut), [lut[n] for n in sorted(lut)], "s-", color="C0"); a2.set_ylabel("LUTs (synth cell count)", color="C0"); a2.set_xscale("log", base=2); a2.set_xticks([2, 4, 8, 16]); a2.set_xticklabels(["2", "4", "8", "16"])
    a3 = a2.twinx(); a3.plot(sorted(fm), [1000 / fm[n][0] for n in sorted(fm)], "o--", color="C3"); a3.set_ylabel("Fmax estimate MHz (period - WNS)", color="C3")
fig.suptitle("Sv32 TLB sweep -- cycles/misses from simulation (synthetic kernels, FUSION_EN=0); area/Fmax from Vivado, out-of-context, router-estimated", fontsize=10)
fig.tight_layout(); fig.savefig(out, dpi=130)
# summary table (markdown)
with open(os.path.join(d, "sweep_summary.md"), "w") as f:
    f.write("| kernel | map | I | D | cycles | ITLB miss | DTLB miss | PTW reads |\n|---|---|---|---|---|---|---|---|\n")
    for k, kn in (("data", 16), ("data", 8), ("code", 10), ("code", 8), ("mixed", 0)):
        for m in ("4K", "4M"):
            for I, D in ((2, 2), (4, 4), (8, 8), (8, 16)):
                x = get(I, D, m, k, kn); f.write(f"| {k}{'' if k=='mixed' else ' '+str(kn)+'p'} | {m} | {I} | {D} | {x['cycles']} | {x['itlb_miss']} | {x['dtlb_miss']} | {x['ptw_reads']} |\n")
print("wrote", out)
# SPDX-License-Identifier: Apache-2.0
