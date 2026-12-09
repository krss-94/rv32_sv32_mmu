// Sv32 two-level hardware page-table walker. One walk at a time.
// Memory protocol: mem_rd is a 1-cycle pulse with mem_addr; the response (mem_rvalid/mem_rdata)
// arrives at least one cycle later. A walk issues at most two reads.
module sv32_ptw #(
  parameter int PA_W = 32
) (
  input  logic        clk,
  input  logic        rst_n,
  // request
  input  logic        req_valid,
  output logic        req_ready,
  input  logic [31:0] req_va,
  input  logic [1:0]  req_acc,        // 0 load, 1 store, 2 fetch
  input  logic        req_eff_s,      // effective privilege: 1 = S, 0 = U
  input  logic        req_sum,
  input  logic        req_mxr,
  input  logic [21:0] req_satp_ppn,
  // memory
  output logic        mem_rd,
  output logic [31:0] mem_addr,
  input  logic        mem_rvalid,
  /* verilator lint_off UNUSEDSIGNAL */
  input  logic [31:0] mem_rdata,       // RSW bits [9:8] intentionally unused
  /* verilator lint_on UNUSEDSIGNAL */
  // response (1-cycle pulse)
  output logic        resp_valid,
  output logic        resp_fault,
  output logic [3:0]  resp_cause,
  output logic [21:0] resp_ppn,
  output logic        resp_super,
  output logic [7:0]  resp_flags,     // leaf PTE [7:0]
  output logic [19:0] resp_vpn,
  output logic [1:0]  resp_nreads
);
  import sv32_pkg::*;

  typedef enum logic [2:0] {S_IDLE, S_RD1, S_WAIT1, S_RD0, S_WAIT0, S_RESP} state_e;
  state_e state;

  /* verilator lint_off UNUSEDSIGNAL */
  logic [31:0] va_q;               // page offset [11:0] unused by the walker
  /* verilator lint_on UNUSEDSIGNAL */
  logic [1:0]  acc_q;
  logic        eff_s_q, sum_q, mxr_q;
  logic [21:0] base_ppn;           // table base for the next read
  logic [1:0]  nreads;

  // result registers
  logic        r_fault;
  logic [21:0] r_ppn;
  logic        r_super;
  logic [7:0]  r_flags;

  wire [9:0] vpn1 = va_q[31:22];
  wire [9:0] vpn0 = va_q[21:12];
  wire       lvl1 = (state == S_WAIT1);

  // address generation, truncated to PA_W
  logic [33:0] addr34;
  always_comb begin
    addr34 = {base_ppn, 12'b0} + {22'b0, (lvl1 || state == S_RD1) ? vpn1 : vpn0, 2'b00};
    mem_addr = 32'(addr34);
    if (PA_W < 32) mem_addr = 32'(addr34 & ((34'd1 << PA_W) - 34'd1));
  end
  assign mem_rd    = (state == S_RD1) || (state == S_RD0);
  assign req_ready = (state == S_IDLE);

  // PTE decode
  wire [7:0]  pte_f    = mem_rdata[7:0];
  wire [21:0] pte_ppn  = mem_rdata[31:10];
  wire        pte_v    = pte_f[F_V];
  wire        pte_leaf = pte_f[F_R] | pte_f[F_X];
  wire        pte_rsv  = pte_f[F_W] & ~pte_f[F_R];
  wire        misal    = lvl1 && (pte_ppn[9:0] != 10'd0);
  logic       perm_okay, perm_adf;
  sv32_perm u_perm (.pte_flags(pte_f), .acc(acc_q), .eff_s(eff_s_q), .sum(sum_q), .mxr(mxr_q),
                    .ok(perm_okay), .ad_only_fail(perm_adf));
  /* verilator lint_off UNUSEDSIGNAL */
  wire _unused_adf = perm_adf;
  /* verilator lint_on UNUSEDSIGNAL */

  logic [21:0] ppn_masked;
  always_comb begin
    ppn_masked = pte_ppn;
    if (PA_W < 34) ppn_masked = pte_ppn & 22'((32'd1 << (PA_W - 12)) - 32'd1);
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state <= S_IDLE; va_q <= '0; acc_q <= '0; eff_s_q <= 1'b0; sum_q <= 1'b0; mxr_q <= 1'b0;
      base_ppn <= '0; nreads <= '0; r_fault <= 1'b0; r_ppn <= '0; r_super <= 1'b0; r_flags <= '0;
    end else begin
      unique case (state)
        S_IDLE: if (req_valid) begin
          va_q <= req_va; acc_q <= req_acc; eff_s_q <= req_eff_s; sum_q <= req_sum; mxr_q <= req_mxr;
          base_ppn <= req_satp_ppn; nreads <= '0;
          state <= S_RD1;
        end
        S_RD1: begin nreads <= nreads + 2'd1; state <= S_WAIT1; end
        S_RD0: begin nreads <= nreads + 2'd1; state <= S_WAIT0; end
        S_WAIT1, S_WAIT0: if (mem_rvalid) begin
          r_flags <= pte_f; r_ppn <= ppn_masked; r_super <= lvl1;
          if (!pte_v || pte_rsv) begin
            r_fault <= 1'b1; state <= S_RESP;
          end else if (pte_leaf) begin
            r_fault <= misal || !perm_okay; state <= S_RESP;
          end else if (lvl1 && (pte_f[4] | pte_f[6] | pte_f[7])) begin
            r_fault <= 1'b1; state <= S_RESP;             // pointer PTE with U/A/D set: reserved, page fault (Finding 1)
          end else if (lvl1) begin
            base_ppn <= pte_ppn; state <= S_RD0;          // pointer: go to level 0
          end else begin
            r_fault <= 1'b1; state <= S_RESP;             // non-leaf at level 0
          end
        end
        S_RESP: begin r_fault <= r_fault; state <= S_IDLE; end
        default: state <= S_IDLE;
      endcase
    end
  end

  assign resp_valid  = (state == S_RESP);
  assign resp_fault  = r_fault;
  assign resp_cause  = r_fault ? fault_cause(acc_q) : 4'd0;
  assign resp_ppn    = r_ppn;
  assign resp_super  = r_super;
  assign resp_flags  = r_flags;
  assign resp_vpn    = va_q[31:12];
  assign resp_nreads = nreads;
endmodule
// SPDX-License-Identifier: Apache-2.0
