# B11c progress 4 (corrected fix 1; env rebuilt from scratch)
Core @30fa157 + b8b,b9a,b9b,b9c,b11c(corrected). Verilator 5.020, gcc 13.2.0, Spike d56c7ec. Builds via wc_build_b9b.sh (MMU linked). Logs: docs/results/b11c_progress4_logs/.
Configs (FUSION,ISOL,BR): A(0,0,0) B/Bf(1,0,0) C(0,1,0) D/Df(1,1,0) X/Xf(1,1,1) Y/Yf(1,0,1) Z(0,1,1, ablation).

## 1. Directed suite (50 tests) + MPRV pair, RTL vs Spike final state + RTL UART self-check
| Config | Default suite | MPRV pair |
|---|---|---|
| A (0,0,0) | 49 PASS, 1 FAIL (t_nonleaf_adu_bits, Finding 1) | 2/2 |
| B (1,0,0) | 49 / 1 (same) [progress3] | 2/2 [progress3] |
| C (0,1,0) | 49 / 1 (same) | 2/2 |
| D (1,1,0) | 49 / 1 (same) [progress3] | 2/2 [progress3] |
| X (1,1,1) | 49 / 1 (same) [progress3] | 2/2 [progress3] |
| Y (1,0,1) | 49 / 1 (same): tests 1-13 from progress3 (not re-run), 14-50 run here (36 PASS + Finding 1) | 2/2 |
| Z (0,1,1) | 49 / 1 (same) | 2/2 |
Run here: A, C, Z fully; Y tests 14-50 + MPRV. B/D/X rows are carried from progress3, not re-run.

## 2. Core lockstep (harness/run_lockstep_pipeline.sh, 7 configs): 92/92 on every config
Sorted (order-insensitive) compare; paging off; MMU-linked builds; t_trap_during_muldiv_stall is standalone-only (skipped); standalone_checks.sh NOT run.

## 3. Stage suites vs Spike: smode 15/15, ifetch 9/9, dmem 16/16, sfence 12/12 on all 7 configs
ORDERED=1 on FUSION_EN=0 configs (A,C,Z), ORDERED=0 on fusion configs (D,X,Y,B) because the ordered compare is FUSION_EN=0 only. The 4 t_sfx_* sfence tests are self-checked (Spike flushes whole TLB).
Caveat: these tests do not contain fused pairs that fault, so they show no regression, not fusion+MMU coverage; that comes from t_fused_mmu/t_fused_mmu2.

## 4. Negative control: fix 1 reverted entirely (idiom-5 pc fix kept), config Y
t_fused_mmu FAIL and t_fused_mmu2 FAIL (x30=0, no UART output = no completion, not diagnosed further). Corrected core: both PASS.
The first-version fix control (t_fused_mmu2 fails) is from progress3, not re-run.

## NOT run
B11a lockstep and B11b randlock (any config, incl. fusion); fusion-aware per-commit compare; C/D label swap fix; standalone_checks.sh; mutants on the corrected core; first-version-fix control re-run. B11b full acceptance (seeds 101..105) still open from before.
## Status
Directed + core + stage evidence is clean on all 7 configs. B11c milestone is still OPEN until B11a/B11b on fusion configs and the per-commit/final-state criterion statement are done.

## Update (same session, later): label swap + B11a on fusion
- C/D label swap fixed in tb/lockstep/run_lockstep_mmu.sh and run_rand_mmu.sh: C_isol_only=(0,1,0), D_isol_scope_ablation=(0,1,1). The old b11a_results.md table had C and D swapped (all 3 rows were 49/0/1). Added configs X_fusion_isol_br (1,1,1), Y_fusion_br (1,0,1).
- Per-commit register compare is not sound on a fusing core: fused pair = one write, 2nd write lands after the 1st (register reorder). Tried dead-intermediate heuristics (stream adjacency, pc adjacency, multi-view): each left 6-35 false FAILs. 
- **Fusion criterion (decided): store, csr, trap streams strict and in order (checks precise faults, epc/cause/tval, on fused pairs) + final value of every register (lockstep.py reg_equiv) + final memory (run_rtl.sh).** Documented in lockstep.py.
- B11a on B_fusion_only (1,0,0) with this criterion: PASS=51 FAIL=0 XFAIL=1 (t_nonleaf_adu_bits). JSON: docs/results/b11a_fusion_B.json.

## B11a / B11b on fusion configs (final of this session)
Criterion: store/csr/trap strict + in order, final value per register (lockstep.py reg_equiv), final memory/UART via run_rtl.sh. Tapped sims built from the clean patched core (md5 of B sim 6ed613d1...).
| Config | B11a directed lockstep (52 tests) |
|---|---|
| B_fusion_only (1,0,0) | PASS 51, FAIL 0, XFAIL 1 (Finding 1) |
| D_proposed (1,1,0) | PASS 51, FAIL 0, XFAIL 1 |
| X_fusion_isol_br (1,1,1) | PASS 51, FAIL 0, XFAIL 1 |
| Y_fusion_br (1,0,1) | PASS 51, FAIL 0, XFAIL 1 |
JSON: docs/results/b11a_fusion_*.json. (b11a_fusion_B.json = B.)
B11b random lockstep (rand_prog.py now passes the fusion flag to LS.compare): SMOKE ONLY, not the acceptance run:
- seed 101, N=20: B, D, X, Y all 20/20 programs PASS, 0 DIV, 0 GENFAIL (B alone, then D+X+Y).
- seed 102, N=30: B, D, X, Y all 30/30 PASS.
- NOT run: seeds 103..105 and N=1000 (about 3 s per program per config: ~50 min per seed per config here; run `make randlock` on the VM with CONFIGS="B_fusion_only D_proposed X_fusion_isol_br Y_fusion_br").
What the compare does NOT prove on fusion: the order of register writes and the values of dead fused intermediates (AUIPC base, ADD address) are not checked per commit. Faults on fused pairs ARE checked strictly via the trap stream (epc/cause/tval) and the final registers/memory.
## Still NOT run
standalone_checks.sh; mutants on the corrected core; B11b full acceptance (all configs, seeds 101..105 x 1000); re-run of the first-version-fix control; FUSION_EN=1 with the demo (b10c) and the pre-B11c Bf/Df tables are superseded by progress3/4.
