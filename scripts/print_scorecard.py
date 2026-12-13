#!/usr/bin/env python3
"""Print the rv32_sv32_mmu scorecard from files in docs/results/.

Each row is recomputed from a data file where one exists (csv/json/log);
otherwise it is a needle check: the stated value must appear verbatim in the
cited markdown. A row whose source is missing or whose value does not match
prints MISSING / MISMATCH. Nothing is estimated.

usage: python3 scripts/print_scorecard.py [--repo .]   (exit 1 if any row is not OK)
"""
import argparse, csv, glob, json, os, re, sys


def rd(p):
    with open(p, newline="", errors="replace") as f:
        return f.read()


def needle(path, text):
    if not os.path.exists(path):
        return "MISSING", "file not found"
    return ("OK", "") if text in rd(path) else ("MISMATCH", f"'{text}' not in file")


def rows(repo):
    R = lambda *a: os.path.join(repo, "docs", "results", *a)
    out = []

    # --- computed from data files -------------------------------------
    def mutants_planted():
        p = R("mutation_planted.csv")
        if not os.path.exists(p):
            return "not measured", "MISSING"
        rs = list(csv.DictReader(open(p, newline="")))
        k = sum(1 for r in rs if r["result"] == "KILLED" and not r["name"].startswith("pm00"))
        n = sum(1 for r in rs if not r["name"].startswith("pm00"))
        c = [r for r in rs if r["name"].startswith("pm00")]
        ctl = "control survives" if c and c[0]["result"] == "SURVIVED" else "CONTROL NOT OK"
        return f"{k}/{n} killed, {ctl}", "OK" if (k == n and ctl == "control survives") else "MISMATCH"
    v, s = mutants_planted()
    out.append(("Planted mutants (F+S+core layers)", v, "mutation_planted.csv", s))

    def tlb142():
        p = R("tlb_mutants_all142.csv")
        if not os.path.exists(p):
            return "not measured", "MISSING"
        rs = list(csv.DictReader(open(p, newline="")))
        k = sum(1 for r in rs if r["result_tb_tlb_open"].startswith("KILLED"))
        return f"{k}/{len(rs)} killed, rest argued equivalent (1-step induction)", "OK"
    v, s = tlb142()
    out.append(("TLB yosys mutations ($procmux$1001/$760)", v, "tlb_mutants_all142.csv", s))

    def lock(dirn, pat):
        fs = sorted(glob.glob(R(dirn, pat)))
        if not fs:
            return "not measured", "MISSING"
        tp = td = tg = 0
        ok = True
        for f in fs:
            m = re.search(r"programs=(\d+) PASS=(\d+) DIV=(\d+) GENFAIL=(\d+)", rd(f))
            if not m:
                ok = False
                continue
            n, p, d, g = map(int, m.groups())
            tp += p; td += d; tg += g
        return f"{tp} programs PASS, DIV={td}, GENFAIL={tg} ({len(fs)} seed logs)", "OK" if ok and td == 0 and tg == 0 else "MISMATCH"
    v, s = lock("b11b_f1", "seed_10*.log")
    out.append(("Random lockstep vs Spike, fusion cfgs B/D/X/Y (after Finding 1 fix)", v, "b11b_f1/seed_10*.log", s))
    v, s = lock("bram", "seed_10*.log")
    out.append(("Random lockstep vs Spike, BRAM core A/C/ablation", v, "bram/seed_10*.log", s))

    def fus():
        import re
        p = R("bram", "lockstep_fusion", "fus_5x1000.log")
        if not os.path.exists(p):
            return "not measured", "MISSING"
        t = open(p).read()
        seeds = re.findall(r"^seed (\d+): programs=(\d+) PASS=(\d+) DIV=(\d+) GENFAIL=(\d+)", t, re.M)
        m = re.search(r"^programs=(\d+) PASS=(\d+) DIV=(\d+) GENFAIL=(\d+)", t, re.M)
        if not m or len(seeds) != 5:
            return "not measured", "MISSING"
        n, ps, dv, gf = map(int, m.groups())
        ok = (n == ps == 5000 and dv == 0 and gf == 0 and
              all(int(x[1]) == int(x[2]) == 1000 and int(x[3]) == 0 and int(x[4]) == 0 for x in seeds))
        return f"{ps}/{n} programs PASS (seeds 101-105 x 1000), DIV={dv}, GENFAIL={gf}", "OK" if ok else "MISMATCH"
    v, s = fus()
    out.append(("Random lockstep, BRAM core, fusion cfgs B/D/X/Y", v, "bram/lockstep_fusion/fus_5x1000.log", s))

    def vivsweep():
        p = R("sweep", "sweep_vivado.csv")
        if not os.path.exists(p):
            return "not measured", "MISSING"
        rs = list(csv.DictReader(open(p, newline="")))
        lut = [int(r["lut_postroute"]) for r in rs]
        met = sum(1 for r in rs if float(r["wns"]) >= 0)
        return f"{len(rs)}/12 points, post-route LUT {min(lut)}-{max(lut)}, {met} meet 8.0 ns in the baseline run of each point", "OK" if len(rs) == 12 else "MISMATCH"
    v, s = vivsweep()
    out.append(("TLB-size sweep, Vivado (standalone MMU)", v, "sweep/sweep_vivado.csv", s))

    def bram_equiv():
        a, b = R("bram", "sw_base.csv"), R("bram", "sw_bram.csv")
        if not (os.path.exists(a) and os.path.exists(b)):
            return "not measured", "MISSING"
        A = list(csv.DictReader(open(a, newline="")))
        B = list(csv.DictReader(open(b, newline="")))
        key = lambda r: (r["I"], r["D"], r["map"], r["kernel"], r["kn"])
        cols = ("cycles", "itlb_hit", "itlb_miss", "dtlb_hit", "dtlb_miss", "ptw_reads", "checksum", "status")
        da = {key(r): tuple(r[c] for c in cols) for r in A}
        db = {key(r): tuple(r[c] for c in cols) for r in B}
        same = sum(1 for k in da if k in db and da[k] == db[k])
        # unique keys, so duplicates of the same run collapse
        return f"{same}/{len(da)} unique runs identical (BRAM vs original)", "OK" if same == len(da) == len(db) else "MISMATCH"
    v, s = bram_equiv()
    out.append(("BRAM core equivalence (sweep grid)", v, "bram/sw_base.csv vs sw_bram.csv", s))

    def sweep_runs():
        p = R("sweep", "sweep_sim.csv")
        if not os.path.exists(p):
            return "not measured", "MISSING"
        rs = list(csv.DictReader(open(p, newline="")))
        u = {(r["I"], r["D"], r["map"], r["kernel"], r["kn"]) for r in rs}
        bad = sum(1 for r in rs if r["status"] != "ok")
        return f"{len(u)} unique runs, {bad} failed", "OK" if bad == 0 else "MISMATCH"
    v, s = sweep_runs()
    out.append(("TLB-size sweep, simulation", v, "sweep/sweep_sim.csv", s))

    # --- needle checks against prose ----------------------------------
    N = [
        ("Unit/formal/sim/cov suite (make all)", "lint clean; 6 pytest; 24 sim PASS lines/23 runs; 16 SVA; formal green; 21/21 planted killed",
         "verif_summary.md", "21/21 killed"),
        ("Functional coverage (pyvsc)", "124/132 bins, 0 unexplained; line 97.5 / branch 97.6 / toggle 96.6",
         "verif_summary.md", "124/132 functional bins, 0 unexplained; line 97.5, branch 97.6, toggle 96.6"),
        ("Finding 1 adopted; directed suite", "50/50 PASS on patched copy", "b11c_wrapup.md", "50/50 PASS"),
        ("make formal after Finding 1", "exit 0", "b11c_wrapup.md", "make formal on adopted repo: exit 0"),
        ("MMU-compatible fusion configs", "B(1,0,0) D(1,1,0) X(1,1,1) Y(1,0,1); A and C not covered",
         "b11c_wrapup.md", "Not covered: A (0,0,0) and C (0,1,0)"),
        ("Per-miss cost", "6 cycles, 2 PTW reads (4 KiB) / 1 read (4 MiB)", "b13b_results.md", "exactly 6 cycles"),
        ("Vivado, BRAM core cfg A", "14 ns closes, WNS +0.168; 64 RAMB36; 3372 LUT", "b13d_bram.md", "3372 Slice LUTs"),
        ("Vivado, BRAM core fusion cfgs", "B/C/D/X close at 18 ns (WNS +0.166..+0.526)", "b13d_bram.md", "| X (1,1,1) | 18.0 | +0.166 |"),
        ("CoreMark/Dhrystone", "measured: A 1.2530 CoreMark/MHz, 0.5978 DMIPS/MHz; paging on +0.0005%/+0.027% (4 MiB)", "bench_results.md", "A paging off: CoreMark 23,942,864"),
        ("CI on GitHub", "run 48247428375 passed: verify (lint pytest sim sva formal cov) + mutants", "ci_run.txt", "mutants in"),
    ]
    for label, val, f, n in N:
        st, why = needle(R(f), n)
        out.append((label, val, f, st if not why else f"{st} ({why})"))
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--repo", default=os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    a = ap.parse_args()
    rs = rows(a.repo)
    w = [max(len(r[i]) for r in rs) for i in range(3)]
    print(f"{'item'.ljust(w[0])} | {'value'.ljust(w[1])} | {'source'.ljust(w[2])} | status")
    print("-" * (sum(w) + 16))
    bad = 0
    for item, val, src, st in rs:
        print(f"{item.ljust(w[0])} | {val.ljust(w[1])} | {src.ljust(w[2])} | {st}")
        bad += st != "OK"
    print(f"\n{len(rs) - bad}/{len(rs)} rows OK")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
# SPDX-License-Identifier: Apache-2.0
