# B11c milestone 1 (progress)

## Step 2: the 2 "unexplained" fails = test fragility, NOT an RTL bug
- Reproduced with riscv64-unknown-elf-gcc 13.2.0 (project toolchain) -> not toolchain.
- DTLB trace (debug build, $display in sv32_tlb): 4-entry round-robin DTLB; t_global_pages / t_sfence_va_asid need 5 live tags
  (global TV0, TV1 per ASID, identity superpage per ASID). 5th fill evicts global TV0 (idx0) before the fence; the later walk
  correctly sees the new PTE. Fence kills only the matching entries (checked in the trace).
- B10b already superseded both with *_r2 (global identity map, <=4 tags); run_all.sh excludes the originals. B11c wrongly ran the originals.
- *_r2 PASS RTL-vs-Spike on B_fusion_only. Correct suite = 49 tests + MPRV pair (build_ss), not 53.

## Env (rebuilt)
Verilator 5.020, riscv64-unknown-elf-gcc 13.2.0, Spike d56c7ec, core @30fa157 + b8b,b9a,b9b,b9c,b11c. Tests linked with -Wl,--build-id=none.

## B_fusion_only (FUSION_EN=1, ISOL=0, BR=0) suite, RTL vs Spike final state, partial (36 of 51)
PASS t_ad_d4_inv_drop
PASS t_ad_d4_recovery
PASS t_ad_fault_fetch
PASS t_ad_fault_load
PASS t_ad_fault_store
PASS t_ad_super
PASS t_asid_isolation
PASS t_back_to_back_faults
PASS t_dfault_after_muldiv
PASS t_ecall_paging
PASS t_fault_in_branch_shadow
PASS t_fault_no_side_effects
PASS t_fused_mmu
PASS t_global_pages_r2
PASS t_ifetch_fault_recovery
PASS t_invalid_l0
PASS t_invalid_l1
PASS t_mxr_on_off
PASS t_nested_fault_in_handler
FAIL t_nonleaf_adu_bits :: FAIL t_nonleaf_adu_bits rtl-not-pass(x30=x30 0xd); final-state-differs; no-UART-PASS(got: FAIL t_nonleaf_adu_bits);
PASS t_nonleaf_l0
PASS t_page_boundary_ifetch
PASS t_perm_r_s
PASS t_perm_r_u
PASS t_perm_w_s
PASS t_perm_w_u
PASS t_perm_x_s
PASS t_perm_x_u
PASS t_ptw_during_muldiv_stall
PASS t_reserved_wnr
PASS t_satp_bare_off
PASS t_satp_write_then_fetch
PASS t_sfence_all
PASS t_sfence_asid
PASS t_sfence_va
PASS t_sfence_va_asid_r2
