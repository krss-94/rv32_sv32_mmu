// B12 follow-up: PTE flag fidelity through the TLB fill path (X-only page, G/ASID tagging). Added to kill PTW mutants 128/148/54 (see docs/results/b12_ptw_open8.md).
module tb_mmu_flags;
  logic clk = 0, rst_n = 0; always #5 clk = ~clk;
  logic [21:0] satp_ppn = 22'h80010; logic [8:0] satp_asid = 9'd1;
  logic i_req_valid = 0, i_xlate_en = 1; logic [31:0] i_va = 0; logic i_eff_s = 1; logic i_done; logic [31:0] i_pa; logic i_fault; logic [3:0] i_cause;
  logic d_req_valid = 0, d_xlate_en = 1; logic [31:0] d_va = 0; logic d_store = 0, d_eff_s = 1, d_sum = 0, d_mxr = 0;
  logic d_done; logic [31:0] d_pa; logic d_fault; logic [3:0] d_cause;
  logic sf_v = 0, sf_va_v = 0; logic [31:0] sf_va = 0; logic sf_asid_v = 0; logic [8:0] sf_asid = 0;
  logic mem_rd; logic [31:0] mem_addr; logic mem_rvalid = 0; logic [31:0] mem_rdata = 0;
  logic walk_kill = 0; logic [31:0] dbg_stale_drop_cnt, dbg_stale_fill_cnt;   // B9c (unused here)
  sv32_mmu_top dut(.*);
  logic [31:0] mem [bit [31:0]];
  logic pend = 0; logic [31:0] pend_addr; int reads = 0;
  always @(posedge clk) begin
    mem_rvalid <= 1'b0;
    if (mem_rd) begin pend <= 1; pend_addr <= mem_addr; reads <= reads + 1; end
    else if (pend) begin pend <= 0; mem_rvalid <= 1; mem_rdata <= mem.exists(pend_addr & ~32'd3) ? mem[pend_addr & ~32'd3] : 32'd0; end
  end
  int errors = 0, checks = 0;
  task automatic chk(input string n, input bit c); checks++; if (!c) begin errors++; $display("FAIL: %s", n); end endtask
  // issue a D access, wait for done, return outcome; reads_delta = PTE reads during the access
  task automatic dacc(input logic [31:0] va, input bit store, output bit fault, output logic [3:0] cause, output logic [31:0] pa, output int rd);
    int r0 = reads, g = 0;
    #1 d_va = va; d_store = store; d_req_valid = 1;
    forever begin @(negedge clk); if (d_done) break; if (++g > 100) begin errors++; $display("TIMEOUT"); break; end end
    fault = d_fault; cause = d_cause; pa = d_pa; rd = reads - r0;
    @(posedge clk); #1 d_req_valid = 0; @(posedge clk); #1;
  endtask
  task automatic iacc(input logic [31:0] va, output bit fault, output logic [3:0] cause, output logic [31:0] pa);
    int g = 0;
    #1 i_va = va; i_req_valid = 1;
    forever begin @(negedge clk); if (i_done) break; if (++g > 100) begin errors++; $display("TIMEOUT"); break; end end
    fault = i_fault; cause = i_cause; pa = i_pa;
    @(posedge clk); #1 i_req_valid = 0; @(posedge clk); #1;
  endtask
  function automatic logic [31:0] leaf(input logic [31:0] pa, input logic [7:0] f); return ((pa >> 12) << 10) | f; endfunction
  localparam logic [7:0] V = 8'h01, R = 8'h02, W = 8'h04, X = 8'h08, G = 8'h20, A = 8'h40, D = 8'h80;
  bit f; logic [3:0] c; logic [31:0] p; int rd;
  initial begin
    // ASID 1 tree (root ppn 0x80010) and ASID 2 tree (root ppn 0x80020): same VAs, different leaf PAs except the global page
    mem[32'h80010004] = ((32'h80011000 >> 12) << 10) | V;
    mem[32'h80020004] = ((32'h80021000 >> 12) << 10) | V;
    mem[32'h80011000] = leaf(32'h80200000, V | X | A);         // page 0: execute-only, non-global
    mem[32'h80021000] = leaf(32'h80300000, V | X | A);         // page 0 under ASID 2 -> different PA
    mem[32'h80011004] = leaf(32'h80201000, V | R | A | G);     // page 1: global, same in both trees
    mem[32'h80021004] = leaf(32'h80201000, V | R | A | G);
    mem[32'h80011008] = leaf(32'h80202000, V | R | A);         // page 2: read-only non-global
    mem[32'h80021008] = leaf(32'h80302000, V | R | A);
    repeat (3) @(posedge clk); #1 rst_n = 1; @(posedge clk); #1;
    // 1. X-only page: fetch ok, then a data LOAD to the same (now cached) page must fault 13 (mxr=0); mxr=1 makes it readable
    iacc(32'h0040_0000, f, c, p);         chk("xonly fetch ok", !f && p == 32'h8020_0000);
    dacc(32'h0040_0010, 0, f, c, p, rd);  chk("xonly load faults 13 (R must not appear)", f && c == 4'd13);
    d_mxr = 1; dacc(32'h0040_0010, 0, f, c, p, rd); chk("xonly load ok with MXR", !f && p == 32'h8020_0010); d_mxr = 0;
    dacc(32'h0040_0014, 0, f, c, p, rd);  chk("cached xonly page: load w/o MXR still faults 13 (R must not appear in TLB flags)", f && c == 4'd13);
    // 2. non-global X page cached under ASID 1 must NOT hit under ASID 2 (different tree)
    #1 satp_asid = 9'd2; satp_ppn = 22'h80020;
    iacc(32'h0040_0000, f, c, p);         chk("non-global X page: ASID 2 gets its own PA (G must not appear)", !f && p == 32'h8030_0000);
    // 3. non-global R page under ASID 2 likewise (control of the check above for a non-X page)
    #1 satp_asid = 9'd1; satp_ppn = 22'h80010;
    dacc(32'h0040_2000, 0, f, c, p, rd);  chk("p2 asid1", !f && p == 32'h8020_2000);
    #1 satp_asid = 9'd2; satp_ppn = 22'h80020;
    dacc(32'h0040_2000, 0, f, c, p, rd);  chk("non-global R page: ASID 2 gets its own PA", !f && p == 32'h8030_2000);
    // 4. global page cached under ASID 1 hits under ASID 2 with no walk (design behaviour: G honoured)
    #1 satp_asid = 9'd1; satp_ppn = 22'h80010;
    dacc(32'h0040_1000, 0, f, c, p, rd);  chk("global page fill (asid 1)", !f && rd == 2);
    #1 satp_asid = 9'd2; satp_ppn = 22'h80020;
    dacc(32'h0040_1008, 0, f, c, p, rd);  chk("global page hits under ASID 2, no walk (G must be kept)", !f && p == 32'h8020_1008 && rd == 0);
    $display("MMU_FLAGS checks=%0d errors=%0d %s", checks, errors, errors == 0 ? "PASS" : "FAIL");
    $finish;
  end
endmodule
// SPDX-License-Identifier: Apache-2.0
