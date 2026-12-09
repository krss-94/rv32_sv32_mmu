#!/usr/bin/env bash
# Probe: does this Spike trap (Svade) or update A/D in hardware when S-mode loads a leaf with A=0?
# Expect: result word (0x80003010) = 0x0000000d (load page fault) and PTE unchanged.
set -e
cd "$(dirname "$0")"
riscv64-unknown-elf-gcc -march=rv32im_zicsr -mabi=ilp32 -mno-relax -nostdlib -static -Wl,-N \
  -Wl,--section-start=.text=0x80000000 -Wl,--section-start=.data=0x80002000 -Wl,-melf32lriscv \
  -Wl,--no-warn-rwx-segments svade_probe.S -o /tmp/svade_probe.elf
for isa in rv32im_zicsr rv32im_zicsr_svade rv32im_zicsr_svadu; do
  echo "== $isa"; timeout 20 spike --isa=$isa --priv=msu -m0x80000000:0x100000 --log-commits /tmp/svade_probe.elf 2>&1 \
    | grep -E "mem 0x8000301[04]" | head -2
done
