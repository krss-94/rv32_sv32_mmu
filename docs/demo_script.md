# Demo: Sv32 demand paging (75 s)

## Before recording
```
cd sw/mmu/demo
make CC=riscv64-unknown-elf-gcc OBJCOPY=riscv64-unknown-elf-objcopy OBJDUMP=riscv64-unknown-elf-objdump
export CORE=<patched core> SPIKE=<spike> SIM=<FUSION_EN=0 sim>
bash run_demo.sh        # must end in === DEMO PASS
clear
```
Terminal: 100 columns, large font. One pane.

## Storyboard
| time | on screen | say |
|---|---|---|
| 0-10 s | `sed -n '/static uint32_t handler/,/^}/p' demo_demand_paging.c` | "This is an Sv32 MMU I built into my RV32IM pipeline. This S-mode handler does demand paging." |
| 10-18 s | highlight `map_4k`, `sfence_va`, `return epc` | "On a page fault it zeroes a page, maps it, flushes that address and retries the instruction." |
| 18-24 s | run: `$SIM build/demo.bin 3000000 2>&1 >/dev/null \| python3 -I uart_live.py 0.6` | "This is the RTL in Verilator, running bare-metal C." |
| 24-42 s | fault lines scrolling | "Nothing in this 64 KB window is mapped. Each first touch faults: cause 13 for loads, 15 for stores." |
| 42-48 s | `mismatches=0` | "All 16 pages read back correctly, through a 4-entry data TLB." |
| 48-60 s | two `[kill]` lines, `secret intact` | "A user program tries to read, then write, kernel memory. The MMU stops both and the kernel keeps running." |
| 60-65 s | summary and PASS | "16 faults, 16 pages, 2 processes killed." |
| 65-75 s | run: `bash run_demo.sh` ending in `DEMO PASS` and the `B9C_CNT` line | "The same binary on Spike, the RISC-V reference simulator, prints a byte-identical log." |

The run with a 0.6 s line pause takes about 19 s. Cut or speed up in the edit if needed.

## Claims to keep honest
- Verilator simulation, not FPGA. FUSION_EN=0.
- "Identical" means the UART log, not per-instruction lockstep.
- "Process killed" means the U-mode run is ended by the handler; there is no scheduler or process model.
- TLB miss / walker read counts (`B9C_CNT`) are simulation debug ports, not CSRs software can read, so they are not in the UART log.
