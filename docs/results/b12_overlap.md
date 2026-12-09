# B12 planted mutants vs earlier sets (static comparison of patch text; nothing run)
Compared against verif/mutation/rtl_mutants_b10b.py (15) and formal_mutants.sh (TLB 6). The B7 "21" (make mutants) were not re-compared by text.
| B12 | same patch as | note |
|---|---|---|
| pm02_skip_d_on_store | b10b m05 | identical text |
| pm03_ignore_sum | b10b m01 | identical |
| pm04_ignore_mxr | b10b m02 | identical |
| pm05_no_superpage_align_check | b10b m06 | identical |
| pm08_global_bit_ignored | b10b m09, formal m3 | identical |
| pm10_store_fault_cause | b10b m13 | identical |
| pm01_skip_a_on_fetch | b10b m04 (variant) | m04 drops A for all accesses; pm01 only for fetch |
| pm06_sfence_ignores_asid | b10b m10/m11, formal m2 (related) | different line effect: ASID forced to 0 |
| pm12_mprv_ignored_for_loads | b10b m14 (variant) | m14 drops MPRV entirely; pm12 keeps it for stores |
| pm07_asid_top_bit_dropped | new | |
| pm09_ptw_fills_on_fault | new at B10b level (B7 top-level list has "fill on fault": likely same) | |
| pm11_stale_satp_walk_not_killed | new vs B10b (B9c bug) | |
Result: 6 of 12 are textual duplicates, 3 more are variants, 3 are new. B12 therefore does not add independent evidence for most of the set.
Prediction to check (hypothesis, not a result): pm07 may SURVIVE the S layer, since tb/tlb/gen_vectors.py uses ASIDs {0,1,2,3,511} and no two differ only in bit 8. Only the formal TLB checks (symbolic ASID) could kill it.
