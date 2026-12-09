// PTW testbench: associative-array memory with random latency 1..3, vectors from the Python model.
module tb_ptw #(parameter string MEM = "mem.txt", parameter string VEC = "vec.txt", parameter int LATMAX = 3);
  logic clk = 0, rst_n = 0; always #5 clk = ~clk;
  logic req_valid, req_ready; logic [31:0] req_va; logic [1:0] req_acc; logic req_eff_s, req_sum, req_mxr;
  logic [21:0] req_satp_ppn; logic mem_rd; logic [31:0] mem_addr; logic mem_rvalid; logic [31:0] mem_rdata;
  logic resp_valid, resp_fault; logic [3:0] resp_cause; logic [21:0] resp_ppn; logic resp_super; logic [7:0] resp_flags;
  logic [19:0] resp_vpn; logic [1:0] resp_nreads;
  sv32_ptw #(.PA_W(32)) dut(.*);

  logic [31:0] mem [bit [31:0]];
  int lat_cnt, lat_target; logic [31:0] pend_addr; logic pend;
  int seed_lat = 1;
  // memory model: response LAT cycles after request
  always @(posedge clk) begin
    mem_rvalid <= 1'b0;
    if (mem_rd) begin pend <= 1'b1; pend_addr <= mem_addr; lat_cnt <= 0; lat_target <= 1 + ($urandom % LATMAX); end
    else if (pend) begin
      if (lat_cnt + 1 >= lat_target) begin
        pend <= 1'b0; mem_rvalid <= 1'b1; mem_rdata <= mem.exists(pend_addr & ~32'd3) ? mem[pend_addr & ~32'd3] : 32'd0;
      end else lat_cnt <= lat_cnt + 1;
    end
  end

  int fdm, fdv, r, ops = 0, bad = 0, nreads_bad = 0, timeouts = 0;
  logic [31:0] a, d, va, exp_pa, got_pa; logic [3:0] acc, s, sum_, mxr, ef, ec; logic [3:0] erd;
  int reads_seen;
  always @(posedge clk) if (mem_rd) reads_seen <= reads_seen + 1;
  initial begin
    mem_rvalid = 0; pend = 0; req_valid = 0; req_va = 0; req_acc = 0; req_eff_s = 0; req_sum = 0; req_mxr = 0;
    req_satp_ppn = 22'h80010; reads_seen = 0; mem_rdata = 0;
    fdm = $fopen(MEM, "r");
    while (!$feof(fdm)) begin r = $fscanf(fdm, "%h %h\n", a, d); if (r == 2) mem[a] = d; end
    $fclose(fdm);
    fdv = $fopen(VEC, "r");
    repeat (3) @(posedge clk); #1 rst_n = 1; @(posedge clk); #1;
    while (!$feof(fdv)) begin
      r = $fscanf(fdv, "%h %h %h %h %h %h %h %h %h\n", va, acc, s, sum_, mxr, ef, ec, exp_pa, erd);
      if (r == 9) begin
        ops++; reads_seen = 0;
        req_va = va; req_acc = acc[1:0]; req_eff_s = s[0]; req_sum = sum_[0]; req_mxr = mxr[0];
        req_valid = 1; @(posedge clk); #1; req_valid = 0;
        begin int guard = 0;
          while (!resp_valid && guard < 40) begin @(posedge clk); #1; guard++; end
          if (guard >= 40) begin timeouts++; bad++; $display("TIMEOUT op#%0d va=%h", ops, va); end
        end
        got_pa = resp_super ? {resp_ppn[21:10], resp_vpn[9:0], va[11:0]} : {resp_ppn[19:0], va[11:0]};
        if (resp_fault !== ef[0] || (ef[0] && resp_cause !== ec) || (!ef[0] && got_pa !== exp_pa)) begin
          bad++; if (bad < 8) $display("MISMATCH op#%0d va=%h acc=%0d fault got=%b exp=%b cause got=%0d exp=%0d pa got=%h exp=%h",
                                      ops, va, acc, resp_fault, ef[0], resp_cause, ec, got_pa, exp_pa);
        end
        if (resp_nreads !== erd[1:0] || reads_seen != int'(erd)) begin nreads_bad++; bad++; if (nreads_bad < 4) $display("READS op#%0d got=%0d/%0d exp=%0d", ops, resp_nreads, reads_seen, erd); end
        @(posedge clk); #1;   // RESP -> IDLE
      end
    end
    $display("PTW_VECTORS ops=%0d mismatches=%0d timeouts=%0d %s", ops, bad, timeouts, bad == 0 ? "PASS" : "FAIL");
    $finish;
  end
endmodule
// SPDX-License-Identifier: Apache-2.0
