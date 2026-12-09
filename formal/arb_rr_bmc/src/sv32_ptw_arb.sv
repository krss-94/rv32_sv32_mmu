// Two-requester arbiter for the shared walker. Owner is latched when the walk is accepted
// and held until the walker responds.  ARB_MODE 0: D side priority; 1: round-robin.
module sv32_ptw_arb #(
  parameter int ARB_MODE = 0
) (
  input  logic clk,
  input  logic rst_n,
  input  logic req_i,
  input  logic req_d,
  input  logic ptw_ready,       // walker idle (accepts a request this cycle)
  input  logic ptw_resp_valid,
  output logic grant_valid,     // a request is presented to the walker this cycle
  output logic grant_d,         // 1 = D side selected, 0 = I side
  output logic owner_d,         // side that owns the in-flight walk
  output logic busy             // a granted walk has not responded yet
);
  logic last_d;                 // last granted side (round-robin)
  logic pick_d;
  always_comb begin
    if (req_i && req_d) pick_d = (ARB_MODE == 0) ? 1'b1 : ~last_d;
    else                pick_d = req_d;
  end
  assign grant_valid = (req_i | req_d) & ptw_ready & ~busy;
  assign grant_d     = pick_d;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      busy <= 1'b0; owner_d <= 1'b0; last_d <= 1'b0;
    end else begin
      if (grant_valid) begin busy <= 1'b1; owner_d <= pick_d; last_d <= pick_d; end
      else if (ptw_resp_valid) busy <= 1'b0;
    end
  end
endmodule
// SPDX-License-Identifier: Apache-2.0
