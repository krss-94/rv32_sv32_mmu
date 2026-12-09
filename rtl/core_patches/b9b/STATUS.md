# B9b: BUILT AND VERIFIED: dmem 16/16 vs Spike (+ordered) on FUSION_EN=0 configs, ifetch 9/9, smode 15/15 x5, old 92/92 x5.
Apply: core @30fa157 + b8b_core.patch + b9a_over_b8b.patch + b9b_over_b9a.patch.
Build: REPO=<repo> [VEXTRA=-DB9A_TAP] bash scripts/wc_build_b9b.sh <core> <FUSION> <ISOL> <BRCMP> <out>
Run:   SPIKE=<spike> GCC=<gcc> OBJCOPY=<objcopy> ORDERED=1 bash scripts/run_lockstep_dmem.sh <sim>   -> DMEM PASS=16 FAIL=0
