# B10c demo. usage (from sw/mmu/demo): make [CC=.. OBJCOPY=.. OBJDUMP=..]; CORE=.. SPIKE=.. SIM=.. bash run_demo.sh
CC      ?= riscv32-unknown-elf-gcc
OBJCOPY ?= riscv32-unknown-elf-objcopy
OBJDUMP ?= riscv32-unknown-elf-objdump
CFLAGS  := -march=rv32im_zicsr -mabi=ilp32 -O1 -ffreestanding -nostdlib -fno-builtin -fno-pic -mno-relax \
           -Wall -Wextra -DUART_PRINT -DPT_L0_POOL=3
SRC     := ../crt0_mmu.S ../trap_s.S ../pt_build.c ../trap_s.c ../rt.c ../m_svc.c demo_ucode.S demo_demand_paging.c
B       := build
all: $(B)/demo.bin
$(B)/demo.elf: $(SRC) ../mmu.h link_demo.ld
	@mkdir -p $(B)
	$(CC) $(CFLAGS) -T link_demo.ld -nostartfiles -static -Wl,--no-warn-rwx-segments -o $@ $(SRC)
$(B)/demo.bin: $(B)/demo.elf
	$(OBJCOPY) -O binary $< $@
	$(OBJDUMP) -d $< > $(B)/demo.dis
clean:
	rm -rf $(B)
