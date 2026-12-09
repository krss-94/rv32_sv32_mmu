#!/usr/bin/env python3
"""B10b RTL mutants + negative control, run against the directed suite.
Needs: sw/mmu built and run_all.sh already run (its Spike .snorm files are the golden final states).
env: REPO=<rv32_sv32_mmu root> CORE=<core @30fa157, patched b8b..b9c, never built> WORK=<scratch dir>
usage: rtl_mutants_b10b.py mut            build 15 mutants, run until first kill
       rtl_mutants_b10b.py full <sim>     run every test on <sim> (base sanity or no-MMU control)"""
import sys,glob,os,subprocess,re,shutil
from concurrent.futures import ThreadPoolExecutor
REPO=os.path.abspath(os.environ['REPO']); CORE=os.path.abspath(os.environ['CORE']); WORK=os.path.abspath(os.environ.get('WORK','/tmp/b10b_mut'))
R=REPO+'/sw/mmu'; H=CORE+'/harness/spike_normalize.py'
tests=[('build',os.path.basename(p)[:-4]) for p in sorted(glob.glob(R+'/build/t_*.elf'))]
tests=[x for x in tests if not re.fullmatch(r't_global_pages|t_sfence_va_asid|t_mprv_.*|t_nonleaf_adu_bits',x[1])]+[('build_ss','t_mprv_loadstore'),('build_ss','t_mprv_perms')]
def run(sim,b,t,uart):
  try:
    if uart:
      r=subprocess.run([sim,f'{R}/{b}/uart/{t}.bin','2000000'],capture_output=True,timeout=100)
      s=''.join(re.findall(r'UART: (.)',r.stderr.decode(errors='replace').replace('\n','')))
      return s.startswith('PASS '+t)
    r=subprocess.run([sim,f'{R}/{b}/{t}.bin','2000000'],capture_output=True,timeout=100,env={**os.environ,'TB_TRACE':'1'})
    n=subprocess.run(['python3',H,'/dev/stdin'],input=r.stdout,capture_output=True).stdout.decode()
    g=open(f'{R}/{b}/run/{t}.snorm').read()
    return sorted(n.splitlines())==sorted(g.splitlines())
  except subprocess.TimeoutExpired: return False
def go(name,sim,full):
  kill=[]
  for uart in (False,True):
    for b,t in tests:
      if not run(sim,b,t,uart):
        kill.append(t+('(uart)' if uart else ''))
        if not full: return print(name,'KILLED by',kill[0],flush=True)
    if full: print(name,'uart' if uart else 'state','fail',len(kill) if not uart else sum('(uart)' in k for k in kill),'of',len(tests),flush=True)
  if full:
    st={k for k in kill if '(' not in k}; print('passed-state:',[t for _,t in tests if t not in st]); print('passed-both:',[t for _,t in tests if t not in st and t+'(uart)' not in kill])
  else: print(name,'SURVIVED',flush=True)
P='rtl/pkg/sv32_pkg.sv'; T='rtl/mmu/sv32_tlb.sv'; W='rtl/mmu/sv32_ptw.sv'; M='rtl/mmu/sv32_mmu_top.sv'; C='core:rtl/core_top_pipelined.sv'
muts={
 'm01_sum_ignored':(P,"(acc != ACC_FETCH) && sum","(acc != ACC_FETCH)"),
 'm02_mxr_ignored':(P,"f[F_R] | (mxr & f[F_X])","f[F_R]"),
 'm03_u_page_open':(P,"else       u_ok = f[F_U];","else       u_ok = 1'b1;"),
 'm04_a_ignored':(P,"& f[F_A] & ((acc","& ((acc"),
 'm05_d_ignored':(P,"((acc != ACC_STORE) | f[F_D])","1'b1"),
 'm06_misaligned_super_ok':(W,"r_fault <= misal || !perm_okay","r_fault <= !perm_okay"),
 'm07_reserved_wnr_ok':(W,"!pte_v || pte_rsv","!pte_v"),
 'm08_asid_ignored':(T,"(e_g[i] || (e_asid[i] == lk_asid))","1'b1"),
 'm09_global_ignored':(T,"(e_g[i] || (e_asid[i] == lk_asid))","(e_asid[i] == lk_asid)"),
 'm10_sfence_noop':(T,"if (sf_kill[i]) e_v[i] <= 1'b0","if (1'b0) e_v[i] <= 1'b0"),
 'm11_sfence_asid_kills_global':(T,"as_m = !e_g[i] && (e_asid[i] == sf_asid)","as_m = (e_g[i] || e_asid[i] == sf_asid)"),
 'm12_d4_inv_off':(M,"assign d_inv       = d_adf_hit && !d_issued && !d_stale;","assign d_inv       = 1'b0;"),
 'm13_store_cause_as_load':(P,"ACC_STORE: fault_cause = CAUSE_STORE_PF","ACC_STORE: fault_cause = CAUSE_LOAD_PF"),
 'm14_mprv_ignored':(C,"csr_mstatus[17] ? csr_mstatus[12:11] : csr_priv","csr_priv"),
 'm15_replace_stuck':(T,"rr_ptr <= rr_ptr + IDXW'(1)","rr_ptr <= rr_ptr"),
}
def build(n):
  f,a,b=muts[n]; d=WORK+'/'+n; shutil.rmtree(d,ignore_errors=True); os.makedirs(d)
  shutil.copytree(REPO+'/rtl',d+'/repo/rtl'); shutil.copytree(CORE,d+'/c')
  p=d+'/c/'+f[5:] if f.startswith('core:') else d+'/repo/'+f
  s=open(p).read()
  if a not in s: print(n,'NOT_APPLIED'); return None
  open(p,'w').write(s.replace(a,b))
  r=subprocess.run(f'VEXTRA= REPO={d}/repo bash {REPO}/rtl/core_patches/b9b/scripts/wc_build_b9b.sh {d}/c 0 1 1 mutsim',shell=True,capture_output=True)
  if r.returncode: print(n,'BUILD_FAIL'); return None
  return (n,d+'/c/mutsim')
if sys.argv[1]=='full': go('full',os.path.abspath(sys.argv[2]),True)
else:
  with ThreadPoolExecutor(2) as ex:
    sims=[x for x in ex.map(build,muts) if x]
    list(ex.map(lambda x:go(x[0],x[1],False),sims))
  print('built',len(sims),'of',len(muts))
