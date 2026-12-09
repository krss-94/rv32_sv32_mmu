// Formal wrapper for sv32_ptw: protocol, address generation, fault/ok invariants, bounded progress.
module ptw_formal (input logic clk, input logic rst_n,
  input logic req_valid, input logic [31:0] req_va, input logic [1:0] req_acc, input logic req_eff_s,
  input logic req_sum, input logic req_mxr, input logic [21:0] req_satp_ppn,
  input logic mem_rvalid, input logic [31:0] mem_rdata);
  wire req_ready, mem_rd, resp_valid, resp_fault, resp_super; wire [31:0] mem_addr;
  wire [3:0] resp_cause; wire [21:0] resp_ppn; wire [7:0] resp_flags; wire [19:0] resp_vpn; wire [1:0] resp_nreads;
  sv32_ptw #(.PA_W(32)) dut (.clk(clk), .rst_n(rst_n), .req_valid(req_valid), .req_ready(req_ready), .req_va(req_va),
    .req_acc(req_acc), .req_eff_s(req_eff_s), .req_sum(req_sum), .req_mxr(req_mxr), .req_satp_ppn(req_satp_ppn),
    .mem_rd(mem_rd), .mem_addr(mem_addr), .mem_rvalid(mem_rvalid), .mem_rdata(mem_rdata),
    .resp_valid(resp_valid), .resp_fault(resp_fault), .resp_cause(resp_cause), .resp_ppn(resp_ppn),
    .resp_super(resp_super), .resp_flags(resp_flags), .resp_vpn(resp_vpn), .resp_nreads(resp_nreads));

  reg init = 1; always @(posedge clk) init <= 0;
  always @* if (init) assume (!rst_n); else assume (rst_n);
  always @* if (init) assume (!req_valid);   // async2sync: keep inputs idle in the reset cycle
  always @* assume (req_acc != 2'd3);

  // ---- memory protocol assumptions ----
  reg pend_q; reg [1:0] lc;
  initial begin pend_q = 0; lc = 0; end
  always @(posedge clk) begin
    pend_q <= mem_rd | (pend_q & ~mem_rvalid);
    if (mem_rd) lc <= 0; else if (pend_q) lc <= lc + 2'd1;
  end
  always @* if (!pend_q) assume (!mem_rvalid);            // response only after a request, >= 1 cycle later
  always @* if (pend_q && lc >= 2'd2) assume (mem_rvalid); // bounded latency (<= 3 cycles)

  // ---- snapshot at accept ----
  reg busy_s, accepted_q; reg [1:0] acc_s; reg eff_s_s, sum_s, mxr_s; reg [31:0] va_s; reg [21:0] satp_s;
  reg [1:0] rdcnt; reg [31:0] first_rdata; reg [4:0] age; reg resp_q;
  initial begin busy_s = 0; accepted_q = 0; acc_s = 0; eff_s_s = 0; sum_s = 0; mxr_s = 0; va_s = 0; satp_s = 0;
                rdcnt = 0; first_rdata = 0; age = 0; resp_q = 0; end
  wire accept = req_valid && req_ready;
  always @(posedge clk) begin
    resp_q <= resp_valid;
    if (accept) begin busy_s <= 1; acc_s <= req_acc; eff_s_s <= req_eff_s; sum_s <= req_sum; mxr_s <= req_mxr;
                      va_s <= req_va; satp_s <= req_satp_ppn; rdcnt <= 0; age <= 0; end
    else if (resp_valid) busy_s <= 0;
    else if (busy_s && age != 5'd31) age <= age + 5'd1;
    if (busy_s) begin
      if (mem_rd) rdcnt <= rdcnt + 2'd1;
      if (mem_rvalid && rdcnt == 2'd1) first_rdata <= mem_rdata;   // PTE returned for the first read
    end
  end
  // first PTE value (captured when its response arrives; the second read happens later)
  reg [31:0] pte1; reg pte1_ok;
  initial begin pte1 = 0; pte1_ok = 0; end
  always @(posedge clk) begin
    if (accept) pte1_ok <= 0;
    if (busy_s && mem_rvalid && !pte1_ok) begin pte1 <= mem_rdata; pte1_ok <= 1; end
  end

  wire [9:0] vpn1_s = va_s[31:22], vpn0_s = va_s[21:12];
  // ---- protocol / progress ----
  always @* if (!init && busy_s) a_not_ready_busy: assert (!req_ready);
  always @* if (!init) a_no_overlap_rd: assert (!(mem_rd && pend_q));
  always @* if (!init && resp_valid) a_resp_needs_req: assert (busy_s);
  always @* if (!init && resp_valid) a_nreads: assert (resp_nreads == 2'd1 || resp_nreads == 2'd2);
  always @* if (!init && resp_valid) a_resp_pulse: assert (!resp_q);
  always @* if (!init && resp_q) a_idle_after_resp: assert (req_ready);   // the walker is free again the cycle after a response (no kill needed: a walk always runs to completion)
  always @* if (!init) a_progress: assert (!(busy_s && age >= 5'd18));
  // ---- addresses ----
  always @* if (!init && mem_rd && rdcnt == 2'd0) a_addr_l1: assert (mem_addr == 32'({satp_s, 12'b0} + {22'b0, vpn1_s, 2'b00}));
  always @* if (!init && mem_rd && rdcnt == 2'd1) a_addr_l0: assert (mem_addr == 32'({pte1[31:10], 12'b0} + {22'b0, vpn0_s, 2'b00}));
  // second read only after a valid non-leaf, non-reserved first PTE
  always @* if (!init && mem_rd && rdcnt == 2'd1) a_second_only_ptr: assert (pte1_ok && pte1[0] && !pte1[1] && !pte1[2] && !pte1[3]);
  // ---- response invariants ----
  wire d = resp_flags[7], a = resp_flags[6], u = resp_flags[4], x = resp_flags[3], w = resp_flags[2], r = resp_flags[1], v = resp_flags[0];
  wire fetch = (acc_s == 2'd2), store = (acc_s == 2'd1);
  wire gate  = (~eff_s_s & u) | (eff_s_s & ~u) | (eff_s_s & u & ~fetch & sum_s);
  wire right = fetch ? x : (store ? w : (r | (x & mxr_s)));
  wire [3:0] want_cause = fetch ? 4'd12 : (store ? 4'd15 : 4'd13);
  always @* if (!init && resp_valid && resp_fault) a_fault_cause: assert (resp_cause == want_cause);
  always @* if (!init && resp_valid && !resp_fault) begin
    a_ok_leaf:   assert (v && (r || x) && !(w && !r));
    a_ok_perm:   assert (gate && right && a && (!store || d));
    a_ok_super:  assert (resp_super == (resp_nreads == 2'd1));
    a_ok_align:  assert (!resp_super || resp_ppn[9:0] == 10'd0);
    a_ok_vpn:    assert (resp_vpn == va_s[31:12]);
  end
  always @* if (!init && resp_valid && !resp_fault && resp_super) a_ok_super_read1: assert (rdcnt == 2'd1);
  // ---- covers ----
  always @* begin
    if (!init && resp_valid && !resp_fault && resp_super)  c_ok_super: cover (1);
    if (!init && resp_valid && !resp_fault && !resp_super) c_ok_4k:    cover (1);
    if (!init && resp_valid && resp_fault && resp_nreads == 2'd1) c_fault_l1: cover (1);
    if (!init && resp_valid && resp_fault && resp_nreads == 2'd2) c_fault_l0: cover (1);
  end
endmodule
// SPDX-License-Identifier: Apache-2.0
