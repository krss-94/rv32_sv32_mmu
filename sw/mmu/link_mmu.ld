/* B10a: bare-metal layout for the Sv32 tests. 128 KiB RAM at 0x80000000 (the sim's MEM_BYTES, Spike -m0x80000000:0x20000).
 * Everything lives inside the boot identity map (one 4 MiB RWX superpage), including page tables, demand pool and stacks.
 * Page tables sit at the start of .bss (section .bss.pagetables, NOBITS) so crt0's bss clear zeroes them (no reliance on power-up RAM contents).
 * The demand pool and S-trap stack follow __bss_end (not cleared, not in the .bin). */
OUTPUT_ARCH(riscv)
ENTRY(_start)
MEMORY { RAM (rwx) : ORIGIN = 0x80000000, LENGTH = 128K }
SECTIONS {
  .text   : { *(.text.init) *(.text .text.*) } > RAM
  .rodata : { *(.rodata .rodata.*) *(.srodata .srodata.*) } > RAM
  .data   : { . = ALIGN(4); *(.data .data.*) *(.sdata .sdata.*) } > RAM
  /* B11c: .rodata/.data now precede .pgcode so they fill the alignment gap before the first 4 KiB code page (RAM is tight: 2 more code pages in t_fused_mmu) */
  .pgcode : { . = ALIGN(4096); *(.pgcode) } > RAM        /* B10b: page-aligned code pages (u_stubs.S) used as exec/fetch targets */
  .bss    : {
    . = ALIGN(4096);
    __bss_start = .;               /* page tables first (page-aligned), then ordinary .bss; crt0 clears all of it */
    __pt_start = .;
    *(.bss.pagetables)
    . = ALIGN(4);
    *(.bss .bss.*) *(.sbss .sbss.*) *(COMMON)
    . = ALIGN(4096);
    __bss_end = .;
    /* beyond __bss_end: not cleared. Kept inside .bss so the output stays NOBITS (small .bin). */
    __demand_pool = .;
    . += 32K;                      /* 8 physical pages for demand mapping */
    __demand_pool_end = .;
    . = ALIGN(16);
    . += 2048;                     /* S-mode trap stack (sscratch) */
    __s_trap_stack_top = .;
    . += 1024;                     /* B10b: M-mode service stack */
    __m_stack_top = .;
  } > RAM
  __stack_top = ORIGIN(RAM) + LENGTH(RAM);   /* main stack grows down from the top of RAM */
  ASSERT(__m_stack_top + 4096 <= __stack_top, "RAM overflow: pools collide with the main stack")
}
