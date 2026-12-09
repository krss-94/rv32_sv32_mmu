import sqlite3,subprocess,os,shutil,sys,time
P='/home/claude/rv32_final/verif/mcy/tlb'; R='/home/claude/rv32_final/formal'
d=sqlite3.connect(P+'/database/db.sqlite3'); muts=dict(d.execute("select mutation_id,mutation from mutations"))
i=int(sys.argv[1]); D=sys.argv[2] if len(sys.argv)>2 else '24'
w=f'/tmp/ta/{i}'; shutil.rmtree(w,ignore_errors=True); os.makedirs(w)
ys=lambda mut,nm,fn: f"read_rtlil {P}/database/design.il\n{mut}\nhierarchy -top sv32_tlb\nflatten\nopt_clean\nrename sv32_tlb {nm}\nwrite_rtlil {fn}\n"
open(w+'/r.ys','w').write(ys('','t_r','r.il')); open(w+'/m.ys','w').write(ys('mutate '+muts[i].split(' ',1)[1] if i>1 else '','t_m','m.il'))
subprocess.run("yosys -q r.ys && yosys -q m.ys",shell=True,cwd=w,capture_output=True)
open(w+'/e.sby','w').write("""[tasks]
bmc

[options]
mode bmc
depth 40

[engines]
abc bmc3

[script]
read_rtlil r.il
read_rtlil m.il
miter -equiv -flatten -make_assert t_r t_m miter
hierarchy -top miter
proc
async2sync
dffunmap
setundef -zero -undriven -init
opt -fast

[files]
r.il
m.il
""")
shutil.copy(R+'/run_abc.sh',w+'/run_abc.sh')
t=time.time(); o=subprocess.run(f"BMC_TIMEOUT=200 bash run_abc.sh e.sby bmc {D}",shell=True,cwd=w,capture_output=True,text=True).stdout.strip().splitlines()
print(i,f'{time.time()-t:.0f}s',(o[-1] if o else 'NO_OUTPUT')[:230],flush=True)
