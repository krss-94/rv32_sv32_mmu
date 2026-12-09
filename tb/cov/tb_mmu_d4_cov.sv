// Directed tests: Svade A/D behaviour with stale TLB entries (rule D4), bypass, fetch faults.
module tb_mmu_d4_cov;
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
  `include "mmu_monitor.svh"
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
  localparam logic [7:0] V = 8'h01, R = 8'h02, W = 8'h04, X = 8'h08, A = 8'h40, D = 8'h80;
  bit f; logic [3:0] c; logic [31:0] p; int rd;
  initial begin
    mem[32'h80010004] = ((32'h80011000 >> 12) << 10) | V;          // L1[1] -> L0 table (VA 0x00400000..)
    mem[32'h80011000] = leaf(32'h80200000, V | R | W | A);          // page 0: A=1 D=0
    mem[32'h80011004] = leaf(32'h80201000, V | R | W | A);          // page 1: A=1 D=0
    mem[32'h80011008] = leaf(32'h80202000, V | R | W);              // page 2: A=0 D=0
    mem[32'h8001100C] = leaf(32'h80203000, V | R | A);              // page 3: no X (fetch fault)
    repeat (3) @(posedge clk); #1 rst_n = 1; @(posedge clk); #1;
    // --- bypass
    d_xlate_en = 0; dacc(32'h1234_5678, 0, f, c, p, rd);
    chk("bypass pa", !f && p == 32'h1234_5678 && rd == 0); d_xlate_en = 1;
    // --- 1. load fills entry with D=0
    dacc(32'h0040_0010, 0, f, c, p, rd);
    chk("load ok", !f && p == 32'h8020_0010 && rd == 2);
    dacc(32'h0040_0020, 0, f, c, p, rd);
    chk("load hit, no walk", !f && p == 32'h8020_0020 && rd == 0);
    // --- 2. store hits D=0 entry -> D4 invalidate + re-walk -> still D=0 -> store page fault
    dacc(32'h0040_0010, 1, f, c, p, rd);
    chk("store D=0 faults 15 after re-walk", f && c == 4'd15 && rd == 2);
    // --- 3. software sets D, no sfence: store must now succeed
    mem[32'h80011000] = leaf(32'h80200000, V | R | W | A | D);
    dacc(32'h0040_0010, 1, f, c, p, rd);
    chk("store after D set ok", !f && p == 32'h8020_0010 && rd == 2);
    // --- 4. stale entry: load caches page 1 with D=0, software sets D=1, store must NOT fault
    dacc(32'h0040_1000, 0, f, c, p, rd);   chk("p1 load ok", !f && rd == 2);
    mem[32'h80011004] = leaf(32'h80201000, V | R | W | A | D);
    dacc(32'h0040_1004, 1, f, c, p, rd);
    chk("stale D=0 entry: store succeeds via re-walk", !f && p == 32'h8020_1004 && rd == 2);
    dacc(32'h0040_1008, 1, f, c, p, rd);   chk("then hits", !f && rd == 0);
    // --- 5. A=0: load faults 13, then software sets A, load ok
    dacc(32'h0040_2000, 0, f, c, p, rd);   chk("A=0 load fault 13", f && c == 4'd13);
    dacc(32'h0040_2000, 0, f, c, p, rd);   chk("fault not cached (re-walks)", f && c == 4'd13 && rd == 2);
    mem[32'h80011008] = leaf(32'h80202000, V | R | W | A);
    dacc(32'h0040_2000, 0, f, c, p, rd);   chk("A set: load ok", !f && p == 32'h8020_2000);
    // --- 6. fetch: no-X page -> cause 12; X page missing -> same
    iacc(32'h0040_3000, f, c, p);          chk("fetch no-X fault 12", f && c == 4'd12);
    // --- 7. sfence.vma drops cached entries
    #1 sf_v = 1; sf_va_v = 0; sf_asid_v = 0; @(posedge clk); #1 sf_v = 0;
    dacc(32'h0040_0010, 0, f, c, p, rd);   chk("after sfence: re-walk", !f && rd == 2);
    // --- 8. bare mode through satp off for I side
    i_xlate_en = 0; iacc(32'h8000_0000, f, c, p); chk("I bypass", !f && p == 32'h8000_0000);
    $display("MMU_D4 checks=%0d errors=%0d %s", checks, errors, errors == 0 ? "PASS" : "FAIL");
    $fclose(tfd);
    $finish;
  end
endmodule
// SPDX-License-Identifier: Apache-2.0
