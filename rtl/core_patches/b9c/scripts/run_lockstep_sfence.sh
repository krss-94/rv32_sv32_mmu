#!/bin/bash
# B9c runner for sw/test/stage_sfence. Run from the core root.
# usage: SPIKE=<spike> [GCC=..] [OBJCOPY=..] [ORDERED=1] run_lockstep_sfence.sh <sim>
#  t_sf_*  : final state + memory trace vs Spike (like the other stages)
#  t_sfx_* : '# SELFCHECK' tests: final x registers vs the '# EXPECT xN=0x..' header (Spike flushes its whole TLB on every
#            sfence/satp write, so selective flush / stale-without-sfence cannot be confirmed by it). Spike's verdict is printed as info.
# SPIKE_CACHED=1: reuse $OUT/<test>.snorm from an earlier run instead of running Spike (used by the mutant runner).
# NOCNT=1: skip the B9C_CNT checks (negative control on a pre-B9c sim that has no counters).
# every test: x31==0x600D, no 'B9C_ASSERT' line, B9C_CNT stale_fill==0, and '# EXPECT_STALE_DROP_GE n' if present.
HERE=$(cd "$(dirname "$0")" && pwd)
SIM=$(realpath "${1:?sim binary}"); SPIKE=${SPIKE:-spike}
GCC=${GCC:-riscv32-unknown-elf-gcc}; OBJCOPY=${OBJCOPY:-riscv32-unknown-elf-objcopy}
O=${OUT:-harness/out_sfence}; mkdir -p $O; export TB_TRACE=1; P=0; F=0
for f in sw/test/stage_sfence/*.s; do b=$(basename $f .s); ok=1; msg=""
  $GCC -march=rv32im_zicsr -mabi=ilp32 -nostartfiles -nostdlib -static -T sw/boot/link_spike.ld $f -o $O/$b.elf || { F=$((F+1)); echo "BUILD FAIL $b"; continue; }
  $OBJCOPY -O binary $O/$b.elf $O/$b.bin
  if [ "${SPIKE_CACHED:-0}" = 1 ] && [ -f $O/$b.snorm ]; then :; else
  timeout 120 $SPIKE --isa=rv32im_zicsr_zicclsm --priv=msu -m0x80000000:0x1000000 --instructions=100000 -l --log-commits $O/$b.elf 2>$O/$b.sraw
  python3 harness/spike_normalize.py $O/$b.sraw | sort >$O/$b.snorm; fi
  $SIM $O/$b.bin 3000 2>$O/$b.err >$O/$b.rraw
  python3 harness/spike_normalize.py $O/$b.rraw >$O/$b.rfinal; sort $O/$b.rfinal >$O/$b.rnorm
  grep -q '^x31 0x600d' $O/$b.rnorm || { ok=0; msg="$msg no-x31;"; }
  grep -q B9C_ASSERT $O/$b.rraw && { ok=0; msg="$msg B9C_ASSERT;"; }
  cnt=$(grep B9C_CNT $O/$b.err | tail -1); sf=$(echo "$cnt" | sed -n 's/.*stale_fill=\([0-9]*\).*/\1/p'); sd=$(echo "$cnt" | sed -n 's/.*stale_drop=\([0-9]*\).*/\1/p')
  [ "${NOCNT:-0}" = 1 ] || [ "${sf:-1}" = 0 ] || { ok=0; msg="$msg stale_fill=$sf;"; }
  need=$(sed -n 's/^# EXPECT_STALE_DROP_GE \([0-9]*\).*/\1/p' $f); [ -z "$need" ] || [ "${NOCNT:-0}" = 1 ] || { [ "${sd:-0}" -ge "$need" ] || { ok=0; msg="$msg stale_drop=$sd<$need;"; }; }
  if grep -q '^# SELFCHECK' $f; then
    for kv in $(sed -n 's/^# EXPECT \(x.*\)/\1/p' $f); do r=${kv%%=*}; v=${kv##*=}
      got=$(awk -v r=$r '$1==r{print $2}' $O/$b.rfinal); [ "$got" = "$v" ] || { ok=0; msg="$msg $r got=${got:-none} exp=$v;"; }
    done
    sp="spike-differs"; diff -q $O/$b.snorm $O/$b.rnorm >/dev/null && sp="spike-agrees"; kind="selfcheck/$sp"
  else
    diff -q $O/$b.snorm $O/$b.rnorm >/dev/null || { ok=0; msg="$msg differs-from-spike;"; }; grep -q '^x31 0x600d' $O/$b.snorm || { ok=0; msg="$msg spike-no-x31;"; }; kind="spike"
  fi
  if [ $ok = 1 ]; then P=$((P+1)); echo "PASS $b [$kind] stale_drop=${sd:-?} stale_fill=${sf:-?}"
  else F=$((F+1)); echo "FAIL $b [$kind]$msg"; diff $O/$b.snorm $O/$b.rnorm | head -8; fi
  [ "${ORDERED:-0}" = 1 ] && [ "$kind" = spike ] && echo "  $(python3 $HERE/../../b9b/scripts/ordered_cmp.py $O/$b.sraw $O/$b.rraw | cut -c1-200)"
  [ -f $O/$b.sraw ] && rm -f $O/$b.sraw
done
echo "=== SFENCE PASS=$P FAIL=$F ==="
