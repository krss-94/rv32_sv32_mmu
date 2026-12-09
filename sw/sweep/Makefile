# B13b: build one sweep kernel.  make -C sw/sweep CC=riscv64-unknown-elf-gcc KERN=0 KN=8 MAP4M=0 OUT=/tmp/k.bin
CC ?= riscv64-unknown-elf-gcc
OBJCOPY ?= riscv64-unknown-elf-objcopy
KERN ?= 0
KN ?= 4
MAP4M ?= 0
REPS ?= 100
OUT ?= build/k_$(KERN)_$(KN)_$(MAP4M).bin
M := ../mmu
CFLAGS := -march=rv32im_zicsr -mabi=ilp32 -O1 -ffreestanding -nostdlib -fno-builtin -fno-pic -mno-relax -Wall -Wno-implicit-function-declaration \
          -DUART_PRINT -DPT_L0_POOL=3 -DKERN=$(KERN) -DKN=$(KN) -DMAP4M=$(MAP4M) -DREPS=$(REPS)
LDFLAGS := -T link_sweep.ld -nostartfiles -static -Wl,--no-warn-rwx-segments -Wl,--build-id=none
SRC := $(M)/crt0_mmu.S $(M)/trap_s.S $(M)/pt_build.c $(M)/trap_s.c $(M)/rt.c $(M)/m_svc.c sweep_pages.S sweep_k.c
$(OUT): $(SRC) link_sweep.ld
	@mkdir -p $(dir $@)
	$(CC) $(CFLAGS) $(LDFLAGS) -o $(OUT:.bin=.elf) $(SRC)
	$(OBJCOPY) -O binary $(OUT:.bin=.elf) $@
