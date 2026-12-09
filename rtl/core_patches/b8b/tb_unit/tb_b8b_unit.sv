// Unit test: decoder + trap_unit + csr_file (B8b). No core needed.
// Wiring mimics the intended EX stage: one instruction per cycle.
module tb;
  logic clk=0, rst_n=0; always #5 clk=~clk;
  logic [31:0] instr=32'h13, wdata=0, pc=0;

  logic is_csr, illegal_dec, rw, mr, mw, mu, asa, asb, md, br, jl, jr, fb, fo;
  logic [1:0] mwid, rs, cop; logic [3:0] aop, sys_op; logic [2:0] mop; logic [11:0] caddr;
  decoder u_dec(.instr(instr), .reg_write(rw), .mem_read(mr), .mem_write(mw), .mem_width(mwid),
    .mem_unsigned(mu), .alu_op(aop), .alu_src_a_pc(asa), .alu_src_b_imm(asb), .result_src(rs),
    .is_muldiv(md), .muldiv_op(mop), .is_branch(br), .is_jal(jl), .is_jalr(jr),
    .is_fisol_bound(fb), .is_fisol_off(fo), .illegal_instr(illegal_dec), .is_csr(is_csr),
    .csr_op(cop), .csr_addr(caddr), .sys_op(sys_op));

  wire is_write = is_csr && !(cop!=2'b01 && instr[19:15]==5'd0);
  logic [31:0] rdata, mepc, mcause, mtval, mtvec, mstatus, medeleg, stvec, sscratch, sepc, scause, stval, satp;
  logic [1:0] priv; logic csr_illegal;
  logic trap, to_s, mret_ok, sret_ok, sf_ok; logic [31:0] cause, tval;
  wire illegal_in = illegal_dec || (is_csr && csr_illegal);
  trap_unit u_tu(.illegal_instr(illegal_in), .sys_op(sys_op), .priv(priv), .medeleg(medeleg),
    .faulting_instr(instr), .trap_taken(trap), .trap_to_s(to_s), .trap_cause(cause), .trap_tval(tval),
    .mret_ok(mret_ok), .sret_ok(sret_ok), .sfence_ok(sf_ok));
  wire [31:0] new_val = cop==2'b01 ? wdata : cop==2'b10 ? (rdata|wdata) : (rdata&~wdata);
  csr_file u_csr(.clk(clk), .rst_n(rst_n), .csr_raddr(caddr), .csr_rdata(rdata),
    .csr_we(is_write && !trap), .csr_waddr(caddr), .csr_wdata(new_val),
    .csr_is_write(is_write), .csr_illegal(csr_illegal),
    .trap_valid(trap), .trap_to_s(to_s), .trap_epc(pc), .trap_cause(cause), .trap_tval(tval),
    .mret_valid(mret_ok), .sret_valid(sret_ok),
    .muldiv_active(1'b0), .isol_active(1'b0), .fusion_active(1'b0),
    .priv(priv), .mepc(mepc), .mcause(mcause), .mtval(mtval), .mtvec(mtvec), .mstatus(mstatus),
    .medeleg(medeleg), .stvec(stvec), .sscratch(sscratch), .sepc(sepc), .scause(scause),
    .stval(stval), .satp(satp));

  int checks=0, fails=0;
  task chk(string n, logic [31:0] got, logic [31:0] exp);
    checks++; if (got!==exp) begin fails++; $display("FAIL %s got=%h exp=%h", n, got, exp); end
  endtask
  // present one instruction for one cycle, then return to NOP
  task ex(logic [31:0] i, logic [31:0] d=0, logic [31:0] at=0);
    @(negedge clk); instr=i; wdata=d; pc=at; @(negedge clk); instr=32'h13; wdata=0;
  endtask
  function automatic [31:0] csrrw(logic [11:0] a); return {a,5'd5,3'b001,5'd0,7'b1110011}; endfunction
  function automatic [31:0] csrrs0(logic [11:0] a); return {a,5'd0,3'b010,5'd6,7'b1110011}; endfunction
  localparam ECALL=32'h73, MRET=32'h30200073, SRET=32'h10200073, SFENCE=32'h12000073,
             EBREAK=32'h00100073, WFI=32'h10500073;

  // drop to priv p via mret with MPP=p
  task go(logic [1:0] p);
    ex(csrrw(12'h300), {19'b0,p,11'b0}); ex(csrrw(12'h341), 32'h100); ex(MRET);
    chk("go priv", priv, p);
  endtask
  task to_m(); // ecall, medeleg cleared by reset sequence
    ex(ECALL); chk("back to M", priv, 3);
  endtask
  task reset(); rst_n=0; repeat(2) @(negedge clk); rst_n=1; @(negedge clk); endtask

  initial begin
    reset(); chk("reset priv", priv, 3); chk("reset mtvec", mtvec, 32'h8000_1000);
    // ecall from M
    ex(csrrw(12'h300), 32'h8); ex(ECALL,0,32'h80000040);
    chk("ecallM cause", mcause, 11); chk("ecallM epc", mepc, 32'h80000040); chk("ecallM tval", mtval, 0);
    chk("ecallM mstatus", mstatus, 32'h0000_1880); chk("ecallM priv", priv, 3);
    // ecall from U, not delegated
    reset(); go(0); ex(ECALL,0,32'h200);
    chk("ecallU cause", mcause, 8); chk("ecallU MPP", mstatus[12:11], 0); chk("ecallU priv", priv, 3);
    // ecall from S, not delegated
    reset(); go(1); ex(ECALL,0,32'h204);
    chk("ecallS cause", mcause, 9); chk("ecallS MPP", mstatus[12:11], 1);
    // delegated ecall U -> S
    reset(); ex(csrrw(12'h302), 32'h100); ex(csrrw(12'h300), 32'h2); ex(csrrw(12'h341), 32'h100); ex(MRET);
    chk("in U", priv, 0); ex(ECALL,0,32'h300);
    chk("deleg priv", priv, 1); chk("deleg scause", scause, 8); chk("deleg sepc", sepc, 32'h300);
    chk("deleg SPP", mstatus[8], 0); chk("deleg SPIE", mstatus[5], 1); chk("deleg SIE", mstatus[1], 0);
    chk("deleg mcause untouched", mcause, 0);
    // sret back to U
    ex(SRET); chk("sret priv", priv, 0); chk("sret SIE", mstatus[1], 1); chk("sret SPIE", mstatus[5], 1);
    // delegation never applies to traps from M
    reset(); ex(csrrw(12'h302), 32'hFFFF_FFFF); chk("medeleg mask", medeleg, 32'h0000_B304);
    ex(32'h0000_200B,0,32'h44); chk("M illegal stays M", priv, 3); chk("M illegal cause", mcause, 2);
    chk("M illegal tval", mtval, 32'h0000_200B);
    // trap inside S handler: S ecall delegated to S, SPP=1
    reset(); ex(csrrw(12'h302), 32'h200); go(1); ex(ECALL,0,32'h500);
    chk("S->S priv", priv, 1); chk("S->S SPP", mstatus[8], 1); chk("S->S sepc", sepc, 32'h500);
    ex(SRET); chk("sret to S", priv, 1); chk("sret clears SPP", mstatus[8], 0);
    // privilege misuse
    reset(); go(1); ex(MRET,0,32'h600); chk("mret in S cause", mcause, 2); chk("mret in S tval", mtval, MRET);
    reset(); go(0); ex(SRET);   chk("sret in U", mcause, 2); chk("sret in U priv", priv, 3);
    reset(); go(0); ex(MRET);   chk("mret in U", mcause, 2);
    reset(); go(0); ex(SFENCE); chk("sfence in U", mcause, 2); chk("sfence in U tval", mtval, SFENCE);
    reset(); go(1); ex(SFENCE); chk("sfence in S ok", mcause, 0); chk("sfence keeps S", priv, 1);
    reset(); ex(EBREAK); chk("ebreak illegal", mcause, 2);
    reset(); ex(WFI);    chk("wfi illegal", mcause, 2);
    reset(); ex(32'h12000173); chk("sfence rd!=0 illegal", mcause, 2);
    // illegal CSR access: no state change on the target
    reset(); go(0); ex(csrrw(12'h340-12'h200), 32'h55, 32'h700); // 0x140 sscratch from U
    chk("U csr cause", mcause, 2); chk("U csr no write", sscratch, 0);
    // mret MPRV rule
    reset(); ex(csrrw(12'h300), 32'h0002_1800); ex(MRET); chk("mret->M keeps MPRV", mstatus[17], 1);
    reset(); ex(csrrw(12'h300), 32'h0002_0800); ex(MRET); chk("mret->S clears MPRV", mstatus[17], 0);
    chk("mret sets MPIE", mstatus[7], 1); chk("mret MPP=U", mstatus[12:11], 0);
    // sret in M clears MPRV (Spike sret.h)
    reset(); ex(csrrw(12'h300), 32'h0002_0100); ex(SRET); chk("sret clears MPRV", mstatus[17], 0); chk("sret->S", priv, 1);
    // alignment / WARL
    reset(); ex(csrrw(12'h341), 32'hFFFF_FFFF); chk("mepc align", mepc, 32'hFFFF_FFFC);
    ex(csrrw(12'h141), 32'hFFFF_FFFF); chk("sepc align", sepc, 32'hFFFF_FFFC);
    ex(csrrw(12'h305), 32'hFFFF_FFFF); chk("mtvec bit1", mtvec, 32'hFFFF_FFFD);
    ex(csrrw(12'h105), 32'hFFFF_FFFF); chk("stvec bit1", stvec, 32'hFFFF_FFFD);
    // csrrs rs1=x0 on read-only CSR is not a write
    reset(); ex(csrrs0(12'hF14)); chk("ro read ok", mcause, 0);

    $display("B8B_UNIT checks=%0d fails=%0d", checks, fails);
    if (fails) $fatal(1); $finish;
  end
endmodule
