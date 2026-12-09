#!/bin/bash
# Standalone expected-value checks for the B8a directed tests (run on RTL sim; no Spike here).
SIM=${SIM:?set SIM=<patched sim binary>}; ROOT=${ROOT:?set ROOT=<dir containing sw/test/stage_smode>}; CORE=${CORE:?set CORE=<core checkout>}; OUT=${OUT:-/tmp/b8a_out}; mkdir -p $OUT
export TB_TRACE=1
F=0; P=0
getreg(){ $SIM $OUT/$1.bin 3000 2>/dev/null | grep "^core" | awk -v r="$2" '$6==r{v=$7} END{print v}'; }
eq(){ got=$(getreg $1 $2); if [ "$got" == "$3" ]; then P=$((P+1)); echo "  OK $1.$2=$got"; else F=$((F+1)); echo "  MISMATCH $1.$2 exp $3 got '$got'"; fi; }
unw(){ got=$(getreg $1 $2); if [ -z "$got" ]; then P=$((P+1)); echo "  OK $1.$2 never written"; else F=$((F+1)); echo "  MISMATCH $1.$2 should be unwritten, got $got"; fi; }
for n in t_smode_csr_masks t_smode_csr_access; do
  riscv64-unknown-elf-gcc -march=rv32im_zicsr -mabi=ilp32 -nostartfiles -nostdlib -static -T $CORE/sw/boot/link_spike.ld $ROOT/sw/test/stage_smode/$n.s -o $OUT/$n.elf && riscv64-unknown-elf-objcopy -O binary $OUT/$n.elf $OUT/$n.bin || { echo BUILD FAIL $n; exit 1; }
done
echo "-- t_smode_csr_masks --"
eq t_smode_csr_masks x2  0x000e19aa
eq t_smode_csr_masks x4  0x00000000
eq t_smode_csr_masks x5  0x000e19aa
eq t_smode_csr_masks x6  0x000c0122
eq t_smode_csr_masks x7  0x00021888
eq t_smode_csr_masks x9  0x00000000
eq t_smode_csr_masks x10 0xfffffffd
eq t_smode_csr_masks x11 0xfffffffe
eq t_smode_csr_masks x13 0xa5a55a5a
eq t_smode_csr_masks x15 0x8000000d
eq t_smode_csr_masks x17 0xdeadbeef
eq t_smode_csr_masks x19 0x80012345
eq t_smode_csr_masks x20 0x0000b304
eq t_smode_csr_masks x21 0x00000000
eq t_smode_csr_masks x22 0xa5a55a5a
eq t_smode_csr_masks x23 0x00000000
echo "-- t_smode_csr_access --"
eq t_smode_csr_access x5  0x00000000
eq t_smode_csr_access x6  0x00000011
eq t_smode_csr_access x9  0x00000055
unw t_smode_csr_access x8
eq t_smode_csr_access x20 0x00000002
eq t_smode_csr_access x22 0x00000033
a=$(getreg t_smode_csr_access x24); b=$(getreg t_smode_csr_access x21)
if [ "$a" == "$b" ] && [ -n "$a" ]; then P=$((P+1)); echo "  OK mepc == trapper address ($a)"; else F=$((F+1)); echo "  MISMATCH mepc $b vs trapper $a"; fi
x10=$(getreg t_smode_csr_access x10); x11=$(getreg t_smode_csr_access x11)
if [ $((16#${x10#0x})) -lt $((16#${x11#0x})) ]; then P=$((P+1)); echo "  OK back-to-back counter reads advance ($x10 < $x11)"; else F=$((F+1)); echo "  MISMATCH counter reads $x10 $x11"; fi
echo "=== B8a DIRECTED PASS=$P FAIL=$F ==="
