// B8a unit test for csr_file: masks, sstatus view, access rules, priv hook.
module tb_csr_file;
    logic clk = 0, rst_n = 0;
    always #5 clk = ~clk;
    logic [11:0] raddr = 0; logic [31:0] rdata;
    logic we = 0; logic [11:0] waddr = 0; logic [31:0] wdata = 0;
    logic is_write = 0, illegal;
    logic trap_we = 0; logic [31:0] t_epc = 0, t_cause = 0, t_tval = 0;
    logic priv_we = 0; logic [1:0] priv_wdata = 0;
    logic [1:0] priv;
    logic [31:0] mepc, mcause, mtval, mtvec, mstatus, medeleg, stvec, sscratch, sepc, scause, stval, satp;
    int errors = 0, checks = 0;

    csr_file dut (.clk, .rst_n, .csr_raddr(raddr), .csr_rdata(rdata), .csr_we(we), .csr_waddr(waddr),
        .csr_wdata(wdata), .csr_is_write(is_write), .csr_illegal(illegal),
        .trap_we, .trap_mepc_wdata(t_epc), .trap_mcause_wdata(t_cause), .trap_mtval_wdata(t_tval),
        .priv_we, .priv_wdata, .muldiv_active(1'b0), .isol_active(1'b0), .fusion_active(1'b0),
        .priv, .mepc, .mcause, .mtval, .mtvec, .mstatus, .medeleg, .stvec, .sscratch, .sepc,
        .scause, .stval, .satp);

    task automatic wr(input [11:0] a, input [31:0] v);
        @(negedge clk); we = 1; waddr = a; wdata = v;
        @(negedge clk); we = 0;
    endtask
    task automatic chk(input string name, input [31:0] got, input [31:0] exp);
        checks++;
        if (got !== exp) begin errors++; $display("FAIL %s: got %08x exp %08x", name, got, exp); end
        else $display("ok   %s = %08x", name, got);
    endtask
    task automatic chk_rd(input string name, input [11:0] a, input [31:0] exp);
        raddr = a; #1; chk(name, rdata, exp);
    endtask
    task automatic set_priv(input [1:0] p);
        @(negedge clk); priv_we = 1; priv_wdata = p; @(negedge clk); priv_we = 0;
    endtask
    task automatic chk_illegal(input string name, input [11:0] a, input w, input exp);
        raddr = a; is_write = w; #1; checks++;
        if (illegal !== exp) begin errors++; $display("FAIL %s: illegal=%0b exp %0b", name, illegal, exp); end
        else $display("ok   %s illegal=%0b", name, illegal);
    endtask

    localparam [31:0] MST_MASK = 32'h000E_19AA; // SIE MIE SPIE MPIE SPP MPP MPRV SUM MXR
    localparam [31:0] SST_MASK = 32'h000C_0122; // SIE SPIE SPP SUM MXR
    initial begin
        #22 rst_n = 1;
        chk("reset priv", {30'b0, priv}, 32'd3);
        chk_rd("reset mstatus", 12'h300, 0);
        chk_rd("reset mtvec", 12'h305, 32'h8000_1000);
        // mstatus
        wr(12'h300, 32'hFFFF_FFFF); chk_rd("mstatus all-ones", 12'h300, MST_MASK);
        wr(12'h300, 32'h0000_0000); wr(12'h300, 32'h0000_1000); // MPP=10 reserved
        chk_rd("mstatus MPP=2 legalised to U", 12'h300, 0);
        wr(12'h300, 32'h0000_0800); chk_rd("mstatus MPP=1 (S)", 12'h300, 32'h0000_0800);
        // sstatus view cannot touch M-only bits
        wr(12'h300, 32'h0000_0000);
        wr(12'h300, (32'h1<<3)|(32'h1<<7)|(32'h3<<11)|(32'h1<<17)); // MIE MPIE MPP MPRV
        chk_rd("sstatus hides M-only bits", 12'h100, 0);
        wr(12'h100, 32'hFFFF_FFFF);
        chk_rd("sstatus write sets S bits", 12'h100, SST_MASK);
        chk_rd("mstatus keeps M-only bits", 12'h300, SST_MASK | (32'h1<<3)|(32'h1<<7)|(32'h3<<11)|(32'h1<<17));
        wr(12'h100, 32'h0);
        chk_rd("sstatus clear leaves M bits", 12'h300, (32'h1<<3)|(32'h1<<7)|(32'h3<<11)|(32'h1<<17));
        // S CSRs
        wr(12'h105, 32'hFFFF_FFFF); chk_rd("stvec bit1 cleared", 12'h105, 32'hFFFF_FFFD);
        wr(12'h141, 32'hFFFF_FFFF); chk_rd("sepc bit0 cleared", 12'h141, 32'hFFFF_FFFE);
        wr(12'h140, 32'hA5A5_5A5A); chk_rd("sscratch", 12'h140, 32'hA5A5_5A5A);
        wr(12'h142, 32'h8000_000D); chk_rd("scause", 12'h142, 32'h8000_000D);
        wr(12'h143, 32'hDEAD_BEEF); chk_rd("stval", 12'h143, 32'hDEAD_BEEF);
        wr(12'h180, 32'h8001_2345); chk_rd("satp store/readback", 12'h180, 32'h8001_2345);
        // medeleg / mideleg
        wr(12'h302, 32'hFFFF_FFFF); chk_rd("medeleg mask", 12'h302, 32'h0000_B304);
        chk_rd("medeleg bit11 is 0", 12'h302, 32'h0000_B304 & ~32'h0000_0800);
        wr(12'h303, 32'hFFFF_FFFF); chk_rd("mideleg RO 0", 12'h303, 0);
        // existing M CSRs untouched, trap path unchanged and does not touch mstatus
        wr(12'h300, 32'h0); wr(12'h300, 32'h0000_0008);
        @(negedge clk); trap_we = 1; t_epc = 32'h1000; t_cause = 2; t_tval = 32'h0BAD; @(negedge clk); trap_we = 0;
        chk("trap mepc", mepc, 32'h1000); chk("trap mcause", mcause, 2);
        chk("trap leaves mstatus", mstatus, 32'h0000_0008);
        wr(12'h341, 32'h2000); chk_rd("csr write mepc", 12'h341, 32'h2000);
        // access rules
        set_priv(2'b00);
        chk_illegal("U reads sstatus", 12'h100, 0, 1);
        chk_illegal("U reads satp", 12'h180, 0, 1);
        chk_illegal("U reads mstatus", 12'h300, 0, 1);
        chk_illegal("U reads cycle(C00) ok", 12'hC00, 0, 0);
        chk_illegal("U writes cycle(C00) illegal", 12'hC00, 1, 1);
        set_priv(2'b01);
        chk_illegal("S reads sstatus ok", 12'h100, 0, 0);
        chk_illegal("S writes satp ok", 12'h180, 1, 0);
        chk_illegal("S reads mstatus", 12'h300, 0, 1);
        chk_illegal("S reads medeleg", 12'h302, 0, 1);
        chk_illegal("S reads mhpm B03", 12'hB03, 0, 1);
        set_priv(2'b11);
        chk_illegal("M reads mstatus ok", 12'h300, 0, 0);
        chk_illegal("M reads S csr ok", 12'h141, 1, 0);
        chk_illegal("M write RO C00 illegal", 12'hC00, 1, 1);
        chk_illegal("M read RO C00 (csrrs x0) ok", 12'hC00, 0, 0);
        chk_illegal("M write mcycle B00 (dropped, not illegal)", 12'hB00, 1, 0);
        $display("%s: %0d checks, %0d errors", errors == 0 ? "PASS" : "FAIL", checks, errors);
        $finish;
    end
endmodule
