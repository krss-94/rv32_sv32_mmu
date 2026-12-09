import subprocess,sys,re
res={}
for i in (2,54,128,148):
    w=f'/tmp/cx/{i}'
    open(w+'/o.ys','w').write(f"""read_rtlil r.il
read_rtlil m.il
read_verilog -sv /tmp/cx/obs.v
hierarchy -top obs
flatten
async2sync
opt_clean
sat -seq 40 -set-init-zero -set-at 1 rst_n 0 -prove obs_diff 0 -verify -show-inputs -show-outputs
""")
    r=subprocess.run("yosys -q -l olog o.ys",shell=True,cwd=w,capture_output=True,text=True)
    log=open(w+'/olog').read()
    v='EQUIV<=40' if 'SUCCESS' in log else ('OBS-DIFF' if 'FAIL' in log else 'ERROR '+log[-200:])
    print(i,v,flush=True)
