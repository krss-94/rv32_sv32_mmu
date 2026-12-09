import sqlite3,subprocess,os,shutil,sys,time
P='/home/claude/rv32_final/verif/mcy/tlb'
d=sqlite3.connect(P+'/database/db.sqlite3'); muts=dict(d.execute("select mutation_id,mutation from mutations"))
i=int(sys.argv[1]); w=f'/tmp/tc/{i}'; shutil.rmtree(w,ignore_errors=True); os.makedirs(w)
ys=lambda mut,nm,fn: f"read_rtlil {P}/database/design.il\n{mut}\nhierarchy -top sv32_tlb\nflatten\nopt_clean\nrename sv32_tlb {nm}\nwrite_rtlil {fn}\n"
open(w+'/r.ys','w').write(ys('','t_r','r.il')); open(w+'/m.ys','w').write(ys('mutate '+muts[i].split(' ',1)[1] if i else '','t_m','m.il'))
open(w+'/s.ys','w').write("read_rtlil r.il\nread_rtlil m.il\nproc\nequiv_make t_r t_m eq\nhierarchy -top eq\nasync2sync\nequiv_simple -seq 3\nequiv_induct -seq 3\nequiv_status\n")
subprocess.run("yosys -q r.ys && yosys -q m.ys",shell=True,cwd=w,capture_output=True)
t=time.time(); subprocess.run("yosys -q -l log s.ys",shell=True,cwd=w,capture_output=True,text=True)
l=open(w+'/log').read(); import re; st=[x for x in l.splitlines() if 'Found a total of' in x or 'Unproven' in x or 'unproven' in x]; v=(' | '.join(st)[:200])+' ' if st else ''; v+=('EQUIV-PROVEN' if ('Equivalence successfully proven' in l) else 'NOT-PROVEN')
print(i,v,f'{time.time()-t:.0f}s',flush=True)
