// Directed self-checking TB for sv32_tlb (ENTRIES=4).
module tb_tlb;
  localparam int N = 4;
  logic clk = 0, rst_n = 0;
  always #5 clk = ~clk;
  logic [19:0] lk_vpn; logic [8:0] lk_asid;
  logic hit; logic [1:0] hit_idx; logic [21:0] hit_ppn; logic hit_super; logic [7:0] hit_flags;
  logic fill_v; logic [19:0] fill_vpn; logic [8:0] fill_asid; logic [21:0] fill_ppn; logic fill_super; logic [7:0] fill_flags;
  logic inv_v; logic [1:0] inv_idx;
  logic sf_v, sf_va_v, sf_asid_v; logic [19:0] sf_vpn; logic [8:0] sf_asid;
  sv32_tlb #(.ENTRIES(N)) dut(.*);
  int errors = 0, checks = 0;
  task automatic check(input string name, input logic cond);
    checks++;
    if (!cond) begin errors++; $display("FAIL: %s @%0t", name, $time); end
  endtask
  task automatic idle();
    fill_v = 0; inv_v = 0; sf_v = 0; sf_va_v = 0; sf_asid_v = 0; sf_vpn = 0; sf_asid = 0;
    fill_vpn = 0; fill_asid = 0; fill_ppn = 0; fill_super = 0; fill_flags = 0; inv_idx = 0;
  endtask
  task automatic fill(input logic [19:0] vpn, input logic [8:0] asid, input logic [21:0] ppn,
                      input logic sup, input logic [7:0] fl);
    idle(); fill_v = 1; fill_vpn = vpn; fill_asid = asid; fill_ppn = ppn; fill_super = sup; fill_flags = fl;
    @(posedge clk); #1; idle();
  endtask
  task automatic sfence(input logic va_v, input logic [19:0] vpn, input logic as_v, input logic [8:0] asid);
    idle(); sf_v = 1; sf_va_v = va_v; sf_vpn = vpn; sf_asid_v = as_v; sf_asid = asid;
    @(posedge clk); #1; idle();
  endtask
  task automatic look(input logic [19:0] vpn, input logic [8:0] asid);
    lk_vpn = vpn; lk_asid = asid; #1;
  endtask
  localparam logic [7:0] FL  = 8'b1100_0111;  // D A _ _ _ W R V (non-global)
  localparam logic [7:0] FLG = 8'b1110_0111;  // global

  initial begin
    idle(); lk_vpn = 0; lk_asid = 0;
    repeat (2) @(posedge clk); #1; rst_n = 1; #1;
    // 1. miss on empty, fill, hit
    look(20'h12345, 9'd1); check("empty miss", !hit);
    fill(20'h12345, 9'd1, 22'h2ABCD, 0, FL);
    look(20'h12345, 9'd1); check("hit", hit && hit_ppn == 22'h2ABCD && !hit_super && hit_flags == FL);
    // 2. ASID mismatch
    look(20'h12345, 9'd2); check("asid mismatch miss", !hit);
    // 3. superpage: differing low VPN bits, PPN merges lk_vpn[9:0]
    fill(20'h00400, 9'd1, {12'h002, 10'h000}, 1, FL);   // vpn1 = 1
    look(20'h00400, 9'd1);       check("super hit lo=0", hit && hit_super && hit_ppn[21:10] == 12'h002);
    look(20'h003FF, 9'd1);       check("super different vpn1 miss", !hit);
    // use cleaner superpage values
    sfence(0, 0, 0, 0);
    fill(20'h00C00, 9'd5, {12'hABC, 10'h000}, 1, FL);          // vpn1 = 3
    look(20'h00C00 | 20'h155, 9'd5); check("super hit lo=0x155", hit && hit_ppn == {12'hABC, 10'h155});
    look(20'h00C00 | 20'h3FF, 9'd5); check("super hit lo=0x3FF", hit && hit_ppn == {12'hABC, 10'h3FF});
    // 4. global across ASIDs
    fill(20'h77777, 9'd9, 22'h11111, 0, FLG);
    look(20'h77777, 9'd9);   check("global asid9", hit);
    look(20'h77777, 9'd300); check("global asid300", hit && hit_ppn == 22'h11111);
    // 5. fill-existing-no-duplicate (overwrite same tag)
    fill(20'h77777, 9'd1, 22'h22222, 0, FLG);
    look(20'h77777, 9'd0);   check("global overwritten", hit && hit_ppn == 22'h22222);
    // 6. replacement wrap: TLB holds 2 entries (super vpn1=3, global 77777); add 2 more then a 5th
    fill(20'h00001, 9'd5, 22'h1, 0, FL);
    fill(20'h00002, 9'd5, 22'h2, 0, FL);                       // full now (4)
    look(20'h00C00, 9'd5);   check("full: super still there", hit);
    fill(20'h00003, 9'd5, 22'h3, 0, FL);                       // evicts rr_ptr=0 (first-filled slot 0)
    look(20'h00003, 9'd5);   check("5th fill hits", hit && hit_ppn == 22'h3);
    // 7. invalidate by index
    look(20'h00003, 9'd5); begin logic [1:0] ix; ix = hit_idx;
      idle(); inv_v = 1; inv_idx = ix; @(posedge clk); #1; idle();
      look(20'h00003, 9'd5); check("invalidate index", !hit); end
    // 8. sfence forms
    sfence(0, 0, 0, 0);
    fill(20'h00010, 9'd1, 22'h10, 0, FL);   // asid1 vpn 0x10
    fill(20'h00020, 9'd2, 22'h20, 0, FL);   // asid2 vpn 0x20
    fill(20'h00010, 9'd2, 22'h30, 0, FL);   // asid2 vpn 0x10
    fill(20'h00040, 9'd0, 22'h40, 0, FLG);  // global vpn 0x40
    sfence(1, 20'h00010, 0, 0);             // VA only: kills both vpn 0x10 (any asid)
    look(20'h00010, 9'd1); check("sf va asid1", !hit);
    look(20'h00010, 9'd2); check("sf va asid2", !hit);
    look(20'h00020, 9'd2); check("sf va keeps others", hit);
    look(20'h00040, 9'd7); check("sf va keeps global", hit);
    fill(20'h00010, 9'd1, 22'h10, 0, FL);
    sfence(0, 0, 1, 9'd2);                  // ASID only: kills asid2 non-global, keeps asid1 + global
    look(20'h00020, 9'd2); check("sf asid2 killed", !hit);
    look(20'h00010, 9'd1); check("sf asid keeps asid1", hit);
    look(20'h00040, 9'd2); check("sf asid keeps global", hit);
    sfence(1, 20'h00040, 1, 9'd1);          // VA+ASID: global entry NOT killed by asid forms
    look(20'h00040, 9'd2); check("sf va+asid keeps global", hit);
    sfence(1, 20'h00010, 1, 9'd1);          // VA+ASID match kills asid1 vpn 0x10
    look(20'h00010, 9'd1); check("sf va+asid kills", !hit);
    sfence(0, 0, 0, 0);
    look(20'h00040, 9'd2); check("sf all kills global", !hit);
    // 9. superpage sfence by VA
    fill(20'h01400, 9'd1, {12'h123, 10'h0}, 1, FL);
    sfence(1, 20'h014AB, 0, 0);
    look(20'h01400, 9'd1); check("sf va kills superpage via vpn1", !hit);
    // 10. sfence and fill same cycle: fill dropped
    idle(); sf_v = 1; fill_v = 1; fill_vpn = 20'h0AAAA; fill_asid = 1; fill_ppn = 22'h5; fill_flags = FL;
    @(posedge clk); #1; idle();
    look(20'h0AAAA, 9'd1); check("sfence beats fill", !hit);
    $display("TLB_DIRECTED checks=%0d errors=%0d %s", checks, errors, errors == 0 ? "PASS" : "FAIL");
    $finish;
  end
endmodule
// SPDX-License-Identifier: Apache-2.0
