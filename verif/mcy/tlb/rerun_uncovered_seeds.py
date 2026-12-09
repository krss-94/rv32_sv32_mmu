import sqlite3,subprocess,os,shutil,sys
REPO='/home/claude/repo/rv32_sv32_mmu'; P=os.getcwd()
d=sqlite3.connect('database/db.sqlite3')
ids=[r[0] for r in d.execute("select m.mutation_id from mutations m join tags t on t.mutation_id=m.mutation_id where t.tag='UNCOVERED' and m.mutation_id>1 order by 1")]
muts=dict(d.execute("select mutation_id,mutation from mutations"))
seeds=[12,13,14,15,16,17]
for i in ids:
    w=f'/tmp/tm/{i}'; shutil.rmtree(w,ignore_errors=True); os.makedirs(w)
    open(f'{w}/input.txt','w').write(f"{i} {muts[i]}\n")
    env={**os.environ,'SCRIPTS':'/usr/local/share/mcy/scripts'}
    r=subprocess.run(f"bash $SCRIPTS/create_mutated.sh -d {P}/database/design.il && sed -i 's/^module sv32_tlb(/module sv32_tlb #(parameter ENTRIES = 4) (/' mutated.v && verilator --binary --timing -Wno-fatal --top-module tb_tlb_replay -GN=4 mutated.v {REPO}/tb/tlb/tb_tlb_replay.sv >b.log 2>&1",shell=True,cwd=w,env=env,capture_output=True)
    if r.returncode: print(i,'BUILD_ERR'); continue
    res=[]
    for s in seeds:
        subprocess.run(f"python3 {REPO}/tb/tlb/gen_vectors.py {s} 12000 4 vec.txt",shell=True,cwd=w,capture_output=True)
        o=subprocess.run("./obj_dir/Vtb_tlb_replay | grep TLB_REPLAY",shell=True,cwd=w,capture_output=True,text=True).stdout
        res.append('F' if 'FAIL' in o else 'p')
    print(i,''.join(res),flush=True)
