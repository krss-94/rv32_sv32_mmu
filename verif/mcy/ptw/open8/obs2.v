module obs(input clk, input rst_n, input req_valid, input [31:0] req_va, input [1:0] req_acc, input req_eff_s,
  input req_sum, input req_mxr, input [21:0] req_satp_ppn, input rv_free, input [31:0] mem_rdata, output obs_diff, output o_gv, output o_gf, output [7:0] o_gfl, output [7:0] o_mfl, output o_gs, output o_ms, output [21:0] o_gp, output [21:0] o_mp);
  wire g_ready,m_ready,g_rd,m_rd,g_v,m_v,g_f,m_f,g_s,m_s; wire [31:0] g_a,m_a; wire [3:0] g_c,m_c;
  wire [21:0] g_p,m_p; wire [7:0] g_fl,m_fl; wire [19:0] g_vpn,m_vpn; wire [1:0] g_n,m_n;
  reg prev_rd; always @(posedge clk or negedge rst_n) if(!rst_n) prev_rd<=0; else prev_rd<=g_rd;
  wire rvalid = prev_rd;     // protocol: response exactly 1 cycle after mem_rd
  wire [1:0] acc = (req_acc==2'd3) ? 2'd0 : req_acc;   // acc 3 is not a legal access type
  ptw_r R(.clk(clk),.rst_n(rst_n),.req_valid(req_valid),.req_ready(g_ready),.req_va(req_va),.req_acc(acc),.req_eff_s(req_eff_s),.req_sum(req_sum),.req_mxr(req_mxr),.req_satp_ppn(req_satp_ppn),.mem_rd(g_rd),.mem_addr(g_a),.mem_rvalid(rvalid),.mem_rdata(mem_rdata),.resp_valid(g_v),.resp_fault(g_f),.resp_cause(g_c),.resp_ppn(g_p),.resp_super(g_s),.resp_flags(g_fl),.resp_vpn(g_vpn),.resp_nreads(g_n));
  ptw_m M(.clk(clk),.rst_n(rst_n),.req_valid(req_valid),.req_ready(m_ready),.req_va(req_va),.req_acc(acc),.req_eff_s(req_eff_s),.req_sum(req_sum),.req_mxr(req_mxr),.req_satp_ppn(req_satp_ppn),.mem_rd(m_rd),.mem_addr(m_a),.mem_rvalid(rvalid),.mem_rdata(mem_rdata),.resp_valid(m_v),.resp_fault(m_f),.resp_cause(m_c),.resp_ppn(m_p),.resp_super(m_s),.resp_flags(m_fl),.resp_vpn(m_vpn),.resp_nreads(m_n));
  assign o_gv=g_v; assign o_gf=g_f; assign o_gfl=g_fl; assign o_mfl=m_fl; assign o_gs=g_s; assign o_ms=m_s; assign o_gp=g_p; assign o_mp=m_p;
  // observable: handshake always; payload only when valid / mem_rd
  assign obs_diff = (g_ready!=m_ready) | (g_rd!=m_rd) | (g_v!=m_v)
     | (g_rd & (g_a!=m_a))
     | (g_v & ((g_f!=m_f)|(g_c!=m_c)|(g_vpn!=m_vpn)|(g_n!=m_n)|(!g_f & ((g_p!=m_p)|(g_s!=m_s)|(g_fl!=m_fl)))));
endmodule
