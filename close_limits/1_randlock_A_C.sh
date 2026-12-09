#!/usr/bin/env bash
# LIMIT: fusion configs A (0,0,0) and C (0,1,0) were never in the random Spike lockstep. Also covers 0,1,1 (D_isol_scope_ablation).
# Linux VM, repo ~/rv32_sv32_mmu (or ~/rv32_f1). Use the SAME env as the run that produced /tmp/b11b_f1.out:
#   history | grep run_b11b_full      -> copy CORE=/SPIKE=/CC=/OBJCOPY=/OBJDUMP= from that line.
# Step 1 (smoke, ~minutes): bash 1_randlock_A_C.sh smoke      Step 2 (full, ~2 h 10 min, 5 parallel seeds): nohup bash 1_randlock_A_C.sh full > /tmp/b11b_AC.out 2>&1 &
set -uo pipefail
REPO=${REPO:-$HOME/rv32_sv32_mmu}; cd "$REPO"
: "${CORE:?set CORE (patched never-built core, as in the earlier run)}"; : "${SPIKE:?set SPIKE}"
export CONFIGS="A_baseline C_isol_only D_isol_scope_ablation" FINDING1=1 WORK=${WORK:-/tmp/lockstep_AC}
case "${1:-smoke}" in
  smoke) N=20 SEEDS=101 RWORK=/tmp/rand_AC_smoke bash tb/lockstep/run_rand_mmu.sh ;;
  full)  OUT=/tmp/b11b_AC N=1000 bash scripts/run_b11b_full.sh ;;
esac
echo "CLEAN only if: every seed shows programs=1000 PASS=1000 DIV=0 GENFAIL=0 and exit=0, for all 3 configs."
