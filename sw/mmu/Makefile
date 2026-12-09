# B10a: build the bare-metal Sv32 tests. Run from sw/mmu:  make [CC=riscv64-unknown-elf-gcc]  ;  make check SIM=<core sim> SPIKE=<spike>
CC      ?= riscv32-unknown-elf-gcc
OBJCOPY ?= riscv32-unknown-elf-objcopy
OBJDUMP ?= riscv32-unknown-elf-objdump
CFLAGS  := -march=rv32im_zicsr -mabi=ilp32 -O1 -ffreestanding -nostdlib -fno-builtin -fno-pic -mno-relax \
           -Wall -Wextra -Wno-implicit-function-declaration
LDFLAGS := -T link_mmu.ld -nostartfiles -static -Wl,--no-warn-rwx-segments -Wl,--build-id=none
SRC     := crt0_mmu.S trap_s.S pt_build.c trap_s.c rt.c m_svc.c tl.c u_stubs.S
HDR     := mmu.h tl.h link_mmu.ld
TESTS   := $(basename $(notdir $(wildcard tests/*.c)))
B       := build
.PHONY: all clean check
.SECONDARY:
all: $(foreach t,$(TESTS),$(B)/$(t).bin $(B)/uart/$(t).bin)
# plain build (no UART stores): Spike-safe and lockstep-comparable
$(B)/%.elf: tests/%.c $(SRC) $(HDR)
	@mkdir -p $(B)
	$(CC) $(CFLAGS) $(LDFLAGS) -o $@ $(SRC) $<
# UART build (-DUART_PRINT): RTL prints PASS/FAIL text on stderr; do NOT run it on Spike (its store to 0x80000000 hits RAM)
$(B)/uart/%.elf: tests/%.c $(SRC) $(HDR)
	@mkdir -p $(B)/uart
	$(CC) $(CFLAGS) -DUART_PRINT -DRTL_ONLY $(LDFLAGS) -o $@ $(SRC) $<
%.bin: %.elf
	$(OBJCOPY) -O binary $< $@
	$(OBJDUMP) -d $< > $(basename $@).dis
check: all
	bash run_smoke.sh
clean:
	rm -rf $(B)
