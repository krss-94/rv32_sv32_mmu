#!/usr/bin/env bash
# B10b: full directed suite, Spike vs RTL. Build first (make; make -f Makefile.ss). Run from sw/mmu:
#   CORE=<patched core> SPIKE=<spike> SIM=<sim> bash run_all.sh
# Expected: default set PASS=47 FAIL=1 (t_nonleaf_adu_bits, Finding 1); build_ss set PASS=2 FAIL=0.
ts=$(ls build/t_*.elf | xargs -n1 basename | sed 's/\.elf$//' | grep -vxE 't_global_pages|t_sfence_va_asid|t_mprv_.*')
BUILD=build CYCLES=${CYCLES:-2000000} bash run_rtl.sh $ts
BUILD=build_ss CYCLES=${CYCLES:-2000000} bash run_rtl_b.sh t_mprv_loadstore t_mprv_perms
# SPDX-License-Identifier: Apache-2.0
