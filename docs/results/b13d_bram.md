# B13d: BRAM-inferred core (128 KiB memories)

Date 2026-12-09. Same core as B13b (core_b11c) plus rtl/core_patches/bram/bram_inference.diff (imem/dmem/PTW reads registered so Vivado infers BRAM; dmem read holds on stall via a hold register). Part xc7a100tcsg324-1, Vivado 2026.1, default flow, one seed per point, MEMHEX=20000. Raw summaries: fpga/runs/*/summary.txt (tags core_bram_*). Sim/lockstep logs: docs/results/bram/.

## Area
Config A, 14 ns: 64 RAMB36 (47.4% of 135), 44 LUTs as distributed RAM, 3372 Slice LUTs (fpga/runs/run_20261209_v5/util.rpt).

## Timing (WNS ns)
| Config (F,I,B) | Period | WNS | WHS |
|---|---|---|---|
| A (0,0,0) | 14.0 | +0.168 | +0.098 |
| A | 14.5 | +0.107 | +0.097 |
| A | 15.0 | +0.380 | +0.097 |
| A | 13.5 | -0.635 | +0.087 |
| A | 13.0 | -0.230 | +0.097 |
| A | 13.0, EXPLORE=1 flow | +0.014 | +0.097 |
| B (1,0,0) | 18.0 | +0.312 | +0.097 |
| C (0,1,0) | 18.0 | +0.526 | +0.097 |
| D (1,1,0) | 18.0 | +0.383 | +0.097 |
| X (1,1,1) | 18.0 | +0.166 | +0.097 |
Default flow does not close 13 ns or 13.5 ns; 13 ns passes only with the Explore flow (EXPLORE=1 in build_batch.tcl) by 0.014 ns. WNS is not monotonic in period (13.5 ns worse than 13.0 ns): placement noise, single seed. Worst 13 ns path: dmem BRAM output -> load align -> WB forward -> branch compare -> ID/EX clock-enable (fo 216), 15 logic levels, 63.8% routing. Operating point claimed: 14 ns (config A).
The previous 64 KiB LUT-RAM core numbers (B13b / B13a) are a different memory size and are not directly comparable.

## Equivalence to the unpatched core
- Full TLB sweep grid (12 points x 24 kernel/mapping runs): 288/288 rows identical (cycles, ITLB/DTLB hit/miss, ptw_reads, checksum, status): docs/results/bram/sw_base.csv vs sw_bram.csv.
- Lockstep vs Spike, configs A_baseline/C_isol_only/D_isol_scope_ablation: seeds 101-105 x 1000, PASS=1000 DIV=0 GENFAIL=0, exit=0 (docs/results/bram/seed_10*.log).
- Directed suite vs Spike on the patched core: 50/50 and MPRV 2/2 (config A, from the session log; no log file in this zip).
- Fusion configs B/D/X/Y lockstep, seeds 101-105 x 1000: PASS=5000 DIV=0 GENFAIL=0, 343,206,698 Spike-side events (docs/results/bram/lockstep_fusion/fus_5x1000.log).

## Not measured
Vivado for the BRAM core at I/D other than 4/4; BRAM core with fusion at periods other than 18 ns; BRAM-core 1000x5 lockstep on fusion configs; Vivado beyond config A at 14 ns (that point was run under 4 placement variants: WNS +0.168 to +0.317 ns, vivado_placement_variants.txt).

## Placement variants (2026-12-10)
Default flow, `PLACE_DIR` selects the place_design directive (empty = default). Variants, not random seeds. Data: docs/results/bram/vivado_placement_variants.txt (config A, 14 ns) and vivado_fusion_variants_raw.txt (B/D/X, 18 ns). Raw reports: fpga/runs/run_20261210_v1..v16.
- Config A at 14 ns: WNS +0.168 / +0.258 / +0.271 / +0.317 ns.
- Fusion B at 18 ns: +0.312 / +0.564 / +0.353 / +0.383. D: +0.383 / +0.086 / +0.271 / +0.130. X: +0.166 / +0.358 / +0.393 / +0.314.
- Config C at 18 ns was not rerun.
