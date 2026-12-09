# B11c — Fusion + MMU: first real run (partial)

Config run: B_fusion_only (FUSION_EN=1 ISOL=0 BR=0), core @30fa157 + b8b/b9a/b9b/b9c patches, Verilator 5.020, Spike d56c7ec.
Compare = `sw/mmu/run_rtl.sh` (final architectural state + RTL self-check via UART build). NOT the per-commit lockstep.
Toolchain: Ubuntu riscv64-linux-gnu-gcc 13 with `-Wl,--build-id=none` (NOT the project's riscv64-unknown-elf-gcc).

## RTL bugs found with t_fused_mmu (both in fusion, both reproduced, both fixed in b11c_fusion_pend2_pc.patch)
1. **pend2 overwrites the primary write when rd is equal.** The pend2 write lands one cycle after the primary write
   (core_top_pipelined.sv, pend2_fire_valid). For `auipc ra,0 ; jalr ra,-64(ra)` (= `call`) the link was written, then
   overwritten with the AUIPC value, so `ret` looped forever. Same for `add a2,..; lw a2,0(a2)` (ADD result wins over the load).
   Unfixed core: t_fused_mmu hangs at boot (tl_init -> tl_clear). Fix: pend2 address -> x0 when it equals the primary rd
   (pend2_valid kept so pend2_active still clears).
2. **Idiom 5 fault reports the ADD/ADDI pc.** ID/EX pc was `id_pc` for idiom 5 (idiom 3 already used id_pc+4), so a load page
   fault in a fused `addi a2,a4,4 ; lw a3,0(a2)` gave sepc = ADDI pc; Spike (correct) gives the LW pc. Seen for the ADDI form,
   i=4..7 of section A (RTL 0x80001460 vs Spike 0x80001464). Fix: pc_in = id_pc+4 for idiom 5.
   With only fix 1 applied: t_fused_mmu FAILS at source line 29 (section A CHECK).
Also: `dbg_pend2_fire` gated on addr != 0 so the redirected dead write is not printed as an x0 commit (debug tap only).

## Results (fixed core, FUSION_EN=1)
- t_fused_mmu: PASS on Spike (x31=0x600D) and RTL-vs-Spike PASS; also PASS on the same core with FUSION_EN=0.
- All 53 tests in sw/mmu/tests, RTL-vs-Spike: **48 PASS, 5 FAIL**
  - t_nonleaf_adu_bits: known Finding 1 (expected).
  - t_mprv_loadstore, t_mprv_perms: need the build_ss build (Makefile.ss); wrong build here, not a result.
  - **t_global_pages, t_sfence_va_asid: UNEXPLAINED.** Final state matches Spike; only the RTL-only CHECK_RTL stale-TLB checks fail
    (t_global_pages line 20, t_sfence_va_asid line 18/20 region). They fail identically with FUSION_EN=0 and with the ORIGINAL linker
    script, so they are not fusion and not the linker change. Prior notes say only Finding 1 failed in this suite, so the suspect is my
    toolchain/codegen or an environment difference; not investigated further.

## NOT done
B11b random suite; the other 3 configs (C/D ISOL, ablation) and D_proposed with fusion; B11a per-commit lockstep with a fusion-aware
compare; stage_ifetch/dmem/sfence/smode suites on the fusion core; build_ss MPRV pair; the core's own fusion regression
(92/92 old lockstep) against the changed pc/pend2 behaviour (the pc change alters the commit pc the core's trace reports for fused LW);
mutants; formal. The two pass/fail anomalies above are open.
Decision still open: the pc fix changes what the core's own harness sees for idiom-5 commits; re-run its compliance/lockstep before merging.
