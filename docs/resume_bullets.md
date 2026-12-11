# Resume bullets (numbers only from docs/results/; [X] = not measured)

- Designed and integrated a parameterized Sv32 MMU (split I/D TLBs, 2-level PTW, ASID, 4 MiB superpages, sfence.vma, Svade) into a pipelined RV32IM core; verified in lockstep against Spike: 5 seeds x 1000 random paging programs on fusion configs B/D/X/Y, 0 divergences (docs/results/b11c_wrapup.md, b11b_f1/).
- Built a verification stack: SymbiYosys BMC/PDR proofs, 16 SVA, pyvsc coverage (124/132 bins, line 97.5%), 12/12 planted system-level mutants killed with the unmutated control surviving (docs/results/verif_summary.md, mutation_planted.csv).
- Root-caused 3 pipeline/MMU bugs found by directed tests and lockstep (stale-walk TLB fill after csrw satp, stale fetch-fault latch faulting the wrong address after a redirect, fused-load fault losing an ADD result).
- Ran a 12-point TLB-size sweep (288 simulation runs, 0 failed): per-miss cost exactly 6 cycles; 4 MiB superpages flatten all kernels to ~1 miss (docs/results/b13b_results.md).
- Closed timing on Artix-7 xc7a100t at 14 ns (config A, WNS +0.168 ns, 64 RAMB36) with a BRAM-inferred core, equivalent to the original on 288/288 sweep runs (docs/results/b13d_bram.md).
- CoreMark/Dhrystone with the MMU on vs off (same RTL, ideal memory): +0.0005% cycles CoreMark, +0.027% Dhrystone with a 4 MiB superpage; Dhrystone +3.18% with 4 KiB pages. Config A: 1.2530 CoreMark/MHz, 0.5978 DMIPS/MHz.
- BRAM core (128 KiB, 64 RAMB36) closes at 14 ns under 4 placement-directive variants, WNS +0.168 to +0.317 ns (docs/results/bram/vivado_placement_variants.txt). Placement variants, not random seeds; config A only.
- Ran a 12-point standalone-MMU Vivado sweep (xc7a100t, 8.0 ns target, 4 placements each): post-route 372-1853 LUTs, ~69-75 LUTs per TLB entry (docs/results/sweep/sweep_vivado.csv). [X] multi-seed spread: not measured.
