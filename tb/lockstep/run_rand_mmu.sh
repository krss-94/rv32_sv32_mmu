#!/usr/bin/env bash
# B11b: random-program lockstep (Spike vs RTL, FUSION_EN=0). Reuses the tapped sims that `make lockstep` built (same WORK dir, md5 printed),
# or builds them the same way when they are missing.
# usage: CORE=<patched never-built core> SPIKE=<spike> [CC/OBJCOPY/OBJDUMP] [CONFIGS="A_baseline ..."] [WORK=/tmp/lockstep_mmu] \
#        [SEEDS="101 102 103 104 105"] [N=1000] [FINDING1=1] run_rand_mmu.sh [extra rand_prog.py run args]
# First run it small: N=20 SEEDS=101 CONFIGS=A_baseline make randlock
set -euo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd); SPIKE=${SPIKE:-spike}; WORK=${WORK:-/tmp/lockstep_mmu}; CONFIGS=${CONFIGS:-"A_baseline C_isol_only D_isol_scope_ablation"}
CC=${CC:-riscv32-unknown-elf-gcc}; OBJCOPY=${OBJCOPY:-riscv32-unknown-elf-objcopy}; OBJDUMP=${OBJDUMP:-riscv32-unknown-elf-objdump}
mkdir -p "$WORK"; sims=()
for c in $CONFIGS; do
  case $c in A_baseline) g="0 0 0" ;; C_isol_only) g="0 1 0" ;; D_isol_scope_ablation) g="0 1 1" ;; B_fusion_only) g="1 0 0" ;; D_proposed) g="1 1 0" ;; X_fusion_isol_br) g="1 1 1" ;; Y_fusion_br) g="1 0 1" ;; *) echo "unknown or FUSION_EN=1 config: $c"; exit 2 ;; esac
  if [ ! -x "$WORK/core_$c/ls_$c" ]; then
    CORE=$(realpath "${CORE:?need CORE to build the sims}"); rm -rf "$WORK/core_$c"; cp -r "$CORE" "$WORK/core_$c"; rm -rf "$WORK/core_$c"/sim/obj_* "$WORK/core_$c"/sim_*
    python3 -I "$REPO/tb/lockstep/add_tap.py" "$WORK/core_$c/sim/tb_pipeline.cpp"
    VEXTRA="${VEXTRA:-}" REPO="$REPO" bash "$REPO/rtl/core_patches/b9b/scripts/wc_build_b9b.sh" "$WORK/core_$c" $g ls_$c > "$WORK/build_$c.log" 2>&1 || { tail -20 "$WORK/build_$c.log"; exit 1; }
  fi
  sims+=(--sim "$c=$WORK/core_$c/ls_$c")
done
f1=(); [ "${FINDING1:-0}" = 1 ] && f1=(--finding1)
exec python3 -I "$REPO/tb/lockstep/rand_prog.py" run --spike "$SPIKE" --cc "$CC" --objcopy "$OBJCOPY" --objdump "$OBJDUMP" --work "${RWORK:-/tmp/rand_mmu}" \
  --seeds ${SEEDS:-101 102 103 104 105} --n "${N:-1000}" "${f1[@]}" "${sims[@]}" "$@"
# SPDX-License-Identifier: Apache-2.0
