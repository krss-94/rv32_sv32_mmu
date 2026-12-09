#!/usr/bin/env python3
"""Bounded sequential equivalence (yosys miter + sat -seq DEPTH) of each formal-surviving ptw mutant vs the unmutated sv32_ptw.
Outputs: DIFF@k = outputs differ at cycle k (real behaviour change that the formal properties and sims missed); EQUIV<=DEPTH = no difference within DEPTH cycles (bounded only, NOT a proof)."""
import sqlite3,subprocess,os,shutil,sys
P=os.getcwd(); DEPTH=int(sys.argv[1]) if len(sys.argv)>1 else 20; out=P+'/seq_equiv_ptw.txt'
done={l.split()[0] for l in open(out)} if os.path.exists(out) else set()
ids=[int(l.split()[0]) for l in open(P+'/formal_ptw.txt') if l.split()[1]=='SURVIVED']
d=sqlite3.connect('database/db.sqlite3'); muts=dict(d.execute("select mutation_id,mutation from mutations"))
for i in ids:
    if str(i) in done: continue
    w=f'/tmp/se/{i}'; shutil.rmtree(w,ignore_errors=True); os.makedirs(w)
    ys=lambda mut,nm,fn: f"""read_rtlil {P}/database/design.il
{mut}
hierarchy -top sv32_ptw
flatten
opt_clean
delete sv32_perm
rename sv32_ptw {nm}
write_rtlil {fn}
"""
    open(f'{w}/r.ys','w').write(ys('','ptw_r','r.il')); open(f'{w}/m.ys','w').write(ys('mutate '+muts[i].split(' ',1)[1],'ptw_m','m.il'))
    open(f'{w}/s.ys','w').write(f"""read_rtlil r.il
read_rtlil m.il
miter -equiv -flatten -make_outputs ptw_r ptw_m miter
hierarchy -top miter
async2sync
sat -seq {DEPTH} -set-init-zero -set-at 1 in_rst_n 0 -prove trigger 0 -verify -show-inputs
""")
    subprocess.run("yosys -q r.ys && yosys -q m.ys",shell=True,cwd=w,capture_output=True)
    r=subprocess.run("yosys -q -l log s.ys",shell=True,cwd=w,capture_output=True,text=True); log=open(w+'/log').read() if os.path.exists(w+'/log') else r.stderr
    if 'SUCCESS' in log: v=f'EQUIV<={DEPTH}'
    elif 'FAIL' in log or 'failed' in log.lower(): 
        import re; k=re.findall(r'Time\s+(\d+)',log); v='DIFF'
    else: v='ERROR '+(r.stderr+log)[-150:].replace('\n',' ')
    open(out,'a').write(f"{i} {v}\n"); print(i,v[:60],flush=True)
