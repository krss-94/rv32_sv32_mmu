# B12 MCY results (generated from verif/mcy/*/database; control = mutation 1 `-mode none`, expected UNCOVERED)

Bench per module = the existing Verilator benches (perm exhaustive; ptw 4000 vectors LATMAX=1 seed 1; tlb directed then replay N=4 seed 11). Sim only, no formal. Mutations from `mutate -list` on the yosys `prep` netlist of the package-inlined sources (formal/gen) for perm/ptw, rtl/mmu/sv32_tlb.sv for tlb.

| module | mutations in DB | with a result | covered | uncovered (excl. control) | coverage excl. control |
|---|---|---|---|---|---|
| sv32_perm | 184 | 180 | 164 | 15 | 91.6% |
| sv32_ptw | 250 | 244 | 177 | 66 | 72.8% |
| sv32_tlb | 250 | 240 | 229 | 10 | 95.8% |

## sv32_perm: uncovered mutations (id, mode, cell, source line of the generated/flattened file)

- 13: const1 sv32_perm sv32_perm.sv:39.23-39.66
- 18: const0 sv32_perm sv32_perm.sv:41.5-45.12
- 22: const1 sv32_perm sv32_perm.sv:41.5-45.12
- 24: const0 sv32_perm sv32_perm.sv:41.5-45.12
- 26: cnot0 sv32_perm sv32_perm.sv:41.5-45.12
- 36: const1 sv32_perm sv32_perm.sv:41.5-45.12
- 41: const0 sv32_perm sv32_perm.sv:41.5-45.12
- 104: const1 sv32_perm sv32_perm.sv:52.65-52.81
- 108: cnot1 sv32_perm sv32_perm.sv:52.65-52.81
- 110: const0 sv32_perm sv32_perm.sv:52.65-52.81
- 112: cnot0 sv32_perm sv32_perm.sv:52.65-52.81
- 118: const0 sv32_perm sv32_perm.sv:39.34-39.50
- 122: const1 sv32_perm sv32_perm.sv:39.34-39.50
- 124: const0 sv32_perm sv32_perm.sv:39.34-39.50
- 130: cnot1 sv32_perm sv32_perm.sv:39.34-39.50

## sv32_ptw: uncovered mutations (id, mode, cell, source line of the generated/flattened file)

- 2: const1 sv32_ptw sv32_ptw.sv:141.14-163.14
- 5: const0 sv32_perm sv32_perm.sv:58.59-58.92
- 6: const0 sv32_ptw sv32_ptw.sv:136.3-165.6
- 9: const0 sv32_perm sv32_perm.sv:39.34-39.50
- 10: cnot1 sv32_ptw sv32_ptw.sv:151.11-159.14
- 11: inv sv32_perm sv32_perm.sv:58.20-58.92
- 13: const0 sv32_ptw sv32_ptw.sv:142.17-146.12
- 14: inv sv32_ptw sv32_ptw.sv:149.27-160.12
- 15: inv sv32_ptw sv32_ptw.sv:142.17-146.12
- 23: inv sv32_ptw sv32_ptw.sv:153.20-159.14
- 24: const0 sv32_ptw sv32_ptw.sv:122.35-122.56
- 32: const0 sv32_ptw sv32_ptw.sv:136.3-165.6
- 38: const0 sv32_perm sv32_perm.sv:44.27-44.50
- 41: cnot1 sv32_ptw sv32_ptw.sv:141.14-163.14
- 44: inv sv32_perm sv32_perm.sv:44.37-44.49
- 45: inv sv32_ptw sv32_ptw.sv:136.3-165.6
- 46: const1 sv32_ptw sv32_ptw.sv:124.13-125.61
- 48: const0 sv32_ptw sv32_ptw.sv:136.3-165.6
- 50: cnot1 sv32_ptw sv32_ptw.sv:147.32-147.45
- 52: inv sv32_ptw sv32_ptw.sv:155.20-159.14
- 54: inv sv32_ptw sv32_ptw.sv:149.27-160.12
- 56: const1 sv32_perm sv32_perm.sv:44.27-44.50
- 58: cnot1 sv32_ptw sv32_ptw.sv:142.17-146.12
- 67: cnot1 sv32_ptw sv32_ptw.sv:136.3-165.6
- 73: const1 sv32_perm sv32_perm.sv:58.20-58.92
- 75: inv sv32_ptw sv32_ptw.sv:136.3-165.6
- 77: cnot0 sv32_ptw sv32_ptw.sv:136.3-165.6
- 80: inv sv32_perm sv32_perm.sv:44.37-44.49
- 84: const0 sv32_perm sv32_perm.sv:44.37-44.49
- 85: const1 sv32_perm sv32_perm.sv:44.37-44.49
- 102: const1 sv32_perm sv32_perm.sv:58.59-58.92
- 103: inv sv32_ptw sv32_ptw.sv:136.3-165.6
- 104: inv sv32_ptw sv32_ptw.sv:136.3-165.6
- 115: const1 sv32_ptw sv32_ptw.sv:114.23-114.38
- 117: inv sv32_ptw sv32_ptw.sv:142.17-146.12
- 120: const0 sv32_perm sv32_perm.sv:58.20-58.92
- 121: inv sv32_perm sv32_perm.sv:58.59-58.92
- 124: inv sv32_ptw sv32_ptw.sv:149.27-160.12
- 126: const1 sv32_ptw sv32_ptw.sv:147.32-147.45
- 128: cnot1 sv32_ptw sv32_ptw.sv:136.3-165.6
- 134: cnot1 sv32_ptw sv32_ptw.sv:153.20-159.14
- 135: inv sv32_ptw sv32_ptw.sv:122.35-122.56
- 139: inv sv32_ptw sv32_ptw.sv:122.35-122.56
- 148: const1 sv32_ptw sv32_ptw.sv:136.3-165.6
- 157: const1 sv32_ptw sv32_ptw.sv:155.20-159.14
- 161: const0 sv32_ptw sv32_ptw.sv:136.3-165.6
- 165: const0 sv32_ptw sv32_ptw.sv:142.17-146.12
- 166: const0 sv32_ptw sv32_ptw.sv:136.3-165.6
- 167: const0 sv32_ptw sv32_ptw.sv:136.3-165.6
- 169: const0 sv32_perm sv32_perm.sv:58.59-58.92
- 173: const0 sv32_ptw sv32_ptw.sv:124.13-125.61
- 179: inv sv32_ptw sv32_ptw.sv:141.14-163.14
- 182: cnot0 sv32_ptw sv32_ptw.sv:136.3-165.6
- 183: const1 sv32_ptw sv32_ptw.sv:142.17-146.12
- 184: const1 sv32_ptw sv32_ptw.sv:136.3-165.6
- 186: const0 sv32_ptw sv32_ptw.sv:142.17-146.12
- 197: cnot0 sv32_ptw sv32_ptw.sv:136.3-165.6
- 200: const1 sv32_ptw sv32_ptw.sv:136.3-165.6
- 201: const0 sv32_ptw sv32_ptw.sv:136.3-165.6
- 207: const0 sv32_perm sv32_perm.sv:58.20-58.92
- 214: const1 sv32_perm sv32_perm.sv:52.65-52.81
- 216: inv sv32_ptw sv32_ptw.sv:136.3-165.6
- 221: inv sv32_ptw sv32_ptw.sv:136.3-165.6
- 232: cnot1 sv32_ptw sv32_ptw.sv:155.20-159.14
- 244: inv sv32_ptw sv32_ptw.sv:124.13-125.61
- 248: inv sv32_ptw sv32_ptw.sv:109.14-109.88

## sv32_tlb: uncovered mutations (id, mode, cell, source line of the generated/flattened file)

- 16: const0 sv32_tlb sv32_tlb.sv:59.7-64.10
- 24: const1 sv32_tlb sv32_tlb.sv:84.7-84.44
- 42: const0 sv32_tlb sv32_tlb.sv:101.31-101.43
- 76: const1 sv32_tlb sv32_tlb.sv:115.14-126.8
- 115: cnot0 sv32_tlb sv32_tlb.sv:80.19-80.23
- 138: const0 sv32_tlb sv32_tlb.sv:117.14-126.8
- 139: const1 sv32_tlb sv32_tlb.sv:59.7-64.10
- 163: const1 sv32_tlb sv32_tlb.sv:75.21-75.57
- 178: cnot0 sv32_tlb sv32_tlb.sv:95.28-95.60
- 247: const0 sv32_tlb sv32_tlb.sv:101.31-101.43
