# rv32_sv32_asic: RV32IM + Sv32 MMU RTL-to-GDS

Integrated 5-stage RV32IM core with Sv32 MMU (split TLBs, 2-level PTW, ASID, superpages, sfence.vma, Svade),
taken through OpenROAD Flow Scripts on three platforms. Config: `FUSION_EN=0 ISOL_EN=0 BR_CMP_EN=0`.

Platforms: **nangate45** (open 45 nm academic library), **Sky130HD** (open SkyWater 130 nm PDK) and **gt2n** (predictive 2 nm-class collateral from ORFS;
NOT a commercial or foundry 2 nm implementation).

## Tools
Yosys 0.71 + slang frontend, OpenROAD (`~/asic/tools/openroad`), ORFS in `~/asic/src/OpenROAD-flow-scripts`,
KLayout, Verilator. Exact versions: `versions.txt`.

## Source modifications (vs original repos, which are untouched)
- `prepare.py` generates `rtl/rv32_sv32_asic.sv`: the two internal 128 KiB memories are exposed as ports at the
  top boundary instead of being mapped to macros (no matching FakeRAM GDS available). Pipeline, MMU, TLBs and PTW are unchanged.
- `core_top_pipelined.sv` is replaced by that wrapper in the VERILOG_FILES list.
- gt2n only: `config_gt2n.mk` sets `MAX_ROUTING_LAYER = M5` (the gt2n platform requires it per design).

## Reproduce

The core RTL is not stored in this folder. Build the working tree from the base core and this repo's patches
(`REPO` is your clone of this repository):

```bash
git clone https://github.com/krss-94/riscv-fusion-isolation-pipeline core
git -C core checkout -q 30fa157
for p in b8b/b8b_core b9a/b9a_over_b8b b9b/b9b_over_b9a b9c/b9c_over_b9b b11c/b11c_fusion_pend2_pc; do
  patch -d core -p1 < "$REPO/rtl/core_patches/$p.patch"
done
mkdir -p ~/asic/rv32_sv32_asic/rtl
cp -r "$REPO"/asic/. ~/asic/rv32_sv32_asic/
cp -r core/rtl ~/asic/rv32_sv32_asic/rtl/core
cp -r "$REPO"/rtl/mmu "$REPO"/rtl/pkg ~/asic/rv32_sv32_asic/rtl/
cd ~/asic/rv32_sv32_asic && sha256sum -c sources.sha256
```

The run scripts also expect your own `~/asic/env.sh` and the tool paths listed under Tools.

```bash
cd ~/asic/rv32_sv32_asic
bash run.sh                   # nangate45, 20 ns baseline -> run/{results,reports,logs}/nangate45/.../base
bash run.sh elaborate         # RTL elaboration only

# nangate45 at period p (ns); I/O delays scaled 35% in / 15% out
p=2
awk -v p=$p '{
  if ($0 ~ /create_clock/) sub(/-period [0-9.]+/, "-period " p);
  else if ($0 ~ /set_input_delay -clock clk -max/) sub(/-max [0-9.]+/, "-max " 0.35*p);
  else if ($0 ~ /set_output_delay -clock clk -max/) sub(/-max [0-9.]+/, "-max " 0.15*p);
  print }' processor.sdc > processor_n45_$p.sdc
bash run.sh all SDC_FILE=$PWD/processor_n45_$p.sdc FLOW_VARIANT=p$p

# gt2n at period p (ps)
p=600
sed -E "s/^set period .*/set period $p/" processor_gt2n.sdc > processor_gt2n_$p.sdc
./run_gt2n.sh SDC_FILE=$PWD/processor_gt2n_$p.sdc FLOW_VARIANT=p$p

# functional check: lockstep vs original core, demand-paging demo (2,000,000 cycles)
bash checks/compare.sh <path to sw/mmu/demo/build/demo.bin>

# extra metrics (GDS sizes, cell breakdown, skew, wirelength)
bash collect.sh
python3 metal_area.py         # routed metal area per layer, both nodes
```
gt2n has no routed SPEF in this flow; min period and hold use placement-estimated parasitics
(`/tmp/rv32_fmax.tcl`: read libs, `6_final.odb/.sdc`, `source platforms/gt2n/setRC.tcl`, `estimate_parasitics -placement`).

## Evidence in this folder

- Committed: per-run finish reports (`archive/`: timing and power), constraints, configs, run and check scripts, tool versions, figures.
- Not committed: GDS/ODB/netlists, stage logs, DRC and antenna reports, lockstep logs, `audit/audit.txt`, `synth_check.txt`,
  `congestion.rpt` and the `/tmp/rv32_fmax.tcl` script. Numbers taken from those (area, cell counts, wirelength, DRC,
  antenna, gate-level lockstep) cannot be checked from this repository alone.
- The gt2n hold figure below comes from that separate estimate; the committed flow report shows 1.54 ps.

## Results (measured, post-route)

Each node at its own closing period: nangate45 p2 (2 ns), gt2n p600 (600 ps).

| Item | nangate45 (2 ns) | gt2n (600 ps) |
|---|---|---|
| Closing period | 2 ns quoted (1.75 ns meets timing with zero margin; 1.6 ns fails) | 600 ps (575 ps fails) |
| Setup slack (flow report) | +0.04 ns, WNS/TNS 0 | +1.55 ps, WNS/TNS 0 |
| Hold slack | +0.01 ns (routed SPEF) | +2.28 ps (estimated parasitics) |
| Critical path at first failure | `u_ex_mem.alu_result_out` -> `dmem_write_data` (output port, 1.6 ns) | `u_if_id.instr_out` -> `u_id_ex.pend2_data_out` (reg-to-reg) |
| Router DRC | 0 | 0 |
| Antenna | OpenROAD 0; KLayout deck 3 markers (2 x METAL8, 1 x METAL9) at both 20 ns and 2 ns (p2), no other violations; net identity at 2 ns not checked | OpenROAD 0; KLayout not run (ORFS ships no gt2n DRC deck) |
| Synthesized area | 39,596.8 um^2 (20,172 cells) | 1,112.6 um^2 (24,526 cells) |
| Post-route instance area | 40,917 um^2 (36% util); 40,859 at 20 ns | 1,308 um^2 (29% util); 1,280 at 1600 ps |
| Total cells | 21,808 | 40,546 |
| Sequential | 3,295 cells, 16,660 um^2 (40.7%) | 3,295 cells, 599 um^2 (45.8%) |
| Multi-input combinational | 13,746 cells, 20,689 um^2 (50.6%) | 22,029 cells, 512 um^2 (39.1%) |
| Timing-repair buffers | 1,828 cells, 1,608 um^2 (3.9%) | 3,555 cells, 69 um^2 (5.3%) |
| Clock buffers + inverters | 1,024 cells, 1,129 um^2 (2.8%) | 1,386 cells, 55 um^2 (4.2%) |
| Remaining cells (total minus the rows above) | 1,915 cells, 831 um^2 (2.0%) | 10,281 cells (8,580 are tap/endcap), 73 um^2 (5.6%) |
| Raw clock skew (setup path) | ~20 ps (20 ns run) | ~26 ps |
| Final GDS | 20.7 MB (20.9 MB at 20 ns) | 46.7 MB |
| Total signal wirelength (final route) | 426,495 um (20 ns run) | 96,271 um |
| Routed metal area (length x LEF width, all nets incl. clock, no vias/PDN) | 41,427 um^2 (m2 9,910; m3 11,008; m4 7,064; m5 5,278; m6 3,941; m7 1,438; m8 1,328; m9 1,180; m10 280) | 1,419 um^2 (M2 447, M3 536, M4 175, M5 261) |
| Lockstep vs original RTL | RTL boundary variant: 2M cycles, 30 output ports, demo PASS (20 ns design). Gate-level: routed 2 ns netlist `p2/6_final.v`, same bench, 2M cycles, demo PASS, counters identical (3 / 63 / 119) | not run |

Post-route area ratio, each node at its own closing period: 40,917 / 1,308 = 31.3x. The closing-period ratio is about 3.3x (2 ns vs 600 ps).

nangate45 sweep (period ns -> worst setup slack ns): 1.5 -0.15, 1.6 -0.05, 1.75 0.00, 1.9 +0.02, 2 +0.04, 2.5 +0.32,
3 +0.74, 4 +1.57, 5 +2.49, 6 +3.31, 8 +4.92, 20 +12.79.

gt2n sweep (ps -> worst setup slack ps): 500 -70.1, 525 -37.8, 550 -16.3, 575 -21.7, 600 +1.55, 700 +10.3, 800 +21.1, 900 +8.0,
1000 +106.6, 1100 +63.8, 1200 +109.2, 1400 +234.0, 1600 +307.9.

Sky130HD (open SkyWater 130 nm, real PDK collateral; `config_sky130hd.mk`, same RTL/flags, I/O delays 35%/15% of the period, `set_load` converted to 0.005 pF) sweep (period ns -> worst setup slack ns, post-route area um^2, router DRC 0):
12 +1.29 215,908; 10 +0.32 216,787; 9 +0.10 217,970; 8 -0.11 220,625 (fails). Closes at 9 ns, first failure 8 ns (4.5x slower and 5.3x larger than nangate45 at 2 ns, same RTL). Not bisected between 8 and 9 ns, so quote about 9 ns.

Slack is not monotonic on either node. Treat closing periods as about +/-5% (nangate45) and +/-25 ps (gt2n).

## Default configuration (FUSION_EN=1, ISOL_EN=1, BR_CMP_EN=0), nangate45

Flags overridden on the make command line (`VERILOG_TOP_PARAMS`). The two flags were switched together, so cost cannot be split between fusion and isolation.

| Period | Setup slack | Hold (routed SPEF) | Post-route area | Router DRC |
|---|---|---|---|---|
| 2.0 ns | -0.01 ns | +0.01 ns | 45,209 um^2 | 0 |
| 2.2 ns | -0.00 ns (fails by <5 ps) | +0.01 ns | 44,784 um^2 | 0 |
| 2.5 ns | +0.06 ns | +0.01 ns | 44,524 um^2 | 0 |

- Closes at about 2.5 ns (2.3 and 2.4 ns not tried) versus 2.0 ns with the flags off: about 25% longer period.
- Area: +9.2% at 2.5 ns (44,524 vs 40,781 um^2, fusion off) and +10.5% at 2.0 ns. Flops 3,295 -> 3,547 (+252, +1,289 um^2); combinational cells 13,746 -> 15,428.
- Only the PPA cost is measured. The benefit (cycles) is not measured here.
- Lockstep with these flags on (`FUSION=1 bash checks/compare.sh <demo.bin>`, `FUSION_EN=1 ISOL_EN=1` on both the original core and the ASIC wrapper, RTL boundary, `run/compare_f1`): 2M cycles, 30 output ports, 0 mismatches, `PASS demo_demand_paging`, counters identical to fusion-off (ITLB 3 / DTLB 63 / PTW 119). This checks wrapper vs original with the same flags; it is not a fusion-on vs fusion-off equivalence proof, and it is one workload. Gate-level, fusion on: routed `f2.5` (2.5 ns) netlist vs original core with `FUSION_EN=1 ISOL_EN=1`, 2M cycles, `PASS demo_demand_paging`, counters 3 / 63 / 119 (`run/compare_gl_f1_f2.5`).

## Sky130HD (open SkyWater 130 nm) detail, 9 ns closing point

Routed SPEF. Setup +0.10 ns, hold +0.07 ns, 0 router DRC, GDS 27.6 MB. 26,387 cells, 217,970 um^2: sequential 3,295 cells 87,687 um^2 (40.2%), multi-input combinational 12,783 cells 93,268 um^2 (42.8%), tap cells 6,994 / 8,751 um^2 (4.0%), clock buffers+inverters 728 cells / 13,345 um^2 (6.1%), timing-repair buffers 2,043 / 13,076 um^2 (6.0%), antenna diode cells 159 / 398 um^2, remaining (total minus the above) 385 cells / 1,445 um^2 (0.7%). Unlike nangate45, the Sky130HD flow has antenna rules and inserted diodes. KLayout DRC with the ORFS-shipped `sky130hd_drc.py` on the p9 GDS: 0 violations (145 rule categories; DRC, BEOL and off-grid/angles sections ran). This is the ORFS deck, not a foundry signoff run, so it is not a "DRC clean" or signoff claim.

## Platform comparison and trade-offs (same RTL, fusion/isolation/branch-compare off)

| | nangate45 | Sky130HD | gt2n |
|---|---|---|---|
| What it is | Open 45 nm academic library (not a foundry PDK) | Open SkyWater 130 nm PDK, manufacturable via open shuttles | Predictive 2 nm-class collateral from ORFS (not a real process) |
| Closing period (first failure) | 2 ns (1.6 ns; 1.75 ns meets with zero margin) | 9 ns (8 ns) | 600 ps (575 ps) |
| Post-route area | 40,917 um^2 | 217,970 um^2 | 1,308 um^2 |
| Setup / hold at closing point | +0.04 / +0.01 ns (SPEF) | +0.10 / +0.07 ns (SPEF) | +1.55 / +2.28 ps (estimated parasitics) |
| GDS | 20.7 MB | 27.6 MB | 46.7 MB |
| Antenna handling in flow | none (no LEF rules) | diodes inserted (159) | not run |
| Memories | external ports | external ports | external ports |

Ratios: Sky130HD is 4.5x slower and 5.3x larger than nangate45; gt2n is 3.3x faster and 31x smaller than nangate45 (15x faster, 167x smaller than Sky130HD).

- nangate45: fastest to get running here and already validated on the machine. It is an academic library, its tech LEF has no antenna rules (so the flow cannot see antenna problems), and its results do not map to a real fabrication path.
- Sky130HD: the one real, open, manufacturable PDK of the three, with antenna handling and a realistic area/timing scale for a student tapeout path. Costs: biggest area, slowest clock, and the 128 KiB memories would need macros (OpenRAM or similar) that this flow does not have.
- gt2n: only useful for scaling trends. Hold and min period use placement-estimated parasitics, and the numbers must not be presented as a 2 nm implementation.
- The ratios mix library, flow settings and utilisation targets (35%, 35%, 25%). They are same-RTL, different-library figures, not a measure of the processes themselves.

## Layout figures (nangate45, 2 ns run, OpenROAD)

![routed layout](figures/layout.jpg)

*Routed layout. The large empty regions are unused core area (36% utilisation). Memories are external ports.*

![placement density](figures/density.jpg)

*Placement-density heat map (dark = empty, red = dense). This is placement density, not routing congestion.*

![clock tree](figures/clock.jpg)

*Clock nets.*

![module placement](figures/module_montage.jpg)

*Cells highlighted by instance prefix. regfile, muldiv and csr_file are compact, mmu forms two clusters, and the pipeline registers are spread out.*

## Power (post-route `report_power`, vectorless default activity; estimates, not measurements)

Each node at its own closing point, fusion/isolation/branch-compare off.

| | nangate45 (2 ns) | gt2n (600 ps) | Sky130HD (9 ns) |
|---|---|---|---|
| Total | 23.8 mW | 13.5 mW | 41.5 mW |
| Internal / switching / leakage | 16.6 / 6.48 / 0.77 mW | 8.22 / 4.79 / 0.52 mW | 28.0 / 13.5 / ~0 mW |
| Sequential / combinational / clock | 51.4 / 14.7 / 33.9 % | 42.8 / 15.6 / 41.6 % | 40.4 / 19.4 / 40.3 % |
| Power x period (derived) | about 48 pJ/cycle | about 8.1 pJ/cycle | about 374 pJ/cycle |

- Fusion-on (`FUSION_EN=1 ISOL_EN=1`), nangate45: 21.3 mW at 2.5 ns vs 19.2 mW fusion-off at 2.5 ns (+10.9%); 26.4 vs 23.8 mW at 2.0 ns (+10.9%). Area cost was +9 to +10%.
- Caveats: activity is the tool default, not from simulation. gt2n logs `STA-2402` (activity propagation through registers did not converge). Sky130HD leakage prints about 1e-7 W and is not meaningful. Not a cross-process efficiency claim.

## Caveats (read before quoting)
- Area ratio is same-RTL / different-library, each node at its own limit. It is not a power or efficiency claim.
- gt2n hold and min-period use placement-estimated parasitics, not routed SPEF.
- nangate45 antenna: OpenROAD reports 0, but that is uninformative: the nangate45 tech LEF contains no ANTENNA rules at all
  (grep returns nothing), so its checker cannot flag anything. KLayout's 300:1 rule flags one long net with a single small gate and no diode. Do not claim "DRC clean". Capping the router at metal7 (variant `m7`, 2 ns, `MAX_ROUTING_LAYER=metal7` passed on the make command line because
  the nangate45 platform config hardcodes `metal10`) removes all metal8-10 wire, gives setup +0.08 ns and 0 router DRC, but KLayout
  still reports 3 antenna markers (2x METAL6, 1x METAL7). The violation moves down a layer, so a layer cap is not a fix; a diode on that net is. The 2 ns (p2) GDS shows the same 3 markers as the 20 ns run (2 x METAL8, 1 x METAL9). A diode ECO was not attempted: the nangate45 platform has no antenna rules or diode cell in its config, so the flow cannot see or repair it. The `cap7` variant is not used: its results equal `p2` (the layer cap was not applied; the platform hardcodes `metal10`); `m7` is the real capped run.
- Functional checks cover one workload (demand-paging demo) with fusion/isolation/branch-compare off. The gate-level run uses zero-delay cell models generated from the nangate45 liberty (`checks/lib2v.py`, 76 cells), so it checks logic equivalence of the routed netlist, not timing (no SDF). The CTS dummy-load inverters (`clkload*`) have unconnected outputs, which Verilator reports as PINMISSING warnings. Fusion-off gate-level was run on the nangate45 2 ns netlist and fusion-on on the 2.5 ns netlist; not run on gt2n or Sky130HD.
- Memories are external ports, so memory area and timing are not included.
- Routed metal area = sum of (final-route length x LEF default width) per layer. It excludes vias and the power grid, and ignores any wide-wire rules.

## Per-stage design area (OpenROAD `Design area` line at the end of each stage log, um^2)

| Stage | nangate45 (p2, 2 ns) | gt2n (p600) |
|---|---|---|
| Synthesis (Yosys) | 39,596.8 | 1,112.6 |
| 2_1 floorplan | 39,598 | 1,166 |
| 3_3 global place | 39,462 | 1,227 |
| 3_5 detailed place | 39,493 | 1,228 |
| 4_1 CTS | 40,913 | 1,308 |
| 5_2 route | 40,917 | 1,308 |

- CTS stage adds +1,420 um^2 (+3.6%) on nangate45 and +80 um^2 (+6.5%) on gt2n over detailed placement. Routing adds almost nothing. This stage delta includes CTS-time repair, so it is not clock-buffer area alone (clock buffers and inverters are in the results table).
- Floorplan to route: +3.3% (nangate45), +12.2% (gt2n). Synthesis to route: +3.3% and +17.6%.
- gt2n "Other" cells (8,580 cells, 51.89 um^2) are `gt2_6t_tapbspdn_w31_lvt`: 7,656 tapcells + 924 endcaps (`TAP-0004/0005`, step `2_3`). The 2_1 floorplan area jump (1,166 vs 1,112.6 synthesized) is consistent with the tie cells instead: 4,386 `tiehigh` + 3 `tielow` cells = 53.1 um^2 (about 4% of the final gt2n area). Those are probably counted in the combinational category of the cell-usage table (not verified).
- Timing-driven global placement estimates (not signoff): nangate45 worst slack +0.14 then +0.06 ns; gt2n -14.6 then -18.9 ps. gt2n is still failing at placement and closes only after repair and CTS.
- gt2n `6_report.log` prints `Design area 4437 um^2 100% utilization` because fill is counted. Do not quote it.
- nangate45 global route logged `GRT-0115` / `GRT-0128` "finished with congestion" warnings (p2 run). `congestion.rpt` lists 18 markers, all "Horizontal congestion" via markers (congestion 1, capacity 0 / usage 0) in ~2.85 um gcells on metal7, on clock nets (`clknet_6_*`). Detailed route still ended with 0 DRC.

## Source audit (from grep of the ASIC snapshot, `audit/audit.txt`)

Snapshot: 18 files in `sources.f`, 2,710 lines.

**Parameters and configurations**
- Core: `MEM_BASE=0x8000_0000`, `MEM_BYTES=0x20000` (128 KiB), `FUSION_EN`, `ISOL_EN`, `BR_CMP_EN`. The RTL defaults are `FUSION_EN=1`, `ISOL_EN=1`, `BR_CMP_EN=0`; the ASIC runs override all three to 0 through `VERILOG_TOP_PARAMS`. The default fusion/isolation configuration was run separately on nangate45 (see Default configuration section).
- MMU: `I_ENTRIES=4`, `D_ENTRIES=4`, `ARB_MODE=0` (0 = D-side priority, 1 = round-robin), TLB `ENTRIES=4`, PTW `PA_W=32`. Only the 4+4 / ARB_MODE 0 point has been run.
- Macros: `SV32_FORMAL_PROPS`, `SV32_FORMAL_TABLES_CONSISTENT`, `SV32_FORMAL_PROVE_HELPERS`, `SV32_FORMAL_NO_SAME_TAG`, `SV32_FORMAL_A_INV` (formal only), `SYNTHESIS`, `VERILATOR`, `B9A_TAP` (debug tap). None of the formal macros or `B9A_TAP` is defined in the flow.

**FPGA-specific constructs**
- `(* ram_style = "block" *)` on `imem` and `dmem`, plus `initial $readmemh("imem_init.hex", ...)`, all in `rtl/core/core_top_pipelined.sv` (lines 55-62). That file is replaced by the generated wrapper in the ASIC flow, so these never reach synthesis. The wrapper exposes the memories as ports.
- Remaining `initial` blocks: `sv32_tlb.sv:153` (formal section, starts after the `SV32_FORMAL_PROPS` ifdef at line 129) and `rv32_sv32_asic.sv:860` (inside `B9A_TAP`). Verified: the line-153 `initial` is inside `ifdef SV32_FORMAL_PROPS` (opened at line 129, no `endif` before it), which the flow never defines.
- No Xilinx/Altera primitives or vendor instances found by the grep. One comment in `csr_file.sv` mentions a Vivado synth warning (comment only).

**Constructs that could stress synthesis**
- `unique case` is used widely (decoder, CSR file, PTW, muldiv, core forwarding/result muxes). Synthesis completed with the slang frontend.
- `cover` statements, `$display` (`sv32_mmu_top.sv:209`, under `ifndef SYNTHESIS`) and `$fwrite` (`B9A_TAP`) are gated or ignored by synthesis. Verified: the ORFS slang path passes `-D SYNTHESIS` (`synth_preamble.tcl`), so those blocks are excluded.
- Yosys `check`: 0 problems (no loops, multiple drivers or undriven nets reported).

**Source-modification record**
- `diff -ru` of the snapshot against the originals shows **no content differences** in any shared file: `rtl/core` vs `core_b11c/rtl` and `rtl/mmu` vs `rv32_sv32_mmu/rtl/mmu` differ only in "Only in" notes. The original has `core_top.sv`, `core_top_synth_wrapper_sv.tmpl` and `regfile.sv` that are not in the snapshot (not in `sources.f`; I did not check why, presumably older/unused). The snapshot adds a `LICENSE` file; the original has a `.gitkeep`.
- The only functional source change is the generated wrapper `rtl/rv32_sv32_asic.sv` (memories as boundary ports), which replaces `core_top_pipelined.sv` in `VERILOG_FILES`. It is outside the diffed folders.
- Yosys `check` pass on the synthesized design: 0 problems (`synth_check.txt`). Latch cells were not separately grepped.

## Not yet measured
Gate-level on gt2n and Sky130HD, Sky130HD closing period between 8 and 9 ns (quote about 9 ns), nangate45 fusion-on at 2.3 and 2.4 ns, equal-utilisation rerun across platforms, memory macros (memories are external ports).

## Critical paths (archived)

Full reports: `archive/<platform>__<variant>__6_finish.rpt`; one-line summary per variant: `archive/summary.txt`
(`archive_paths.sh`). The first block is the worst setup path overall; a second block, where present, is a different
path group. Slack units: nangate45/Sky130HD ns, gt2n ps.

| Run | Worst setup path (slack) | Other group |
|---|---|---|
| nangate45 p1.5 | `u_csr_file.satp[25]` -> `u_id_ex.pend2_data_out[26]` (-0.15) | |
| nangate45 p1.6 | `u_ex_mem.alu_result_out[31]` -> `dmem_write_data[10]` (-0.05, output port) | reg-to-reg `alu_result_out[31]` -> `pend2_data_out[26]` (-0.03) |
| nangate45 p2 (closing) | `u_csr_file.satp[26]` -> `dmem_write_data[30]` (+0.04, output port) | reg-to-reg `u_ex_mem.rd_addr_out[3]` -> `u_id_ex.imm_out[20]` (+0.04) |
| gt2n p500 | `alu_result_out[18]` -> `u_mem_wb.muldiv_result_out[11]` (-70.12) | |
| gt2n p525 | `alu_result_out[16]` -> `dmem_write_data[21]` (-37.78) | |
| gt2n p550 | `u_csr_file.satp[22]` -> `dmem_write_data[21]` (-16.27) | reg-to-reg `u_if_id.instr_out[16]` -> `pend2_data_out[31]` (+18.07) |
| gt2n p575 | `u_if_id.instr_out[21]` -> `u_id_ex.pend2_data_out[31]` (-21.66) | |
| gt2n p600 (closing) | `alu_result_out[27]` -> `dmem_write_data[23]` (+1.55, output port) | reg-to-reg `u_id_ex.instr_out[28]` -> `u_id_ex.imm_out[9]` (+6.27) |
| Sky130HD p8 (fails) | `u_csr_file.satp[26]` -> `dmem_write_data[12]` (-0.11) | reg-to-reg `u_mem_wb.instr_out[11]` -> `pc[23]` (-0.11) |
| Sky130HD p9 (closing) | `u_csr_file.satp[24]` -> `u_id_ex.pend2_data_out[31]` (+0.10) | |
| fusion-on 2.0 ns (fus2) | `alu_result_out[30]` -> `u_id_ex.pend2_data_out[31]` (-0.01) | |
| fusion-on 2.2 ns (f2.2) | `u_csr_file.satp[22]` -> `u_id_ex.pend2_data_out[31]` (0.00, VIOLATED, <5 ps) | |

- Several worst paths end at `dmem_write_data`, a top-level output driven from `alu_result_out`. Their slack depends on
  the SDC output delay (15% of the period) and on the memories being external ports, so the closing periods above are
  partly set by that I/O constraint. At gt2n p600 the output-port path (+1.55 ps) is tighter than the reg-to-reg path.
- The failing path moves with the period (gt2n p500-p575), consistent with the non-monotonic slack noted above.
