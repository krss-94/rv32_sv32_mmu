import re,sys
i=sys.argv[1]; steps={}; f=False
for l in open(f'/tmp/cx/{i}/o2log'):
    if 'Time Signal Name' in l: f=True; continue
    m=re.match(r'\s+(\d+)\s+\\(\S+)\s+(\d+)\s+([0-9a-f]+)',l)
    if f and m: steps.setdefault(int(m[1]),{})[m[2]]=m[4]
for t in sorted(steps):
    s=steps[t]
    if s['obs_diff']=='1': print(i,'t',t,{k:s[k] for k in ('o_gv','o_gf','o_gfl','o_mfl','o_gs','o_ms','o_gp','o_mp','req_acc')})
