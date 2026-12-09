# B11c progress 5 (env rebuilt from scratch; partial B11b + standalone_checks)
Core @30fa157 + b8b,b9a,b9b,b9c,b11c(corrected). Verilator 5.020, riscv64-unknown-elf-gcc 13.2.0, Spike d56c7ec (-O1 build, Werror sed). 1 CPU.
Tapped B_fusion_only sim md5 6ed613d1ac12af8a8ae5fee78c12b115 = same as progress4. Other tapped sims: D aaa02ea6.., X cfa757c5.., Y 139cada9...

## B11b random lockstep vs Spike, fusion criterion (strict store/csr/trap in order + final regs + final mem). THIS IS PARTIAL, NOT THE ACCEPTANCE RUN.
| Run | Configs | Programs | Result | Events |
|---|---|---|---|---|
| seed 103 idx 0-2 | B only | 3 | 3 PASS | 208,751 |
| seed 103 idx 0 | D,X,Y | 1 | PASS | 74,648 |
| seed 103 idx 3-22 | B,D,X,Y | 20 | 20 PASS, 0 DIV, 0 GENFAIL | 1,375,049 |
| seed 104 idx 0-21 | B,D,X,Y | 22 | 21 PASS, 0 DIV, 1 GENFAIL (idx 13) | 1,515,711 |
Coverage of the acceptance target (5 seeds x 1000 x 4 configs): ~45 programs of 5000 per config (<1%).

## GENFAIL seed 104 idx 13 (generator/engine bug, Spike-side; not an RTL result)
Spike ends x31=0xBAD0. Spike log: M-mode `m_trap` runs `csrr t0,mepc; sw t0,68(sp); lw t1,0(t0)` at pc 0x8000016c and takes trap_load_access_fault, tval 0x20004ff8. So mepc is the virtual code address 0x20004ff8 (the fetch-across-page-boundary VA, +0xFF8) and the M handler loads from it as a physical address. Hypothesis (NOT verified): the engine's M handler assumes mepc is readable in M-mode, which fails for this code VA. Fix the generator/engine first; repro: `python3 tb/lockstep/rand_prog.py repro --seed 104 --idx 13 --spike .. --sim ...`. Seeds 101,102 smoke (earlier sessions) did not hit it.

## standalone_checks.sh on the corrected core (clean untapped sims; 15 test bins built with the lockstep script's gcc flags)
| Config | Result |
|---|---|
| D (1,1,0) | PASS=15 FAIL=0 |
| X (1,1,1) | PASS=15 FAIL=0 |
| Y (1,0,1) | PASS=14 FAIL=1: t_hpm_isol idle-cycle count flat 0,0,0 (probably ISOL=0, not verified) |
B (1,0,0) not run.

## NOT run
B11b seeds 101..105 x 1000 on B,D,X,Y (needs ~17 h on 1 CPU: run on the VM); generator fix for idx 13; mutants on the corrected core; first-version-fix control re-run; standalone on B and FUSION_EN=0 configs; diagnosis of Y t_hpm_isol.
