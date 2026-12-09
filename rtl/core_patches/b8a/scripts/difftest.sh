#!/bin/bash
# differential regression: original-RTL sim vs patched-RTL sim, identical stdout trace required
ROOT=${CORE:?set CORE=<core checkout>}; B=${B8A_BUILD:?set B8A_BUILD=<dir with bo/ and bn/ built sims>}; OUT=$B/out; mkdir -p $OUT
cd $ROOT
export TB_TRACE=1
pass=0; fail=0; nb=0
for d in "$@"; do for f in $d/*.s; do
  n=$(basename $f .s)
  riscv64-unknown-elf-gcc -march=rv32im_zicsr -mabi=ilp32 -nostartfiles -nostdlib -static -T sw/boot/link_spike.ld $f -o $OUT/$n.elf 2>$OUT/$n.gcc.log || { echo "BUILD FAIL $n"; nb=$((nb+1)); continue; }
  riscv64-unknown-elf-objcopy -O binary $OUT/$n.elf $OUT/$n.bin
  $B/bo/obj/sim_orig $OUT/$n.bin 3000 >$OUT/$n.orig.txt 2>/dev/null
  $B/bn/obj/sim_new  $OUT/$n.bin 3000 >$OUT/$n.new.txt 2>/dev/null
  if cmp -s $OUT/$n.orig.txt $OUT/$n.new.txt && [ -s $OUT/$n.orig.txt ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "DIFF/EMPTY $n"; fi
done; done
echo "same-trace=$pass differ-or-empty=$fail build-fail=$nb"
