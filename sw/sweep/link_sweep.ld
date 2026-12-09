/* B13b: layout for the TLB-sweep kernels. 128 KiB RAM at 0x80000000 (sim MEM_BYTES). Own copy of link_mmu.ld: no .pgcode from
 * u_stubs, instead N_CPAGES page-aligned code pages (sweep_pages.S). Everything is identity mapped (4 KiB pages or one 4 MiB superpage). */
OUTPUT_ARCH(riscv)
ENTRY(_start)
MEMORY { RAM (rwx) : ORIGIN = 0x80000000, LENGTH = 128K }
SECTIONS {
  .text   : { *(.text.init) *(.text .text.*) } > RAM
  .rodata : { *(.rodata .rodata.*) *(.srodata .srodata.*) } > RAM
  .data   : { . = ALIGN(4); *(.data .data.*) *(.sdata .sdata.*) } > RAM
  .pgcode : { . = ALIGN(4096); __pgcode = .; *(.pgcode) } > RAM
  .bss    : {
    . = ALIGN(4096);
    __bss_start = .;
    __pt_start = .;
    *(.bss.pagetables)
    . = ALIGN(4);
    *(.bss .bss.*) *(.sbss .sbss.*) *(COMMON)
    . = ALIGN(4096);
    __bss_end = .;
    __demand_pool = .;
    . += 4K;
    __demand_pool_end = .;
    . = ALIGN(16);
    . += 2048;
    __s_trap_stack_top = .;
    . += 1024;
    __m_stack_top = .;
  } > RAM
  __stack_top = ORIGIN(RAM) + LENGTH(RAM);
  ASSERT(__m_stack_top + 2048 <= __stack_top, "RAM overflow")
}
