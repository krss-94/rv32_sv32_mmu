// Monitor shared by tb_mmu_cov and tb_mmu_d4_cov: one trace line per completed translation / sfence / effective fill.
// Included inside a TB module that declares clk, rst_n, the MMU port signals and `dut`.
  string trace_path = "trace.txt"; int tfd;
  initial begin void'($value$plusargs("trace=%s", trace_path)); tfd = $fopen(trace_path, "w"); end
  function automatic int occ_i(); int n = 0; for (int k = 0; k < 4; k++) n += dut.u_itlb.e_v[k]; return n; endfunction
  function automatic int occ_d(); int n = 0; for (int k = 0; k < 4; k++) n += dut.u_dtlb.e_v[k]; return n; endfunction
  function automatic int cls(int n); return n == 0 ? 0 : (n == 4 ? 2 : 1); endfunction
  logic i_prev = 0, d_prev = 0; int i_d4 = 0, d_d4 = 0;
  logic i_fhit, i_fsup, i_fgl, i_fmm, d_fhit, d_fsup, d_fgl, d_fmm; logic [8:0] i_fas, d_fas;
  // first-lookup snapshot of a side: hit?, superpage?, global-only hit?, same-VPN-other-ASID entry (asid mismatch miss)?
  task automatic snap(input bit is_d, output logic hit, output logic sup, output logic gl, output logic mm);
    logic [19:0] v = is_d ? d_va[31:12] : i_va[31:12];
    hit = is_d ? dut.d_hit : dut.i_hit; sup = is_d ? dut.d_hit_super : dut.i_hit_super; gl = 0; mm = 0;
    for (int k = 0; k < 4; k++) begin
      logic ev, es, eg; logic [8:0] ea; logic [19:0] evpn;
      ev = is_d ? dut.u_dtlb.e_v[k] : dut.u_itlb.e_v[k]; es = is_d ? dut.u_dtlb.e_super[k] : dut.u_itlb.e_super[k];
      eg = is_d ? dut.u_dtlb.e_g[k] : dut.u_itlb.e_g[k]; ea = is_d ? dut.u_dtlb.e_asid[k] : dut.u_itlb.e_asid[k];
      evpn = is_d ? dut.u_dtlb.e_vpn[k] : dut.u_itlb.e_vpn[k];
      if (ev && (es ? evpn[19:10] == v[19:10] : evpn == v)) begin
        if (eg) gl = 1; else if (ea != satp_asid) mm = 1;
      end
    end
  endtask
  always @(posedge clk) if (rst_n) begin
    if (i_req_valid && !i_prev) begin snap(1'b0, i_fhit, i_fsup, i_fgl, i_fmm); i_fas = satp_asid; i_d4 = 0; end
    if (d_req_valid && !d_prev) begin snap(1'b1, d_fhit, d_fsup, d_fgl, d_fmm); d_fas = satp_asid; d_d4 = 0; end
    i_prev <= i_req_valid; d_prev <= d_req_valid;
    if (dut.i_inv) i_d4 = 1; if (dut.d_inv) d_d4 = 1;
    if (i_done) $fdisplay(tfd, "O 0 0 %0d 0 0 %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d", i_eff_s, i_fhit, i_fsup, i_fgl, i_fmm, i_fault, i_cause, dut.i_hit, dut.i_hit_flags, i_d4, i_fas, i_xlate_en);
    if (d_done) $fdisplay(tfd, "O 1 %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d", d_store ? 1 : 0, d_eff_s, d_sum, d_mxr, d_fhit, d_fsup, d_fgl, d_fmm, d_fault, d_cause, dut.d_hit, dut.d_hit_flags, d_d4, d_fas, d_xlate_en);
    if (sf_v) begin
      $fdisplay(tfd, "S 0 %0d %0d %0d", sf_va_v, sf_asid_v, cls(occ_i()));
      $fdisplay(tfd, "S 1 %0d %0d %0d", sf_va_v, sf_asid_v, cls(occ_d()));
    end
    if (dut.u_itlb.fill_v && !sf_v && !dut.i_inv) $fdisplay(tfd, "F 0 %0d %0d %0d %0d", dut.u_itlb.fill_super, dut.u_itlb.fill_flags[5], (!dut.u_itlb.have_same && !dut.u_itlb.have_free), dut.u_itlb.have_same);
    if (dut.u_dtlb.fill_v && !sf_v && !dut.d_inv) $fdisplay(tfd, "F 1 %0d %0d %0d %0d", dut.u_dtlb.fill_super, dut.u_dtlb.fill_flags[5], (!dut.u_dtlb.have_same && !dut.u_dtlb.have_free), dut.u_dtlb.have_same);
  end

