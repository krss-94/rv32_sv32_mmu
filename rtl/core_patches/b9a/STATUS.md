# B9a: BUILT AND VERIFIED: ifetch 9/9 vs Spike, old 92/92 x5, smode 15/15 x5. See docs/results/b9a_results.md and docs/decisions/D7.md.
Apply: copy of core @30fa157, `patch -p1 < b8b_core.patch`, then `patch -p1 < b9a_over_b8b.patch`.
Build: `REPO=<repo> bash scripts/wc_build_b9a.sh <core copy> 0 1 1 <name>` (FUSION_EN=0). Check: `SPIKE=<spike> bash scripts/run_lockstep_ifetch.sh <sim>` -> expect `=== IFETCH PASS=9 FAIL=0 ===`.
