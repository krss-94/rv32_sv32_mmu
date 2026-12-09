#!/usr/bin/env python3
"""Add the lockstep tap to a WORK COPY of the core's sim/tb_pipeline.cpp: CSR-instruction writes, xRET and trap entries.
Signals are sampled before the clock edge; the resulting CSR values are read after it. Lines start with 'LS '.
usage: add_tap.py <core copy>/sim/tb_pipeline.cpp"""
import sys
p = sys.argv[1]; s = open(p).read()
R = 'top->rootp->core_top_pipelined__DOT__'
C = R + 'u_csr_file__DOT__'
pre = f'''        const bool ls_on = getenv("TB_TRACE") != nullptr;
        const bool ls_trap = {C}trap_valid, ls_we = {C}csr_we;
        const bool ls_ret = {C}mret_valid || {C}sret_valid;
        const unsigned ls_addr = {C}csr_waddr, ls_pc = {R}ex_pc;
'''
rd = ''.join(f'            case 0x{a:03x}: ls_v = {C}{n}; break;\n' for a, n in
             [(0x300,'mstatus'),(0x100,'mstatus'),(0x302,'medeleg'),(0x305,'mtvec'),(0x341,'mepc'),(0x342,'mcause'),
              (0x343,'mtval'),(0x105,'stvec'),(0x140,'sscratch'),(0x141,'sepc'),(0x142,'scause'),(0x143,'stval'),(0x180,'satp')])
post = f'''        if (ls_on && ls_trap) {{
            const bool s_ = {C}priv == 1;
            printf("LS TRAP 0x%08x %u 0x%08x\\n", s_ ? {C}sepc : {C}mepc, s_ ? {C}scause : {C}mcause, s_ ? {C}stval : {C}mtval);
        }} else if (ls_on && ls_ret) {{
            printf("LS CSR 0x%08x 768 0x%08x\\n", ls_pc, {C}mstatus);
        }} else if (ls_on && ls_we) {{
            unsigned ls_v = 0;
            switch (ls_addr) {{
{rd}            default: ls_v = 0; break;
            }}
            printf("LS CSR 0x%08x %u 0x%08x\\n", ls_pc, ls_addr == 0x100 ? 768 : ls_addr, ls_v);
        }}
'''
a = 'top->clk = 0; top->eval();  // settle BEFORE the committing edge\n'
b = 'top->clk = 1; top->eval();  // commit\n'
assert s.count(a) == 1 and s.count(b) == 1, 'testbench anchors not found'
s = s.replace(a, a + pre).replace(b, b + post)
open(p, 'w').write(s)
# SPDX-License-Identifier: Apache-2.0
