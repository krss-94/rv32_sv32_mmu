# B11a results: per-commit lockstep with paging (DONE)
Setup: core @30fa157 + b8b..b9c, tap added to a work copy of the testbench (tb/lockstep/add_tap.py), Verilator 5.020, Spike d56c7ec, gcc 13.2. No RTL change.
Check: `CORE=.. SPIKE=.. CC=.. OBJCOPY=.. OBJDUMP=.. make lockstep` (about 5 min on 2 cores). JSON: $WORK/lockstep_summary.json, copy in docs/results/b11a_lockstep.json.

## Compared
Four ordered streams, each event tagged with PC: register writes, stores, CSR-instruction writes plus mret/sret mstatus, trap entries (epc, cause, tval).
NOT compared: ordering between streams; M-mode mret/sret priv value except through mstatus; cycle timing.
Waived (counted in the summary): writes to mscratch 0x340 (not implemented, Finding 2); mstatush 0x310 (Spike-only log entry).

## Results
| config | PASS | FAIL | XFAIL | events |
|---|---|---|---|---|
| A_baseline | 49 | 0 | 1 | 1508249 |
| C_isol_only | 49 | 0 | 1 | 1508249 |
| D_isol_scope_ablation | 49 | 0 | 1 | 1508249 |
XFAIL = t_nonleaf_adu_bits (Finding 1). First divergence: missing load page fault at pc 0x80001160.
FUSION_EN=1 configs are rejected by the script (B11c).
Test set: sw/mmu/tests minus superseded t_global_pages, t_sfence_va_asid; the MPRV pair uses build_ss.

## Negative controls (run before the t_asid_isolation fix)
- no-MMU core: 47 FAIL, 2 PASS, 1 XFAIL.
- B10b mutants m01-m08, m10, m13, m14 on their killer test: all diverge, with first-divergence report.
- m09, m11, m12: whole suite PASSES in lockstep. Their only killers are CHECK_RTL parts of the UART build, which lockstep cannot use (Spike differs legitimately). Keep run_all.sh (B10b) alongside lockstep.
- m15: diverged only on t_asid_isolation, which exposed the test bug below. With the fixed test the whole suite passes on m15.

## Bug found in this block (test, not RTL)
t_asid_isolation reused ASIDs across two roots with no sfence and passed only because the 4-entry TLB happened to evict. Fixed with sfence_all.
Consequence: B10b mutant score corrected from 15/15 to 14/15. m15 changes replacement policy only (translations stay legal); catching it needs a unit-level or formal check that rr_ptr advances.
