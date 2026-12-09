#!/usr/bin/env python3
"""Probe for the 12 data-kernel rows where RTL != Spike by exactly REPS*(0x93-0x53).
The data kernel sums RAM word 0 (the first instruction word, 0x93) once per rep, and the kernel's own 'S' marker store writes 0x53 into that word.
Run the same kernel with a different marker value m (0x53 and 0x55) on SPIKE and on the RTL sim:
  * if the RTL checksum moves by 100*(0x55-0x53)=200 like Spike's does  -> RTL loads see the stored marker; the old +0x1900 gap is something else
  * if the RTL checksum does NOT move                                   -> RTL loads of that word do not see the store (stale/ignored) -> investigate as a possible RTL bug
usage (Linux VM): python3 6_marker_probe.py --repo ~/rv32_sv32_mmu --sim <sweep work dir>/sim_i4_d4 --spike $SPIKE --cc $CC --objcopy $OBJCOPY"""
import argparse, os, re, shutil, subprocess, tempfile
ap=argparse.ArgumentParser(); ap.add_argument("--repo",required=True); ap.add_argument("--sim",required=True); ap.add_argument("--spike",required=True)
ap.add_argument("--cc",default="riscv64-unknown-elf-gcc"); ap.add_argument("--objcopy",default="riscv64-unknown-elf-objcopy"); a=ap.parse_args()
tmp=tempfile.mkdtemp(prefix="mprobe_"); sw=os.path.join(tmp,"sw"); os.makedirs(sw)
shutil.copytree(os.path.join(a.repo,"sw/mmu"),os.path.join(sw,"mmu")); shutil.copytree(os.path.join(a.repo,"sw/sweep"),os.path.join(sw,"sweep"))
src=open(os.path.join(sw,"sweep/sweep_k.c")).read(); assert src.count("MK('S');")==1
res={}
for m in (0x53,0x55,0x93):
    d=os.path.join(sw,f"v{m:x}"); shutil.copytree(os.path.join(sw,"sweep"),d)
    open(os.path.join(d,"sweep_k.c"),"w").write(src.replace("MK('S');",f"MK({m:#x});"))
    out=os.path.join(tmp,f"k_{m:x}.bin")
    subprocess.run(["make","-s","-C",d,f"CC={a.cc}",f"OBJCOPY={a.objcopy}","KERN=0","KN=2","MAP4M=0",f"OUT={out}"],check=True)
    # RTL sim (same invocation as run_sweep.py); the sweep TB hook only matches 'S'/'E' markers for the cycle counters, the SUM store still ends the run
    p=subprocess.run([a.sim,out,"20000000"],capture_output=True,text=True,errors="replace",timeout=250); r=re.search(r"SWEEP SUM=0x([0-9a-f]+)",p.stderr)
    rtl=int(r.group(1),16) if r else None
    # SPIKE
    sp=subprocess.Popen([a.spike,"--isa=rv32im_zicsr_zicclsm","--priv=msu","-m0x80000000:0x20000","--instructions=40000000","-l","--log-commits",out.replace(".bin",".elf")],stdout=subprocess.DEVNULL,stderr=subprocess.PIPE,text=True)
    spk=None; rx=re.compile(r"mem 0x80000008 0x([0-9a-f]+)")
    for line in sp.stderr:
        mm=rx.search(line)
        if mm: spk=int(mm.group(1),16); break
    sp.kill(); sp.wait(); res[m]=(rtl,spk)
    print(f"marker={m:#04x}: RTL={rtl if rtl is None else hex(rtl)}  SPIKE={spk if spk is None else hex(spk)}")
b=0x53
for m in (0x55,0x93):
    (r0,s0),(r1,s1)=res[b],res[m]
    if None in (r0,s0,r1,s1): print("a run produced no checksum; send the lines above"); continue
    print(f"marker {b:#x}->{m:#x} (expect {100*(m-b)} if the word is read once per rep): RTL moved {(r1-r0)&0xffffffff}  SPIKE moved {(s1-s0)&0xffffffff}")
r0,s0=res[b]
print("RTL-SPIKE at marker 0x53:", None if None in (r0,s0) else hex((r0-s0)&0xffffffff))
