# B10b results: directed Sv32 suite (DONE)
Setup: core @30fa157 + b8b..b9c patches, FUSION_EN=0 base sim, Verilator 5.020, Spike d56c7ec (rebuilt at -O1 with -Werror removed), riscv64-unknown-elf-gcc 13.2. All rebuilt from scratch in this session. No RTL change.
"PASS vs Spike" = x31=0x600d on both, identical normalized final state, and UART build prints PASS on RTL. This is NOT per-commit lockstep (B11a).

## Totals
| run | pass | fail |
|---|---|---|
| default build, RTL vs Spike (48 tests) | 47 | 1 (Finding 1) |
| build_ss, MPRV pair | 2 | 0 |
| default build, MPRV pair (last full run before the new test) | 0 | 2 (Finding 2) |
| no-MMU control (b8b core only), 49 passing tests | 2 pass: t_smoke_boot, t_sv32_identity (identity mapping, expected) | 47 |
| RTL mutants | 14/15 killed (corrected in B11a) | m15 survives |

## Spike vs RTL
| test | Spike | RTL vs Spike | note |
|---|---|---|---|
| t_ad_d4_inv_drop | PASS | PASS | new; its D4 check runs in the UART build only |
| t_ad_d4_recovery | PASS | PASS |  |
| t_ad_fault_fetch | PASS | PASS |  |
| t_ad_fault_load | PASS | PASS |  |
| t_ad_fault_store | PASS | PASS |  |
| t_ad_super | PASS | PASS |  |
| t_asid_isolation | PASS | PASS |  |
| t_back_to_back_faults | PASS | PASS |  |
| t_dfault_after_muldiv | PASS | PASS |  |
| t_ecall_paging | PASS | PASS |  |
| t_fault_in_branch_shadow | PASS | PASS |  |
| t_fault_no_side_effects | PASS | PASS |  |
| t_global_pages_r2 | PASS | PASS |  |
| t_ifetch_fault_recovery | PASS | PASS |  |
| t_invalid_l0 | PASS | PASS |  |
| t_invalid_l1 | PASS | PASS |  |
| t_mprv_loadstore (build_ss) | PASS | PASS | sscratch workaround build only |
| t_mprv_loadstore (default) | PASS | FAIL | Finding 2: no mscratch in csr_file.sv |
| t_mprv_perms (build_ss) | PASS | PASS | sscratch workaround build only |
| t_mprv_perms (default) | PASS | FAIL | Finding 2 |
| t_mxr_on_off | PASS | PASS |  |
| t_nested_fault_in_handler | PASS | PASS |  |
| t_nonleaf_adu_bits | PASS | FAIL | Finding 1 (RTL = priv 1.12, Spike = 1.13: pointer PTE with U/A/D faults) |
| t_nonleaf_l0 | PASS | PASS |  |
| t_page_boundary_ifetch | PASS | PASS |  |
| t_perm_r_s | PASS | PASS |  |
| t_perm_r_u | PASS | PASS |  |
| t_perm_w_s | PASS | PASS |  |
| t_perm_w_u | PASS | PASS |  |
| t_perm_x_s | PASS | PASS |  |
| t_perm_x_u | PASS | PASS |  |
| t_ptw_during_muldiv_stall | PASS | PASS |  |
| t_reserved_wnr | PASS | PASS |  |
| t_satp_bare_off | PASS | PASS |  |
| t_satp_write_then_fetch | PASS | PASS |  |
| t_sfence_all | PASS | PASS |  |
| t_sfence_asid | PASS | PASS |  |
| t_sfence_va | PASS | PASS |  |
| t_sfence_va_asid_r2 | PASS | PASS |  |
| t_smoke_boot | PASS | PASS |  |
| t_smoke_demand | PASS | PASS |  |
| t_smoke_paging | PASS | PASS |  |
| t_stale_tlb_without_sfence | PASS | PASS |  |
| t_store_fault_recovery | PASS | PASS |  |
| t_stval_offsets | PASS | PASS |  |
| t_sum_on_off | PASS | PASS |  |
| t_sv32_identity | PASS | PASS |  |
| t_sv32_remap_4k | PASS | PASS |  |
| t_sv32_super_misaligned_fault | PASS | PASS |  |
| t_sv32_superpage_4m | PASS | PASS |  |
| t_tlb_capacity | PASS | PASS |  |
| t_u_mode_basic | PASS | PASS |  |

## Mutants (verif/mutation/rtl_mutants_b10b.py)
| mutant | first killer |
|---|---|
| m01 SUM ignored | t_mxr_on_off |
| m02 MXR ignored | t_mxr_on_off |
| m03 U-mode may use S pages | t_ecall_paging |
| m04 A bit ignored | t_ad_d4_recovery |
| m05 D bit ignored | t_ad_d4_recovery |
| m06 misaligned superpage accepted | t_sv32_super_misaligned_fault |
| m07 W&!R accepted | t_mxr_on_off |
| m08 ASID ignored | t_asid_isolation |
| m09 G ignored | t_global_pages_r2 (UART-build check only) |
| m10 sfence no-op | t_global_pages_r2 |
| m11 sfence by ASID kills global | t_global_pages_r2 (UART-build check only) |
| m12 D4 invalidate off | t_ad_d4_inv_drop (UART-build check only); SURVIVED the earlier suite, test added for it |
| m13 store fault reported as load | t_ad_d4_recovery |
| m14 MPRV ignored | t_mprv_loadstore |
| m15 TLB round-robin pointer stuck | SURVIVES. The earlier kill by t_asid_isolation was a test bug (ASID reused across roots without sfence), fixed in B11a |
"First killer" depends on run order; other tests may also kill.

## Open RTL bugs
1. Pointer PTE with U/A/D set is translated instead of faulting (priv 1.13). rtl/mmu/sv32_ptw.sv:107 (`else if (lvl1)` takes the pointer without checking flags). Repro: t_nonleaf_adu_bits (set PTE_U on a valid L1 pointer, sfence, load: Spike cause 13, RTL loads). Also affects docs/arch_spec.md:16 and model/sv32_model.py. NOT fixed: needs a spec-version decision, and model/spec/formal must move together.
2. No mscratch (CSR 0x340): writes dropped, reads 0. Core rtl/csr_file.sv (only sscratch 0x140 is implemented, line 62/186/215). Repro: t_mprv_loadstore / t_mprv_perms in the default build; both pass in build_ss (sscratch workaround). Not fixed (more than one line).

## Test fixes in this session
- Removed two always-true checks (t_sum_on_off, t_ad_fault_fetch).
- Added t_ad_d4_inv_drop.

## Limits
- Not run: per-commit lockstep, FUSION_EN=1, other configs for this suite, formal/lint/older regressions (RTL unchanged), Vivado, CI.
- t_global_pages and t_sfence_va_asid are superseded by _r2 and not run.
- t_tlb_capacity RTL check assumes a 4-entry DTLB.
- 5 batch-1 tests are rewrites (originals lost in a sandbox reset).
- run_smoke.sh (B10a) over the whole build dir gives 44/8: 3 are its 300000-instruction Spike cap (t_mxr_on_off, t_stval_offsets, t_sum_on_off; all pass in run_rtl.sh), 2 superseded tests, 2 Finding 2, 1 Finding 1. Use run_all.sh.

## Correction (B11a)
t_asid_isolation depended on TLB eviction (spec-illegal ASID reuse without sfence). An sfence_all was added. The 15/15 mutant score reported for B10b was wrong; it is 14/15.
