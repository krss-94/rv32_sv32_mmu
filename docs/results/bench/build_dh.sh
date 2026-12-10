#!/usr/bin/env bash
set -e
O=$1; mkdir -p $O; P=$HOME/bench/dh_port
FL="-O2 -march=rv32im_zicsr -mabi=ilp32"
CC=riscv64-unknown-elf-gcc
$CC $FL -c $HOME/bench/crt0.S -o $O/crt0.o
$CC $FL -ffreestanding -nostdlib -fno-builtin -fno-pic -include stddef.h -I$P -nostartfiles -static -Wl,--no-warn-rwx-segments -Wl,--build-id=none -T $HOME/bench/link.ld \
  $O/crt0.o $P/dhrystone.c $P/dhrystone_main.c $P/dh_support.c $HOME/bench/libc_min.c -lgcc -o $O/dhrystone.elf 2>$O/build.warn
riscv64-unknown-elf-objcopy -O binary $O/dhrystone.elf $O/dhrystone.bin
riscv64-unknown-elf-size $O/dhrystone.elf
