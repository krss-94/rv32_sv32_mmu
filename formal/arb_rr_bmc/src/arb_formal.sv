// Formal wrapper for sv32_ptw_arb. ARB_MODE chosen with -DARB_RR (round-robin) else D-priority.
module arb_formal (input logic clk, input logic rst_n, input logic req_i, input logic req_d,
                   input logic ptw_ready, input logic ptw_resp_valid);
`ifdef ARB_RR
  localparam int MODE = 1;
`else
  localparam int MODE = 0;
`endif
  wire grant_valid, grant_d, owner_d, busy;
  sv32_ptw_arb #(.ARB_MODE(MODE)) dut (.clk(clk), .rst_n(rst_n), .req_i(req_i), .req_d(req_d), .ptw_ready(ptw_ready),
    .ptw_resp_valid(ptw_resp_valid), .grant_valid(grant_valid), .grant_d(grant_d), .owner_d(owner_d), .busy(busy));
  reg init = 1; always @(posedge clk) init <= 0;
  always @* if (init) assume (!rst_n); else assume (rst_n);
  always @* if (init) assume (!req_i && !req_d && !ptw_resp_valid);
  // walker behaviour: not ready while a granted walk is in flight; responds only when busy
  always @* if (busy) assume (!ptw_ready);
  always @* if (!busy) assume (!ptw_resp_valid);
  reg busy_q, owner_q, grant_q; reg last_d_shadow;
  initial begin busy_q = 0; owner_q = 0; grant_q = 0; last_d_shadow = 0; end
  always @(posedge clk) begin busy_q <= busy; owner_q <= owner_d; grant_q <= grant_valid;
    if (grant_valid) last_d_shadow <= grant_d; end
  always @* if (!init) begin
    a_grant_needs_req: assert (!grant_valid || req_i || req_d);
    a_grant_side_d:    assert (!(grant_valid && grant_d) || req_d);
    a_grant_side_i:    assert (!(grant_valid && !grant_d) || req_i);
    a_no_grant_busy:   assert (!(grant_valid && busy));
    a_no_grant_notready: assert (!(grant_valid && !ptw_ready));
    a_owner_stable:    assert (!(busy && busy_q) || owner_d == owner_q);
    a_busy_after_grant: assert (!grant_q || busy);
`ifdef ARB_RR
    a_rr_alternates:   assert (!(grant_valid && req_i && req_d) || grant_d == !last_d_shadow);
`else
    a_d_priority:      assert (!(grant_valid && req_i && req_d) || grant_d);
`endif
    c_grant_i: cover (grant_valid && !grant_d);
    c_grant_d: cover (grant_valid &&  grant_d);
    c_both:    cover (grant_valid && req_i && req_d);
  end
endmodule
// SPDX-License-Identifier: Apache-2.0
