import subprocess,os
P='/home/claude/rv32_final/verif/mcy/ptw'
w='/tmp/cx/ctl'; os.makedirs(w,exist_ok=True)
ys=lambda nm,fn: f"read_rtlil {P}/database/design.il\nhierarchy -top sv32_ptw\nflatten\nopt_clean\ndelete sv32_perm\nrename sv32_ptw {nm}\nwrite_rtlil {fn}\n"
open(w+'/r.ys','w').write(ys('ptw_r','r.il')); open(w+'/m.ys','w').write(ys('ptw_m','m.il'))
subprocess.run("yosys -q r.ys && yosys -q m.ys",shell=True,cwd=w)
open(w+'/o.ys','w').write(open('/tmp/cx/2/o.ys').read())
subprocess.run("yosys -q -l olog o.ys",shell=True,cwd=w)
l=open(w+'/olog').read(); print('CONTROL','EQUIV<=40' if 'SUCCESS' in l else 'FAIL')
