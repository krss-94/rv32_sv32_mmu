#!/usr/bin/env python3
"""B13b: run the TLB sweep in simulation. Cycles/hits/misses/walks come ONLY from these sim runs (never mixed with Vivado data).
usage: run_sweep.py --repo R --core <patched core copy> --work W --out docs/results/sweep/sweep_sim.csv [--points 4x4,8x8] [--cc ..]
Resumable: rows already in --out are skipped. Each (point, kernel) = one Verilator run; region = markers 'S'..'E' stored by the kernel."""
import argparse, csv, os, re, subprocess, sys, time
KERNS = [("data", 0, k) for k in (2, 4, 6, 8, 12, 16)] + [("code", 1, k) for k in (2, 4, 6, 8, 10)] + [("mixed", 2, 0)]
ap = argparse.ArgumentParser()
ap.add_argument("--repo", required=True); ap.add_argument("--core", required=True); ap.add_argument("--work", required=True); ap.add_argument("--out", required=True)
ap.add_argument("--points", default=",".join(f"{i}x{d}" for i in (2, 4, 8) for d in (2, 4, 8, 16)))
ap.add_argument("--cc", default="riscv64-unknown-elf-gcc"); ap.add_argument("--objcopy", default="riscv64-unknown-elf-objcopy")
ap.add_argument("--budget", type=int, default=270, help="stop starting new runs after this many seconds")
a = ap.parse_args(); t0 = time.time()
FIELDS = ["I", "D", "map", "kernel", "kn", "cycles", "itlb_hit", "itlb_miss", "dtlb_hit", "dtlb_miss", "ptw_reads", "checksum", "status"]
done = set()
if os.path.exists(a.out):
    for r in csv.DictReader(open(a.out)): done.add((r["I"], r["D"], r["map"], r["kernel"], r["kn"]))
new = not os.path.exists(a.out); fo = open(a.out, "a", newline=""); w = csv.DictWriter(fo, FIELDS)
if new: w.writeheader()
swdir = os.path.join(a.repo, "sw/sweep"); os.makedirs(a.work, exist_ok=True)
def build_bins():
    for name, k, kn in KERNS:
        for m in (0, 1):
            out = os.path.join(a.work, f"k_{k}_{kn}_{m}.bin")
            if not os.path.exists(out):
                subprocess.run(["make", "-s", "-C", swdir, f"CC={a.cc}", f"OBJCOPY={a.objcopy}", f"KERN={k}", f"KN={kn}", f"MAP4M={m}", f"OUT={out}"], check=True)
build_bins()
rx = re.compile(r"SWEEP (S|E) cyc=(\d+) ih=(\d+) im=(\d+) dh=(\d+) dm=(\d+) pr=(\d+)"); rs = re.compile(r"SWEEP SUM=0x([0-9a-f]+)")
for pt in a.points.split(","):
    I, D = pt.split("x")
    sim = os.path.join(a.work, f"sim_i{I}_d{D}")
    if not os.path.exists(sim):
        r = subprocess.run(["bash", os.path.join(a.repo, "scripts/sweep/build_point.sh"), a.core, I, D, a.work], env=dict(os.environ, REPO=a.repo), capture_output=True, text=True)
        if r.returncode: print("BUILD", pt, "rc", r.returncode, r.stdout[-300:], r.stderr[-300:]); sys.exit(2)
    for name, k, kn in KERNS:
        for m in (0, 1):
            key = (I, D, str(m), name, str(kn))
            if key in done: continue
            if time.time() - t0 > a.budget: print("budget reached; rerun to resume"); sys.exit(3)
            p = subprocess.run([sim, os.path.join(a.work, f"k_{k}_{kn}_{m}.bin"), "20000000"], capture_output=True, text=True, timeout=250)
            ev = {mm.group(1): tuple(map(int, mm.groups()[1:])) for mm in rx.finditer(p.stderr)}; sm = rs.search(p.stderr)
            if "S" in ev and "E" in ev and sm and not sm.group(1).startswith("dead"):
                d = [e - s for s, e in zip(ev["S"], ev["E"])]
                row = dict(I=I, D=D, map="4M" if m else "4K", kernel=name, kn=kn, cycles=d[0], itlb_hit=d[1], itlb_miss=d[2], dtlb_hit=d[3], dtlb_miss=d[4], ptw_reads=d[5], checksum=sm.group(1), status="ok")
            else:
                row = dict(I=I, D=D, map="4M" if m else "4K", kernel=name, kn=kn, status="FAILED")
            row["map"] = "4M" if m else "4K"; w.writerow(row); fo.flush()
print("complete", time.time() - t0)
# SPDX-License-Identifier: Apache-2.0
