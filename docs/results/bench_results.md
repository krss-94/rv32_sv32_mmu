# CoreMark / Dhrystone (RTL simulation)

Environment: independent Linux build (Verilator 5.020, riscv64-unknown-elf-gcc 13.2.0), flags `-O2 -march=rv32im_zicsr -mabi=ilp32`. Ideal memory. Timer = `mcycle` (CSR 0xB00), not cross-checked against a sim-side cycle count. CoreMark: 30 iterations, CRCs 0xe714/0x1fd7/0x8e3a/0xf8b3 validated. Dhrystone: 500 runs, self-check validated. Raw logs: `bench/`, paging-on runs `bench/paging/`.

| Config / mode | CoreMark timed cycles | CoreMark/MHz | Dhrystone cycles | DMIPS/MHz |
|---|---|---|---|---|
| A paging off | 23,942,864 | 1.2530 | 476,030 | 0.5978 |
| B, D, X paging off (fusion) | 24,652,874 | 1.2169 | 476,030 | 0.5978 |

A paging off: CoreMark 23,942,864 cycles. Fusion (B minus A): +710,010 cycles (+2.965%) over 177,541 fusion events, about 4 cycles per event; single 30-iteration run. D and X equal B. Dhrystone: fusion fired 27 times.

Paging on, config A (S-mode, timer read via an M-mode service added in the bench copy only, `bench/paging/m_svc_op3.diff`):

| Mapping | CoreMark cycles | vs paging off | Dhrystone cycles | vs paging off |
|---|---|---|---|---|
| 4 MiB superpage | 23,942,994 | +130 (+0.0005%) | 476,159 | +129 (+0.027%) |
| 4 KiB pages (128 KiB mapped) | 23,942,994 | +130 (+0.0005%) | 491,147 | +15,117 (+3.18%) |

Empty timed region (two service calls) costs 117 cycles, which accounts for almost all of the superpage difference. Dhrystone with 4 KiB pages: 2,604 D-TLB misses, 5,214 PTW reads (2 per walk), about 5.8 cycles per miss. CoreMark with 4 KiB pages equals the superpage run to the cycle; the cause was not checked. Ideal memory makes the walk cost a lower bound. Embench was not run.
