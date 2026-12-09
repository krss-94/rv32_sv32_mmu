# B13c: closing the limits (status as of this run)
Legend: CLOSED = done and reproduced; NEEDS-RUN = script provided, result not yet seen; SCOPED-OUT = cannot be closed with what exists, removed from claims.

## CLOSED (run in the Claude sandbox, yosys 0.33, verilator 5.020, `design.il` regenerated with `read_verilog -sv rtl/mmu/sv32_tlb.sv; prep -top sv32_tlb`; cell line numbers identical to the earlier analysis)
- tb_tlb_open on clean RTL: PASS, 150 checks, 0 errors (was 107).
- ALL 142 yosys mutations of `$procmux$1001` (26) and `$procmux$760` (116): 135 killed, 7 survive = exactly the 7 proven equivalent by 1-step induction (rows 120,124,130,134,137,141,142). No unclassified step-check failures remain. Table: docs/results/tlb_mutants_all142.csv.
  - Row 42 (`$procmux$760`, select forced 0) first SURVIVED the 107-check bench: it is a real TLB-level gap (an `inv_v` and a same-tag `fill_v` in the same cycle let the mutant overwrite entry flags; the TLB spec gives invalidate priority over fill). New section E of the bench closes it. Not analysed: whether the MMU can ever issue both in one cycle (system-level reachability).
- B10b m15 (round-robin pointer stuck) survived the directed suite at system level (replacement only). tb_tlb_open section F (successive fills in a full TLB go to r, r+1, r+2 ... mod 4) kills it at unit level; clean passes. Verified: m15 build FAILS F#2..#4.
- Mutant 76 (reconstructed row 3) and all other `$procmux$760` modes are now classified by actual bench runs (previously "step-check fail, unclassified").
- The clean tb_tlb_open pass and the mutant kills were reproduced without MCY (yosys only).

## NEEDS-RUN (scripts in close_limits/, written but NOT executed: they need Spike, the RISC-V toolchain, the core copy or Vivado, none of which exist in the sandbox)
1. 1_randlock_A_C.sh: random Spike lockstep on A (0,0,0), C (0,1,0), and (0,1,1), seeds 101..105 x 1000. Clean = PASS=1000 DIV=0 GENFAIL=0 exit=0 per seed per config.
2. 2_b10b_mutants_and_control.sh: 15 B10b mutants on the corrected core (expect 14 killed + m15 surviving at system level) and the revert-b11c-patch control (t_fused_mmu and t_fused_mmu2 must FAIL, PASS with the patch).
3. 3_tlb_unit_m15_and_all142.sh: reproduce the CLOSED items above on the Linux VM (expected output stated in the script header).
4. 4_vivado_more.ps1: noise probe (4x4, 8x4, 4x8, 8x8 at 7.5 and 8.5 ns, a PERIOD perturbation, not a seed sweep) and fusion-off core at 12/13/15 ns.
5. 5_spike_xcheck_sweep.py: every sweep kernel on Spike vs the RTL checksum.

## SCOPED-OUT (cannot be closed; do not claim)
- First-version-fix control: the original wrong patch is not preserved in the repo. The revert-patch control (script 2) replaces it.
- Mutant 76 unbounded proof: only bounded (5 cycles from reset, V pinned to 1) at TLB level; the bench now kills it at TLB level, and the MMU never fills V=0 (from the earlier analysis; the fill assertions in sv32_mmu_top were not re-read here). Not an unbounded equivalence proof.
- CoreMark/Dhrystone/Embench: no sources in this repo.
- Core-level I/D other than 4/4: needs a core RTL change (excluded in B13b).
- Vivado: single runs; true multi-seed is not available in the batch flow here.

## Status update 2026-12-09 (B14 reconciliation)
- close_limits/1 (random lockstep A, C, D_isol_scope_ablation, seeds 101..105 x 1000): DONE on the BRAM core (core_b11c + rtl/core_patches/bram). PASS=1000 DIV=0 GENFAIL=0 exit=0 on all 5 seeds (docs/results/bram/seed_10*.log). Not run on the unpatched core_b11c separately; the BRAM core is cycle-identical to it on the 288-run sweep grid.
- close_limits/3: already CLOSED above (sandbox).
- close_limits/4: not run as written. Related BRAM-core Vivado runs exist (docs/results/b13d_bram.md): A at 13/13.5/14/14.5/15 ns, B/C/D/X at 18 ns.
- close_limits/2 (15 B10b mutants + revert-b11c control on the corrected core), /5 (Spike cross-check of sweep kernels), /6 (marker probe): NOT RUN, no result files in this repo.
- close_limits/6 docstring refers to 12 data-kernel rows where RTL differs from Spike by exactly 100*(0x93-0x53) = 0x1900. No result for the probe is recorded here, so the cause (test artifact vs RTL load behaviour) is unresolved.
