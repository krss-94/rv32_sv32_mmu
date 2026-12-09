#!/usr/bin/env bash
# LIMIT: the 15 B10b RTL mutants were not run on the corrected core; the "first-version-fix control" was never re-run.
# Linux VM. Needs the same env as `make sim`: REPO, CORE (core @30fa157 with b8b..b9c AND the b11c patches, never built), SPIKE, CC/OBJCOPY.
# Expected (from B10b/B11a): 14 killed, m15 survives at SYSTEM level (rr_ptr stuck changes replacement only); m15 is killed at unit level by tb_tlb_open section F (verified: script 3 / sandbox run).
set -uo pipefail
REPO=${REPO:-$HOME/rv32_sv32_mmu}; : "${CORE:?}"; : "${SPIKE:?}"; export REPO CORE WORK=${WORK:-/tmp/b10b_mut_c}
cd "$REPO/sw/mmu" && SPIKE=$SPIKE CORE=$CORE bash run_all.sh 2>&1 | tail -5     # builds the suite + golden .snorm files
cd "$REPO" && python3 verif/mutation/rtl_mutants_b10b.py mut 2>&1 | tee /tmp/b10b_mut_corrected.txt
echo; echo "== control: revert the b11c fusion patch on a fresh core copy; t_fused_mmu AND t_fused_mmu2 must FAIL, and PASS with the patch =="
echo "The wrong 'first-version fix' of progress3 is not preserved in the repo, so it cannot be re-run; the revert control below is the reproducible one."
C2=/tmp/core_nob11c; rm -rf $C2; cp -r "$CORE" $C2
# core copy must be the b11c-patched tree; undo only the fusion pend2 patch:
( cd $C2 && patch -R -p1 < "$REPO/rtl/core_patches/b11c/b11c_fusion_pend2_pc.patch" ) || { echo "reverse patch failed: check the -p level / that CORE has the patch applied"; exit 2; }
echo "Now build a Df/Xf sim from $C2 exactly as for make sim (wc_build_b9b.sh ... 1 1 0), then:"
echo "  cd $REPO/sw/mmu && CORE=$C2 SPIKE=$SPIKE SIM=<sim built from $C2> bash run_rtl.sh t_fused_mmu t_fused_mmu2   # expect FAIL FAIL"
echo "  same with the patched core's sim                                                                           # expect PASS PASS"
