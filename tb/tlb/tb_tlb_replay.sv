// Replays vectors from gen_vectors.py against sv32_tlb and compares every lookup with the Python reference.
module tb_tlb_replay #(parameter int N = 4, parameter string VEC = "vec.txt");
  logic clk = 0, rst_n = 0; always #5 clk = ~clk;
  localparam int IW = $clog2(N);
  logic [19:0] lk_vpn; logic [8:0] lk_asid; logic hit; logic [IW-1:0] hit_idx; logic [21:0] hit_ppn; logic hit_super; logic [7:0] hit_flags;
  logic fill_v; logic [19:0] fill_vpn; logic [8:0] fill_asid; logic [21:0] fill_ppn; logic fill_super; logic [7:0] fill_flags;
  logic inv_v; logic [IW-1:0] inv_idx; logic sf_v, sf_va_v, sf_asid_v; logic [19:0] sf_vpn; logic [8:0] sf_asid;
  sv32_tlb #(.ENTRIES(N)) dut(.*);
  int fd, r, ops = 0, looks = 0, hits = 0, bad = 0;
  logic [3:0] op; logic [19:0] vpn; logic [8:0] asid; logic [21:0] ppn; logic sup; logic [7:0] fl;
  logic [7:0] idx; logic va_v, as_v, eh; logic [7:0] ei; logic [21:0] ep; logic es; logic [7:0] ef;
  task automatic idle(); fill_v=0; inv_v=0; sf_v=0; sf_va_v=0; sf_asid_v=0; endtask
  initial begin
    idle(); lk_vpn=0; lk_asid=0; fill_vpn=0; fill_asid=0; fill_ppn=0; fill_super=0; fill_flags=0; inv_idx=0; sf_vpn=0; sf_asid=0;
    fd = $fopen(VEC, "r");
    repeat (3) @(posedge clk); #1 rst_n = 1; @(posedge clk); #1;
    while (!$feof(fd)) begin
      r = $fscanf(fd, "%h %h %h %h %h %h %h %h %h %h %h %h %h %h\n", op, vpn, asid, ppn, sup, fl, idx, va_v, as_v, eh, ei, ep, es, ef);
      if (r == 14) begin
        ops++; idle();
        case (op)
          0: begin
            lk_vpn = vpn; lk_asid = asid; #1; looks++;
            if (eh) begin
              hits++;
              if (!(hit && hit_idx == ei[IW-1:0] && hit_ppn == ep && hit_super == es && hit_flags == ef)) begin
                bad++; if (bad < 5) $display("MISMATCH op#%0d hit exp: idx=%0d ppn=%h", ops, ei, ep);
              end
            end else if (hit) begin bad++; if (bad < 5) $display("MISMATCH op#%0d DUT hit, ref miss", ops); end
          end
          1: begin fill_v=1; fill_vpn=vpn; fill_asid=asid; fill_ppn=ppn; fill_super=sup; fill_flags=fl; @(posedge clk); #1; idle(); end
          2: begin sf_v=1; sf_va_v=va_v; sf_vpn=vpn; sf_asid_v=as_v; sf_asid=asid; @(posedge clk); #1; idle(); end
          default: begin inv_v=1; inv_idx=idx[IW-1:0]; @(posedge clk); #1; idle(); end
        endcase
      end
    end
    $display("TLB_REPLAY entries=%0d ops=%0d lookups=%0d hits=%0d mismatches=%0d %s", N, ops, looks, hits, bad, bad==0 ? "PASS" : "FAIL");
    $finish;
  end
endmodule
// SPDX-License-Identifier: Apache-2.0
