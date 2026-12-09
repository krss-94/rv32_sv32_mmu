#!/usr/bin/env bash
# B11a: build every sw/mmu test, build tapped sims for the FUSION_EN=0 configs, run per-commit lockstep vs Spike.
# usage: CORE=<core @30fa157 patched b8b..b9c, never built> SPIKE=<spike> [CC=.. OBJCOPY=.. OBJDUMP=..] \
#        [CONFIGS="A_baseline C_isol_only D_isol_scope_ablation"] [WORK=/tmp/lockstep_mmu] run_lockstep_mmu.sh [test ...]
# SKIP_BUILD=1 reuses the sims in $WORK (their md5 is printed and stored in the JSON).
set -euo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd); CORE=$(realpath "${CORE:?}"); SPIKE=${SPIKE:-spike}
WORK=${WORK:-/tmp/lockstep_mmu}; CONFIGS=${CONFIGS:-"A_baseline C_isol_only D_isol_scope_ablation"}
CC=${CC:-riscv32-unknown-elf-gcc}; OBJCOPY=${OBJCOPY:-riscv32-unknown-elf-objcopy}; OBJDUMP=${OBJDUMP:-riscv32-unknown-elf-objdump}
mkdir -p "$WORK"
for mk in Makefile Makefile.ss; do make -s -C "$REPO/sw/mmu" -f $mk CC="$CC" OBJCOPY="$OBJCOPY" OBJDUMP="$OBJDUMP" > "$WORK/$mk.log" 2>&1 || { tail -20 "$WORK/$mk.log"; exit 1; }; done
sims=()
for c in $CONFIGS; do
  case $c in
    A_baseline) g="0 0 0" ;; C_isol_only) g="0 1 0" ;; D_isol_scope_ablation) g="0 1 1" ;; B_fusion_only) g="1 0 0" ;; D_proposed) g="1 1 0" ;; X_fusion_isol_br) g="1 1 1" ;; Y_fusion_br) g="1 0 1" ;;
    *) echo "unknown or FUSION_EN=1 config: $c (fusion is block B11c)"; exit 2 ;;
  esac
  if [ "${SKIP_BUILD:-0}" != 1 ]; then
    rm -rf "$WORK/core_$c"; cp -r "$CORE" "$WORK/core_$c"
    rm -rf "$WORK/core_$c"/sim/obj_* "$WORK/core_$c"/sim_*
    python3 -I "$REPO/tb/lockstep/add_tap.py" "$WORK/core_$c/sim/tb_pipeline.cpp"
    VEXTRA="${VEXTRA:-}" REPO="$REPO" bash "$REPO/rtl/core_patches/b9b/scripts/wc_build_b9b.sh" "$WORK/core_$c" $g ls_$c > "$WORK/build_$c.log" 2>&1 || { tail -20 "$WORK/build_$c.log"; exit 1; }
  fi
  sims+=(--sim "$c=$WORK/core_$c/ls_$c")
done
exec python3 -I "$REPO/tb/lockstep/lockstep.py" --spike "$SPIKE" --sw "$REPO/sw/mmu" --json "${JSON:-$WORK/lockstep_summary.json}" "${sims[@]}" "$@"
# SPDX-License-Identifier: Apache-2.0
