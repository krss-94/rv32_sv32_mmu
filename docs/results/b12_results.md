# B12 results (run in this session on a sandbox with Yosys 0.33, Verilator 5.020, z3 4.8.12, sby b21f778; mcy 5a2cad0 built from git, no GUI)
Not run: pm12 (needs the patched core), the core layer (C) for every mutant, the B11b/B11c items, the Finding 1 decision.

## 1. Planted mutants (verif/mutation/planted_mutants.py, layers F+S, `--no-core`)
Control pm00 SURVIVED all 15 checks (141 s), so the checks themselves pass the unmutated design. pm01..pm11: 11/11 KILLED, 0 survived. pm12: NOT RUN.
Table: docs/results/mutation_report.md (first killing check + seconds), raw: mutation_planted.csv.
Observations (facts from the run):
- pm01..pm04 are killed in <0.5 s by the first check (perm_bmc); pm05 and pm10 by ptw_bmc24 in <2 s; pm06 and pm08 by tlb_directed (~16 s).
- pm07, pm09 and pm11 passed every simulation bench and every TLB/PTW formal check and were killed only by the LAST check, mmu_top_dp30 (formal, 95-118 s). So the sims do not detect: a TLB ASID compare that drops bit 8 (tb/tlb/gen_vectors.py uses ASIDs {0,1,2,3,511}), a TLB fill on a faulted D walk, or a stale-walk-not-killed bug, at the seeds/configs in the quick suite. (Whether the core layer would catch them was not run.)
- Overlap with earlier sets: docs/results/b12_overlap.md (6 of 12 are textual duplicates of B10b mutants; 3 variants; 3 new).
Runner bugs found and fixed while running: (a) tool/build/model errors were counted as kills, now INVALID; (b) mmu_top and mmu_d4 builds omitted their testbench source (control failed with BUILD_FAIL until fixed); (c) pm12 with --no-core reported SURVIVED, now SKIPPED; (d) report now gates on the control; (e) added tlb g1_bmc check.

## 2. MCY (sim-based, see mcy_summary.md for the numbers and the uncovered lists)
Setup: verif/mcy/{perm,ptw,tlb}/config.mcy + test_sim.sh. Run: `make flatten` (perm/ptw read formal/gen), then in each dir `mcy init && mcy run -j2` (about 4/5/20 min on 2 CPUs; run is resumable). Sizes: perm 400 requested (184 exist), ptw 250, tlb 250. Some mutations in each DB have no result (perm 4, ptw 6, tlb 10); not investigated.
Two portability fixes needed: yosys `prep` removes module parameters the benches override (PA_W for ptw, ENTRIES for tlb), so test_sim.sh sed-restores them (tlb bakes in ENTRIES=4, which both benches use).
- sv32_perm: 164 covered, 15 uncovered excl. the control (91.6%). All 15 were checked with a yosys `sat -prove` miter against the unmutated module under the assumption acc != 3 and are EQUIVALENT there (they only change behaviour on the reserved access encoding acc=3, which the bench excludes by contract). Sanity: the same check on a covered mutant reports a difference. Adjusted: every non-equivalent perm mutation is covered.
- sv32_ptw: 177 covered, 66 uncovered excl. the control (72.8%). NOT classified. Observations only: 8 uncovered are in only_ad_fail (perm.sv L58 of the flattened file), whose output the PTW bench does not look at (covered by the perm bench); 21 sit on the reset/clock always_ff line and 7 on the S_IDLE branch of the state machine (likely reset/state-encoding mutations the bench cannot see, but this is a guess, not checked).
- sv32_tlb: 229 covered, 10 uncovered excl. the control (95.8%). NOT classified. Two uncovered mutations (ids 42, 247) are on sv32_tlb.sv L101, the sfence case where BOTH a VA and an ASID are given (`va_m && as_m`): candidate real gap, to be checked by adding a directed case (not done).
- Control (mutation 1, mode none) is UNCOVERED in all three, as it must be.

## 3. What this does and does not show
Planted-mutant kills at the formal layer show the properties are not vacuous for 11 specific bugs. MCY numbers are simulation-bench coverage only; perm is effectively complete, ptw 72.8% and tlb 95.8% raw with the uncovered ones unclassified. No MCY run used the formal layer or the core layer.

## 4. Follow-up on the 10 uncovered sv32_tlb mutants (verif/mcy/tlb/rerun_uncovered_seeds.py; replay N=4, seeds 12-17, 12000 ops)
Mutants 42, 247 (sfence with both VA and ASID, L101), 138 (fill-path mux, L117-126) and 178 (superpage VA match in sfence, L95) FAIL on at least one extra seed: they are real and were missed only because the MCY bench used one seed (11). Per-seed results (F = detected): 42 FpFFFp, 247 FppFpp, 138 pppFpp, 178 pppFFF.
Mutants 16, 139 (hit mux L59-64), 24 (same_idx L84), 76 (fill mux L115-126), 115 (have_free L80), 163 (same_tag L75) were not detected by 6 more seeds. Not proven equivalent and not checked further; they are the real open items for TLB sim coverage.
Consequence: the 95.8% raw TLB figure understates the multi-seed suite, which `make sim` already runs at N=2,4,8 and seeds 11,12 (this MCY used only N=4 seed 11).

## 5. Follow-up on the 66 uncovered sv32_ptw mutants (verif/mcy/ptw/rerun_uncovered_seeds.py, results verif/mcy/ptw/rerun_ptw.txt)
Extra benches: vector seeds 2,3,4 at LATMAX=1 and seeds 1,2 at LATMAX=3 (4000 ops each). 19 of 66 FAIL on at least one extra run (real mutants the single MCY bench missed). 47 are still undetected, none errored.
Still undetected, by source line of the flattened file: sv32_ptw L136 (reset/clock always_ff) 14, sv32_perm L58 only_ad_fail 8 (output not observed by the PTW bench), L142 (S_IDLE) 4, L149 3, L124 3 (perm instance), L155 3, L141 2, L153 2, L147 2, others 1 each (incl. one perm L39 acc compare, probably the acc=3 kind). NOT classified as equivalent or real; the formal ptw_bmc24 check was not run per mutant.
Adjusted ptw simulation coverage with the extra benches: (177+19)/243 = 80.7% of non-control mutations with a result.

## 6. Formal and equivalence follow-up on the 47 sv32_ptw mutants still undetected by simulation (verif/mcy/ptw/{formal_uncovered.py,formal_ptw.txt,seq_equiv_uncovered.py,seq_equiv_ptw.txt})
Formal: `run_abc.sh ptw.sby bmc 24` on each mutant (mutated netlist substituted for gen/sv32_ptw.sv; control id 1 = unmutated through the same flow: No output asserted, 6 s). 13 of 47 KILLED by the formal wrapper (frames 2-4), 34 SURVIVED.
Equivalence of the 34 survivors vs the unmutated sv32_ptw (yosys miter + `sat -seq 20`, zero init, reset in step 1, inputs unconstrained; control id 1 EQUIV): 8 DIFF (outputs can differ within 20 cycles), 26 EQUIV<=20 (bounded only, not a proof).
DIFF ids: 2 (L141 state case), 9 (perm L39 acc compare), 14 and 54 (L149), 23 and 134 (L153), 128 and 148 (L136 reset/clock block). They were missed by every sim bench and by the formal wrapper. Caveat: the equivalence check does not apply the formal wrapper's assumptions, so a DIFF may use inputs the contract excludes (id 9 is probably the acc=3 kind); each DIFF needs a look at its counterexample before calling it a property gap.
EQUIV<=20 by line: perm L58 only_ad_fail 8 (output unused by the PTW), L136 7, L124 3, L155 3, L142 2, L147 2, perm L52 1.
Final accounting of the 66 MCY-uncovered ptw mutants: 19 killed by extra sim seeds, 13 by formal, 8 differ but undetected (open), 26 bounded-equivalent. Non-equivalent coverage with sims+formal: (177+19+13)/(243-26) = 96.3% (this treats the 26 bounded-equivalents as equivalent, which is a depth-20 claim).

## 7. The 6 sv32_tlb mutants that survived MCY and 6 extra seeds (verif/mcy/tlb/{many_seeds_survivors.py,many_seeds_tlb.txt})
200 more replay seeds (20..219, N=4, 12000 ops): 0 failures on each of ids 16, 24, 76, 115, 139, 163; control id 1 also 0. So they survive 207 seeds in total. NOT proven equivalent. An attempt at a bounded equivalence proof for the TLB did not work in this session (yosys built-in SAT timed out even on the control; an abc miter flagged the control at frame 0, so that flow is broken and was not used; one early SAT run printed DIFF for id 76, ignored because the flow was unvalidated). Open item: prove or kill these six, e.g. with a directed test or a fixed sequential miter. Source lines: hit mux L59-64 (16, 139), same_idx L84 (24), fill mux L115-126 (76), have_free L80 (115), same_tag L75 (163).
