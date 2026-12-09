# B11c wrap-up (2026-12-07)

Finding 1 adopted: a pointer PTE with U, A or D set raises a page fault (matches Spike).
Patch: rtl/core_patches/b11b/finding1_ptw_nonleaf_uad.patch (sv32_ptw.sv + model/sv32_model.py).

Evidence:
- B11b lockstep vs Spike, FINDING1=1: seeds 101-105 x 1000 programs, configs B,D,X,Y. PASS=5000 DIV=0 GENFAIL=0, exit=0 on all seeds. 343,206,698 events. Files in docs/results/b11b_f1/
- Directed suite on patched copy: 50/50 PASS (earlier session)
- make sim on adopted repo: ALL SIM PASS (28 runs), including MMU_FLAGS
- make formal on adopted repo: exit 0
- tb_tlb_open on clean RTL: 107 checks, 0 errors
- 12 planted mutants on patched copy: all killed, control survived (earlier session)

MMU-compatible fusion configs (verified): B (1,0,0), D (1,1,0), X (1,1,1), Y (1,0,1).
Not covered: A (0,0,0) and C (0,1,0).

Not done: 15 B10b mutants and first-version-fix control on corrected core; random lockstep on A and C; tb_tlb_open mutant kill check not reproduced in this VM (no MCY); other procmux$760 modes not run through tb_tlb_open.
