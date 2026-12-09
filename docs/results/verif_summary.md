# Verification summary — rv32_sv32_mmu (B0-B7)

All numbers below come from a clean run in one session. Tools: Verilator 5.020, Yosys 0.33, z3 4.8.12, sby `b21f778`, yosys-abc, pyvsc 1.1.0, Python 3.12.3.
`make all` (lint + pytest + sim + sva + formal): each step re-run after the last RTL/formal change; formal alone is 201 s.

| Check | Command | Result | Time |
|---|---|---|---|
| Lint | `make lint` | clean (`-Wall`) | few s |
| Python model | `make pytest` | 6 passed | <1 s |
| Simulation | `make sim` | 24 PASS lines, 23 runs, 0 mismatches | 107 s |
| SVA | `make sva` | 16 concurrent assertions pass; 2/2 planted mutants caught | 27 s |
| Formal | `make formal` | green (details below) | 201 s |
| Coverage | `make cov` | 124/132 functional bins, 0 unexplained; line 97.5, branch 97.6, toggle 96.6 | 60 s |
| Mutants | `make mutants` | 21/21 killed (6 TLB, 8 PTW, 7 top-level) | 78 s |

## Formal (`make formal`, 201 s)
| Block | Result |
|---|---|
| sv32_perm | bmc, unbounded prove (k-induction) and cover pass (z3) |
| sv32_ptw_arb | BMC 16 + PDR proved, both arbiter modes |
| sv32_ptw | BMC 24 + PDR proved, now incl. `a_idle_after_resp` |
| sv32_tlb g0/g1/inv | BMC 20; `inv` also UNBOUNDED (abc `int`, 46 s) |
| sv32_tlb structural (2 entries) | replacement policy, no duplicate tags, invalidate clears: BMC 16 + UNBOUNDED (`int`, 0.03 s); 4 entries BMC 16 |
| sv32_mmu_top (2+2 entries) | 12 properties, BMC depth 30, both arbiter modes: done&&!fault => permitted hit; faulting walk caches nothing; filled leaves valid/accessed/aligned (+W,D for stores); sfence-overlapped walk fills nothing and latches no fault; no I-side D4 |
| Covers | 17 original + perm's 9 + 3 TLB + 11 top-level, all reachable; a planted impossible cover is reported unreachable |

Planted bugs: `make mutants` kills 21 of 21 (6 TLB, 8 PTW, 7 top-level), 0 survive (78 s). Top-level mutants: D4 invalidate off, stale-discard removed, fill on fault, stale flag not set at grant, D permission ignored, store walks as load, fault latched from a stale walk.

Contracts the proofs depend on (stated as assumptions in `formal/mmu_top_formal.sv` and `sv32_tlb.sv`): held request until done, fault-done request drops, memory latency 1-3 cycles, and page-table consistency. Without the last one formal finds real multi-match counterexamples (see HANDOFF "B7 CONTRACTS"); `CONTRACT=0 formal/run_props.sh` reproduces them.

## Simulation-only
SVA is simulation-only because Yosys 0.33 cannot read it; the bypass assertions are exercised only by the D4 TB. TLB replace-when-full and the D4 re-walk are now also formal covers; top-level "no PA on fault" is not literally true (PA is not gated), the proved form is `done && !fault` => permitted hit.

## Not done
Unbounded proofs for mmu_top, TLB g0/g1 and 4 entries; the walker has no kill port, so "kill returns to IDLE" does not apply (stale-discard is proved instead); core integration (B8+), Spike lockstep, PyUVM, cocotb, MCY, Vivado. The CI file parses but has not run on GitHub.
