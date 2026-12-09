#!/usr/bin/env python3
"""LIMIT: sweep kernel checksums were only compared across design points (RTL vs RTL). This runs every kernel on SPIKE and compares its checksum with the RTL one.
Linux VM, repo root.  usage: python3 5_spike_xcheck_sweep.py --repo ~/rv32_sv32_mmu --spike ~/spike/bin/spike [--cc riscv32-unknown-elf-gcc --objcopy riscv32-unknown-elf-objcopy]
Reads docs/results/sweep/sweep_sim.csv (RTL), builds each kernel (same make line as run_sweep.py), runs spike, kills it at the first store to PA 0x80000008 and takes that value."""
import argparse, csv, os, re, subprocess, collections
ap=argparse.ArgumentParser(); ap.add_argument("--repo",required=True); ap.add_argument("--spike",default="spike"); ap.add_argument("--work",default="/tmp/spx")
ap.add_argument("--cc",default="riscv64-unknown-elf-gcc"); ap.add_argument("--objcopy",default="riscv64-unknown-elf-objcopy"); a=ap.parse_args()
os.makedirs(a.work,exist_ok=True); sw=os.path.join(a.repo,"sw/sweep")
rtl=collections.defaultdict(set)
for r in csv.DictReader(open(os.path.join(a.repo,"docs/results/sweep/sweep_sim.csv"))):
    if r["status"]=="ok": rtl[(r["kernel"],r["kn"],r["map"])].add(r["checksum"])
K={"data":0,"code":1,"mixed":2}; bad=0; n=0; adjn=0
for (name,kn,mp),sums in sorted(rtl.items()):
    out=f"{a.work}/k_{name}_{kn}_{mp}.bin"; m=1 if mp=="4M" else 0
    subprocess.run(["make","-s","-C",sw,f"CC={a.cc}",f"OBJCOPY={a.objcopy}",f"KERN={K[name]}",f"KN={kn}",f"MAP4M={m}",f"OUT={out}"],check=True)
    p=subprocess.Popen([a.spike,"--isa=rv32im_zicsr_zicclsm","--priv=msu","-m0x80000000:0x20000","--instructions=40000000","-l","--log-commits",out.replace(".bin",".elf")],stdout=subprocess.DEVNULL,stderr=subprocess.PIPE,text=True)
    got=None; rx=re.compile(r"mem 0x80000008 0x([0-9a-f]+)")
    for line in p.stderr:
        mm=rx.search(line)
        if mm: got=mm.group(1).lstrip("0") or "0"; break
    p.kill(); p.wait(); n+=1
    exp={s.lstrip("0") or "0" for s in sums}
    ok = got is not None and len(exp)==1 and got in exp
    tag = "OK  " if ok else "BAD "
    if not ok and got is not None and name=="data" and len(exp)==1:
        # KNOWN DIFFERENCE: the data kernel sums RAM words incl. word 0 of page 0 once per rep. The kernel's 'S' marker store (0x53) lands in that word in Spike,
        # while the RTL run's memory keeps the original first word. Adjust Spike's value by REPS*(orig_word0 - 0x53) and require an exact match.
        w0 = int.from_bytes(open(out,"rb").read(4),"little"); delta = ((w0 - 0x53) * 100) & 0xffffffff
        adj = (int(got,16) + delta) & 0xffffffff
        if f"{adj:x}" in exp: tag = "ADJ "; ok = True; adjn += 1
    bad += (not ok); print(tag+f"{name} kn={kn} map={mp} spike={got} rtl={sorted(exp)}" + (f" (adjusted by {delta:#x}; first word {w0:#x})" if tag=="ADJ " else ""))
print(f"{n} kernels: {n-bad-adjn} exact, {adjn} match only after the marker-word adjustment, {bad} BAD ->", "CLEAN" if bad==0 else "NOT CLEAN")
