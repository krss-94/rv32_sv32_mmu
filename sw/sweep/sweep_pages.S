/* B13b: NPG physical code pages, each holds a tiny leaf at +0:  addi a0,a0,1 ; ret  (position independent).
 * The kernels map them at K virtual addresses to put K distinct pages through the ITLB. */
    .section .pgcode, "ax"
    .option norelax
    .globl cpage0
    .balign 4096
cpage0:
    .rept 12
    addi a0, a0, 1
    ret
    .balign 4096
    .endr
