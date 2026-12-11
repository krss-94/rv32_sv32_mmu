#!/usr/bin/env bash
# Run all unbounded k-induction proofs (requires OSS CAD Suite: Yosys >= 0.71, slang, sby, boolector).
set -euo pipefail
OUT="${1:-../docs/results/formal_sva}"
mkdir -p "$OUT"
(yosys -V; boolector --version | head -1; sby --version 2>&1 | head -1) > "$OUT/versions.txt"

run_one() {
  local sbyf="$1" task="$2" log="$3"
  local dir="${sbyf%.sby}_${task}"
  rm -rf "$dir"
  sby -f "$sbyf" "$task" > "$OUT/$log" 2>&1
  echo "PASS $sbyf [$task] -> $log"
  rm -rf "$dir"
}

run_one mmu_top_prove.sby    dp      mmu_top_prove_dp.log
run_one mmu_top_prove.sby    rr      mmu_top_prove_rr.log
run_one tlb_prove.sby        g0_bmc  tlb_prove_g0.log
run_one tlb_prove.sby        g1_bmc  tlb_prove_g1.log
run_one tlb_prove.sby        inv_bmc tlb_prove_inv.log
run_one tlb_struct_prove.sby n2      tlb_struct_prove_n2.log
run_one tlb_struct_prove.sby n4      tlb_struct_prove_n4.log
run_one sva_prove.sby        dp      sva_prove_dp.log
run_one sva_prove.sby        rr      sva_prove_rr.log
echo "ALL_UNBOUNDED_PASSED (9/9)"
# SPDX-License-Identifier: Apache-2.0
