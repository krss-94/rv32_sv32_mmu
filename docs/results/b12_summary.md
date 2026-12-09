# B12 summary (all runs in one sandbox: Yosys 0.33, Verilator 5.020, z3 4.8.12, sby b21f778, mcy 5a2cad0)
| item | result |
|---|---|
| 12 planted mutants (F+S layers) | control survives 15 checks; pm01-pm11 11/11 killed; pm12 NOT RUN (needs core) |
| first kills | pm01-04 perm_bmc <0.5 s; pm05/pm10 ptw_bmc24 <2 s; pm06/pm08 tlb_directed ~16 s; pm07/pm09/pm11 only mmu_top_dp30 (95-118 s) |
| overlap with B10b | 6 duplicates, 3 variants, 3 new (b12_overlap.md) |
| MCY sv32_perm | 164 covered / 15 uncovered, all 15 proven equivalent for acc!=3 |
| MCY sv32_ptw | 177 covered / 66 uncovered -> 19 extra sims, 13 formal, 26 bounded-equivalent (depth 20), 8 open |
| MCY sv32_tlb | 229 covered / 10 uncovered -> 4 real on extra seeds, 6 survive 207 seeds (open) |
Not run: pm12 and the core layer, B11b, B11c wrap-up, Finding 1. Details: b12_results.md; raw: mutation_planted.csv, mcy_summary.md, verif/mcy/*/.
