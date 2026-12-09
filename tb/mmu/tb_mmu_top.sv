// Concurrent I/D traffic + random sfence injection against sv32_mmu_top; static tables from the model.
module tb_mmu_top #(parameter string MEM = "mem.txt", parameter string IVEC = "ivec.txt", parameter string DVEC = "dvec.txt",
                    parameter int LATMAX = 3, parameter int ARB_MODE = 0, parameter int SFENCE_EVERY = 40, parameter int GAPMAX = 2, parameter int KILL_EVERY = 0);
  logic clk = 0, rst_n = 0; always #5 clk = ~clk;
  logic [21:0] satp_ppn = 22'h80010; logic [8:0] satp_asid = 9'd3;
  logic i_req_valid = 0, i_xlate_en = 1; logic [31:0] i_va = 0; logic i_eff_s = 0; logic i_done; logic [31:0] i_pa; logic i_fault; logic [3:0] i_cause;
  logic d_req_valid = 0, d_xlate_en = 1; logic [31:0] d_va = 0; logic d_store = 0, d_eff_s = 0, d_sum = 0, d_mxr = 0;
  logic d_done; logic [31:0] d_pa; logic d_fault; logic [3:0] d_cause;
  logic sf_v = 0, sf_va_v = 0; logic [31:0] sf_va = 0; logic sf_asid_v = 0; logic [8:0] sf_asid = 0;
  logic mem_rd; logic [31:0] mem_addr; logic mem_rvalid = 0; logic [31:0] mem_rdata = 0;
  logic walk_kill = 0; logic [31:0] dbg_stale_drop_cnt, dbg_stale_fill_cnt;   // B9c
  sv32_mmu_top #(.ARB_MODE(ARB_MODE)) dut(.*);

  logic [31:0] mem [bit [31:0]];
  int lat_cnt, lat_target; logic [31:0] pend_addr; logic pend = 0;
  int walks = 0;
  always @(posedge clk) begin
    mem_rvalid <= 1'b0;
    if (mem_rd) begin pend <= 1'b1; pend_addr <= mem_addr; lat_cnt <= 0; lat_target <= 1 + ($urandom % LATMAX); walks <= walks + 1; end
    else if (pend) begin
      if (lat_cnt + 1 >= lat_target) begin pend <= 1'b0; mem_rvalid <= 1'b1; mem_rdata <= mem.exists(pend_addr & ~32'd3) ? mem[pend_addr & ~32'd3] : 32'd0; end
      else lat_cnt <= lat_cnt + 1;
    end
  end

  int ibad = 0, dbad = 0, iops = 0, dops = 0, ifl = 0, dfl = 0, nsf = 0, done_i = 0, done_d = 0;
  // sfence injector: random form, only while traffic runs
  initial begin
    wait (rst_n);
    while (!(done_i && done_d)) begin
      repeat (SFENCE_EVERY + ($urandom % SFENCE_EVERY)) @(posedge clk);
      #1 sf_v = 1; sf_va_v = $urandom; sf_asid_v = $urandom; sf_va = $urandom; sf_asid = $urandom % 4; nsf++;
      @(posedge clk); #1 sf_v = 0;
    end
  end

  // B9c: random walk_kill pulses (satp-write style: drop in-flight walks, keep TLB entries). Results must still match the model.
  int nkill = 0;
  initial if (KILL_EVERY > 0) begin
    wait (rst_n);
    while (!(done_i && done_d)) begin
      repeat (KILL_EVERY + ($urandom % KILL_EVERY)) @(posedge clk);
      #1 walk_kill = 1; nkill++;
      @(posedge clk); #1 walk_kill = 0;
    end
  end

  task automatic run_side(input bit is_d, input string path);
    int fd, r, guard; logic [31:0] va, epa; logic [3:0] acc, s, sum_, mxr, ef, ec; logic [3:0] erd;
    fd = $fopen(path, "r");
    while (!$feof(fd)) begin
      r = $fscanf(fd, "%h %h %h %h %h %h %h %h %h\n", va, acc, s, sum_, mxr, ef, ec, epa, erd);
      if (r == 9) begin
        // gap
        repeat ($urandom % (GAPMAX + 1)) @(posedge clk);
        #1;
        if (is_d) begin d_va = va; d_store = (acc == 4'd1); d_eff_s = s[0]; d_sum = sum_[0]; d_mxr = mxr[0]; d_req_valid = 1; dops++; end
        else      begin i_va = va; i_eff_s = s[0]; i_req_valid = 1; iops++; end
        guard = 0;
        forever begin
          @(negedge clk);
          if (is_d ? d_done : i_done) begin
            logic gf; logic [3:0] gc; logic [31:0] gp;
            gf = is_d ? d_fault : i_fault; gc = is_d ? d_cause : i_cause; gp = is_d ? d_pa : i_pa;
            if (gf !== ef[0] || (ef[0] && gc !== ec) || (!ef[0] && gp !== epa)) begin
              if (is_d) dbad++; else ibad++;
              if (ibad + dbad < 8) $display("MISMATCH %s va=%h acc=%0d: fault got=%b exp=%b cause got=%0d exp=%0d pa got=%h exp=%h",
                                           is_d ? "D" : "I", va, acc, gf, ef[0], gc, ec, gp, epa);
            end
            if (ef[0]) begin if (is_d) dfl++; else ifl++; end
            break;
          end
          guard++;
          if (guard > 400) begin if (is_d) dbad++; else ibad++; $display("TIMEOUT %s va=%h", is_d ? "D" : "I", va); break; end
        end
        @(posedge clk); #1;
        if (is_d) d_req_valid = 0; else i_req_valid = 0;
        @(posedge clk); #1;
      end
    end
    if (is_d) done_d = 1; else done_i = 1;
  endtask

  int fdm, r0; logic [31:0] a, dd;
  initial begin
    fdm = $fopen(MEM, "r");
    while (!$feof(fdm)) begin r0 = $fscanf(fdm, "%h %h\n", a, dd); if (r0 == 2) mem[a] = dd; end
    $fclose(fdm);
    repeat (3) @(posedge clk); #1 rst_n = 1; @(posedge clk); #1;
    fork run_side(1'b1, DVEC); run_side(1'b0, IVEC); join
    $display("MMU_TOP arb=%0d latmax=%0d I ops=%0d fault=%0d bad=%0d | D ops=%0d fault=%0d bad=%0d | sfences=%0d kills=%0d walks=%0d stale_drop=%0d stale_fill=%0d %s",
             ARB_MODE, LATMAX, iops, ifl, ibad, dops, dfl, dbad, nsf, nkill, walks, dbg_stale_drop_cnt, dbg_stale_fill_cnt,
             (ibad + dbad == 0 && dbg_stale_fill_cnt == 0) ? "PASS" : "FAIL");
    $finish;
  end
endmodule
// SPDX-License-Identifier: Apache-2.0
