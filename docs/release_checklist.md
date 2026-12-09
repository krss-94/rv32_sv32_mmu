# Release checklist v1.0-release (reconciled 2026-12-09 against the final zip)

## Done (evidence in repo)
- [x] README.md, docs/writeup.md, docs/arch.svg, docs/resume_bullets.md; `python3 scripts/print_scorecard.py` 20/20 rows OK
- [x] LICENSE (Apache-2.0 text present)
- [x] BRAM core: patch rtl/core_patches/bram/bram_inference.diff, docs/results/b13d_bram.md, patched core copy, Vivado summaries fpga/runs/*/summary.txt (v5..v14)
- [x] BRAM core verified: 288/288 sweep rows identical; lockstep A/C/D 5 x 1000 clean (= close_limits/1 done); fusion B/D/X/Y 100 programs clean (docs/results/bram/lockstep_fusion/rand_fus/rand_summary.json)
- [x] env/env_b13.sh, env/versions.env (GCC, Vivado, MCY, Spike commit filled from repo notes)
- [x] b13b_results.md kernel count corrected (12 kernels, 288 unique runs)
- [x] close_limits/3 closed (b13c_limits.md)

## Open
- [ ] `rm LICENSE.NOTE` (still in the zip; the earlier rm never ran)
- [ ] CI: ci.yml has never run on GitHub; push, get a run, replace the README badge
- [ ] Fresh-clone `make all` (+ core rebuild from the patch chain); last full pass predates Finding 1 and BRAM
- [ ] SPDX headers: 0 of 405 source files have one. Not auto-added: tlb mutant analysis refers to sv32_tlb.sv by line/cell numbers, so adding a header line to rtl/mmu would invalidate it
- [ ] Demo GIF/video (sw/mmu/demo, docs/demo_script.md)
- [ ] Spike directed 50/50 and MPRV 2/2 on the BRAM core: terminal only, no log file
- [ ] Raw Vivado reports of the 2026-12-07 runs (core_B14, MMU 4x4/8x8): not in the zip, only pasted numbers
- [ ] close_limits/2, /5, /6 not run; /6 refers to 12 data-kernel sweep rows where RTL differs from Spike by 0x1900, unresolved
- [ ] Reproduce path: env/env_b13.sh uses CORE=$HOME/core_b11c; the zip has the core at ../core_b11c
- [ ] `git tag v1.0-release`
