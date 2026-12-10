# Release checklist v1.0-release (reconciled 2026-12-09 against the final zip)

## Done (evidence in repo)
- [x] README.md, docs/writeup.md, docs/arch.svg, docs/resume_bullets.md; `python3 scripts/print_scorecard.py` 20/20 rows OK
- [x] LICENSE (Apache-2.0 text present)
- [x] BRAM core: patch rtl/core_patches/bram/bram_inference.diff, docs/results/b13d_bram.md, patched core copy, Vivado summaries fpga/runs/*/summary.txt (v5..v14)
- [x] BRAM core verified: 288/288 sweep rows identical; lockstep A/C/D 5 x 1000 clean (= close_limits/1 done); fusion B/D/X/Y 5 x 1000 clean (docs/results/bram/lockstep_fusion/fus_5x1000.log)
- [x] env/env_b13.sh, env/versions.env (GCC, Vivado, MCY, Spike commit filled from repo notes)
- [x] b13b_results.md kernel count corrected (12 kernels, 288 unique runs)
- [x] close_limits/3 closed (b13c_limits.md)

## Open
- [x] LICENSE.NOTE removed
- [x] CI green on GitHub (run 48247428375, docs/results/ci_run.txt), README badge is live
- [x] Fresh checkout lint/pytest/sim/sva/formal/cov/mutants green in CI. Not covered by CI: core rebuild from the patch chain
- [x] SPDX headers added at end of file (keeps line numbers); CI green after (run 48249682660)
- [x] Demo GIF: docs/media/demo.gif (script: docs/demo_script.md)
- [x] Spike directed 50/50 and MPRV 2/2 on the BRAM core (config A, own VM): docs/results/bram/bram_directed_A.log, bram_mprv_A.log; configs B, D, X: independent sandbox run (Verilator 5.020, Spike 8d3aef6), docs/results/bram/sandbox_directed/
- [x] 12-point MMU Vivado sweep rerun 2026-12-09 (fpga/runs v15..v26, raw reports in repo). The 2026-12-07 raw reports stay missing but are superseded
- [x] close_limits /2, /5, /6 run: 14/15 mutants killed (m15 survives at system level, killed at unit level), revert control fails t_fused_mmu and t_fused_mmu2 and passes with the patch; the 0x1900 sweep gap is the UART store at PA 0x80000000 (docs/results/close_limits_*.log)
- [x] Reproduce path: env/env_b13.sh defaults to CORE=$HOME/core_b11c and can be overridden (`CORE=/path/to/core_b11c source env/env_b13.sh`); the zip has the core at ../core_b11c
- [x] `git tag v1.0-release`
