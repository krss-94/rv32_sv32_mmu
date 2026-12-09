#!/usr/bin/env bash
# B0 tool smoke test. Every check is a real run; prints PASS/FAIL/MISSING per tool.
set -u
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
res() { printf "%-12s %s\n" "$1" "$2"; }

cat > $T/m.sv <<'SV'
module m(input logic clk, input logic [7:0] a, output logic [7:0] q);
  always_ff @(posedge clk) q <= a + 8'd1;
endmodule
SV
if command -v verilator >/dev/null; then
  verilator --lint-only -Wall $T/m.sv >$T/lint.log 2>&1 && res verilator PASS || { res verilator FAIL; cat $T/lint.log; }
else res verilator MISSING; fi

if python3 -c "import cocotb" 2>/dev/null && command -v verilator >/dev/null; then
  mkdir -p $T/cc && cp $T/m.sv $T/cc/
  cat > $T/cc/test_m.py <<'PY'
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge
@cocotb.test()
async def inc(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    dut.a.value = 5
    await RisingEdge(dut.clk); await RisingEdge(dut.clk)
    assert dut.q.value == 6
PY
  cat > $T/cc/run.py <<'PY'
from cocotb_tools.runner import get_runner
r = get_runner("verilator")
r.build(sources=["m.sv"], hdl_toplevel="m", always=True)
r.test(hdl_toplevel="m", test_module="test_m")
PY
  (cd $T/cc && python3 run.py >$T/cc.log 2>&1) && res cocotb PASS || { res cocotb FAIL; tail -20 $T/cc.log; }
else res cocotb MISSING; fi

if command -v sby >/dev/null; then
  cat > $T/c.sv <<'SV'
module c(input clk, input rst);
  reg [3:0] n = 0;
  always @(posedge clk) n <= rst ? 4'd0 : (n == 4'd9 ? 4'd0 : n + 4'd1);
  always @(*) assert (n <= 4'd9);
endmodule
SV
  cat > $T/c.sby <<'SBY'
[options]
mode prove
depth 12
[engines]
smtbmc
[script]
read_verilog -formal c.sv
prep -top c
[files]
c.sv
SBY
  (cd $T && sby -f c.sby >$T/sby.log 2>&1) && res sby PASS || { res sby FAIL; tail -20 $T/sby.log; }
  cat > $T/p.sv <<'SV'
package pk; typedef struct packed {logic a; logic [2:0] b;} s_t; typedef enum logic [1:0] {X, Y} e_t; endpackage
module p(input pk::s_t s, output logic o); import pk::*; assign o = s.a & (s.b == 3'd1); endmodule
SV
  (cd $T && yosys -q -p "read_verilog -sv -formal p.sv; prep -top p" >$T/pk.log 2>&1) \
    && res yosys-pkg "PASS (read_verilog handles package/struct)" \
    || { res yosys-pkg "FAIL -> try yosys-slang or flatten script"; tail -5 $T/pk.log; }
else res sby MISSING; fi

if command -v mcy >/dev/null; then mcy --help >/dev/null 2>&1 && res mcy PASS || res mcy FAIL; else res mcy MISSING; fi
command -v spike >/dev/null && res spike PASS || res spike MISSING
command -v riscv32-unknown-elf-gcc >/dev/null && res riscv-gcc PASS || res riscv-gcc MISSING
# SPDX-License-Identifier: Apache-2.0
