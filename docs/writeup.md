# Retrofitting Sv32 into a pipelined RV32IM core

All numbers are from docs/results/. Where a number is missing it says so.

## 1. Why MMUs are hard in pipelines
A TLB lookup is a CAM plus a permission check in front of a memory address, and a miss needs a multi-cycle walk while the rest of the pipe holds state. Three things made it hard here: faults must be precise but the core decided traps in EX and committed CSR writes in EX (D6); an in-flight walk can outlive the instruction that started it; and `satp`/`sfence.vma` change the meaning of addresses already in flight. The two worst bugs (stale-walk fill, fetch-fault latch) were both pipeline-interaction bugs, not translation bugs. Every translation block passed its unit checks long before the core did.

## 2. Design decisions (docs/decisions/)
- **D1** DTLB lookup in MEM from the registered EX/MEM address, so the EX forwarding path stays untouched. Provisional until timing: the worst path in the BRAM core at 13 ns runs dmem BRAM -> load align -> forward -> branch compare (b13d_bram.md), not the TLB, but D1 was never compared against the EX-stage alternative (not measured).
- **D2** ITLB lookup in IF; a miss holds PC and bubbles IF/ID only. Lookahead word valid only within the same 4 KiB page; fusion cannot span a page.
- **D3** Verify with FUSION_EN=0 first; fusion re-enabled in B11c. Result: B, D, X, Y are MMU-compatible; A and C were not covered.
- **D4** An A/D-only permission failure on a TLB hit invalidates that entry and re-walks, so a stale D=0 entry cannot fault forever after software sets D.
- **D8** A data-side miss freezes the whole pipe (no D-side orphaned request, no PTW kill port). **D9** `satp` write kills in-flight walks, fills are generation-checked.

## 3. Verification stack and what it caught
Python model + pytest; SymbiYosys (all blocks proved unbounded: perm, arb, PTW, TLB g0/g1/inv + 2/4-entry structural, `mmu_top` dp/rr at 2+2 entries, plus all 16 bound SVA via `yosys-slang` + Boolector k-induction); pyvsc coverage (124/132 bins; the 8 unhit need page tables changed without sfence); directed bare-metal suite (50 tests) vs Spike final state; per-commit lockstep (B11a); random lockstep (B11b, 5 seeds x 1000); planted mutants (12/12) and yosys TLB mutations (135/142, 7 equivalent). Caught by the stack: stale-walk fill (D9), fetch-fault latch (D8), fusion pend2 loss (B11c), pointer-PTE U/A/D (Finding 1), and a test bug (t_asid_isolation reused an ASID without sfence). Figures: verif_summary.md, b11c_wrapup.md, mutation_report.md.

## 4. Sweep results
12 (I,D) points, 288 simulation runs, 0 failed (b13b_results.md). Miss = 6 cycles, 2 reads. Working-set cliff, not a slope. 4 MiB superpages beat any TLB size. The small-footprint kernel (308532 cycles at all 12 points) does not care. The Vivado sweep (all 12 points at 8.0 ns, each under 4 placements: the original run plus three directive variants) shows area growing roughly linearly with entries (about 63-84 LUTs and 55-59 FFs per added entry, not constant) and only 2 points closing 8.0 ns (I=D=2 under all 4 placements, I=4/D=2 under 2 of 4, no other point under any), so I=D=4 is not shown to be the best default; Fmax estimates from failing runs vary by ~1.4 ns across targets, so no Fmax ranking is claimed. Real programs: CoreMark and Dhrystone were run with paging off and on (docs/results/bench_results.md); with a 4 MiB superpage paging costs about 0.03% (the timer service call), and Dhrystone with 4 KiB pages costs +3.18% (its D-TLB thrashes).
Separately, the BRAM-inferred core (128 KiB) closes at 14 ns on xc7a100t (WNS +0.168), equal to the original on 288/288 rows (b13d_bram.md). Simulation cycles and Vivado numbers are never combined in one claim.

## 5. Limitations
See README "Scope and known limits". The short version: fusion+MMU verified on B, D, X, Y only (A and C not covered), formal proofs depend on stated contracts (unbounded at 2+2 entries under OSS CAD Suite; CI runs Yosys 0.33 BMC), Vivado is one run per point (no seeds), CI is green but does not rebuild the core from the patch chain.
