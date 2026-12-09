import sqlite3,subprocess,os,shutil,sys,time
REPO='/home/claude/rv32_final'; P=REPO+'/verif/mcy/ptw'
d=sqlite3.connect(P+'/database/db.sqlite3'); muts=dict(d.execute("select mutation_id,mutation from mutations"))
i=int(sys.argv[1]); w=f'/tmp/mf/{i}'
shutil.rmtree(w,ignore_errors=True); os.makedirs(w); shutil.copytree(REPO+'/formal',w+'/formal',ignore=shutil.ignore_patterns('*_bmc*','*dp*','*rr*','*.log')); shutil.copytree(REPO+'/rtl',w+'/rtl')
if i:
    open(f'{w}/input.txt','w').write(f"{i} {muts[i]}\n")
    env={**os.environ,'SCRIPTS':'/usr/local/share/mcy/scripts'}
    subprocess.run(f"bash $SCRIPTS/create_mutated.sh -d {P}/database/design.il && sed -i 's/^module sv32_ptw(/module sv32_ptw #(parameter PA_W = 32) (/' mutated.v && cp mutated.v formal/gen/sv32_ptw.sv && echo '//' > formal/gen/sv32_perm.sv",shell=True,cwd=w,env=env,capture_output=True)
t=time.time()
o=subprocess.run("BMC_TIMEOUT=300 ./run_abc.sh mmu_top.sby dp 30",shell=True,cwd=w+'/formal',capture_output=True,text=True).stdout.strip().splitlines()
print(i,f'{time.time()-t:.0f}s',o[-1][:200] if o else 'NO_OUTPUT',flush=True)
