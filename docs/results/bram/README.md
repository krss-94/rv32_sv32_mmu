# BRAM-inferred core (128 KiB memories), verification summary

RTL: ../../../../core_bram_patched (compared against the original core in this zip).
Part: xc7a100tcsg324-1, Vivado 2026.1, default flow unless noted.

- BRAM: 64 RAMB36, 44 LUTs distributed RAM, 3372 LUTs (config A, 14 ns).
- Timing config A (F0): 14.0 ns +0.168, 14.5 ns +0.107, 15.0 ns +0.380 WNS.
- Timing at 18 ns: B +0.312, C +0.526, D +0.383, X +0.166 WNS.
- 13 ns: fails default flow (-0.230 at 13.0, -0.635 at 13.5); passes only with Explore (+0.014, EXPLORE=1 env in build_batch.tcl). Not claimed.
- Full TLB sweep grid vs original core: 288/288 rows identical (cycles, TLB/PTW counters, checksum, status).
- Lockstep vs Spike, configs A/C/D: 5 seeds x 1000 programs, PASS=1000 DIV=0 GENFAIL=0, exit=0.
- Lockstep, fusion configs B/D/X/Y: 100 programs, PASS=100 DIV=0 GENFAIL=0.
- Spike equivalence: 50/50 and 2/2.
