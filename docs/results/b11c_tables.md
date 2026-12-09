# B11c pass tables: 49-test suite + MPRV pair (build_ss), RTL vs Spike final state + RTL UART self-check
Core @30fa157 + b8b,b9a,b9b,b9c,b11c; Verilator 5.020; Spike d56c7ec; gcc 13.2.0 (riscv64-unknown-elf). FAIL t_nonleaf_adu_bits = Finding 1 (expected, known open RTL issue).
Config key: Bf=FUSION1 ISOL0 BR0 (B_fusion_only), Df=1 1 0 (D_proposed), Xf=1 1 1 (fusion+isol+brcmp), Yf=1 0 1 (fusion+brcmp)

## Bf: 50 PASS, 1 FAIL of 51 run
- FAIL t_nonleaf_adu_bits :: FAIL t_nonleaf_adu_bits rtl-not-pass(x30=x30 0xd); final-state-differs; no-UART-PASS(got: FAIL t_nonleaf_adu_bits);

## Df: 50 PASS, 1 FAIL of 51 run
- FAIL t_nonleaf_adu_bits :: FAIL t_nonleaf_adu_bits rtl-not-pass(x30=x30 0xd); final-state-differs; no-UART-PASS(got: FAIL t_nonleaf_adu_bits);

## Xf: 50 PASS, 1 FAIL of 51 run
- FAIL t_nonleaf_adu_bits :: FAIL t_nonleaf_adu_bits rtl-not-pass(x30=x30 0xd); final-state-differs; no-UART-PASS(got: FAIL t_nonleaf_adu_bits);

## Yf: 19 PASS, 1 FAIL of 51 run
- FAIL t_nonleaf_adu_bits :: FAIL t_nonleaf_adu_bits rtl-not-pass(x30=x30 0xd); final-state-differs; no-UART-PASS(got: FAIL t_nonleaf_adu_bits);

