# B11c progress 6 (continues progress5; same env: core @30fa157 + b8b,b9a,b9b,b9c,b11c, Verilator 5.020, gcc 13.2.0, Spike d56c7ec, 1 CPU)

## 1. GENFAIL seed 104 idx 13: diagnosed and fixed (engine bug in sw/mmu/rand/rand_rt.c, NOT an RTL result)
Spike log: S-mode `jalr` to VA 0x20004ff8 (the 4 MiB-alias fetch, op 'sup') took 3 instruction page faults; the engine's fault handler then demand-mapped the page with a DATA pool page (is_code() only recognised the 0x5000_0000 code region), so Spike fetched 0x0000f6e8, took an illegal-instruction trap to M, and the M service handler read mepc physically -> load access fault -> x31=0xBAD0.
Fix (rand_rt.c, both demand-map sites): `code = (cause == 12) || is_code(va)`, i.e. any instruction-fetch fault gets a code page. A first attempt (not aligning misaligned superpages on fetch) did NOT fix it and was dropped (wrong hypothesis).
Verified: idx 13 PASS on B,D,X,Y; `make randcheck` passes (9/9 tests, host handler 0 failures, checker 5000 programs 0 violations). The checker model (rand_check.py) was not changed.
Applied in a COPY of the tree (preference: no in-place edits while experimenting) -> this zip.

## 2. B11b random lockstep vs Spike with the fixed engine, B/D/X/Y, fusion criterion (strict store/csr/trap in order + final regs + final mem). PARTIAL.
| Run (fixed engine) | Programs | Result | Events |
|---|---|---|---|
| seed 104 idx 0-21 (all 4 configs) | 22 | 22 PASS, 0 DIV, 0 GENFAIL | 1,537,452 |
| seed 105 idx 0-21 (all 4 configs) | 22 | 22 PASS, 0 DIV, 0 GENFAIL | 1,492,994 |
| seed 101 idx 20-41 (all 4 configs) | 22 | 22 PASS, 0 DIV, 0 GENFAIL | 1,528,090 |
Earlier, on the pre-fix engine (progress5): seed 103 idx 0-22 all PASS (valid for that engine; not re-run on the fixed one).
Total so far on the fixed engine: 66 programs per config of the 5000 target (<1%).

## 3. standalone_checks.sh (15 bins, clean untapped sims) across configs (FUSION,ISOL,BR)
| Config | Result |
|---|---|
| D (1,1,0), X (1,1,1) | 15/15 |
| B (1,0,0), Y (1,0,1) | 14/15, only t_hpm_isol (idle-cycle counter flat 0) |
| C (0,1,0) | 8/15 (7 fusion-idiom checks fail) |
| A (0,0,0) | 7/15 (those 7 + t_hpm_isol) |
Reading: t_hpm_isol fails on exactly the ISOL=0 configs (A,B,Y) and the fusion-idiom checks fail on exactly the FUSION=0 configs (A,C). The script's expected values assume FUSION=1 and ISOL=1, so Y/B 14/15 is a config-expectation mismatch, not a regression. This is a pattern over 6 configs, not a check against the RTL source.

## NOT run
B11b seeds 101..105 x 1000 on B,D,X,Y (~17 h on 1 CPU; run on the VM); mutants on the corrected core; first-version-fix control re-run; formal/cov regressions with the b11c patch; Finding 1 decision.
