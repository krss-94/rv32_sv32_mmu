/* CSR register file (B8a: S/U privilege state + S-mode CSRs, paging still OFF).
 * Sole owner and sole writer of the M/S CSRs. Two write requesters feed the
 * single write port: the hardware trap path (trap_we/trap_*_wdata, M-mode
 * only until B8b) and the software CSRRW/CSRRS/CSRRC path (csr_we/csr_waddr/
 * csr_wdata, driven from WB). Trap wins on a same-cycle collision. Read port
 * is combinational, address-only.
 *
 * B8a additions: priv register (reset M), mstatus fields SIE/MIE/SPIE/MPIE/
 * SPP/MPP/MPRV/SUM/MXR, sstatus masked view, stvec/sscratch/sepc/scause/
 * stval/satp (storage only), medeleg (causes 2,8,9,12,13,15; bit 11 = 0),
 * mideleg read-only 0. Access check: csr_illegal. Trap/return behaviour is
 * NOT changed here; priv_we/priv_wdata are the hook B8b will drive.
 */
module csr_file (
    input  logic        clk, rst_n,

    input  logic [11:0] csr_raddr,
    output logic [31:0] csr_rdata,

    input  logic        csr_we,
    input  logic [11:0] csr_waddr,
    input  logic [31:0] csr_wdata,

    /* Access check, evaluated in EX alongside csr_raddr. csr_is_write is 0
     * for csrrs/csrrc with rs1=x0 (must neither write nor trap on RO CSRs). */
    input  logic        csr_is_write,
    output logic        csr_illegal,

    input  logic        trap_we,
    input  logic [31:0] trap_mepc_wdata,
    input  logic [31:0] trap_mcause_wdata,
    input  logic [31:0] trap_mtval_wdata,

    /* B8b hook: privilege update. Tied 0 in B8a (priv stays M). */
    input  logic        priv_we,
    input  logic [1:0]  priv_wdata,

    input  logic        muldiv_active,
    input  logic        isol_active,
    input  logic        fusion_active,

    output logic [1:0]  priv,
    output logic [31:0] mepc,
    output logic [31:0] mcause,
    output logic [31:0] mtval,
    output logic [31:0] mtvec,
    output logic [31:0] mstatus,
    output logic [31:0] medeleg,
    output logic [31:0] stvec,
    output logic [31:0] sscratch,
    output logic [31:0] sepc,
    output logic [31:0] scause,
    output logic [31:0] stval,
    output logic [31:0] satp
);
    localparam CSR_SSTATUS  = 12'h100;
    localparam CSR_STVEC    = 12'h105;
    localparam CSR_SSCRATCH = 12'h140;
    localparam CSR_SEPC     = 12'h141;
    localparam CSR_SCAUSE   = 12'h142;
    localparam CSR_STVAL    = 12'h143;
    localparam CSR_SATP     = 12'h180;
    localparam CSR_MSTATUS  = 12'h300;
    localparam CSR_MEDELEG  = 12'h302;
    localparam CSR_MIDELEG  = 12'h303;
    localparam CSR_MTVEC    = 12'h305;
    localparam CSR_MEPC     = 12'h341;
    localparam CSR_MCAUSE   = 12'h342;
    localparam CSR_MTVAL    = 12'h343;
    localparam CSR_MULDIV_ACTIVE = 12'hB03; /* mhpmcounter3 */
    localparam CSR_ISOL_ACTIVE   = 12'hB04; /* mhpmcounter4 */
    localparam CSR_FUSION_ACTIVE = 12'hB05; /* mhpmcounter5, reserved: no fusion mechanism yet */
    localparam CSR_MCYCLE = 12'hB00; /* free-running cycle counter, read-only (writes dropped) */

    localparam logic [1:0] PRIV_U = 2'b00, PRIV_S = 2'b01, PRIV_M = 2'b11;

    /* mstatus bit positions (RV32) */
    localparam int B_SIE = 1, B_MIE = 3, B_SPIE = 5, B_MPIE = 7, B_SPP = 8,
                   B_MPP = 11, B_MPRV = 17, B_SUM = 18, B_MXR = 19;
    localparam logic [31:0] MSTATUS_MASK = (32'h1 << B_SIE)  | (32'h1 << B_MIE)  |
                                           (32'h1 << B_SPIE) | (32'h1 << B_MPIE) |
                                           (32'h1 << B_SPP)  | (32'h3 << B_MPP)  |
                                           (32'h1 << B_MPRV) | (32'h1 << B_SUM)  |
                                           (32'h1 << B_MXR);
    localparam logic [31:0] SSTATUS_MASK = (32'h1 << B_SIE)  | (32'h1 << B_SPIE) |
                                           (32'h1 << B_SPP)  | (32'h1 << B_SUM)  |
                                           (32'h1 << B_MXR);
    /* delegable causes: 2 illegal, 8 ecall-U, 9 ecall-S, 12/13/15 page faults.
     * bit 11 (ecall-M) hardwired 0. */
    localparam logic [31:0] MEDELEG_MASK = 32'h0000_B304;

    logic [31:0] mcycle_cnt;
    logic [31:0] muldiv_active_cnt;
    logic [31:0] isol_active_cnt;
    logic [31:0] fusion_active_cnt;

    /* ---- write-value legalisation ---- */
    /* mstatus write value: masked; MPP=2'b10 is reserved -> legalised to U. */
    logic [31:0] mstatus_next_m, mstatus_next_s;
    logic [31:0] w_m;
    always_comb begin
        w_m = csr_wdata & MSTATUS_MASK;
        if (w_m[B_MPP +: 2] == 2'b10) w_m[B_MPP +: 2] = PRIV_U;
        mstatus_next_m = w_m;
        /* sstatus write: only the sstatus-visible fields change */
        mstatus_next_s = (mstatus & ~SSTATUS_MASK) | (csr_wdata & SSTATUS_MASK);
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            priv <= PRIV_M;
            mstatus <= 32'b0;
            medeleg <= 32'b0;
            stvec <= 32'b0; sscratch <= 32'b0; sepc <= 32'b0;
            scause <= 32'b0; stval <= 32'b0; satp <= 32'b0;
            mepc <= 32'b0; mcause <= 32'b0; mtval <= 32'b0;
            mtvec <= 32'h8000_1000; /* preserves old TRAP_VEC default */
            muldiv_active_cnt <= 32'b0;
            isol_active_cnt   <= 32'b0;
            fusion_active_cnt <= 32'b0;
            mcycle_cnt <= 32'b0;
        end else begin
            if (priv_we) priv <= priv_wdata;
            if (trap_we) begin
                mepc   <= trap_mepc_wdata;
                mcause <= trap_mcause_wdata;
                mtval  <= trap_mtval_wdata;
            end else if (csr_we) begin
                unique case (csr_waddr)
                    CSR_MEPC:   mepc   <= csr_wdata;
                    CSR_MCAUSE: mcause <= csr_wdata;
                    CSR_MTVAL:  mtval  <= csr_wdata;
                    CSR_MTVEC:  mtvec  <= csr_wdata;
                    CSR_MSTATUS:  mstatus  <= mstatus_next_m;
                    CSR_SSTATUS:  mstatus  <= mstatus_next_s;
                    CSR_MEDELEG:  medeleg  <= csr_wdata & MEDELEG_MASK;
                    CSR_STVEC:    stvec    <= csr_wdata & ~32'h2; /* MODE in {0,1} */
                    CSR_SSCRATCH: sscratch <= csr_wdata;
                    CSR_SEPC:     sepc     <= csr_wdata & ~32'h1;
                    CSR_SCAUSE:   scause   <= csr_wdata;
                    CSR_STVAL:    stval    <= csr_wdata;
                    CSR_SATP:     satp     <= csr_wdata; /* storage only until B9 */
                    default: ; /* unimplemented / read-only (incl. mideleg): dropped */
                endcase
            end
            /* free-running HPM counters: see original comment -- must stay nested
             * under the reset else (Stage 8 fix, Vivado synth-8-91 shape). */
            if (muldiv_active) muldiv_active_cnt <= muldiv_active_cnt + 32'b1;
            if (isol_active)   isol_active_cnt   <= isol_active_cnt + 32'b1;
            /* fusion_active must already be gated to pulse once per real fusion event */
            if (fusion_active) fusion_active_cnt <= fusion_active_cnt + 32'b1;
            mcycle_cnt <= mcycle_cnt + 32'b1; /* increments every cycle outside reset */
        end
    end

    always_comb begin
        unique case (csr_raddr)
            CSR_MEPC:   csr_rdata = mepc;
            CSR_MCAUSE: csr_rdata = mcause;
            CSR_MTVAL:  csr_rdata = mtval;
            CSR_MTVEC:  csr_rdata = mtvec;
            CSR_MSTATUS:  csr_rdata = mstatus;
            CSR_SSTATUS:  csr_rdata = mstatus & SSTATUS_MASK;
            CSR_MEDELEG:  csr_rdata = medeleg;
            CSR_MIDELEG:  csr_rdata = 32'b0; /* read-only 0: no interrupt delegation (documented) */
            CSR_STVEC:    csr_rdata = stvec;
            CSR_SSCRATCH: csr_rdata = sscratch;
            CSR_SEPC:     csr_rdata = sepc;
            CSR_SCAUSE:   csr_rdata = scause;
            CSR_STVAL:    csr_rdata = stval;
            CSR_SATP:     csr_rdata = satp;
            CSR_MULDIV_ACTIVE: csr_rdata = muldiv_active_cnt;
            CSR_ISOL_ACTIVE:   csr_rdata = isol_active_cnt;
            CSR_FUSION_ACTIVE: csr_rdata = fusion_active_cnt;
            CSR_MCYCLE:        csr_rdata = mcycle_cnt;
            default:    csr_rdata = 32'b0;
        endcase
    end

    /* Access check: addr[9:8] = minimum privilege (U=0,S=1,H=2,M=3); addr[11:10]==3
     * means read-only. A write attempt to a read-only CSR, or any access below the
     * minimum privilege, is illegal. Unimplemented M-level addresses keep the old
     * behaviour (read 0, write dropped) -- not changed in B8a. */
    always_comb begin
        csr_illegal = (priv < csr_raddr[9:8]) ||
                      (csr_is_write && (csr_raddr[11:10] == 2'b11));
    end
endmodule
