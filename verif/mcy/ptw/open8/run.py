import sqlite3,subprocess,os,shutil,sys,re
P='/home/claude/rv32_final/verif/mcy/ptw'
d=sqlite3.connect(P+'/database/db.sqlite3'); muts=dict(d.execute("select mutation_id,mutation from mutations"))
for i in (2,9,14,23,54,128,134,148):
    w=f'/tmp/cx/{i}'; shutil.rmtree(w,ignore_errors=True); os.makedirs(w)
    ys=lambda mut,nm,fn: f"read_rtlil {P}/database/design.il\n{mut}\nhierarchy -top sv32_ptw\nflatten\nopt_clean\ndelete sv32_perm\nrename sv32_ptw {nm}\nwrite_rtlil {fn}\n"
    open(w+'/r.ys','w').write(ys('','ptw_r','r.il')); open(w+'/m.ys','w').write(ys('mutate '+muts[i].split(' ',1)[1],'ptw_m','m.il'))
    open(w+'/s.ys','w').write("read_rtlil r.il\nread_rtlil m.il\nmiter -equiv -flatten -make_outputs ptw_r ptw_m miter\nhierarchy -top miter\nasync2sync\nsat -seq 20 -set-init-zero -set-at 1 in_rst_n 0 -prove trigger 0 -verify -show-inputs -show-outputs\n")
    subprocess.run("yosys -q r.ys && yosys -q m.ys",shell=True,cwd=w,capture_output=True)
    r=subprocess.run("yosys -q -l log s.ys",shell=True,cwd=w,capture_output=True,text=True)
    print(i,'log bytes',os.path.getsize(w+'/log') if os.path.exists(w+'/log') else 'none')
