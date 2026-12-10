#!/usr/bin/env bash
# usage: build_pg.sh cm|dh 4m|4k outdir
set -e
W=$1; PM=$2; O=$3; mkdir -p $O; H=$HOME/bench/pg; CM=$HOME/coremark
FL="-O2 -march=rv32im_zicsr -mabi=ilp32"; CC=riscv64-unknown-elf-gcc
COM="-ffreestanding -nostdlib -fno-builtin -fno-pic -include stddef.h -Dmain=bench_main -DUART_PRINT"
[ $PM = 4k ] && COM="$COM -DPG_4K"
LD="-nostartfiles -static -Wl,--no-warn-rwx-segments -Wl,--build-id=none -T $H/link_mmu.ld"
$CC $FL -c $H/crt0_mmu_ss.S -o $O/crt0.o; $CC $FL -c $H/trap_s.S -o $O/trap_s_asm.o
BASE="$O/crt0.o $O/trap_s_asm.o $H/pt_build.c $H/trap_s.c $H/rt.c $H/m_svc.c $H/pg_support.c $HOME/bench/libc_min.c"
if [ $W = cm ]; then
  P=$H/cm_port_pg
  DEFS="-DPERFORMANCE_RUN=1 -DITERATIONS=30 -DHAS_FLOAT=0 -DHAS_TIME_H=0 -DUSE_CLOCK=0 -DHAS_STDIO=0 -DHAS_PRINTF=0"
  FS="\"$FL $COM\""
  $CC $FL $DEFS -DFLAGS_STR="$FS" $COM -I$P -I$CM $LD $BASE $CM/core_list_join.c $CM/core_main.c $CM/core_matrix.c $CM/core_state.c $CM/core_util.c $P/core_portme.c $P/ee_printf.c -lgcc -o $O/$W.elf
else
  P=$H/dh_port_pg
  $CC $FL $COM -I$P $LD $BASE $P/dhrystone.c $P/dhrystone_main.c $P/dh_support.c -lgcc -o $O/$W.elf 2>$O/build.warn
fi
riscv64-unknown-elf-objcopy -O binary $O/$W.elf $O/$W.bin; riscv64-unknown-elf-size $O/$W.elf
