# B10c results: demand-paging demo (DONE)
Setup: core @30fa157 + b8b..b9c, Verilator 5.020, Spike d56c7ec, riscv64-unknown-elf-gcc 13.2. No RTL change. B10a/B10b sources unchanged by this block.

## Files
sw/mmu/demo/{demo_demand_paging.c, demo_ucode.S, link_demo.ld, Makefile, run_demo.sh, uart_live.py}, docs/demo_script.md,
docs/results/b10c_demo_{rtl,spike}.log

## Results
| config (fusion isol brcmp) | Spike PASS | RTL PASS | UART logs |
|---|---|---|---|
| 0 1 1 | yes | yes | identical, 31 lines |
| 0 0 0 | yes | yes | identical |
| 0 1 0 | yes | yes | identical |
Control: no-MMU core (b8b only) fails (16 mismatches, then an M-mode trap).
RTL sim counters (same on all three): itlb_miss=3 dtlb_miss=63 ptw_rd=119 stale_drop=0 stale_fill=0.

## Design notes
- Same binary on both. Spike has no UART at 0x80000000, so its log is rebuilt from committed stores to that word (RAM holding dead boot code).
- Own link_demo.ld: 64 KiB demand pool (16 pages) and PT_L0_POOL=3 to fit in 128 KiB. Demo has its own handler because the B10a default one does not zero pages or handle U kills.
- Handler zeroes each page; step [3] also checks the physical pages through the identity map.

## Not verified
Per-commit lockstep (B11a), FUSION_EN=1, FPGA. The storyboard timings were not rehearsed with a recording.
