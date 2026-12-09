#!/usr/bin/env python3
"""Rerun MCY-uncovered sv32_ptw mutants on more benches: vector seeds 2,3,4 at LATMAX=1 and seed 1,2 at LATMAX=3. Resumable: appends to rerun_ptw.txt (id, F/p per run)."""
import sqlite3,subprocess,os,shutil
REPO=os.path.abspath('../../..'); P=os.getcwd(); out=P+'/rerun_ptw.txt'
done={l.split()[0] for l in open(out)} if os.path.exists(out) else set()
d=sqlite3.connect('database/db.sqlite3')
ids=[r[0] for r in d.execute("select m.mutation_id from mutations m join tags t on t.mutation_id=m.mutation_id where t.tag='UNCOVERED' and m.mutation_id>1 order by 1")]
muts=dict(d.execute("select mutation_id,mutation from mutations"))
runs=[(1,2),(1,3),(1,4),(3,1),(3,2)]   # (LATMAX, seed)
import time; t0=time.time()
for i in ids:
    if str(i) in done: continue
    if time.time()-t0>240: break
    w=f'/tmp/pm/{i}'; shutil.rmtree(w,ignore_errors=True); os.makedirs(w)
    open(f'{w}/input.txt','w').write(f"{i} {muts[i]}\n")
    env={**os.environ,'SCRIPTS':'/usr/local/share/mcy/scripts'}
    r=subprocess.run(f"bash $SCRIPTS/create_mutated.sh -d {P}/database/design.il && sed -i 's/^module sv32_ptw(/module sv32_ptw #(parameter PA_W = 32) (/' mutated.v && verilator --binary --timing -Wno-fatal --top-module tb_ptw -GLATMAX=1 {REPO}/rtl/pkg/sv32_pkg.sv mutated.v {REPO}/tb/ptw/tb_ptw.sv >b.log 2>&1",shell=True,cwd=w,env=env,capture_output=True)
    if r.returncode: open(out,'a').write(f"{i} BUILD_ERR\n"); continue
    # LATMAX is a parameter: rebuild once more for LATMAX=3
    subprocess.run(f"mkdir -p l3 && cd l3 && verilator --binary --timing -Wno-fatal --top-module tb_ptw -GLATMAX=3 {REPO}/rtl/pkg/sv32_pkg.sv ../mutated.v {REPO}/tb/ptw/tb_ptw.sv >b.log 2>&1",shell=True,cwd=w)
    res=''
    for lat,s in runs:
        dd=w if lat==1 else w+'/l3'
        subprocess.run(f"python3 {REPO}/tb/ptw/gen_ptw_vectors.py {s} 4000 . >/dev/null",shell=True,cwd=dd)
        o=subprocess.run("timeout 60 ./obj_dir/Vtb_ptw | grep PTW_VECTORS",shell=True,cwd=dd,capture_output=True,text=True).stdout
        res+='F' if 'FAIL' in o else ('p' if 'PASS' in o else 'E')
    open(out,'a').write(f"{i} {res}\n")
