# B11b — random programs + random page tables (lockstep closure): BUILT, NOT YET RUN AGAINST SPIKE/RTL

**Status:** generator, engine, checker, harness and host self-tests are written and pass on the host. The sandbox that wrote them had no Spike, no riscv gcc and no Verilator, so **no program has been assembled, and nothing has been compared with Spike or the RTL.** The acceptance numbers (seeds 101..105 × 1000 programs) are still to be produced on your VM.

## What exists
| File | Role |
|---|---|
| `tb/lockstep/rand_prog.py` | seeded generator (`gen`), emitter with operand validation + lint, builder, runner (Spike once, RTL per config, B11a `compare`), failure grouping, delta-debug shrinker, `run/repro/runasm/gen/check` |
| `tb/lockstep/rand_check.py` | independent checker: replays each program's events against a never-evicting Sv32 TLB model (spec sfence rules, ASID tags, global entries, rule D4) vs a fresh walk, plus memory-safety and Finding-1 invariants |
| `sw/mmu/rand/rand_rt.c`, `rand_hw.h` | engine: table builders, PTE/L1 helpers, seeded page-fault handler (skip / demand-map / fix A,D with or without sfence / fix perms / toggle SUM,MXR) |
| `sw/mmu/rand/rand_stubs.S` | trimmed `u_stubs.S` (u_page, pg_a..pg_c, run_u, callv): frees 20 KiB of the 128 KiB RAM |
| `tb/lockstep/run_rand_mmu.sh`, `make randlock` / `make randcheck` | wrapper (reuses the tapped sims of `make lockstep`) / host self-tests |
| `tests_py/test_rand_prog.py`, `tests_py/host_rp/` | generator/checker tests; x86 `-m32` freestanding test of the real `rand_rt.c` + `pt_build.c` |
| `rtl/core_patches/b11b/finding1_ptw_nonleaf_uad.patch` | **proposal only, not applied, RTL part not run**: Finding 1 fix (PTW) + model rule (model tests 6/6 pass with it) |

Build: runtime objects are compiled once (`pt_build.c` with `-DPT_L0_POOL=10`, `crt0_mmu_ss.S` because MPRV needs the sscratch variant), each program is one generated `.S` linked against them.

## Ops generated
loads lw/lh/lhu/lb/lbu and stores sw/sh/sb at aligned offsets of 13 initialised word offsets per page; pointer-chasing loads; TLB-capacity loops (3–12 pages, loads/stores); fetch from 8 code VAs (+0 and +0xFF8, i.e. across a page boundary) and from a 4 MiB alias; U-mode load/store/fetch via `run_u`; MPRV load/store (MPP 0/1/3) via the M service; SUM/MXR set/clear; satp switches over 2 roots × ASIDs 0..3; sfence.vma in all four forms (also register-holding-zero variants); PTE rewrites by plain stores followed by a covering sfence (all/va/va+asid/asid per ASID the root may have cached under, or none when the root was never active); L1 invalidate/restore/4 MiB leaf/misaligned leaf; ALU, mul/div/rem filler; forward branches over 1–3 ops. Tables: per root 2 of 3 data regions with 3–8 random-flag pages, 0–2 4 MiB leaves (15% misaligned), shared code region, shared global (G) region, shared U stub page, unmapped probe regions demand-mapped by the handler. Flags are random incl. A=0, D=0, W-without-R, X-only, U, RSW bits, pointer-shaped leaves.

## Generator rules (a violation = false divergence)
R1 every PTE rewrite gets a covering sfence; R2 an ASID is never reused by another root without an sfence; R3 L1 rewrites are followed by `sfence.vma zero,zero`; R4 no pointer PTE with U/A/D (Finding 1), no mscratch, leaf PPNs only into the demand pool / pg pages, 4 MiB leaves never R=W=X=0; R5 stores reach only pool pages (4 MiB leaves only through the pool alias VA), naturally aligned accesses, no bare-mode (satp=0) phases, no unaligned cross-page access. The handler's A/D-only edit without sfence relies on rule D4.

## Verified on the host (this session)
- `make randcheck` (22 s): 9/9 generator/checker tests; host handler test 3000 programs × 80 steps, 0 failures (≈107k retries, 108k skips, 6k RA-returns, 64k faults fixed); checker on 5000 programs (seeds 101..105 × 1000): 0 violations; avg 3.8 KB and 89 ops per program, 425k accesses, 71k sfences, 29k PTE rewrites, 7k L1 rewrites, 20k satp writes.
- Controls: checker flags stale TLB results when the sfence after a PTE rewrite is deleted (≥25/100 programs) and when the ASID-reuse flush is deleted (≥5/150); host handler test fails on 3 planted handler mutants (no retry guard, wrong PA class for code, no pointer-U/A/D repair).
- Bugs found by these tests in my own code: stale saved-pointer table across host iterations (fixed: reset in `rp_setup`), weak first sensitivity of the checker (fixed: touch → rewrite → probe correlation in `gen`).

## Not verified (honest list)
1. Nothing here was assembled or linked with riscv gcc; the lint validates operand shapes but not that `as`/`ld` accept every line, nor the RAM budget (link-script ASSERT; a failure is reported as GENFAIL, never as a pass).
2. No Spike/RTL comparison, so the acceptance table is empty; GENFAIL (Spike did not finish cleanly or ended 0xBAD0) is reported separately and means a generator/engine bug, not an RTL bug.
3. The handler model in `rand_check.py` is not the real handler; handler edits are argued sound (sfence va, or A/D-only under D4), not model-checked.
4. Spike's behaviour for RSW bits, W-without-R at L1 superpages, and U/G combinations is assumed to follow the spec; if Spike disagrees with the spec the divergence will appear on all configs including the no-MMU-independent ones, so run the generator once on a core you trust before blaming the RTL.
5. m15 (TLB replacement pointer) is still only catchable by TLB-level/formal checks; random lockstep cannot see a replacement-policy-only change.

## Run
```
make randcheck                                   # host only, 22 s
N=20 SEEDS=101 CONFIGS=A_baseline CORE=<core> SPIKE=<spike> make randlock       # smoke first
CORE=<core> SPIKE=<spike> make randlock          # 5 seeds x 1000 programs x 3 configs (long: run in background)
FINDING1=1 N=30 SEEDS=101 CONFIGS=A_baseline ... make randlock   # positive control: must DIVERGE while Finding 1 is open
python3 tb/lockstep/rand_prog.py repro --seed S --idx I --shrink 80 --spike .. --sim A_baseline=<sim>   # minimise a divergence
```
Expected first outcomes: GENFAIL on the smoke run = fix the generator first (look at `/tmp/rand_mmu/<seed>_<idx>/p.S` and the printed reason). After a clean smoke run the `FINDING1=1` control must diverge at the faulting load (like B11a's XFAIL); if it does not, the generator does not reach the pointer-PTE path and the main run is not trustworthy.

## First run against Spike/RTL (session after the build) — PARTIAL
Tools: Verilator 5.020 (apt), riscv64-unknown-elf-gcc 13.2.0 (apt), Spike d56c7ec (-O0, built with the Werror sed + `git submodule update --init berkeley-softfloat-3`), core @30fa157 + b8b..b9c patches. 1 CPU.
- **Bug found and fixed (first real assemble):** `sw/mmu/rand/rand_stubs.S` line 2 contained `pg_s*/pg_m*` inside a `/* */` comment; the `*/` ended the comment early and `as` failed. Reworded. (Section "Not verified" item 1 was right to worry.)
- `make randcheck`: pass (same numbers as above).
- Smoke `N=20 SEEDS=101 CONFIGS=A_baseline`: PASS=20 DIV=0 GENFAIL=0, 1.37M events compared (~3 s/program).
- Positive control `FINDING1=1 N=30 SEEDS=101 A_baseline`: PASS=25 DIV=5 GENFAIL=0; all 5 in ONE group "trap/value mismatch/cause13" (idx 5, 9, 11, 16, 18) => generator reaches the pointer-PTE path. Not yet shrunk with `repro --shrink 80`.
- 3 configs, no FINDING1, `N=30 SEEDS=102`: PASS=30 DIV=0 GENFAIL=0 (2.06M events; ~7 s/program for 3 configs).
- NOT done: the acceptance run (seeds 101..105 x 1000 x 3 configs, est. ~10 h on 1 CPU), shrinking, Finding 1 decision/patch application, regression reruns after a patch.
- Shrunk (`repro --shrink 80`, ~4 min): FINDING1=1 seed 101 idx 5 -> 4132-byte program, ~160 asm lines; sig "trap/value mismatch/cause13"; saved in `docs/results/b11b_shrunk/`. It ends in a pointer-chasing `lw` loop after an `rp_l1_op` rewrite (op 4) with `sfence.vma zero,zero`, i.e. the Finding 1 path. Not yet minimised below that by hand.

## Finding 1 patch evaluated on a scratch copy (patch NOT applied in this tree)
`finding1_ptw_nonleaf_uad.patch` applied to a copy of the repo; core sim rebuilt from it (A_baseline, md5 98910b8e... vs 900237d4... unpatched).
- `pytest tests_py`: 15 passed. `verilator --lint-only -Wall` on the MMU top: clean.
- `scripts/run_sim.sh` (standalone MMU sims): ALL SIM PASS (27 runs), D4 14/14.
- Positive control `FINDING1=1 N=30 SEEDS=101 A_baseline`: unpatched DIV=5, patched **PASS=30 DIV=0 GENFAIL=0** (same programs, same 2,073,518 events).
- B11a directed lockstep, A_baseline only: PASS=49 FAIL=0 XFAIL=0 **XPASS=1** (t_nonleaf_adu_bits now matches Spike). expected.json still lists it as XFAIL: move it out if the patch is adopted.
- NOT run on the patched RTL: configs C and D, formal (`make formal`, props, mutants, covers), SVA, full randlock, sw/mmu/run_all.sh, FINDING1=0 random runs of any size.
