// Structural TLB properties only (no data shadow): replacement policy, tag uniqueness, invalidate-by-index.
// The asserts live in sv32_tlb.sv under SV32_FORMAL_PROPS. Inputs are fully free apart from reset.
module tlb_struct_formal #(parameter int N = `ifdef N4 4 `else 2 `endif) (input logic clk, input logic rst_n,
  input logic [19:0] lk_vpn, input logic [8:0] lk_asid,
  input logic fill_v, input logic [19:0] fill_vpn, input logic [8:0] fill_asid, input logic [21:0] fill_ppn, input logic fill_super, input logic [7:0] fill_flags,
  input logic inv_v, input logic [$clog2(N)-1:0] inv_idx,
  input logic sf_v, input logic sf_va_v, input logic [19:0] sf_vpn, input logic sf_asid_v, input logic [8:0] sf_asid);
  wire hit, hit_super; wire [$clog2(N)-1:0] hit_idx; wire [21:0] hit_ppn; wire [7:0] hit_flags;
  sv32_tlb #(.ENTRIES(N)) dut (.*);
  reg init = 1; always @(posedge clk) init <= 0;
  always @* if (init) assume (!rst_n); else assume (rst_n);
  always @* if (init) assume (!fill_v && !inv_v && !sf_v);
endmodule
// SPDX-License-Identifier: Apache-2.0
