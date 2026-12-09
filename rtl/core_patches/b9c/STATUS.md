# B9c: BUILT AND VERIFIED: stage_sfence 12/12 on FUSION_EN=0 configs (8 vs Spike ordered + 4 self-checked), negative control 11/12, mutants 8/8 killed, regressions unchanged (dmem 16/16, ifetch 9/9, smode 15/15 x5, old 92/92 x5), standalone MMU sims 27/27, SVA 2/2, mmu_top dp BMC30 clean.
Apply: core @30fa157 + b8b_core.patch + b9a_over_b8b.patch + b9b_over_b9a.patch + b9c_over_b9b.patch (patch -p1 each, in order).
Build: VEXTRA= REPO=<repo> bash rtl/core_patches/b9b/scripts/wc_build_b9b.sh <core copy> <fusion> <isol> <brcmp> <name>  (FUSION_EN=0 for paging; export VEXTRA even if empty)
Run:   SPIKE=<spike> GCC=riscv64-unknown-elf-gcc OBJCOPY=riscv64-unknown-elf-objcopy ORDERED=1 bash rtl/core_patches/b9c/scripts/run_lockstep_sfence.sh <sim> -> SFENCE PASS=12 FAIL=0 (copy sw/test/stage_sfence into the core first)
Mutants: REPO=.. WC=<good core copy> GOODOUT=<out_sfence dir of a good run> bash rtl/core_patches/b9c/scripts/run_mutants_b9c.sh
Details: docs/results/b9c_results.md, docs/decisions/D9.md, docs/arch_spec.md section 14.
