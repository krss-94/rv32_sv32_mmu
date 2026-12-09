#!/usr/bin/env python3
"""Run formal ptw_bmc24 (run_abc.sh ptw.sby bmc 24) on the sim-undetected MCY ptw mutants. Id 1 is the unmutated control (must say No output asserted). Resumable -> formal_ptw.txt"""
import sqlite3,subprocess,os,shutil,time,sys
REPO=os.path.abspath('../../..'); P=os.getcwd(); out=P+'/formal_ptw.txt'
done={l.split()[0] for l in open(out)} if os.path.exists(out) else set()
ids=[1]+[int(l.split()[0]) for l in open(P+'/rerun_ptw.txt') if 'F' not in l.split()[1]]
d=sqlite3.connect('database/db.sqlite3'); muts=dict(d.execute("select mutation_id,mutation from mutations"))
t0=time.time()
for i in ids:
    if str(i) in done: continue
    if time.time()-t0>230: break
    w=f'/tmp/pf/{i}'; shutil.rmtree(w,ignore_errors=True); os.makedirs(w+'/formal/gen')
    open(f'{w}/input.txt','w').write(f"{i} {muts[i]}\n")
    env={**os.environ,'SCRIPTS':'/usr/local/share/mcy/scripts'}
    r=subprocess.run(f"bash $SCRIPTS/create_mutated.sh -d {P}/database/design.il && sed -i 's/^module sv32_ptw(/module sv32_ptw #(parameter PA_W = 32) (/' mutated.v && cp mutated.v formal/gen/sv32_ptw.sv && echo '// perm is inside sv32_ptw.sv (mutated netlist)' > formal/gen/sv32_perm.sv",shell=True,cwd=w,env=env,capture_output=True)
    for f in ('ptw.sby','ptw_formal.sv','run_abc.sh'): shutil.copy(f'{REPO}/formal/{f}',f'{w}/formal/{f}')
    t=time.time()
    o=subprocess.run("./run_abc.sh ptw.sby bmc 24",shell=True,cwd=w+'/formal',capture_output=True,text=True).stdout.strip().splitlines()
    last=o[-1] if o else 'NO_OUTPUT'
    v='SURVIVED' if 'No output asserted' in last else ('KILLED' if 'asserted in frame' in last else 'ERROR')
    open(out,'a').write(f"{i} {v} {time.time()-t:.0f}s | {last[:110]}\n")
