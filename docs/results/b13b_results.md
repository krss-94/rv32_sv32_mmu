# B13b — TLB size sweep (simulation) + the Vivado points that exist

Date 2026-12-07. Core @30fa157 + b8b,b9a,b9b,b9c (FUSION_EN=0 ISOL_EN=0 BR_CMP_EN=0, D3), MMU from this tree (Finding 1 fix present). Verilator 5.020, riscv64-unknown-elf-gcc 13.2.
Cycles / hits / misses / walks come ONLY from the simulation (docs/results/sweep/sweep_sim.csv). Area / Fmax come ONLY from Vivado (sweep_vivado_from_pasted.csv). They are never combined into one claim.

## What was run
- 12 design points, I_ENTRIES in {2,4,8} x D_ENTRIES in {2,4,8,16}, each a separate Verilator build (entries set by editing a COPY of the core; no tracked file was edited).
- 12 kernels x 2 mappings per point = 24 runs/point, **288 unique runs (312 rows: the 4x4 point was run twice, duplicates identical), 0 failed**. S-mode, paging on, region measured between kernel markers (setup excluded) with the core's own dbg counters.
  - data k pages (k = 2,4,6,8,12,16): round-robin read of k distinct 4 KiB virtual pages (aliases of RAM pages, read only).
  - code k pages (k = 2,4,6,8,10): round-robin call of a 2-instruction leaf in k distinct virtual code pages.
  - mixed: insertion sort of 128 words + mul/div checksum (small footprint, stands in for "a normal small program").
  - 4K mapping: RAM identity-mapped with 32 4 KiB pages plus the alias pages. 4M mapping: one 4 MiB identity superpage plus 4 MiB aliases (so all k pages sit inside one superpage).
- Checks (`scripts/sweep/check_sweep.py`, OK): all runs ok; the checksum is identical across all 12 design points for each (kernel,k,mapping) (the two mappings differ only on data k=16, which reads page-table pages that differ between mappings); lookup totals equal across points.

## Results
- **Per-miss cost is exactly 6 cycles, 2 walker reads for a 4 KiB page, 1 read for a 4 MiB page.** Same binary, changing only the TLB size: 10 comparisons (data k=4..16, code k=2..10) all give 6.00 cycles per extra miss and 2.00 reads per extra miss.
- **The TLB shows a cliff, not a slope.** Data kernel, I=4: miss rate is ~25-30% while the working set exceeds D, and ~0.3% once it fits (k=4: D=8, k=6: D=8, k=8: D=8, k=12/16: D=16). Cycles follow: k=16 goes 50520 (D=2..8) -> 41016 (D=16). Code kernel, D=4: k=2 needs I>=4, k=4/6 need I=8, k=8/10 do not fit in 8.
- **The kernel's own stack page counts.** The data k=4 kernel behaves like 5 pages: gcc unrolls the 4-iteration loop and spills one register to the stack once per pass (visible in the disassembly), so D=4 thrashes (502 misses) and D=8 does not (5). The other k values have no spill in the loop. Treat "k" as "k plus ~0-1".
- **4 MiB mapping removes the dependence on TLB size**: data k=16 takes 40918 cycles for every D (1 miss, 1 walk read); code k=10 takes 15422 for every I. For data k=16, 4 KiB pages with D=16 are within 0.3% of it (41016 vs 40918); for code k=10 even I=8 is not (22164 vs 15422, the pages do not fit).
- **The mixed kernel does not care.** 308532 cycles at all 12 design points (4 KiB), 0 ITLB misses, 1 DTLB miss. 4 MiB: 310316 (+0.6%); that gap is code placement (different binaries), not translation: the same kernel has 0 misses in both.
- Sim-vs-sim limits: the 4K-vs-4M comparison uses different binaries (up to ~0.6% layout noise). Comparisons across TLB sizes within one mapping use the identical binary, so they are exact.

## Vivado points that exist (standalone sv32_mmu_top, xc7a100tcsg324-1, out-of-context, router-estimated, one seed; from the numbers you pasted)
| I=D | period | WNS | Fmax est. (period-WNS) | LUT synth cell count | FF |
|---|---|---|---|---|---|
| 4 | 10 ns / 7 ns | +0.529 / -1.019 | 8.02 ns = 124.7 MHz (7 ns run) | 720 | 627 |
| 8 | 10 ns / 8 ns | +0.248 / -0.610 | 8.61 ns = 116.1 MHz (8 ns run) | 1308 (post-route util: 1228) | 1081 |
- 4 -> 8 entries each: +588 LUTs (+82%), +454 FFs (+72%), Fmax estimate -7%.
- **Missing: 10 of 12 points** (all of I,D in {2,4,8}x{2,4,8,16} except 4x4 and 8x8; I != D combinations were never run). The 4x4 post-route util.rpt was not pasted, so its LUT count is a synth number, compared to the 8x8 synth number (same level).
- To fill them in: `scripts/sweep/vivado_sweep.ps1` (12 runs at one period, 8.0 ns, ~35 min), then `parse_vivado.py fpga/runs docs/results/sweep/sweep_vivado.csv` and re-run `make_plots.py`.

## Conclusion (what the data supports)
1. Keep **I=4 / D=4** as the default: for the small-footprint kernel TLB size has zero effect, and going to 8/8 costs ~80% more MMU LUTs and ~7% Fmax estimate (two Vivado points only).
2. Larger TLBs only pay when the page working set crosses the current size, and then the gain is exactly 6 cycles per avoided miss. D=16 would help only a program cycling over more than 8 data pages; I=8 only one cycling over more than 4 code pages.
3. Using 4 MiB superpages for bulk regions is worth far more than TLB entries: it flattens every kernel to ~zero misses at any size.
4. NOT concluded: a "best trade-off" for real programs. The kernels are synthetic. CoreMark / Dhrystone / Embench were not attached, so none ran. A claim like "I=D=4 is enough for CoreMark" is not supported yet.

## NOT done
CoreMark/Dhrystone/Embench port; Vivado for 10 of 12 points and for I != D; any Spike cross-check of the kernels (checksums are only compared across design points); replacement-policy variants; ARB_MODE other than 0; the core-level (not standalone) area/Fmax per point.
Reproduce: patched core copy as in HANDOFF, then `REPO=$PWD python3 scripts/sweep/run_sweep.py --repo $PWD --core <patched core copy> --work /tmp/sw --out docs/results/sweep/sweep_sim.csv` (resumable, ~4 min), `check_sweep.py`, `make_plots.py docs/results/sweep docs/results/tlb_sweep.png`.
