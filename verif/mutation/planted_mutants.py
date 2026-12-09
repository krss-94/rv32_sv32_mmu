#!/usr/bin/env python3
"""B12: 12 named hand-planted mutants, each ONE patch (the old text must occur exactly once), run through a layered quick suite.
Layers run cheapest-first; the first failing check KILLS the mutant and is recorded with the time to kill. A mutant that passes every layer SURVIVED.
  F  formal (yosys+sby/abc, needs `make flatten`-style regeneration, done per mutant)
  S  standalone Verilator sims of the MMU blocks vs the Python model / exhaustive tables (same benches as scripts/run_sim.sh, 1 seed each)
  C  core layer: the RTL self-check (UART PASS) builds of the B10b directed tests on a core sim built from the mutated MMU (needs sw/mmu built)
usage (from the repo root):
  python3 verif/mutation/planted_mutants.py list
  CORE=<patched never-built core> CC.. python3 verif/mutation/planted_mutants.py run [--only m01,m02] [--no-core] [--no-formal] [--core-tests N] [--csv docs/results/mutation_planted.csv]
  python3 verif/mutation/planted_mutants.py report            # writes docs/results/mutation_report.md from the CSV
Nothing here edits the repo's RTL: every mutant is built in WORK/<name>/ (copy of rtl, formal, tb, scripts)."""
import os, sys, re, glob, shutil, subprocess, time, csv, argparse

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
P, T, W, M, C = 'rtl/pkg/sv32_pkg.sv', 'rtl/mmu/sv32_tlb.sv', 'rtl/mmu/sv32_ptw.sv', 'rtl/mmu/sv32_mmu_top.sv', 'core:rtl/core_top_pipelined.sv'

# name, file, old, new, what it models
MUTANTS = [
 ('pm00_control_identity', P, "ACC_STORE: fault_cause = CAUSE_STORE_PF", "ACC_STORE: fault_cause = CAUSE_STORE_PF", 'CONTROL: identical text, must SURVIVE every layer (proves the checks themselves pass)'),
 ('pm01_skip_a_on_fetch', P, "& f[F_A] & ((acc != ACC_STORE)", "& (f[F_A] | (acc == ACC_FETCH)) & ((acc != ACC_STORE)", 'instruction fetch no longer faults on A=0 (Svade)'),
 ('pm02_skip_d_on_store', P, "((acc != ACC_STORE) | f[F_D])", "1'b1", 'store no longer faults on D=0 (Svade)'),
 ('pm03_ignore_sum', P, "((acc != ACC_FETCH) && sum)", "(acc != ACC_FETCH)", 'S-mode load/store to a U page ignores sstatus.SUM'),
 ('pm04_ignore_mxr', P, "f[F_R] | (mxr & f[F_X])", "f[F_R]", 'sstatus.MXR ignored (X-only page not readable)'),
 ('pm05_no_superpage_align_check', W, "r_fault <= misal || !perm_okay", "r_fault <= !perm_okay", 'misaligned 4 MiB superpage leaf accepted'),
 ('pm06_sfence_ignores_asid', T, "as_m = !e_g[i] && (e_asid[i] == sf_asid);", "as_m = !e_g[i] && (e_asid[i] == 9'd0);",
  'ASID-qualified sfence ignores its rs2 ASID and always uses ASID 0 (under-flush; the over-flush variant is architecturally invisible = equivalent)'),
 ('pm07_asid_top_bit_dropped', T, "(e_g[i] || (e_asid[i] == lk_asid))", "(e_g[i] || (e_asid[i][7:0] == lk_asid[7:0]))", 'TLB lookup compares only ASID[7:0]'),
 ('pm08_global_bit_ignored', T, "(e_g[i] || (e_asid[i] == lk_asid))", "(e_asid[i] == lk_asid)", 'global entries no longer match across ASIDs'),
 ('pm09_ptw_fills_on_fault', M, "wire d_fill_go = ptw_resp_valid &&  owner_d && !ptw_resp_fault && !d_discard;", "wire d_fill_go = ptw_resp_valid &&  owner_d && !d_discard;", 'D-side walk that faulted still fills the TLB'),
 ('pm10_store_fault_cause', P, "ACC_STORE: fault_cause = CAUSE_STORE_PF", "ACC_STORE: fault_cause = CAUSE_LOAD_PF", 'store page fault reports cause 13 instead of 15'),
 ('pm11_stale_satp_walk_not_killed', M, "wire sf_any    = sf_v | walk_kill;", "wire sf_any    = sf_v;", 'a satp write does not invalidate an in-flight walk (the B9c bug)'),
 ('pm12_mprv_ignored_for_loads', C, "csr_mstatus[17] ? csr_mstatus[12:11] : csr_priv", "(csr_mstatus[17] && mem_mem_write) ? csr_mstatus[12:11] : csr_priv", 'MPRV only applies to stores'),
]


SCALE = float(os.environ.get('B12_TIMEOUT_SCALE', '1'))   # raise on a busy machine; timeouts are never counted as kills
def sh(cmd, cwd, timeout, env=None):
    try:
        r = subprocess.run(cmd, shell=True, cwd=cwd, capture_output=True, timeout=timeout * SCALE,
                           env={**os.environ, 'BMC_TIMEOUT': str(int(100 * SCALE)), **(env or {})})
        return r.returncode, (r.stdout + r.stderr).decode(errors='replace')
    except subprocess.TimeoutExpired:
        return 124, 'TIMEOUT'


def vbuild(d, name, top, srcs, extra=''):
    b = f'{d}/build/{name}'; os.makedirs(b, exist_ok=True)
    rc, out = sh(f'verilator --binary --timing -Wno-fatal --top-module {top} {extra} {srcs}', b, 240)
    return b, rc, out


def layers(d, args):
    """yield (layer, check, fn) with fn() -> (ok, detail); formal first where it is nearly free, then sims, then the core."""
    R = d
    pkg, perm, tlb, ptw, arb, top = (f'{R}/rtl/pkg/sv32_pkg.sv', f'{R}/rtl/mmu/sv32_perm.sv', f'{R}/rtl/mmu/sv32_tlb.sv', f'{R}/rtl/mmu/sv32_ptw.sv',
                                     f'{R}/rtl/mmu/sv32_ptw_arb.sv', f'{R}/rtl/mmu/sv32_mmu_top.sv')
    mmu = f'{pkg} {perm} {tlb} {ptw} {arb} {top}'
    flat = f'cd {R} && python3 scripts/flatten_pkg.py rtl/pkg/sv32_pkg.sv formal/gen rtl/mmu/sv32_perm.sv rtl/mmu/sv32_ptw.sv rtl/mmu/sv32_mmu_top.sv'
    state = {'flat': False}

    def formal(cmd, tmo):
        def f():
            if not state['flat']: sh(flat, R, 60); state['flat'] = True
            rc, out = sh(cmd, f'{R}/formal', tmo)
            last = out.strip().splitlines()[-1] if out.strip() else ''
            if 'run_abc' in cmd:
                if 'MODEL_ERROR' in out or rc == 124: return None, 'ERROR ' + last[:90]   # None = no verdict (invalid mutant or tool problem)
                if 'asserted in frame' in out: ok = False
                elif 'No output asserted' in out: ok = True
                else: return None, 'INCONCLUSIVE (no BMC result, timeout?) ' + last[:70]
            else:
                if rc not in (0, 2): return None, f'ERROR rc={rc} ' + last[:80]           # sby: 0 pass, 2 fail, anything else is not a kill
                ok = rc == 0
            return ok, last[:100]
        return f

    def mk(name, top_, srcs, extra, pre, token, tmo=120):
        def f():
            b, rc, out = vbuild(R, name, top_, srcs, extra)
            if rc != 0 or not os.path.exists(f'{b}/obj_dir/V{top_}'): return False, 'BUILD_FAIL ' + out[-100:].replace('\n', ' ')
            if pre: sh(pre.replace('{b}', b), R, 60)
            rc, out = sh(f'./obj_dir/V{top_}', b, tmo)
            if rc == 124: return None, 'INCONCLUSIVE sim timeout'
            line = [l for l in out.splitlines() if token in l]
            ok = bool(line) and 'FAIL' not in line[-1].upper().replace('FAILS=0', '').replace('FAIL=0', '') and rc == 0
            return ok, (line[-1] if line else out[-100:].replace('\n', ' '))[:100]
        return f

    yield 'F', 'perm_bmc', formal('sby -f perm.sby bmc', 60)
    yield 'F', 'perm_prove', formal('sby -f perm.sby prove', 90)
    yield 'F', 'ptw_bmc24', formal('./run_abc.sh ptw.sby bmc 24', 100)
    yield 'S', 'perm_exhaustive', mk('perm', 'tb_perm', f'{pkg} {perm} {R}/tb/perm/tb_perm.sv', '',
                                     f'python3 {R}/tb/perm/gen_perm_expected.py {{b}}/perm_expected.mem', 'PERM_EXHAUSTIVE')
    yield 'S', 'tlb_directed', mk('tlb_dir', 'tb_tlb', f'{tlb} {R}/tb/tlb/tb_tlb.sv', '', '', 'TLB_DIRECTED')
    yield 'S', 'ptw_vs_model_s1_l1', mk('ptw_11', 'tb_ptw', f'{pkg} {perm} {ptw} {R}/tb/ptw/tb_ptw.sv', '-GLATMAX=1',
                                       f'python3 {R}/tb/ptw/gen_ptw_vectors.py 1 4000 {{b}}', 'PTW_VECTORS')
    yield 'S', 'tlb_replay_n4_s11', mk('tlb_411', 'tb_tlb_replay', f'{tlb} {R}/tb/tlb/tb_tlb_replay.sv', '-GN=4',
                                       f'python3 {R}/tb/tlb/gen_vectors.py 11 12000 4 {{b}}/vec.txt', 'TLB_REPLAY')
    yield 'F', 'tlb_g0_bmc20', formal('./run_abc.sh tlb.sby g0_bmc 20', 100)
    yield 'F', 'tlb_g1_bmc20', formal('./run_abc.sh tlb.sby g1_bmc 20', 100)
    yield 'F', 'tlb_inv_bmc20', formal('./run_abc.sh tlb.sby inv_bmc 20', 100)
    for cfg in ("0 3 40 0", "0 3 100000 15", "1 3 40 20"):
        a, l, sf, k = cfg.split()
        yield 'S', f'mmu_top_a{a}l{l}sf{sf}k{k}_s1', mk(f'mmu_{a}{l}{sf}k{k}', 'tb_mmu_top', f'{mmu} {R}/tb/mmu/tb_mmu_top.sv',
                                                      f'-GARB_MODE={a} -GLATMAX={l} -GSFENCE_EVERY={sf} -GKILL_EVERY={k}',
                                                      f'python3 {R}/tb/mmu/gen_mmu_vectors.py 1 3000 {{b}}', 'MMU_TOP')
    yield 'S', 'mmu_d4_directed', mk('mmu_d4', 'tb_mmu_d4', f'{mmu} {R}/tb/mmu/tb_mmu_d4.sv', '', '', 'D4')
    yield 'F', 'mmu_top_dp30', formal('./run_abc.sh mmu_top.sby dp 30', 150)


def core_layer(name, d, mutfile_is_core, core_src, args):
    """Build a FUSION_EN=0 core sim (ISOL=1, BR=1) from the mutated MMU (+ mutated core file for core: mutants) and run the UART self-check builds."""
    c = f'{d}/c'
    shutil.rmtree(c, ignore_errors=True); shutil.copytree(core_src, c, ignore=shutil.ignore_patterns('sim_*', 'obj_*', '*.o'))
    shutil.rmtree(f'{c}/sim/obj_dir', ignore_errors=True)
    if mutfile_is_core:
        shutil.copy(f'{d}/core_file.sv', f'{c}/rtl/core_top_pipelined.sv')
    rc, out = sh(f'VEXTRA= REPO={d} bash {REPO}/rtl/core_patches/b9b/scripts/wc_build_b9b.sh {c} 0 1 1 mutsim', REPO, 280)
    sim = f'{c}/mutsim'
    if rc != 0 or not os.path.exists(sim): return [('C', 'core_build', False, 'BUILD_FAIL ' + out[-100:].replace('\n', ' '))]
    sw = f'{REPO}/sw/mmu'
    skip = re.compile(r't_global_pages|t_sfence_va_asid|t_mprv_.*|t_nonleaf_adu_bits')
    pri = re.compile(r'perm|sum|mxr|asid|global|super|ad_|fault|sfence|mprv')
    names = sorted(os.path.basename(p)[:-4] for p in glob.glob(f'{sw}/build/uart/t_*.bin'))
    names = [n for n in names if not skip.fullmatch(n)]
    names.sort(key=lambda n: (0 if pri.search(n) else 1, n))
    tests = [('build_ss', 't_mprv_loadstore'), ('build_ss', 't_mprv_perms')] + [('build', n) for n in names[:args.core_tests]]
    res = []
    for b, t in tests:
        try:
            r = subprocess.run([sim, f'{sw}/{b}/uart/{t}.bin', '2000000'], capture_output=True, timeout=120)
            s = ''.join(re.findall(r'UART: (.)', r.stderr.decode(errors='replace').replace('\n', '')))
            ok = s.startswith('PASS ' + t)
        except subprocess.TimeoutExpired:
            res.append(('C', f'core:{t}', False, 'BUILD_FAIL core test timeout (inconclusive)')); break
        res.append(('C', f'core:{t}', ok, ''))
        if not ok: break
    return res


def run_one(m, args):
    name, f, old, new, why = m
    d = os.path.join(args.work, name); shutil.rmtree(d, ignore_errors=True); os.makedirs(d)
    for sub in ('rtl', 'formal', 'tb', 'scripts', 'model'):
        shutil.copytree(f'{REPO}/{sub}', f'{d}/{sub}', ignore=shutil.ignore_patterns('gen', 'build', '__pycache__', 'core_patches'))
    core = f.startswith('core:')
    src = f'{args.core}/{f[5:]}' if core else f'{d}/{f}'
    if core and args.no_core:
        return dict(name=name, result='SKIPPED', killed_by='', layer='', seconds=0, checks_run=0, why=why, detail='core mutant, --no-core given: no layer can see it')
    text = open(src).read()
    if text.count(old) != 1:
        return dict(name=name, result='NOT_APPLIED', killed_by='', layer='', seconds=0, checks_run=0, why=why, detail=f'old text occurs {text.count(old)}x')
    t0 = time.time(); ran = 0
    if core: open(f'{d}/core_file.sv', 'w').write(text.replace(old, new))
    else: open(src, 'w').write(text.replace(old, new))
    verdict = None
    if not core:
        for layer, check, fn in layers(d, args):
            if layer == 'F' and args.no_formal: continue
            ran += 1
            ok, detail = fn()
            if ok is None or (ok is False and detail.startswith('BUILD_FAIL')):
                return dict(name=name, result='INVALID', killed_by=check, layer=layer, seconds=round(time.time() - t0, 1), checks_run=ran, why=why, detail=detail)
            if ok is False:
                verdict = (layer, check, detail); break
    if verdict is None and not args.no_core:
        for layer, check, ok, detail in core_layer(name, d, core, args.core, args):
            ran += 1
            if not ok and detail.startswith('BUILD_FAIL'):
                return dict(name=name, result='INVALID', killed_by=check, layer=layer, seconds=round(time.time() - t0, 1), checks_run=ran, why=why, detail=detail)
            if not ok: verdict = (layer, check, detail); break
    sec = round(time.time() - t0, 1)
    if verdict: return dict(name=name, result='KILLED', killed_by=verdict[1], layer=verdict[0], seconds=sec, checks_run=ran, why=why, detail=verdict[2])
    return dict(name=name, result='SURVIVED', killed_by='', layer='', seconds=sec, checks_run=ran, why=why, detail='passed every enabled layer')


def main():
    ap = argparse.ArgumentParser(); ap.add_argument('cmd', choices=('list', 'run', 'report'))
    ap.add_argument('--only', default=''); ap.add_argument('--work', default='/tmp/b12_planted')
    ap.add_argument('--core', default=os.environ.get('CORE', '')); ap.add_argument('--core-tests', type=int, default=10)
    ap.add_argument('--no-core', action='store_true'); ap.add_argument('--no-formal', action='store_true')
    ap.add_argument('--csv', default=f'{REPO}/docs/results/mutation_planted.csv')
    a = ap.parse_args()
    if a.cmd == 'list':
        for m in MUTANTS: print(m[0], '|', m[4])
        return
    if a.cmd == 'report':
        allrows = list(csv.DictReader(open(a.csv)))
        ctl = [r for r in allrows if r['name'].startswith('pm00')]
        rows = [r for r in allrows if not r['name'].startswith('pm00')] ; k = [r for r in rows if r['result'] == 'KILLED']; s = [r for r in rows if r['result'] == 'SURVIVED']
        cline = ('CONTROL pm00: ' + ctl[0]['result'] + (' (OK: every check passes the unmutated design)' if ctl[0]['result'] == 'SURVIVED' else ' (BAD: a check fails the UNMUTATED design, so every KILLED below is untrusted)')) if ctl else 'CONTROL pm00: NOT RUN (kill counts are not validated)'
        out = ['# B12 planted-mutant report (generated by planted_mutants.py report from ' + os.path.relpath(a.csv, REPO) + ')', '',
               f'planted: {len(rows)}, killed: {len(k)}, survived: {len(s)}, other (NOT_APPLIED/INVALID/SKIPPED): {len(rows) - len(k) - len(s)}', '', cline, '',
               '| mutant | result | first killing check | layer | s to kill | checks run | models |', '|---|---|---|---|---|---|---|']
        for r in rows: out.append(f"| {r['name']} | {r['result']} | {r['killed_by'] or '-'} | {r['layer'] or '-'} | {r['seconds']} | {r['checks_run']} | {r['why']} |")
        open(f'{REPO}/docs/results/mutation_report.md', 'w').write('\n'.join(out) + '\n'); print('\n'.join(out)); return
    if not a.no_core and not a.core: sys.exit('need CORE=<patched core> (or --no-core)')
    names = set(a.only.split(',')) - {''}
    rows = []
    if os.path.exists(a.csv): rows = list(csv.DictReader(open(a.csv)))
    done = {r['name']: r for r in rows}
    for m in MUTANTS:
        if names and m[0] not in names: continue
        r = run_one(m, a); done[m[0]] = {k: str(v) for k, v in r.items()}
        print(r['name'], r['result'], r['killed_by'], f"{r['seconds']}s", flush=True)
        cols = ['name', 'result', 'killed_by', 'layer', 'seconds', 'checks_run', 'why', 'detail']
        with open(a.csv, 'w', newline='') as fh:
            w = csv.DictWriter(fh, cols); w.writeheader()
            for mm in MUTANTS:
                if mm[0] in done: w.writerow({c: done[mm[0]].get(c, '') for c in cols})


if __name__ == '__main__':
    main()
