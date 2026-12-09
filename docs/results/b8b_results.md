# B8b results — traps, delegation, sret/mret, ecall, sfence.vma decode (paging off)
Base: krss-94/riscv-fusion-isolation-pipeline @ 30fa157. Files: rtl/core_patches/b8b/ (b8b_core.patch includes B8a; b8b_over_b8a.patch is the delta).
Tools: Verilator 5.020 (scripts/wc_build.sh work-copy workarounds), Spike 1.1.1-dev d56c7ec, riscv64-unknown-elf-gcc 13.2.0.
Logs: the session wrote them to rtl/core_patches/b8b/logs/, but this zip was cut early and that folder is empty. Numbers below come from the session output, not from files you can re-read here.

## Results
| Check | Result |
|---|---|
| Unit TB decoder + trap_unit + csr_file (tb_unit/tb_b8b_unit.sv) | 66 checks, 0 fails (run before the last core wiring; the three RTL files unchanged since; re-run in the final session, same result) |
| Core lint | only the pre-existing muldiv_iter LATCH warning |
| Old lockstep, B8a and B8b, 5 configs (A, B, C, D, D_isol_scope_ablation) | 92/92 each |
| standalone_checks, B8a vs B8b | identical per config; MISMATCH lines A 10, B 1, C 9, D 0, ablation 9, same before and after (pre-existing) |
| 107 old tests, B8a sim vs B8b sim full trace | identical on all 5 configs |
| stage_smode (15 tests) vs Spike, final state | 15/15 on all 5 configs (SMODE PASS=15 FAIL=0) |
| Same 15 tests on the B8a sim (negative control) | 1/15 (only t_smode_csr_access) |
| Commit-order compare, configs A, C, ablation | 14/15; t_smode_csr_masks differs only at 5 raw pre-mask CSR reads (x2, x5, x6, x20, x21) |
| sfence port probe, config A | 2 pulses, correct vaddr/asid/x0 flags |
| Fresh-clone rebuild | sim md5 identical to the tested sim on all 5 configs |

## Not run
repo build_pipeline.sh (needs --trace-saif), Vivado and timing of the EX-stage CSR commit (D6), make all / formal, FUSION_EN=1 beyond the 5 lockstep configs.

## Behaviour notes / limits
- CSR writes commit in EX (was WB). mtvec bit 1 reads 0.
- Unknown opcodes are still no-ops; unimplemented CSRs read 0 without trap; CSR immediate forms, ebreak and wfi are illegal; no TSR/TVM/TW.
- B8a's tb_csr_file.sv and b8a_checks.sh are obsolete; tb_b8b_unit.sv does not port all of their checks.
- Spike: --instructions=200 truncates a trace at the first trap; scripts/run_lockstep_smode.sh uses 100000.
