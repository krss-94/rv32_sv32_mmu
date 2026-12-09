    "stream": "trap",
    "index": 82,
    "pc": "0x800027e0",
    "asm": "lw s3,0(t4) # 10001000 <_start-0x6ffff000>",
    "spike": "epc=800027e0 cause=13 tval=10001000",
    "rtl": "epc=80002800 cause=15 tval=1000e803",
    "last_commits": [
     "pc=80001264 instr=00012083 x1=800027d4",
     "pc=80001268 instr=01010113 x2=80020000",
     "pc=800027d4 instr=00050993 x19=6040e000",
     "pc=800027d8 instr=00300e13 x28=00000003",
     "pc=800027dc instr=10001eb7 x29=10001000"
    ],
    "diverging_streams": [
     "csr",
     "reg",
     "store",
     "trap"
    ]
   },
   "rtl_complete": true
  }
 },
 "bytes": 4132,
 "counts": {
  "reg": 42620,
  "store": 29581,
  "csr": 415,
  "trap": 86
 },
 "causes": {
  "15": 27,
  "2": 3,
  "12": 11,
  "13": 37,
  "8": 1,
  "9": 7
 },
 "status": "DIV",
 "dir": "/tmp/rand_mmu/101_5"
}
files: /tmp/rand_mmu/101_5
shrunk 121 -> 5 ops in 80 runs: /tmp/rand_mmu/shrunk_101_5.S
# B11b program seed=101 idx=5 ops=5 opts={"finding1": true}
    .section .text
    .option norelax
    .globl s_main
s_main:
    call rp_setup
    li a0, 0
    li a1, 0x20400000
    li a2, 199
    li a3, 0
    call rp_map_super
    li a0, 1
    li a1, 0x10804000
    li a2, 0
    li a3, 2
    li a4, 87
    call rp_map4
    li a0, 1
    li a1, 0x10808000
    li a2, 0
    li a3, 1
    li a4, 215
    call rp_map4
    li a0, 1
    li a1, 0x1080b000
    li a2, 0
    li a3, 2
    li a4, 195
    call rp_map4
    li a0, 1
    li a1, 0x20400000
    li a2, 197
    li a3, 0
    call rp_map_super
    li a0, 0
    li a1, 0x50000000
    li a2, 1
    li a3, 2
    li a4, 843
    call rp_map4
    li a0, 0
    li a1, 0x50001000
    li a2, 1
    li a3, 1
    li a4, 91
    call rp_map4
    li a0, 0
    li a1, 0x50002000
    li a2, 1
    li a3, 1
    li a4, 195
    call rp_map4
    li a0, 0
    li a1, 0x50003000
    li a2, 1
    li a3, 2
    li a4, 203
    call rp_map4
    li a0, 0
    li a1, 0x50004000
    li a2, 1
    li a3, 2
    li a4, 199
    call rp_map4
    li a0, 0
    li a1, 0x50005000
    li a2, 1
    li a3, 0
    li a4, 265
    call rp_map4
    li a0, 0x50000000
    call rp_share_l1
    li a0, 0
    li a1, 0x34000000
    li a2, 0
    li a3, 0
    li a4, 243
    call rp_map4
    li a0, 0
    li a1, 0x34001000
    li a2, 0
    li a3, 6
    li a4, 1019
    call rp_map4
    li a0, 0
    li a1, 0x34002000
    li a2, 0
    li a3, 6
    li a4, 231
    call rp_map4
    li a0, 0
    li a1, 0x34003000
    li a2, 0
    li a3, 4
    li a4, 103
    call rp_map4
    li a0, 0x34000000
    call rp_share_l1
    li s0, 0xed6245e4
    li s1, 0x6f609637
    li s2, 0xe9be0edc
    li s3, 0xc1b1a5d5
    li s4, 0x4d1637e5
    li s5, 0xf0da650b
    li s6, 0xff3c7bab
    li s7, 0xa519d1b3
    li s8, 0x245a4535
    li s9, 0x2ea48fcb
    li s10, 0xd62b400b
    li s11, 0x96a10f71
    li a0, 0
    li a1, 0
    call rp_switch
    csrw satp, a0
    sfence.vma zero, zero
    li a0, 1
    li a1, 3
    call rp_switch
    csrw satp, a0
    li t0, 0x10804000
    lh s9, 64(t0)
    li t0, 0x10001000
    sw s7, 1024(t0)
    li a0, 1
    li a1, 0x10000000
    li a2, 4
    li a3, 128
    call rp_l1_op
    sfence.vma zero, zero
    li t3, 3
    li t4, 0x10001000
.L1:
    lw s3, 0(t4)
    addi t4, t4, 2047
    addi t4, t4, 2047
    addi t4, t4, 2
    addi t3, t3, -1
    bnez t3, .L1
    la a0, rp_name
    call tl_done
    .section .rodata
rp_name: .asciz "rand"
    .section .data
    .balign 4
    .globl rp_seed
rp_seed: .word 0xb0daabea
rp_ptrs:
    .word 0

