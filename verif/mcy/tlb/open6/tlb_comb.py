import sqlite3,subprocess,os,shutil,sys,time
P='/home/claude/rv32_final/verif/mcy/tlb'
d=sqlite3.connect(P+'/database/db.sqlite3'); muts=dict(d.execute("select mutation_id,mutation from mutations"))
i=int(sys.argv[1]); w=f'/tmp/tc/{i}'; shutil.rmtree(w,ignore_errors=True); os.makedirs(w)
ys=lambda mut,nm,fn: f"read_rtlil {P}/database/design.il\n{mut}\nhierarchy -top sv32_tlb\nflatten\nopt_clean\nrename sv32_tlb {nm}\nwrite_rtlil {fn}\n"
open(w+'/r.ys','w').write(ys('','t_r','r.il')); open(w+'/m.ys','w').write(ys('mutate '+muts[i].split(' ',1)[1] if i else '','t_m','m.il'))
open(w+'/s.ys','w').write("read_rtlil r.il\nread_rtlil m.il\nmiter -equiv -flatten -make_outputs t_r t_m miter\nhierarchy -top miter\nasync2sync\nopt\nsat -seq 2 -prove trigger 0 -verify -timeout 400 -show-inputs -show-outputs\n")
subprocess.run("yosys -q r.ys && yosys -q m.ys",shell=True,cwd=w,capture_output=True)
t=time.time(); subprocess.run("yosys -q -l log s.ys",shell=True,cwd=w,capture_output=True,text=True)
l=open(w+'/log').read(); v='EQUIV(all states, 2 cycles)' if 'SUCCESS' in l else ('DIFF' if 'FAIL' in l else 'TIMEOUT/ERR')
print(i,v,f'{time.time()-t:.0f}s',flush=True)
