## FAST START (B14 release packaging, 2026-12-09) - READ FIRST
- Done: README.md, docs/writeup.md, docs/arch.svg, docs/resume_bullets.md, docs/release_checklist.md, scripts/print_scorecard.py (19/19 rows OK, run this session). No RTL/sim/Vivado run in B14.
- Open before tagging v1.0-release: docs/release_checklist.md (CI never run on GitHub, license decision MIT core vs Apache-2.0, SPDX headers, demo GIF, `make all` from fresh clone, missing raw Vivado reports, NEEDS-RUN scripts in close_limits/). Delete LICENSE.NOTE (LICENSE is real now).
- B13d BRAM section below is still current.

## FAST START (B13d BRAM, 2026-12-09) - READ FIRST
- Details: docs/results/b13d_bram.md. Patch: rtl/core_patches/bram/bram_inference.diff (apply to core_b11c rtl; patched copy = ../core_bram_patched). 128 KiB BRAM memories, 64 RAMB36.
- Done on the patched core: timing A at 14/14.5/15 ns and B/C/D/X at 18 ns closed (default flow); 288/288 sweep rows identical to original; lockstep A/C/D 5x1000 clean; fusion B/D/X/Y 100 programs clean; Spike directed 50/50 + MPRV 2/2.
- Known: 13 ns closes only with EXPLORE=1 (+0.014); not claimed. Single-seed Vivado.
- Not in this zip: raw reports of the 2026-12-07 Vivado runs (core_B14, MMU sweep points); only the pasted numbers in docs/results/sweep/sweep_vivado_from_pasted.csv and b13b_results.md. Missing LICENSE (only LICENSE.NOTE). HANDOFF.md below this section is stale (B11c progress 6, Dec 6): B11c/B12/B13 status is in docs/results/b11c_wrapup.md, b12_summary.md, b13b_results.md, b13c_limits.md.
- Env: Linux VM (~/rv32_sv32_mmu, CORE=~/core_b11c, SPIKE), Windows VM Vivado 2026.1 (C:\work\rv32_sv32_mmu, EXPLORE env switch in fpga/tcl/build_batch.tcl).
# HANDOFF — rv32_sv32_mmu

## FAST START (B11c progress zip 6) — READ FIRST
- Details: docs/results/b11c_progress6.md. GENFAIL seed 104 idx 13 FIXED (rand_rt.c: any fetch fault demand-maps a code page). randcheck passes.
- Fixed engine, B/D/X/Y, fusion criterion: seed 104 idx 0-21 22/22 PASS, seed 105 idx 0-21 22/22 PASS, seed 101 idx 20-41 22/22 PASS; 66 programs per config, 0 DIV, 0 GENFAIL (~1.3% of the acceptance target).
- standalone_checks.sh: D,X 15/15; B,Y 14/15 and A,C worse = script expects FUSION=1+ISOL=1 (t_hpm_isol fails on ISOL=0, idiom checks fail on FUSION=0). Not a regression.
- STILL OPEN: full randlock 5 x 1000 x 4 configs (VM; `CONFIGS="B_fusion_only D_proposed X_fusion_isol_br Y_fusion_br" CORE=.. SPIKE=.. make randlock`), mutants on corrected core, first-version-fix control re-run, Finding 1 decision.

## FAST START (B11c progress zip 5) — READ FIRST
- Details: docs/results/b11c_progress5.md. Env rebuilt (apt verilator 5.020 + gcc-riscv64-unknown-elf + dtc + libboost; clone core, checkout 30fa157, patches b8b,b9a,b9b,b9c,b11c; Spike d56c7ec built in 5 x <=280 s chunks).
- B11b partial on B,D,X,Y: seed 103 idx 0-22 all PASS; seed 104 idx 0-21: 21 PASS + 1 GENFAIL (idx 13: engine M handler loads from virtual mepc 0x20004ff8 -> Spike load access fault; generator/engine bug, fix first). 0 RTL DIV so far. <1% of the acceptance target.
- standalone_checks.sh: D 15/15, X 15/15, Y 14/15 (t_hpm_isol, likely ISOL=0, undiagnosed). B not run.
- STILL OPEN for B11c: fix GENFAIL, full randlock (5 x 1000 x 4 configs, VM), mutants on corrected core, first-version-fix control re-run.
- Gotcha: `rand_prog.py gen --out DIR` writes all 5000 programs; never `ls` it.

## FAST START (B11c progress zip 4) — READ FIRST
- Details: docs/results/b11c_progress4.md (+ logs). On the corrected core: directed suite 49 PASS + t_nonleaf_adu_bits (Finding 1) and MPRV 2/2 on all 7 configs (A,B,C,D,X,Y,Z; B/D/X carried from progress3); Yf now COMPLETE; core lockstep 92/92 x7; smode 15/ifetch 9/dmem 16/sfence 12 on all 7; negative control (fix 1 reverted) fails t_fused_mmu and t_fused_mmu2 on Yf.
- **Done later in this session**: C/D label swap fixed; fusion criterion decided (strict store/csr/trap + final regs + final mem, see progress4 Update); B11a on B_fusion_only 51 PASS + 1 XFAIL.
- **B11a on B,D,X,Y: 51 PASS + 1 XFAIL each (fusion criterion). B11b smoke on B,D,X,Y: seed 101 N=20 and seed 102 N=30 all PASS.**
- **NOT run**: B11b full acceptance (seeds 101..105 x1000, VM), standalone_checks.sh, mutants on corrected core, B11b full acceptance. B11c: open only for the full B11b run, standalone_checks, mutants on corrected core.
- Env rebuild that worked: apt verilator 5.020 + gcc-riscv64-unknown-elf + device-tree-compiler + libboost-regex-dev; clone krss-94/riscv-fusion-isolation-pipeline, checkout 30fa157, apply b8b,b9a,b9b,b9c,b11c patches; Spike d56c7ec + `git submodule update --init`, `sed -i 's/-Werror\b//g' build/Makefile`, `make -s -j1 spike` in <=282 s chunks (4 chunks). Stage suites: copy b9b/sw/test/stage_dmem and b9c/sw/test/stage_sfence into the core's sw/test; scripts under rtl/core_patches/b*/scripts (SPIKE, GCC=riscv64-unknown-elf-gcc, OBJCOPY env; ORDERED=1 only FUSION_EN=0). Tests ~8-14 s each; run in <=285 s chunks with `xargs perl -e 'alarm 285; exec "bash","run_rtl.sh",@ARGV'`; MPRV: `BUILD=build_ss bash run_rtl_b.sh t_mprv_loadstore t_mprv_perms`.

## FAST START (B11c progress zip 3) — READ FIRST
- **Regression found and fixed**: b11c fix 1 (pend2 -> x0 when rd equal, done at ID) lost the ADD result when the fused LW faulted. Now done at WB capture, only if the primary write reaches WB. See docs/results/b11c_progress3.md. Patch regenerated: rtl/core_patches/b11c/b11c_fusion_pend2_pc.patch (apply after b8b,b9a,b9b,b9c).
- **Verified on corrected core, configs Bf, Df, Xf** (each: 50-test suite 49 PASS + t_nonleaf_adu_bits Finding 1; MPRV pair 2/2). **Yf(1,0,1) INCOMPLETE: first 13 tests pass, rest NOT RUN**; new sw/mmu/tests/t_fused_mmu2.c passes (and failed with the old fix).
- **NOT run on corrected core**: rest of Yf, FUSION_EN=0 configs, core lockstep 92/92 x5, stage suites (smode/ifetch/dmem/sfence), B11a/B11b on fusion, negative control reverting the corrected fix, fusion-aware per-commit compare, C/D label swap fix. Earlier B11c tables/negative-control notes in docs/results are STALE for fusion configs (old fix 1).
- Env: apt verilator 5.020 + gcc-riscv64-unknown-elf 13.2 + device-tree-compiler, Spike d56c7ec (+`git submodule update --init`, `sed -i 's/-Werror\b//g' Makefile`, build in <=285 s `make -s -j1` chunks, ~5 chunks). Build sim: `VEXTRA= REPO=$PWD bash rtl/core_patches/b9b/scripts/wc_build_b9b.sh <core copy> 1 0 0 simbin`. Suite: `make -s CC=.. OBJCOPY=.. OBJDUMP=..; make -s -f Makefile.ss ...; CORE=.. SPIKE=.. SIM=.. CYCLES=3000000 bash run_rtl.sh <tests>` (~14 s/test). Demand pool is 8 pages: DP(0..7) only.

## FAST START (B11c progress zip 2)
- **Resolved**: t_global_pages / t_sfence_va_asid fails = test fragility (4-entry DTLB, 5 live tags), NOT RTL; superseded by *_r2 (B10b). Correct suite = 49 tests + MPRV pair (build_ss). See docs/results/b11c_milestone1.md.
- **Done**: 51-test suite RTL-vs-Spike final state: Bf(1,0,0) 50/1, Df(1,1,0) 50/1, Xf(1,1,1) 50/1; only fail = t_nonleaf_adu_bits (Finding 1). Yf(1,0,1) in progress. Tables: docs/results/b11c_tables.md.
- **Env (works)**: apt verilator 5.020 + gcc-riscv64-unknown-elf 13.2 (needs apt-get update), Spike d56c7ec built with `perl -e 'alarm 285; exec @ARGV' make -s` chunks, tests linked with -Wl,--build-id=none (Makefile/Makefile.ss updated). Build sim: wc_build_b9b.sh <core copy> F I B simbin.
- **NOT done**: C/D label swap fix, fusion-aware per-commit lockstep, B11b randlock on fusion, core regression 92/92 etc with b11c patch, negative controls, extra directed tests, MMU-compatibility statement.

## PREVIOUS FAST START (older)
- **B11c IN PROGRESS (this zip)**: sw/mmu/tests/t_fused_mmu.c added (passes Spike + RTL, fixed core, FUSION_EN=1 and 0). Found+fixed 2 fusion RTL bugs (rtl/core_patches/b11c/: pend2 overwrite when rd equal; idiom-5 fault epc = ADD pc). Fusion core B_fusion_only, 53 tests RTL-vs-Spike: 48 PASS / 5 FAIL = Finding1 (expected), t_mprv_* x2 (need Makefile.ss build, not a result), **t_global_pages + t_sfence_va_asid UNEXPLAINED** (RTL-only CHECK_RTL stale-TLB checks; fail the same with FUSION_EN=0 and original linker -> not fusion; suspect my toolchain). Details: docs/results/b11c_results.md. NOT done: B11b random on fusion, other fusion configs, fusion-aware per-commit lockstep, stage suites on fusion, core 92/92 regression with the patch, mutants.
- B11c env notes: no sandbox bg jobs (killed when call returns; build in <=290 s foreground chunks). Ubuntu gcc needs `-Wl,--build-id=none` (else .bin starts with a note and RTL boots into garbage). link_mmu.ld now puts .rodata/.data before .pgcode (t_fused_mmu's 2 extra code pages overflowed 128K). Spike needs `git submodule update --init` (softfloat). Run: `CORE=<core> SPIKE=.. SIM=.. CYCLES=3000000 bash run_rtl.sh <tests>` ~14 s/test.
- **B11c STARTED**: see docs/results/b11c_results.md (fusion configs enabled in lockstep scripts; FUSION_EN=1 lockstep needs a fusion-aware compare before any result means anything).
- **OPEN / FLAGGED (carried into B11c): B11b acceptance run NOT done.** Full randlock (seeds 101..105 x 1000 x 3 configs) was not run (sandbox: 1 CPU, ~10 h). Run `nohup bash scripts/run_b11b_full.sh > full.log 2>&1 &` on the VM. Verified so far: randcheck, smoke 20/20 (A), FINDING1=1 control 5/30 DIV (patched: 0/30), 3 configs N=30 30/30. B11b is NOT closed until the full run is clean.
- Workflow docs live in this zip: workflow/rv32_sv32_mmu_roadmap.md, workflow/rv32_sv32_mmu_prompts.md (master preamble + block prompts), workflow/rv32_sv32_mmu_full_guide.md. Upload only the latest zip each chat.
- Current block: **B11b BUILT; smoke + positive control + 3-config 30-program run PASS (partial, see b11b_results.md); full acceptance run pending** (docs/results/b11b_results.md; host self-tests `make randcheck` pass). B11a DONE. Next: run `make randlock` (smoke first), triage, then B11c.
- One-command setup: on a copy of the core @30fa157: `patch -p1 < rtl/core_patches/b8b/b8b_core.patch && patch -p1 < rtl/core_patches/b9a/b9a_over_b8b.patch && patch -p1 < rtl/core_patches/b9b/b9b_over_b9a.patch && patch -p1 < rtl/core_patches/b9c/b9c_over_b9b.patch`
- Build: `VEXTRA= REPO=<repo> bash rtl/core_patches/b9b/scripts/wc_build_b9b.sh <core copy> 0 1 1 <name>` (FUSION_EN=0; `VEXTRA=-DB9A_TAP` for the tap; VEXTRA must be exported even if empty, else `unbound variable`)
- Check: `ORDERED=1 SPIKE=<spike> GCC=<gcc> OBJCOPY=<objcopy> bash rtl/core_patches/b9b/scripts/run_lockstep_dmem.sh <sim>` -> `=== DMEM PASS=16 FAIL=0 ===`; ifetch 9/9 (b9a script); then old lockstep 92/92 on 5 configs and `run_lockstep_smode.sh` 15/15 (both unchanged expected); B9c: copy `rtl/core_patches/b9c/sw/test/stage_sfence` into the core's sw/test, `ORDERED=1 SPIKE=.. GCC=.. OBJCOPY=.. bash rtl/core_patches/b9c/scripts/run_lockstep_sfence.sh <sim>` -> `=== SFENCE PASS=12 FAIL=0 ===`
- Active decisions: D1 MEM-stage DTLB (provisional), D2 IF-stage ITLB, D3 FUSION_EN=0 for paging work, D4 invalidate+re-walk, D5 CSR access check, D6 CSR commit in EX, D7 orphaned fetch requests + fetch-fault tag, D8 global freeze + MEM fault priority, D9 satp write kills in-flight walks + generation-checked fills (no satp freeze), D10 bare-metal test conventions
- Tools used for verified results (B9a, B9b, B9c): Verilator 5.020 (apt), Spike d56c7ec (built from source), riscv64-unknown-elf-gcc 13.2.0
- Details: docs/results/b9a_results.md, docs/results/b8b_results.md. Core source: github krss-94/riscv-fusion-isolation-pipeline @30fa157 (clone it; the zips carry only patched files).

## B11b STATE (BUILT; acceptance run pending)
- `make randcheck` (host, 22 s) passes; `N=20 SEEDS=101 CONFIGS=A_baseline CORE=.. SPIKE=.. make randlock` is the first real run, then 5 seeds x 1000 x 3 configs. FINDING1=1 is the positive control.
- Not run: any assembly/link of generated programs, any Spike/RTL comparison. Finding 1 fix exists only as a proposal patch (rtl/core_patches/b11b/), unapplied.
- Generator rules R1-R5 and the engine contract are in docs/results/b11b_results.md; keep them if the generator is edited.

## B11a STATE (DONE)
- `make lockstep` (env CORE=patched never-built core, SPIKE, CC, OBJCOPY, OBJDUMP): A, C, ablation each PASS=49 FAIL=0 XFAIL=1 (Finding 1). Run from a clean unzip.
- Streams reg/store/csr/trap compared separately in order; waived: mscratch writes, mstatush. UART-build-only (CHECK_RTL) behaviour is not covered: keep sw/mmu/run_all.sh too.
- Test bug fixed: t_asid_isolation (ASID reuse without sfence). B10b mutant score corrected to 14/15 (m15, replacement-policy only, survives).

## B10c STATE (DONE)
- sw/mmu/demo: demand-paging + U-kill demo. Check: `make -C sw/mmu/demo CC=.. OBJCOPY=.. OBJDUMP=..; cd sw/mmu/demo && CORE=<core> SPIKE=<spike> SIM=<sim> bash run_demo.sh` -> `=== DEMO PASS ... (31 lines) ===` on 3 FUSION_EN=0 configs.
- Open from B10b, still undecided: Finding 1 (pointer PTE U/A/D) and Finding 2 (no mscratch).

## B10b STATE (DONE; docs/results/b10b_results.md)
- 50 test files in sw/mmu/tests (2 superseded). RTL vs Spike: default build 47/48 (t_nonleaf_adu_bits = Finding 1), build_ss MPRV 2/2. No-MMU control fails 47/49 (the 2 passes are identity-map tests). Mutants 14/15 (corrected in B11a).
- Check: `make -C sw/mmu CC=.. OBJCOPY=.. OBJDUMP=..; make -C sw/mmu -f Makefile.ss CC=.. OBJCOPY=.. OBJDUMP=..; cd sw/mmu && CORE=<core> SPIKE=<spike> SIM=<sim> bash run_all.sh` (run_all.sh itself is new; its member scripts are what produced the results; ~10+ min, run in background).
- Mutants: `REPO=$PWD CORE=<patched, never-built core copy> WORK=/tmp/m python3 verif/mutation/rtl_mutants_b10b.py mut` (after run_all.sh) -> 14 KILLED, m15 SURVIVED.
- OPEN DECISIONS: Finding 1 (pointer PTE U/A/D, sv32_ptw.sv:107), Finding 2 (no mscratch in core csr_file.sv).
- Sandbox: Spike d56c7ec at -O1 needs `sed -i 's/-Werror\b//g' Makefile` in build/. Never name a wc_build output `sim` (it deletes the core's sim/ dir).

## B10a STATE (built, run, packaged; results in docs/results/b10a_results.md)
- sw/mmu: crt0_mmu.S (M-boot to S, GPRs zeroed, bss clear), link_mmu.ld (128K RAM; page tables first in .bss; demand pool + S-trap stack after __bss_end), pt_build.c (map_4k/map_4m/build_identity_map/enable_paging/sfence_*), trap_s.S + trap_s.c (default demand-map handler, `s_trap_hook`, counters trap_count/last_scause/last_stval/last_sepc), rt.c (test_done, fail, m_fatal, UART only with -DUART_PRINT), 3 smoke tests.
- Check: `make -C sw/mmu CC=riscv64-unknown-elf-gcc OBJCOPY=riscv64-unknown-elf-objcopy OBJDUMP=riscv64-unknown-elf-objdump && cd sw/mmu && CORE=<core copy> SPIKE=<spike> SIM=<sim> bash run_smoke.sh` -> `=== SMOKE PASS=3 FAIL=0 ===` (needs a FUSION_EN=0 sim; run from sw/mmu). Convention: final x31 0x600D pass / 0xBAD0 fail; UART-free build for Spike, build/uart/ for RTL text only (D10).
- Verified: 3/3 on three FUSION_EN=0 configs; negative controls (no-MMU core, 4 software mutants, one of which survived until the boot test got sp/sscratch checks); handler disassembly reviewed.
- Not run: per-commit lockstep (B11a), FUSION_EN=1, permission/A-D/ASID/U-mode tests (B10b).
- Gotchas: Spike boot ROM leaves nonzero a0/a1/t0 (crt0 zeroes all GPRs); RTL UART is PA 0x80000000 (never use it in a Spike run); `-Wl,--no-warn-rwx-segments` needed on this gcc; page tables must be `.bss.pagetables` (a plain custom section name becomes PROGBITS and bloats the bin); make deletes intermediate ELFs unless `.SECONDARY` (already set).

## B9c STATE (built, run, packaged; results in docs/results/b9c_results.md)
- Bug in B9b found by t_sf_satp_kill: csrw satp (same ASID, new root) during a fetch walk let the walk fill the ITLB under the old root. Fixed (D9): `walk_kill` input on sv32_mmu_top driven by `ex_satp_wr`, asid_q/ppn_q freeze removed, generation counter checked at every fill (`B9C_ASSERT`, `dbg_stale_fill_cnt` must be 0, `dbg_stale_drop_cnt`). Traps/mret deliberately do NOT kill walks (t_sf_trap_in_walk).
- Verified: stage_sfence 12/12 on the three FUSION_EN=0 configs (8 vs Spike with ordered commit, 4 `t_sfx_*` self-checked because Spike flushes its whole TLB on every sfence/satp write); negative control on the B9b sim fails only t_sf_satp_kill; 8/8 planted mutants killed; dmem 16/16, ifetch 9/9, smode 15/15 x5, old 92/92 x5; standalone MMU sims 27/27; SVA 2/2; lint clean; mmu_top dp BMC30 clean (final RTL, 26 s).
- Not run: mmu_top rr mode, `make props`, formal mutants/covers and PDR for the new RTL (PDR: no result); rest of `make formal`; standalone_checks.sh; Vivado/timing (D1 provisional); fresh-clone rebuild; FUSION_EN=1 with paging (D3).
- Gotchas: Spike is -O0 in these runs; mutant runner needs about 600 MB of /tmp (a full disk looks like BUILD_FAIL); t_sfx_* expected values are hard-coded in the test headers (`# EXPECT xN=..`).

## B9b STATE (built and run; results in docs/results/b9b_results.md)
- Verified (this session): 16 stage_dmem tests vs Spike incl. ORDERED commit order on A/C/ablation; ifetch 9/9; smode 15/15 x5; old 92/92 x5; negative control 13/14 fail on the B9a sim; 6 of 8 ad-hoc mutants caught (2 equivalent).
- Bug found and fixed: B9a fetch-fault latch could survive a redirect when IF was stalled (D8); regression test t_dt_hammer2.
- Not run: standalone_checks.sh, Vivado/timing (D1 stays provisional until B13a), fresh-clone rebuild, FUSION_EN=1 with paging (D3).
- B9c scope left (all done in B9c, see B9c STATE): satp write serialization audit, sfence forms/ASID/global tests, stale-walk fill counter + assertion. The D side cannot be orphaned (pipe is frozen during a walk); the I side uses D7 orphaning.
- Gotchas: test code must not clobber s0,s1,s3,s10 or t3..t6 (handler temps); an S/U code page needs U=1 only for U-mode tests; core still treats unknown opcodes as no-ops (use `mret` in S-mode for an illegal instruction in lockstep tests); Spike `--instructions` must be large.

## STATUS TABLE
| Block | Status | Evidence |
|---|---|---|
| B0 audit + ADRs + skeleton | done | docs/audit_core.md, docs/decisions/ |
| B1 spec v1.0 + Python model | done | docs/arch_spec.md, model/, 6 pytest pass; Spike Svade probe only (no model-vs-Spike translation sweep) |
| B2 sv32_perm | done | 6144/6144 exhaustive; sby bmc + induction + cover (z3) |
| B3 sv32_tlb | done | 25 directed checks; 12k-op random replay vs Python ref at 2/4/8 entries x 2 seeds |
| B4 sv32_ptw | done | 6 runs x 4000 vectors vs model, latency 1 and 1..3 |
| B5 sv32_ptw_arb + sv32_mmu_top | done | 8 concurrent I/D runs x ~3000 ops (arb 0/1, latency 1/3, sfence on/off, 2 seeds) 0 mismatches; directed D4/Svade test 14 checks |
| B6 coverage (pyvsc) | done, with limits | `make cov`: 12 runs x 12k translations + D4 = 144,014, 0 mismatches; pyvsc 124/132 bins (8 same_tag fills argued unreachable, not proven), 0 unexplained; Verilator line 97.5 / branch 97.6 / toggle 96.6. Sampled from trace after the run, not live. docs/results/b6_coverage.md |
| B7 formal | done, with limits below | `make formal` (201 s): perm bmc/prove/cover; arb BMC16+PDR (both modes); PTW BMC24+PDR (incl. a_idle_after_resp); TLB g0/g1/inv BMC20; TLB structural N=2 BMC16 + UNBOUNDED (abc `int`, run_int.sh), N=4 BMC16; tlb_inv UNBOUNDED (`int`, 46 s); **mmu_top: 12 properties, BMC depth 30, both arbiter modes** (in-RTL asserts under SV32_FORMAL_PROPS, wrapper formal/mmu_top_formal.sv, `make props` runs each alone). Unbounded for mmu_top / TLB g0,g1 / N=4: no result (pdr, int, ind all stall). |
| B7 SVA | done | sva/: 16 concurrent assertions bound into sv32_mmu_top, run under Verilator --assert (`make sva`); 2/2 planted mutants caught. Simulation-only (Yosys 0.33 cannot read them) |
| B7 formal covers | done | run_covers.sh: 17 original labels + perm's 9 statements + 3 TLB (c_replace_full, c_rr_wrap, c_same_tag_fill) + 11 top-level (fills, D4 re-walk ok / fault, sfence discard I and D, both sides need a walk, walk faults, perm fault, store ok) all reachable; planted impossible cover reported unreachable |
| B7 mutants | done | `make mutants`: 6 TLB + 8 PTW + 7 top-level planted bugs, 21/21 killed, 0 survived (verif/mutation/); the I-side twin of t5 is an equivalent mutant, so t5 is D-side |
| B7 CI file | written, not run | .github/workflows/ci.yml (pinned sby b21f778, yaml parses); has not run on GitHub |
| B7 summary | done | docs/results/verif_summary.md |
| B8a core retrofit: priv + S CSRs | done in RTL, lockstep NOT run | rtl/core_patches/b8a/ (patch + files), docs/results/b8a_results.md; csr_file unit TB 38/38; 107 old tests original-vs-patched sim: 106 identical, 1 explained diff; 24/24 directed tests (fail on original). No Spike here |
| B8b traps, delegation, sret/mret, ecall, sfence decode | done, paging off | rtl/core_patches/b8b/, docs/results/b8b_results.md, D6; 15 tests vs Spike 15/15 x 5 configs; old lockstep 92/92 x 5 |
| B9a ITLB + walker on fetch | done, verified: 9/9 ifetch vs Spike (+ordered), 92/92 x5, smode 15/15 x5 | rtl/core_patches/b9a/, docs/results/b9a_results.md, D7 |
| B9b DTLB in MEM, precise D faults | done, verified: dmem 16/16 vs Spike (+ordered), regressions unchanged, mutants 6/8 (2 equivalent) | rtl/core_patches/b9b/, docs/results/b9b_results.md, D8 |
| B9c satp/sfence serialization, stale-walk safety | done, verified: sfence 12/12 (8 vs Spike ordered + 4 self-checked), neg. control 11/12, mutants 8/8, regressions unchanged | rtl/core_patches/b9c/, docs/results/b9c_results.md, D9 |
| B10a bare-metal boot, page tables, S handler, smoke | done, verified: smoke 3/3 on 3 FUSION_EN=0 configs vs Spike final state, 4 software mutants + no-MMU control | sw/mmu/, docs/results/b10a_results.md, D10 |
| B10b directed suite | done: 47/48 + MPRV 2/2 (build_ss) vs Spike final state, no-MMU control, mutants 14/15 (corrected in B11a); 2 open RTL bugs | docs/results/b10b_results.md |
| B10c demand-paging demo | done: Spike and RTL UART logs identical on 3 FUSION_EN=0 configs; no-MMU control fails | docs/results/b10c_results.md |
| B11a MMU lockstep | done: 49 PASS + 1 XFAIL on each of 3 FUSION_EN=0 configs | docs/results/b11a_results.md |
| B11b random lockstep | built; host self-tests pass; NOT run vs Spike/RTL | docs/results/b11b_results.md |

## VERIFIED vs NOT VERIFIED
- Verified (run here): everything marked done above.
- Formal assumptions (PTW): memory answers >= 1 cycle after mem_rd and within 3 cycles; one outstanding read; inputs idle in the reset cycle (async2sync artifact). TLB: inputs idle in reset cycle; superpage matching is covered only by directed and replay sims.
- mmu_top is verified standalone against the model only; it is NOT integrated into the core. Fault-latch release (request must drop), satp stability during a walk, and "hold request fields until done" are caller contracts, tested by the TBs but not formally proven.
- NOT run: cocotb test (needs newer Verilator), MCY, pyuvm, Vivado, anything on the core beyond a successful baseline build.
- Svade probe (Spike d56c7ec): S-mode load from A=0 leaf traps cause 13, PTE unchanged, for rv32im_zicsr / _svade / _svadu / _zicclsm with --priv=msu.
- Tooling: sby's abc-engine wrapper crashes with Yosys 0.33 (KeyError 'asserts'); formal/run_abc.sh generates the AIGER with sby and runs yosys-abc bmc3/pdr directly. z3 stalls on the TLB wrapper. Yosys 0.33 cannot parse `import pkg::*;` (scripts/flatten_pkg.py) and mis-handled a multi-label `case` in a formal reference (use plain assigns).

## CORE BASELINE BUILD NOTES (working copy only; your repo untouched)
Verilator 5.020 needed: no --trace-saif; delete the `lint_on/off UNOPTPUBLIC` lines in core_top_pipelined.sv; add -Wno-fatal (LATCH warning in muldiv_iter.sv:141); tb_pipeline.cpp peeks at u_ex_mem internals that this Verilator names differently. With those changes `build_pipeline.sh 0 0 0` (FUSION_EN=0) built a working binary. No test was run on it. On your VM (newer Verilator) none of this should be needed.

## OPEN BUGS / TODO
- Formal covers do not include TLB replace-when-full, the D4 re-walk, or top-level "no PA on fault" (simulation only). Prompt's "kill returns to IDLE" property not checked.
- Back-to-back sfences (period < 8 cycles in the TB) starve walks; document as a core-side rule at integration.
- run_lockstep_pipeline.sh sorts traces before diff (order-insensitive); add an ordered mode before B11a.
- Preamble gotchas stale vs source: sub-word stores implemented; UART alias fixed.
- LICENSE: fetch Apache-2.0 text (LICENSE.NOTE); core repo is MIT — decide.
- tb/ptw and tb/tlb random vectors mostly miss/fault; tb/mmu generator is biased to mapped leaves (use it as the model). Fetch-side OK outcomes are still a minority (X bit rarely set).

## KNOWN GOTCHAS FOR THE NEXT BLOCK
- sv32_tlb: ENTRIES must be a power of two; sfence > inv > fill priority.
- sv32_ptw: caller must handle satp.MODE=0 and M-mode bypass; PTW assumes mem response >= 1 cycle after mem_rd.
- Fused LW reports ADD pc/instr; EX/MEM clear tied 0; CSR writes commit in WB (audit §e).

## B7 CONTRACTS the core integration (B8+) MUST honour  (found/proved in B7 formal)
1. Hold `*_req_valid` + request fields + satp/priv context stable until `*_done` (assumed C1 in mmu_top_formal.sv). A walk can OUTLIVE a done request: if another entry completes the request (multi-match after a D4 invalidate) the re-walk still returns and fills. That is safe (fill uses the walk's own VPN), but a core "flush/kill" must not assume the walker stops.
2. The PTW has NO kill port. A walk always runs to completion (a_progress <= 18 cycles, a_idle_after_resp). The kill substitute is stale-discard at the top (sfence during a walk => no fill, no fault latch; proved a_*_no_stale_fill / a_*_no_stale_fault). A trap/redirect retrofit must hold the request or tolerate the late fill; do not add a kill without re-proving.
3. After a fault-done the request must drop for >= 1 cycle before the next one (C2).
4. `i_pa` / `d_pa` are NOT gated on fault. Use them only when `done && !fault`. Proved: done && !fault && paging on => TLB hit with permission OK (a_*_done_ok); a latched walker fault => nothing cached for that VA (a_*_flt_no_entry, under contract 5).
5. PAGE-TABLE CONSISTENCY (RISC-V rule: changing page tables requires sfence.vma). Without it the formal run finds multi-match counterexamples (CONTRACT=0 ./formal/run_props.sh: a_no_same_tag_fill fails at depth 14, a_d_flt_no_entry at 15): e.g. a global and a non-global entry for the same VA once satp.ASID flips back. The TLB still overwrites a same-tag fill in place and never holds duplicate tags (a_victim_same, a_no_dup: proved unbounded for N=2). a_no_same_tag_fill and a_d_flt_no_entry hold only under the assumption m_tables_consistent (sv32_tlb.sv, SV32_FORMAL_TABLES_CONSISTENT): a fill never overlaps a different cached entry that could match the same lookup.
6. sfence storm (every 5-9 cycles in the TB) starves walks: starvation, not a wrong answer.

## Not done (B7 closed with these limits)
- Unbounded proofs for mmu_top, TLB g0/g1 and N=4 (BMC only: mmu_top depth 30, g0/g1 depth 20, N=4 depth 16).
- PyUVM, cocotb (needs a newer Verilator than 5.020), live pyvsc sampler, MCY, Vivado, Spike lockstep. ci.yml parses but has not run on GitHub.

## B8a (core retrofit part 1) — read before B8b
- Files: `rtl/core_patches/b8a/{rtl/csr_file.sv, rtl/core_top_pipelined.sv, b8a_core.patch}`; tests `sw/test/stage_smode/` (copy into the core's sw/test); `tb_unit/tb_csr_file.sv`; scripts `difftest.sh`, `b8a_checks.sh` (env vars, see headers). Decision D5. Full results and caveats: docs/results/b8a_results.md.
- Apply: from the core root `patch -p1 < b8a_core.patch` (work on a copy of ~/ooo).
- YOUR TODO before trusting B8a: build the patched core, run `harness/run_lockstep_pipeline.sh` (expect the old pass count, e.g. 92/92) and `run_all_configs.sh` for all five configs, then `b8a_checks.sh`-style expected-value checks for the two new tests. Expected differences from Spike are listed in b8a_results.md (medeleg mask, sepc/stvec masks, unimplemented CSRs). The only known trace change vs the original core is t_fusion_muldiv_isol_branch's third mhpmcounter4 read (stale forward removed).
- B8b hooks: csr_file `priv_we/priv_wdata` (tied 0 in core), outputs `priv, mstatus, medeleg, stvec, sepc, scause, stval, satp`. csr_file has NO write path yet for hardware updates of mstatus/sepc/scause/stval; B8b must add it (trap path currently only writes mepc/mcause/mtval).
- Gotcha: a CSR op's rs1=x0 test uses `ex_rs1_addr`; keep it correct if fusion/decode changes rs1_addr_in.
- Sandbox note: Spike was not available in the B8a session; Verilator 5.020 needed the workarounds listed under CORE BASELINE BUILD NOTES plus `--public-flat-rw` and a SAIF stub.
