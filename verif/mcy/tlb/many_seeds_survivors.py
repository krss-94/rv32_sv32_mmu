#!/usr/bin/env python3
"""200 extra replay seeds (20..219) x 12000 ops, N=4, on the 6 tlb mutants that survived MCY seed 11 and seeds 12-17, plus control id 1 (must never fail).
Result F=count of failing seeds. 0 failures = survived (NOT a proof of equivalence)."""
import sqlite3,subprocess,os,shutil
REPO=os.path.abspath('../../..'); P=os.getcwd(); out=P+'/many_seeds_tlb.txt'; open(out,'w').close()
d=sqlite3.connect('database/db.sqlite3'); muts=dict(d.execute("select mutation_id,mutation from mutations"))
for i in [1,16,24,76,115,139,163]:
    w=f'/tmp/ms/{i}'; shutil.rmtree(w,ignore_errors=True); os.makedirs(w)
    open(f'{w}/input.txt','w').write(f"{i} {muts[i]}\n")
    env={**os.environ,'SCRIPTS':'/usr/local/share/mcy/scripts'}
    r=subprocess.run(f"bash $SCRIPTS/create_mutated.sh -d {P}/database/design.il && sed -i 's/^module sv32_tlb(/module sv32_tlb #(parameter ENTRIES = 4) (/' mutated.v && verilator --binary --timing -Wno-fatal --top-module tb_tlb_replay -GN=4 mutated.v {REPO}/tb/tlb/tb_tlb_replay.sv >b.log 2>&1",shell=True,cwd=w,env=env,capture_output=True)
    if r.returncode: open(out,'a').write(f"{i} BUILD_ERR\n"); continue
    fails=[]
    for s in range(20,220):
        subprocess.run(f"python3 {REPO}/tb/tlb/gen_vectors.py {s} 12000 4 vec.txt >/dev/null",shell=True,cwd=w)
        o=subprocess.run("./obj_dir/Vtb_tlb_replay | grep TLB_REPLAY",shell=True,cwd=w,capture_output=True,text=True).stdout
        if 'FAIL' in o: fails.append(s)
    open(out,'a').write(f"{i} fails={len(fails)}/200 first={fails[:5]}\n"); print(i,len(fails),flush=True)
