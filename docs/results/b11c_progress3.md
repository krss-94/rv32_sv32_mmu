# B11c progress 3: regression found in b11c fix 1, corrected
Core @30fa157 + b8b,b9a,b9b,b9c + b11c (corrected); Verilator 5.020; Spike d56c7ec; gcc 13.2.0 (-Wl,--build-id=none).

## Bug (introduced by the earlier b11c fix 1)
Fix 1 redirected the pend2 (ADD result) write to x0 at ID time whenever ADD rd == LW rd. If the LW faults in MEM its own write is suppressed, so the ADD result (architecturally retired) was lost. Spike keeps it.
Visible in S-mode when the fused pair is the first instruction after a taken jr/branch, and in U-mode (sret redirect) in every alignment tried; earlier S-mode checks passed only through alignment luck.
Found by the new t_fused_mmu2 (first failing CHECK line 46, U-mode fused pair on an S-only page: a0 stayed the base instead of base+4). Stubs: ADD rd==LW rd lost the ADD (a0 and a2 forms, ADDI form); rd differing kept it.
## Fix
rtl/core_patches/b11c/b11c_fusion_pend2_pc.patch (regenerated, dry-run clean on the pre-b11c core): ID-stage redirect removed; at the pend2 capture (WB) the address goes to x0 only if `wb_reg_write && wb_pend2_addr == wb_rd_addr`, i.e. the primary write really reaches WB. wb_rd_addr/wb_reg_write declarations hoisted. Idiom-5 fault-pc fix unchanged.
## New test
sw/mmu/tests/t_fused_mmu2.c (+ u_stubs.S stubs at u_page+0x40..0x90): F S-mode SUM 0/1 on a U page; F2 U-mode fused pair ok/fault; G stores next to the pair (ok, RO-page store fault, sw of ADD result); H faulting loop with ADD rd == LW base, and ADD rd == LW rd with fault; I fault on the instruction right behind the pair (load 13, store 15). Uses DP(0..7) only (pool is 8 pages; DP(8+) overlaps the trap stacks).
Negative control: with the first (wrong) fix 1, t_fused_mmu2 FAILS (x30=0x2e) while t_fused_mmu passed. With the corrected fix both pass.
NOT re-run: negative control by reverting the corrected fix 1 entirely (expected: t_fused_mmu fails as before).
## Pass table (RTL vs Spike final state + RTL UART self-check), corrected core, config Bf = FUSION1 ISOL0 BR0
| Set | Result |
|---|---|
| default suite (50 tests incl. t_fused_mmu2) | 49 PASS, 1 FAIL = t_nonleaf_adu_bits (Finding 1, known open) |
| MPRV pair (build_ss) | 2/2 PASS |
## NOT run on the corrected core
Configs Df(1,1,0), Xf(1,1,1), Yf(1,0,1); core lockstep 92/92 x5; smode/ifetch/dmem/sfence stage suites; B11a lockstep, B11b randlock; fusion-aware per-commit compare; C/D label swap fix; other extra directed items beyond t_fused_mmu2. The older tables docs/results/b11c_tables.md, Yf.txt and docs/B11c_negative_controls/core_regression notes (if present) were produced with the OLD fix 1 and are stale for fusion configs.

## Update: other fusion configs (corrected core, RTL vs Spike final state + UART)
| Config (FUSION,ISOL,BR) | Default suite (50) | MPRV pair |
|---|---|---|
| Bf (1,0,0) | 49 PASS, 1 FAIL (t_nonleaf_adu_bits, Finding 1) | 2/2 |
| Df (1,1,0) | 49 PASS, 1 FAIL (same) | 2/2 |
| Xf (1,1,1) | 49 PASS, 1 FAIL (same) | 2/2 |
| Yf (1,0,1) | INCOMPLETE: first 13 tests PASS (t_ad_d4_inv_drop..t_fused_mmu); remaining 37 + MPRV NOT RUN | NOT RUN |
Still NOT run: FUSION_EN=0 configs, core lockstep 92/92 x5, stage suites, B11a/B11b on fusion, revert-fix negative control, per-commit fusion compare, C/D label swap. MMU-compatibility of fusion configs is therefore only shown for directed suite on Bf/Df/Xf.
