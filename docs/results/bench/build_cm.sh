#!/usr/bin/env bash
# usage: build_cm.sh <iterations> <outdir>
set -e
IT=$1; O=$2; mkdir -p $O
CM=$HOME/coremark; PORT=$HOME/bench/cm_port
FL="-O2 -march=rv32im_zicsr -mabi=ilp32"
DEFS="-DPERFORMANCE_RUN=1 -DITERATIONS=$IT -DHAS_FLOAT=0 -DHAS_TIME_H=0 -DUSE_CLOCK=0 -DHAS_STDIO=0 -DHAS_PRINTF=0"
FS="\"$FL -ffreestanding -nostdlib\""
CC=riscv64-unknown-elf-gcc
$CC $FL -c $HOME/bench/crt0.S -o $O/crt0.o
$CC $FL $DEFS -DFLAGS_STR="$FS" -ffreestanding -nostdlib -fno-builtin -fno-pic -include stddef.h -I$PORT -I$CM -nostartfiles -static -Wl,--no-warn-rwx-segments -Wl,--build-id=none -T $HOME/bench/link.ld \
  $O/crt0.o $CM/core_list_join.c $CM/core_main.c $CM/core_matrix.c $CM/core_state.c $CM/core_util.c $PORT/core_portme.c $PORT/ee_printf.c $HOME/bench/libc_min.c -lgcc -o $O/coremark.elf
riscv64-unknown-elf-objcopy -O binary $O/coremark.elf $O/coremark.bin
riscv64-unknown-elf-size $O/coremark.elf; ls -l $O/coremark.bin
