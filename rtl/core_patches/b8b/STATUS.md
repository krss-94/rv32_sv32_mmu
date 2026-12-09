# B8b snapshot (sent early, on request). HANDOFF.md / NEXT_PROMPT.md in this zip are still the B8a versions.
Apply: copy of core @30fa157, `patch -p1 < b8b_core.patch` (includes B8a).

## Run in the sandbox (Verilator 5.020 via scripts/wc_build.sh, Spike d56c7ec)
- Lint: only the old muldiv_iter LATCH warning.
- tb_unit/tb_b8b_unit.sv: 66 checks, 0 fails (run before the last core wiring; csr_file/trap_unit/decoder unchanged since).
- Old lockstep: 92/92 on all 5 configs, B8a and B8b. standalone_checks logs identical B8a vs B8b
  (mismatch lines A 10, B 1, C 9, D 0, ablation 9: pre-existing).
- 107 old tests, B8a vs B8b sim traces: identical on all 5 configs.
- 15 stage_smode tests vs Spike, final state: 15/15 on all 5 configs. B8a sim on same tests: 1/15 (negative control).
- Commit-order compare (A, C, ablation): 14/15. t_smode_csr_masks differs only at 5 raw pre-mask reads (x2,x5,x6,x20,x21).
- sfence port: probe on config A saw 2 pulses with correct vaddr/asid/x0 flags.

## Not done
- Fresh-clone rebuild: 4 of 5 configs finished, md5 identical to the tested sims; ablation config interrupted.
- HANDOFF, NEXT_PROMPT, D6 ADR, results doc.
- Your build_pipeline.sh (needs --trace-saif), Vivado/timing of the EX-stage CSR commit.

## Behaviour notes / limits
- CSR writes now commit in EX (was WB). mtvec bit 1 now reads 0.
- Unknown opcodes are still no-ops; unimplemented CSRs read 0 without trap; CSR immediate forms, ebreak, wfi are illegal; no TSR/TVM/TW.
- B8a's tb_csr_file.sv no longer matches csr_file ports; tb_b8b_unit.sv does not port all its checks.
- B8a's two tests are replaced by lockstep-safe versions here.
- Spike: --instructions=200 truncates a trace at the first trap; scripts/run_lockstep_smode.sh uses 100000.
