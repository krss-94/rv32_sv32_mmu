import re
import os
P=os.path.expanduser('~/asic/src/OpenROAD-flow-scripts/flow/platforms/')
def widths(lef):
    w={}; l=None
    for ln in open(lef):
        t=ln.split()
        if len(t)>=2 and t[0]=='LAYER': l=t[1]
        elif len(t)==3 and t[0]=='WIDTH' and t[2]==';' and l and l not in w: w[l]=float(t[1])
    return w
def lengths(log):
    d={}
    for ln in open(log):
        m=re.match(r'Total wire length on LAYER (\S+) = (\d+) um',ln)
        if m: d[m.group(1)]=int(m.group(2))
    return d
L='run/logs/%s/rv32_sv32_asic/%s/5_2_route.log'
for name,lef,var in [('nangate45',P+'nangate45/lef/NangateOpenCellLibrary.tech.lef','p2'),('gt2n',P+'gt2n/lef/gt2_tech.lef','p600')]:
    w=widths(lef); ln=lengths(L%(name,var)); tot=0
    print('##',name,var)
    for k,v in ln.items():
        if v: a=v*w.get(k,float('nan')); tot+=a; print(k,v,'um x',w.get(k),'=',round(a,1))
    print('TOTAL um^2',round(tot,1))
