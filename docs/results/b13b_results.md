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

## Vivado, standalone sv32_mmu_top, all 12 points (xc7a100tcsg324-1, out-of-context, router-estimated, default flow, ONE run per point at an 8.0 ns target)
Source: fpga/runs/run_20261209_v15 .. v26, parsed into docs/results/sweep/sweep_vivado.csv (scripts/sweep/parse_vivado.py). Area/timing only; cycles are in sweep_sim.csv and are not combined with these numbers.
| I | D | post-route LUT | post-route FF | WNS @ 8.0 ns | Fmax est. (8.0 - WNS) |
|---|---|---|---|---|---|
| 2 | 2 | 372 | 399 | +0.205 | 7.795 ns = 128.3 MHz |
| 2 | 4 | 539 | 516 | -0.471 | 8.471 ns = 118.0 MHz |
| 2 | 8 | 837 | 750 | -1.052 | 9.052 ns = 110.5 MHz |
| 2 | 16 | 1409 | 1214 | -1.743 | 9.743 ns = 102.6 MHz |
| 4 | 2 | 521 | 510 | +0.116 | 7.884 ns = 126.8 MHz |
| 4 | 4 | 680 | 628 | -0.755 | 8.755 ns = 114.2 MHz |
| 4 | 8 | 963 | 862 | -1.015 | 9.015 ns = 110.9 MHz |
| 4 | 16 | 1558 | 1327 | -2.331 | 10.331 ns = 96.8 MHz |
| 8 | 2 | 809 | 731 | -0.422 | 8.422 ns = 118.7 MHz |
| 8 | 4 | 972 | 848 | -0.402 | 8.402 ns = 119.0 MHz |
| 8 | 8 | 1249 | 1081 | -0.610 | 8.61 ns = 116.1 MHz |
| 8 | 16 | 1853 | 1546 | -1.895 | 9.895 ns = 101.1 MHz |

- **Area grows roughly linearly with entries**: about 63-84 (and 55-59 FFs) LUTs per added TLB entry (slope varies by point; see sweep_vivado.csv) (I side or D side). 4x4 -> 8x8: +569 LUTs (+84%), +453 FFs (+72%).
- **Only 2 of 12 points meet 8.0 ns**: I=2 D=2 (WNS +0.205), I=4 D=2 (WNS +0.116). All D=16 points are the worst (WNS -2.331 to -1.743).
- **Fmax estimates from failing runs are rough.** The same flow on the same input is repeatable (8x8 at 8.0 ns gave -0.610 both times), but the 4x4 design gave Fmax estimates of 8.02 ns (7 ns target), 8.755 ns (8 ns), 9.47 ns (10 ns). Spread of ~1.4 ns across targets for one design. The estimates here range 96.8-128.3 MHz.
- **The earlier "-7% Fmax from 4 to 8 entries" claim is withdrawn**: at the same 8.0 ns target 4x4 estimates 8.755 ns and 8x8 8.61 ns.
- Not run: other target periods for the 12 points, multiple placement seeds, core-level (not standalone) area/Fmax per point, ARB_MODE other than 0.

## Conclusion (what the data supports)
1. TLB size sets cost and timing, but only larger working sets reward it. Simulation (separately): the small-footprint mixed kernel takes the same cycles at every point, including 2x2. Vivado (separately): 2x2 is 308 LUTs smaller than 4x4 (372 vs 680) and meets 8.0 ns while 4x4 does not (WNS -0.755). I=D=4 is therefore not supported by this data as the best default; 2x2 is the cheapest/fastest for small programs, and D=8 is needed once a loop cycles over ~8 data pages (sim: 22523 -> 17771 cycles on data 8p, I=4), at +283 LUTs (+42%) for 4x4 -> 4x8 in Vivado.
2. Larger TLBs only pay when the page working set crosses the current size, and then the gain is exactly 6 cycles per avoided miss. D=16 would help only a program cycling over more than 8 data pages; I=8 only one cycling over more than 4 code pages.
3. Using 4 MiB superpages for bulk regions is worth far more than TLB entries: it flattens every kernel to ~zero misses at any size.
4. NOT concluded: a "best trade-off" for real programs. The kernels are synthetic. CoreMark / Dhrystone / Embench were not attached, so none ran. A claim like "I=D=4 is enough for CoreMark" is not supported yet.

## NOT done
CoreMark/Dhrystone/Embench port; any Spike cross-check of the kernels (checksums are only compared across design points); replacement-policy variants; ARB_MODE other than 0; the core-level (not standalone) area/Fmax per point.
Reproduce: patched core copy as in HANDOFF, then `REPO=$PWD python3 scripts/sweep/run_sweep.py --repo $PWD --core <patched core copy> --work /tmp/sw --out docs/results/sweep/sweep_sim.csv` (resumable, ~4 min), `check_sweep.py`, `make_plots.py docs/results/sweep docs/results/tlb_sweep.png`.
