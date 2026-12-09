## B13b STATE (DONE for simulation; Vivado points 2/12) — paste at the top of HANDOFF.md
- docs/results/b13b_results.md, tlb_sweep.png, sweep/sweep_sim.csv (312 runs, 0 failed, check_sweep.py OK). New files only: sw/sweep, scripts/sweep, docs/results/sweep.
- Key facts: 6 cycles and 2 walker reads per 4 KiB miss (1 read for 4 MiB); TLB gain is a cliff at working-set size; mixed small kernel indifferent to size; 4M mapping flattens everything.
- Vivado sweep: only MMU 4/4 and 8/8 exist. Run scripts/sweep/vivado_sweep.ps1 on the Windows VM for the other 10, then parse_vivado.py.
- NOT done: CoreMark/Dhrystone/Embench port (not attached), Spike check of kernels, I != D Vivado points. Next block: B14 (packaging) — only after the Vivado points or marking them "not measured".
