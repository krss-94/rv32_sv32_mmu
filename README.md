<p align="center"><img src="docs/media/banner.gif" width="100%" alt="RISC-V Sv32 MMU, checked against Spike, RTL to GDS. MMU cells highlighted on the routed die."></p>

A parameterized **RISC-V Sv32 MMU** (split I/D TLBs, 2-level hardware page-table walker, ASID, 4 MiB superpages, `sfence.vma`, Svade) retrofitted into a pipelined RV32IM core, checked in lockstep against Spike with paging on, formally proven in part, mutation-tested, timed on Artix-7, and taken RTL-to-GDS with OpenROAD.

[![ci](https://github.com/krss-94/rv32_sv32_mmu/actions/workflows/ci.yml/badge.svg)](https://github.com/krss-94/rv32_sv32_mmu/actions/workflows/ci.yml) ![license](https://img.shields.io/badge/license-Apache--2.0-blue)

![architecture](docs/arch.svg)

![demo: Sv32 demand paging, RTL vs Spike](docs/media/demo.gif)

*Demo: an S-mode handler demand-pages 16 pages, then two U-mode accesses to kernel memory are killed. Verilator simulation of the core (not FPGA, FUSION_EN=0). The RTL and Spike UART logs are byte-identical (31 lines); that is a log comparison, not per-instruction lockstep. "Process killed" means the handler ends the U-mode run; there is no scheduler.*

## Summary

- **Lockstep vs Spike:** 5,000 program runs on the BRAM core with fusion (configs B/D/X/Y), 0 divergences.
- **Formal:** all MMU blocks and 16 SVA assertions proved unbounded, under stated contracts.
- **Mutation testing:** 12/12 planted system-level bugs caught.
- **FPGA (Artix-7, Vivado):** BRAM core closes at 14 ns; fusion configs at 18 ns.

## ASIC: RTL to GDS

Core + MMU through OpenROAD Flow Scripts. Full results and caveats: [asic/README.md](asic/README.md).

<table>
<tr><td width="50%" align="center"><a href="asic/figures/layout.jpg"><img src="asic/figures/layout.jpg" alt="Routed layout (nangate45, 2 ns)"></a><br><sub>Routed layout (nangate45, 2 ns)</sub></td><td width="50%" align="center"><a href="asic/figures/density.jpg"><img src="asic/figures/density.jpg" alt="Placement density"></a><br><sub>Placement density</sub></td></tr>
<tr><td width="50%" align="center"><a href="asic/figures/clock.jpg"><img src="asic/figures/clock.jpg" alt="Clock tree"></a><br><sub>Clock tree</sub></td><td width="50%" align="center"><a href="asic/figures/module_map.jpg"><img src="asic/figures/module_map.jpg" alt="Module map"></a><br><sub>Module map (cells coloured by instance)</sub></td></tr>
</table>

<p align="center"><a href="asic/figures/module_montage.jpg"><img src="asic/figures/module_montage.jpg" alt="Placement by module" width="100%"></a><br><sub>Placement by module, one panel each</sub></p>

| Platform | Closing period | Post-route area | Router DRC |
|---|---|---|---|
| nangate45 (academic 45 nm library) | 2 ns | 40,917 um^2 | 0 (KLayout flags 3 antenna markers) |
| Sky130HD (open 130 nm PDK) | 9 ns | 217,970 um^2 | 0 |
| gt2n (predictive 2 nm-class, not a real process) | 600 ps | 1,308 um^2 | 0 |

Fusion and isolation off; memories are external ports. The routed nangate45 netlist passes a 2M-cycle lockstep against the RTL (one workload, zero-delay).

## Scorecard

<details>
<summary>Every result with its source file</summary>

Regenerate and check every row against the files: `python3 scripts/print_scorecard.py`.

| What | Result | Source |
|---|---|---|
| Random lockstep vs Spike, fusion configs B/D/X/Y, after the Finding 1 fix | seeds 101-105 x 1000 programs (each run on all 4 configs), PASS=5000, DIV=0, GENFAIL=0, 343,206,698 Spike-side events | docs/results/b11c_wrapup.md, b11b_f1/ |
| Random lockstep vs Spike, BRAM core, configs A/C/ablation | seeds 101-105 x 1000, PASS=1000 DIV=0 GENFAIL=0 per seed | docs/results/b13d_bram.md, bram/seed_10*.log |
| Lockstep, BRAM core, fusion configs B/D/X/Y | seeds 101-105 x 1000 (each run on all 4 configs), PASS=5000, DIV=0, GENFAIL=0, 343,206,698 Spike-side events | docs/results/bram/lockstep_fusion/fus_5x1000.log |
| Directed suite vs Spike (patched core) | 50/50 PASS (patched core); BRAM core, config A: 50/50 + MPRV 2/2 (own VM); configs B, D, X: 50/50 + MPRV 2/2 (independent sandbox run, Verilator 5.020, Spike 8d3aef6, docs/results/bram/sandbox_directed/) | b11c_wrapup.md, bram/bram_directed_A.log, bram/bram_mprv_A.log |
| Planted system-level mutants | 12/12 killed; unmutated control survives all 15 checks | mutation_planted.csv, mutation_report.md |
| Earlier planted mutants (TLB/PTW/top) | 21/21 killed | verif_summary.md |
| TLB yosys mutations | 135/142 killed; the 7 survivors proven equivalent by 1-step induction | tlb_mutants_all142.csv, b13c_limits.md |
| Formal | **All blocks + 16 SVA proved unbounded**: perm, arb, PTW, TLB (g0/g1/inv, 2 & 4 entries), `mmu_top` (dp/rr; 2+2 TLB entries, under stated contracts), and 16 bound SVA. `mmu_top`, TLB and SVA: `formal/run_unbounded.sh` (Boolector k-induction); perm: k-induction, arbiter and PTW: ABC PDR (all in `make formal`). CI runs `make formal` under Yosys 0.33 (exit 0) | verif_summary.md, docs/results/formal_sva/, b11c_wrapup.md |
| Coverage | 124/132 functional bins; the 8 unhit are `same_tag` fills that need page tables changed without sfence (reachable in RTL, TB never does it), line 97.5 / branch 97.6 / toggle 96.6 | verif_summary.md, b6_coverage.md |
| TLB-size sweep (simulation) | 288 unique runs, 0 failed; 12 kernels x 2 mappings x 12 (I,D) points | docs/results/sweep/, b13b_results.md |
| TLB-size sweep, Vivado (standalone MMU) | 12/12 points x 4 placements, post-route 372-1853 LUTs, 2 meet 8.0 ns (I=D=2 4/4, I=4/D=2 2/4) | docs/results/sweep/sweep_vivado.csv, b13b_results.md |
| Timing, core with BRAM, config A | closes at 14 ns, WNS +0.168 ns; 64 RAMB36 (47.4%); 3372 Slice LUTs | b13d_bram.md |
| Timing, fusion configs B/C/D/X | close at 18 ns, WNS +0.166 to +0.526 ns | b13d_bram.md |
| BRAM core equals original core | 288/288 sweep rows identical | docs/results/bram/sw_base.csv, sw_bram.csv |

Vivado: BRAM core configs A (14 ns), B, D, X and C (18 ns) each close under 4 placement-directive variants (docs/results/bram/); config A at 13 ns fails under all 4 (WNS -0.230 to -0.567 ns) and is not claimed; the MMU sweep ran 4 placements per point (docs/results/sweep/). Everything else is Verilator/Spike simulation. CoreMark and Dhrystone were run on the RTL (ideal memory, mcycle timer): config A 1.2530 CoreMark/MHz and 0.5978 DMIPS/MHz; with Sv32 paging on, a 4 MiB superpage costs +0.0005% (CoreMark) and +0.027% (Dhrystone), 4 KiB pages cost +0.0005% and +3.18%; fusion configs B/D/X cost +2.97% cycles on CoreMark (single run). Details: docs/results/bench_results.md. Embench was not run.

</details>

## Mutation matrix (planted, system level)

<details>
<summary>Which layer killed which mutant</summary>

| Layer | Mutants | Killed by first |
|---|---|---|
| F (formal) | pm01-05, pm07, pm09-11 | perm_bmc, ptw_bmc24, mmu_top_dp30 |
| S (sim bench) | pm06, pm08 | tlb_directed |
| C (core) | pm12 (MPRV ignored for loads) | core:t_mprv_loadstore |

12/12 killed, control pm00 survives (file: docs/results/mutation_report.md). Three mutants (pm07, pm09, pm11) are caught only by the 60-120 s mmu_top BMC.

</details>

## TLB sweep

<details>
<summary>Plot and findings</summary>

![sweep](docs/results/tlb_sweep.png)

- Miss cost is exactly **6 cycles and 2 PTW reads** (4 KiB page), 1 read for a 4 MiB page (b13b_results.md).
- The TLB shows a cliff: ~25-30% miss rate while the working set exceeds D, ~0.3% once it fits. 4 MiB superpages remove the dependence on TLB size.
- Kernels are synthetic. Vivado area/timing exists for all **12** (I,D) points (standalone MMU, 4 placements each at an 8.0 ns target, docs/results/sweep/sweep_vivado.csv): about 69-75 LUTs and 55-58 FFs per TLB entry; only 2 points (D=2, I=2 or 4) meet 8.0 ns. Fmax estimates from failing runs are rough (the same 4x4 design gave 8.02, 8.755 and 9.47 ns at 7, 8 and 10 ns targets).

</details>

## Three bugs, root-caused

<details>
<summary>Stale ITLB fill, stale fetch fault, lost ADD result</summary>

1. **Stale walk fills the ITLB under the old root (B9c, D9).** `csrw satp` (same ASID, new root) as the last instruction of a code page, with the walk for the next page in flight. The walk finished under the frozen old root/ASID, filled the ITLB, the refetch hit it, and the OLD page ran (x10=1, Spike: 2). Found by `t_sf_satp_kill`. Fix: `walk_kill` on `sv32_mmu_top`, a generation counter checked at every fill, no satp freeze. Negative control fails exactly that test. (docs/decisions/D9.md, results/b9c_results.md)
2. **Stale fetch-fault latch (latent B9a bug, found by B9b's `t_dt_hammer2`, D8).** A fetch fault could be latched in the MMU while `stall_pc_ifid` was high (data-walk freeze, load-use or muldiv stall). The capture required `!stall_pc_ifid`, so the I request never dropped; a later redirect changed the VA and the stale latch faulted the NEW address (spurious cause 12 on a mapped page). Fix: if a redirect arrives while IF is presenting a fault, drop the request for one cycle (`if_drop`), costing one cycle on that rare path. (docs/decisions/D8.md, results/b9b_results.md)
3. **Fusion fix lost an ADD result (B11c).** The first fix for pend2 overwrite (clear when rd equal, done at ID) dropped the ADD result when the fused LW faulted. Found while re-running the suite on the corrected core; now done at WB capture only if the primary write reaches WB. New test `t_fused_mmu2` fails the old fix. (results/b11c_progress3.md)

Also: Finding 1 (a pointer PTE with U/A/D set must fault, as Spike does) was found by the directed suite and adopted in B11c (rtl/core_patches/b11b/finding1_ptw_nonleaf_uad.patch).

</details>

## Reproduce

<details>
<summary>Commands and tool versions</summary>

```
make all          # lint, pytest, sim, sva, formal   (formal alone ~201 s)
make cov          # coverage
make mutants      # planted TLB/PTW/top mutants
make lockstep     # B11a vs Spike    (needs the patched core, Spike, riscv gcc)
make randlock     # B11b random lockstep (hours; see scripts/run_b11b_full.sh)
python3 scripts/print_scorecard.py
```
Set `CORE` to the core copy (env/env_b13.sh assumes `~/core_b11c`). Core patches: clone `krss-94/riscv-fusion-isolation-pipeline` at `30fa157`, apply `rtl/core_patches/{b8b,b9a,b9b,b9c,b11c}` (commands in [docs/core_patches.md](docs/core_patches.md); the Finding 1 fix is already in `rtl/mmu`). BRAM variant: `rtl/core_patches/bram/bram_inference.diff`. Tools: Verilator 5.020, Yosys 0.33, sby b21f778, Spike d56c7ec, riscv64-unknown-elf-gcc 13.2, Vivado 2026.1 (env/versions.env).

</details>

## Scope and known limits

<details>
<summary>What was and was not measured</summary>

Everything below is a boundary of what was measured or checked, not an open defect.

- **Fusion + MMU is verified only for configs B, D, X, Y.** Configs A and C are non-fusion configs and have no fusion+MMU result (b11c_wrapup.md); their paging lockstep (5 x 1000) is clean on the BRAM core. Baseline paging work ran with FUSION_EN=0 (D3).
- Formal proofs (`mmu_top` dp/rr at 2+2 entries, TLB g0/g1/inv, 2 & 4-entry TLB structural, and all 16 SVA assertions) are **unbounded** via Boolector k-induction with proved-from-reset helper assertions (zero added assumptions, non-vacuity covers + planted-bug checks in `docs/results/formal_sva/`); CI runs Yosys 0.33 BMC (`make formal`). Proofs depend on stated contracts, including page-table consistency (verif_summary.md).
- Concurrent SVA (`sva/sv32_mmu_sva.sv`) runs in Verilator simulation; its 16 immediate-assert equivalents (`formal/sv32_mmu_sva_imm.sv`) are proved unbounded via `yosys-slang` + Boolector (`formal/sva_prove.sby`).
- Vivado: the BRAM core closes under 4 placement-directive variants each (not random seeds): config A at 14 ns (WNS +0.168 to +0.317 ns) and fusion configs B, D, X at 18 ns (WNS +0.086 to +0.564 ns). Config C at 18 ns closes under 4 variants too (WNS +0.495 to +1.313 ns); config A at 13 ns fails under all 4, so 14 ns is the claimed floor. The MMU sweep (12 points at 8.0 ns) was run under 4 placements each: only I=D=2 (4 of 4) and I=4/D=2 (2 of 4) close (docs/results/sweep/sweep_placements.md). 13 ns closes only with EXPLORE=1 (+0.014 ns, not claimed); WNS is not monotonic in period (placement noise). Raw reports for the 2026-12-09 and 2026-12-10 runs are in fpga/runs (summary.txt per run).
- TLB sweep Vivado: 4 placements per point (original run + 3 directive variants, not random seeds) at one target (8.0 ns). The earlier "-7% Fmax from 4 to 8 entries" claim is withdrawn (b13b_results.md).
- Not in scope: Sv39, H-ext, PMP, hardware A/D update, A-extension, interrupt delegation, multi-core, misaligned cross-page accesses.
- Spike flushes its whole TLB on every sfence/satp write, so 4 sfence tests are self-checked rather than compared to Spike (b9c_results.md).
- Sweep checksums: RTL matches Spike exactly on 12 of 24 kernels; the other 12 (data kernel) differ by exactly 0x1900. Cause (close_limits/6, /5): the RTL maps stores to PA 0x80000000 to the UART port (core_top_pipelined.sv, `is_uart_txdata`), so the kernel's marker store never reaches the word 0 it later sums; Spike treats it as RAM. Marker probe: RTL checksum constant across markers, Spike's moves by 200 and 6400 as predicted. Not an RTL load/store bug. close_limits/2 (corrected core): 14/15 RTL mutants killed, m15 survives at system level (killed at unit level by tb_tlb_open F); revert-control of the b11c fusion fix fails t_fused_mmu and t_fused_mmu2 and passes with the patch.

</details>

## License

License: this repo's code is Apache-2.0 (LICENSE); the base core ([riscv-fusion-isolation-pipeline](https://github.com/krss-94/riscv-fusion-isolation-pipeline), not stored here) keeps its own license.
