#!/bin/bash
# Lockstep for sw/test/stage_smode against Spike. Run from the core root.
# usage: SPIKE=<spike> [GCC=..] [ORDERED=1] run_lockstep_smode.sh <sim>
# ORDERED=1 (FUSION_EN=0 builds only) also compares commit order; t_smode_csr_masks is
# expected to differ there at 5 raw pre-mask reads (x2,x5,x6,x20,x21).
# --instructions must be large: in this Spike build a trap forfeits the rest of the
# current 5000-step slice, so a small limit silently truncates the trace.
HERE=$(cd "$(dirname "$0")" && pwd)
SIM=$(realpath "${1:?sim binary}"); SPIKE=${SPIKE:-spike}
GCC=${GCC:-riscv32-unknown-elf-gcc}; OBJCOPY=${OBJCOPY:-riscv32-unknown-elf-objcopy}
O=${OUT:-harness/out_smode}; mkdir -p $O; export TB_TRACE=1; P=0; F=0
for f in sw/test/stage_smode/*.s; do b=$(basename $f .s)
  $GCC -march=rv32im_zicsr -mabi=ilp32 -nostartfiles -nostdlib -static -T sw/boot/link_spike.ld $f -o $O/$b.elf || { F=$((F+1)); echo "BUILD FAIL $b"; continue; }
  $OBJCOPY -O binary $O/$b.elf $O/$b.bin
  timeout 60 $SPIKE --isa=rv32im_zicsr_zicclsm --priv=msu -m0x80000000:0x1000000 --instructions=100000 -l --log-commits $O/$b.elf 2>$O/$b.sraw
  $SIM $O/$b.bin 3000 2>/dev/null >$O/$b.rraw
  python3 harness/spike_normalize.py $O/$b.sraw | sort >$O/$b.snorm
  python3 harness/spike_normalize.py $O/$b.rraw | sort >$O/$b.rnorm
  if diff -q $O/$b.snorm $O/$b.rnorm >/dev/null && grep -q '^x31 0x600d' $O/$b.snorm; then P=$((P+1)); echo "PASS $b"
  else F=$((F+1)); echo "FAIL $b"; diff $O/$b.snorm $O/$b.rnorm | head -12; fi
  [ "${ORDERED:-0}" = 1 ] && echo "  $(python3 $HERE/ordered_cmp.py $O/$b.sraw $O/$b.rraw | cut -c1-200)"
  rm -f $O/$b.sraw $O/$b.rraw
done
echo "=== SMODE PASS=$P FAIL=$F ==="
