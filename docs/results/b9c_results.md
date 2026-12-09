# B9c results (satp write / sfence.vma serialization, stale-walk safety)
Decision: D9 (docs/decisions/D9.md). Spec: docs/arch_spec.md section 14.
Two sessions contributed. Build + first verification: the B9c chat. Packaging + re-confirmation: this chat (numbers below marked R were re-run here; the rest are carried over from the B9c chat and were not repeated).
Environment (R): Verilator 5.020 (apt), Spike d56c7ec built from source at -O0, riscv64-unknown-elf-gcc 13.2.0 (apt, `-march=rv32im_zicsr -mabi=ilp32`), yosys 0.33 (apt), sby b21f778, core cloned from krss-94/riscv-fusion-isolation-pipeline@30fa157 + b8b_core.patch + b9a_over_b8b.patch + b9b_over_b9a.patch + b9c_over_b9b.patch (all four apply cleanly, R).

## Bug found in B9b and fixed
`csrw satp` with the same ASID and a new root, landing while a fetch walk was in flight: the walk finished under the old frozen `asid/ppn`, filled the ITLB with an old-root translation, and the refetch hit it. `t_sf_satp_kill`: old page B ran (x10=1), Spike gives x10=2. A discarded orphan request also re-walked under the old root.
Fix: `walk_kill` input on `sv32_mmu_top` (discards in-flight walks like sfence, invalidates no TLB entry), driven by `ex_satp_wr`; asid_q/ppn_q freeze removed; 8-bit generation counter (bumped by sfence and walk_kill, sampled at walker grant, compared at every fill; mismatch prints `B9C_ASSERT` and bumps `dbg_stale_fill_cnt`, which must stay 0; `dbg_stale_drop_cnt` counts discarded walks). Traps/mret do not kill walks (satp unchanged, the orphan's fill is valid; `t_sf_trap_in_walk`). Existing flush+refetch after satp write/sfence (`ex_flush_next`) needed no change.

## Results
| Check | Result | Run |
|---|---|---|
| stage_sfence, 12 tests, 3 FUSION_EN=0 configs (baseline 0/0/0, isol-only 0/1/0, ablation 0/1/1) | 12/12 each; 8 t_sf_* diffed vs Spike with ORDERED commit order identical (checked on the ablation config) | R |
| t_sfx_* (4, self-checked, hard-coded expected values) | pass; Spike disagrees with all four, as predicted (Spike flushes its whole TLB on every sfence/satp write) | R |
| Negative control (B9b-only sim, counters skipped with NOCNT=1) | 11/12 pass; only t_sf_satp_kill fails | R |
| Mutants (run_mutants_b9c.sh), 8 planted bugs | 8/8 killed: no_kill -> satp_kill; satp_noflush -> satp_asid_fetch; sfence_noflush -> sfence_stale_fetch; sfence_va_off -> sfx_form_va; sfence_asid_off -> sfx_asid_global; sfence_va_rs2 -> pt_store_sfence, sfence_fetch_va, sfx_form_va; stale_not_set -> satp_asid_fetch, satp_kill, sfence_stale_fetch, sfence_walk; kill_not_stale -> satp_asid_fetch, satp_kill | R |
| Mutant history (B9c chat) | 2 survived the first 10 tests (post-sfence and post-satp-write flush removed); t_sf_satp_asid_fetch and t_sf_sfence_stale_fetch added, both now kill them. The generation assertion alone fires on the stale-flag mutants, including cases the Spike diff cannot see | carried |
| stage_dmem vs Spike (ORDERED) | 16/16 on ablation config | R |
| stage_ifetch vs Spike (ORDERED) | 9/9 on ablation config | R |
| stage_smode vs Spike | 15/15 on all 5 configs (A, B, C, D, ablation) | R |
| Old lockstep suite | 92/92 on all 5 configs | R |
| dmem / ifetch on the other two FUSION_EN=0 configs | not re-run here (reported 16/16 and 9/9 on all three in the B9c chat) | carried |
| Standalone MMU sims (`scripts/run_sim.sh`) | ALL SIM PASS, 27 runs, incl. 4 kill-injection runs (about 6,400 kills) with stale_fill=0 | R |
| MMU lint (verilator --lint-only -Wall) | clean | R |
| SVA (`scripts/run_sva.sh`) | clean runs pass, 2/2 planted mutants caught | R |
| Formal: mmu_top arbiter mode dp, BMC depth 30 with `-DSV32_FORMAL_PROPS` (final file, incl. the last formal-only edit and a_no_gen_mismatch) | no output asserted in 30 frames, 26 s; PDR no result | R |

Sim md5 (this session, wc_build_b9b.sh, with VEXTRA empty): baseline 0/0/0 7703eb8d..., B 1/0/0 4707c9df..., C 0/1/0 f6b6867b..., D 1/1/0 3e32dc4a..., ablation 0/1/1 5abb1c74....
Formal property set: `walk_kill` is a free input constrained only by "satp changes only the cycle after a kill pulse"; added `a_no_gen_mismatch`.

## Tests (rtl/core_patches/b9c/sw/test/stage_sfence)
t_sf_asid_switch, t_sf_pt_store_sfence (all / VA / VA+ASID forms), t_sf_satp_asid_fetch, t_sf_satp_kill, t_sf_sfence_fetch_va, t_sf_sfence_stale_fetch, t_sf_sfence_walk, t_sf_trap_in_walk, and self-checked t_sfx_asid_global, t_sfx_asid_stale, t_sfx_form_va, t_sfx_stale_nosfence. One line per test in each file header. Runner: rtl/core_patches/b9c/scripts/run_lockstep_sfence.sh (checks x31=0x600D, no B9C_ASSERT, B9C_CNT stale_fill=0, optional `# EXPECT_STALE_DROP_GE n`).

## Not done / limits
- Formal: mmu_top rr mode, per-property runs (`make props`), formal mutants and covers NOT run for the new RTL; PDR gives no result for mmu_top dp (BMC only). The rest of `make formal` (perm, arb, PTW, TLB proofs) was not re-run; those modules are unchanged by B9c, mmu_top is the changed module.
- Not run: standalone_checks.sh, Vivado/timing (D1 provisional until B13a), fresh-clone rebuild from this zip, FUSION_EN=1 with paging (D3).
- Spike here is -O0. Spike cannot confirm selective flush or stale-without-sfence, so the four t_sfx_* are self-checked only.
- Environment: `wc_build_b9b.sh` aborts with "VEXTRA: unbound variable" unless VEXTRA is exported (empty is fine): `VEXTRA= bash ...`. The `-nostartfles` typo seen in the B9c chat is not present in the runners in this zip (all use `-nostartfiles`). The mutant runner copies the whole core per mutant (about 600 MB across eight); clean /tmp/mw_* /tmp/mr_* if the disk is small, a full disk shows up as a silent BUILD_FAIL.
