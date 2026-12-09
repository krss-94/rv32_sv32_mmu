#!/usr/bin/env bash
# B11b acceptance: seeds 101..105 x 1000 programs x 3 configs, one process per seed (parallel).
# usage: CORE=<patched never-built core> SPIKE=<spike> CC=.. OBJCOPY=.. OBJDUMP=.. bash scripts/run_b11b_full.sh
# Optional: SEEDS="101 102" N=1000 FINDING1=0 JOBS=<parallel jobs, default all seeds>
# Run it with nohup ... & ; results: /tmp/b11b_full/seed_<s>.log and a summary at the end.
set -uo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd); SEEDS=${SEEDS:-"101 102 103 104 105"}; N=${N:-1000}; OUT=${OUT:-/tmp/b11b_full}
mkdir -p "$OUT"
# build the three tapped sims once (N=1, avoids 5 processes building the same sims)
N=1 SEEDS=101 RWORK=$OUT/warm bash "$REPO/tb/lockstep/run_rand_mmu.sh" > "$OUT/warm.log" 2>&1 || { tail -20 "$OUT/warm.log"; exit 1; }
pids=()
for s in $SEEDS; do
  ( SEEDS=$s N=$N RWORK=$OUT/w$s bash "$REPO/tb/lockstep/run_rand_mmu.sh" > "$OUT/seed_$s.log" 2>&1; echo "exit=$?" >> "$OUT/seed_$s.log" ) &
  pids+=($!)
done
wait "${pids[@]}"
echo "=== B11b FULL SUMMARY ==="; grep -H -E "^seed |^programs=|group \[|exit=" "$OUT"/seed_*.log
# SPDX-License-Identifier: Apache-2.0
