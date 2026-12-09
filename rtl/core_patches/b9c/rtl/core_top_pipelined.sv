module core_top_pipelined #(
    parameter MEM_BASE  = 32'h8000_0000,
    parameter MEM_BYTES = 32'h0002_0000,
    parameter bit FUSION_EN  = 1'b1,
    parameter bit ISOL_EN    = 1'b1,
    /* verilator lint_off UNUSEDPARAM */
    parameter bit BR_CMP_EN  = 1'b0
    /* verilator lint_on UNUSEDPARAM */
) (
    input  logic clk,
    input  logic rst_n,

    output logic [31:0] dbg_wb_pc,
    output logic [31:0] dbg_wb_instr,
    output logic        dbg_wb_reg_we,
    output logic [4:0]  dbg_wb_reg_addr,
    output logic [31:0] dbg_wb_reg_wdata,

    output logic        dbg_pend2_fire,
    output logic [4:0]  dbg_pend2_addr,
    output logic [31:0] dbg_pend2_data,

    output logic [31:0] dbg_mem_pc,
    output logic [31:0] dbg_mem_instr,
    output logic        dbg_mem_we,
    output logic [31:0] dbg_mem_addr,
    output logic [31:0] dbg_mem_wdata,
    output logic [1:0]  dbg_mem_width,

    output logic        dbg_trap_taken,
    output logic [31:0] dbg_mepc,
    output logic [31:0] dbg_mcause,
    output logic [31:0] dbg_mtval,

    /* B8b: sfence.vma request from the instruction in EX (1-cycle pulse); B9a feeds it to the MMU. */
    output logic        mmu_sfence_valid,
    output logic        mmu_sfence_rs1_x0,
    output logic        mmu_sfence_rs2_x0,
    output logic [31:0] mmu_sfence_vaddr,
    output logic [8:0]  mmu_sfence_asid,

    /* B9a: ITLB / walker debug counters (not architectural) */
    output logic [31:0] dbg_itlb_hit_cnt,    /* fetch lookups that hit (paging on, IF advancing) */
    output logic [31:0] dbg_itlb_miss_cnt,   /* fetch requests that needed a walk (one per request) */
    output logic [31:0] dbg_ptw_rd_cnt,      /* walker memory reads */
    /* B9b: DTLB debug counters (not architectural) */
    output logic [31:0] dbg_dtlb_hit_cnt,    /* MEM ops that finished with a translation on their first MEM cycle */
    output logic [31:0] dbg_dtlb_miss_cnt,   /* MEM ops that needed a walk (one per op) */
    /* B9c: stale-walk debug counters (not architectural) */
    output logic [31:0] dbg_stale_drop_cnt,  /* walk results discarded (sfence / satp write during the walk) */
    output logic [31:0] dbg_stale_fill_cnt   /* fills from a stale walk (generation check); must stay 0 */
);
    localparam int MEM_WORDS = MEM_BYTES/4;
    /* verilator lint_off UNDRIVEN */
    (* ram_style = "block" *) logic [31:0] imem [0:MEM_WORDS-1];
`ifndef VERILATOR
    initial $readmemh("imem_init.hex", imem);
`endif
    /* verilator lint_on UNDRIVEN */
    (* ram_style = "block" *) logic [31:0] dmem [0:MEM_WORDS-1];
`ifndef VERILATOR
    initial $readmemh("imem_init.hex", dmem);
`endif

    logic [31:0] pc, pc_next;
    logic        pc_redirect;
    /* B9b: d_wait = MEM op waiting for a walk (whole pipe frozen); mem_flt_now = MEM op takes a page fault now */
    logic        d_wait, mem_flt_now;
    logic [31:0] mem_alu_result, mem_pc_plus4;   /* declared early: used by the B9b MEM-fault trap mux */
    logic [1:0]  csr_priv;
    logic [31:0] csr_satp;
    logic        flush_id;
    logic        stall_pc_ifid;

    /* ================= B9a: instruction-fetch translation (D2) =================
     * The ITLB lookup for the fetch address `pc` is combinational inside sv32_mmu_top.
     *   hit  -> i_done, PA used this cycle (same timing as the old untranslated fetch)
     *   miss -> IF waits: pc holds, bubbles enter IF/ID, the walker runs
     *   fault-> a NOP tagged "fetch fault" enters the pipe; the trap is taken in EX (D7)
     * Walker contracts (HANDOFF B7): hold the request stable until done, no kill port,
     * drop the request >=1 cycle after a fault. A redirect while a request is outstanding
     * therefore ORPHANS it: the old request (va/xlate/eff_s) is held until the MMU says
     * done, its result is thrown away, then one idle cycle, then fetch resumes. */
    logic        i_done, i_fault;
    logic [31:0] i_pa;
    logic [3:0]  i_cause;
    logic        if_orphan, if_drop, if_fhold;
    logic [31:0] if_orph_va;
    logic        if_orph_xlate, if_orph_eff_s;

    wire         fetch_xlate = csr_satp[31] && (csr_priv != 2'b11);   /* MPRV never applies to fetch */
    wire         fetch_eff_s = (csr_priv == 2'b01);
    wire         i_req_valid = !(if_drop || if_fhold);
    wire  [31:0] i_va        = if_orphan ? if_orph_va    : pc;
    wire         i_xlate_en  = if_orphan ? if_orph_xlate : fetch_xlate;
    wire         i_eff_s     = if_orphan ? if_orph_eff_s : fetch_eff_s;
    wire         if_normal   = !if_orphan && !if_drop && !if_fhold;
    wire         if_ok       = if_normal && i_done && !i_fault;       /* a PA is available for pc */
    wire         if_flt_new  = if_normal && i_done &&  i_fault;       /* fetch page fault for pc  */
    wire         if_wait     = if_normal && !i_done;                  /* ITLB miss, walk running  */
    wire         if_bubble   = !if_ok && !if_flt_new;                 /* pc holds, NOP enters     */
    wire         if_kill     = pc_redirect || flush_id;
    wire         i_busy_now  = i_req_valid && i_xlate_en && !i_done;  /* walk outstanding         */

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            if_orphan <= 1'b0; if_drop <= 1'b0; if_fhold <= 1'b0;
            if_orph_va <= 32'b0; if_orph_xlate <= 1'b0; if_orph_eff_s <= 1'b0;
        end else begin
            if_drop <= 1'b0;
            if (if_orphan) begin
                if (i_done) begin if_orphan <= 1'b0; if_drop <= 1'b1; end
            end else if (if_kill && i_busy_now) begin
                if_orphan <= 1'b1; if_orph_va <= pc;
                if_orph_xlate <= i_xlate_en; if_orph_eff_s <= i_eff_s;
            end else if (if_kill && if_normal && i_done && i_fault && i_xlate_en) begin
                /* B9b fix (D8): a fetch fault can be latched in the MMU while the pipe is stalled (the capture
                 * below needs !stall_pc_ifid). A redirect then changes the VA without the request ever dropping,
                 * and the stale fault latch would hit the NEW address. Drop the request one cycle. */
                if_drop <= 1'b1;
            end
            /* after a captured fetch fault stop fetching until the trap/redirect arrives
             * (also gives the MMU its required idle cycle after a fault-done) */
            if (if_kill)                             if_fhold <= 1'b0;
            else if (if_flt_new && !stall_pc_ifid)   if_fhold <= 1'b1;
        end
    end

    /* B9c: satp ASID/PPN are live. A satp write kills every walk in flight (mmu walk_kill, below), so a walk
     * can only fill if satp did not change since its grant; the B9a freeze (asid_q/ppn_q) is no longer needed and
     * would make an orphaned request re-walk under the OLD root after the kill. */
    wire  [8:0]  mmu_asid = csr_satp[30:22];
    wire  [21:0] mmu_ppn  = csr_satp[21:0];

    /* verilator lint_off UNUSEDSIGNAL */
    wire  [31:0] imem_off      = i_pa - MEM_BASE;
    wire  [31:0] imem_off_next = (i_pa + 32'd4) - MEM_BASE;   /* fusion lookahead: only valid inside a page -> FUSION_EN=0 with paging (D3) */
    /* verilator lint_on UNUSEDSIGNAL */

    logic [31:0] pc_d, if_instr_r, if_instr_next_r;
    logic        if_fault_r;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pc_d <= MEM_BASE; if_instr_r <= 32'h00000013; if_instr_next_r <= 32'h00000013; if_fault_r <= 1'b0;
        end else if (flush_id) begin
            pc_d <= MEM_BASE; if_instr_r <= 32'h00000013; if_instr_next_r <= 32'h00000013; if_fault_r <= 1'b0;
        end else if (!stall_pc_ifid) begin
            pc_d <= pc;
            if (if_ok) begin
                if_instr_r      <= imem[imem_off[16:2]];
                if_instr_next_r <= imem[imem_off_next[16:2]];
                if_fault_r      <= 1'b0;
            end else begin
                if_instr_r      <= 32'h00000013;
                if_instr_next_r <= 32'h00000013;
                if_fault_r      <= if_flt_new;
            end
        end
    end

    logic [31:0] id_pc, id_instr, id_instr_next;
    logic        id_lookahead_valid;

    logic        fuse_idiom1, fuse_idiom2, fuse_idiom3, fuse_idiom4, fuse_idiom5;
    logic [4:0]  mem_rd_addr;
    logic        mem_mem_read;

    wire ifid_clear = flush_id || ((fuse_idiom1 || fuse_idiom2 || fuse_idiom3 || fuse_idiom4 || fuse_idiom5) && !stall_pc_ifid);
    logic id_ifault, ex_ifault;   /* B9a: fetch-fault tag follows the bubble IF/ID -> ID/EX */
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)              id_ifault <= 1'b0;
        else if (ifid_clear)     id_ifault <= 1'b0;
        else if (!stall_pc_ifid) id_ifault <= if_fault_r;
    end
    if_id_reg u_if_id (
        .clk(clk), .rst_n(rst_n), .stall(stall_pc_ifid),
        .clear(ifid_clear),
        .pc_in(pc_d), .instr_in(if_instr_r), .instr_next_in(if_instr_next_r),
        .lookahead_valid_in(!flush_id),
        .pc_out(id_pc), .instr_out(id_instr), .instr_next_out(id_instr_next),
        .lookahead_valid_out(id_lookahead_valid)
    );

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) pc <= MEM_BASE;
        else if (pc_redirect || !stall_pc_ifid) pc <= pc_next;
    end

    logic [4:0]  id_rs1_addr, id_rs2_addr, id_rd_addr;
    logic [31:0] id_rs1_data, id_rs2_data, id_imm;
    logic        id_reg_write, id_mem_read, id_mem_write, id_mem_unsigned;
    logic [1:0]  id_mem_width, id_result_src;
    logic [3:0]  id_alu_op;
    logic        id_alu_src_a_pc, id_alu_src_b_imm;
    logic        id_is_muldiv, id_is_branch, id_is_jal, id_is_jalr;
    logic        id_is_fisol_bound, id_is_fisol_off, id_illegal_instr;
    logic [2:0]  id_muldiv_op;
    logic        id_is_csr;
    logic [1:0]  id_csr_op;
    logic [11:0] id_csr_addr;
    logic [3:0]  id_sys_op;

    assign id_rs1_addr = id_instr[19:15];
    assign id_rs2_addr = id_instr[24:20];
    assign id_rd_addr  = id_instr[11:7];

    decoder u_decoder (
        .instr(id_instr), .reg_write(id_reg_write), .mem_read(id_mem_read), .mem_write(id_mem_write),
        .mem_width(id_mem_width), .mem_unsigned(id_mem_unsigned), .alu_op(id_alu_op),
        .alu_src_a_pc(id_alu_src_a_pc), .alu_src_b_imm(id_alu_src_b_imm), .result_src(id_result_src),
        .is_muldiv(id_is_muldiv), .muldiv_op(id_muldiv_op),
        .is_branch(id_is_branch), .is_jal(id_is_jal), .is_jalr(id_is_jalr),
        .is_fisol_bound(id_is_fisol_bound), .is_fisol_off(id_is_fisol_off), .illegal_instr(id_illegal_instr),
        .is_csr(id_is_csr), .csr_op(id_csr_op), .csr_addr(id_csr_addr), .sys_op(id_sys_op)
    );
    imm_gen u_imm_gen (.instr(id_instr), .imm(id_imm));

    wire [6:0] id_opcode      = id_instr[6:0];
    wire [2:0] id_funct3      = id_instr[14:12];
    wire [6:0] id_next_opcode = id_instr_next[6:0];
    wire [2:0] id_next_funct3 = id_instr_next[14:12];
    wire [4:0] id_branch_rs2  = id_instr_next[24:20];
    wire [4:0] id_lui_rd      = id_instr[11:7];
    wire [4:0] id_addi_rd     = id_instr_next[11:7];
    wire [4:0] id_addi_rs1    = id_instr_next[19:15];
    wire [4:0] id_auipc_rd    = id_instr[11:7];

    wire idiom1_pattern_match = id_lookahead_valid
        && (id_opcode == 7'b0110111)
        && (id_next_opcode == 7'b0010011)
        && (id_next_funct3 == 3'b000)
        && (id_lui_rd != 5'd0)
        && (id_addi_rd == id_lui_rd)
        && (id_addi_rs1 == id_lui_rd);

    wire idiom2_pattern_match = id_lookahead_valid
        && (id_opcode == 7'b0010111)
        && (id_next_opcode == 7'b0010011)
        && (id_next_funct3 == 3'b000)
        && (id_auipc_rd != 5'd0)
        && (id_addi_rd == id_auipc_rd)
        && (id_addi_rs1 == id_auipc_rd);

    wire idiom3_pattern_match = id_lookahead_valid
        && (id_opcode == 7'b0010111)
        && (id_next_opcode == 7'b1100111)
        && (id_next_funct3 == 3'b000)
        && (id_auipc_rd != 5'd0)
        && (id_addi_rs1 == id_auipc_rd);

    wire idiom4_pattern_match = id_lookahead_valid
        && (((id_opcode == 7'b0110011) && (id_funct3 == 3'b010 || id_funct3 == 3'b011))
            || ((id_opcode == 7'b0010011) && (id_funct3 == 3'b010 || id_funct3 == 3'b011)))
        && (id_next_opcode == 7'b1100011)
        && (id_next_funct3 == 3'b000 || id_next_funct3 == 3'b001)
        && (id_addi_rs1 == id_rd_addr)
        && (id_branch_rs2 == 5'd0);

    logic [4:0]  ex_rd_addr;
    logic        ex_reg_write;
    logic [4:0]  mem_rd_addr_fwd;
    logic        mem_reg_write_fwd;
    logic [4:0]  wb_rd_addr_fwd;
    logic        wb_reg_write_fwd;

    wire idiom1_hazard_clear = !(ex_reg_write  && ex_rd_addr  == id_lui_rd) &&
                               !(mem_reg_write_fwd && mem_rd_addr_fwd == id_lui_rd) &&
                               !(wb_reg_write_fwd  && wb_rd_addr_fwd  == id_lui_rd);

    wire idiom2_hazard_clear = !(ex_reg_write  && ex_rd_addr  == id_auipc_rd) &&
                               !(mem_reg_write_fwd && mem_rd_addr_fwd == id_auipc_rd) &&
                               !(wb_reg_write_fwd  && wb_rd_addr_fwd  == id_auipc_rd);

    wire idiom3_hazard_clear = !(ex_reg_write  && ex_rd_addr  == id_auipc_rd) &&
                               !(mem_reg_write_fwd && mem_rd_addr_fwd == id_auipc_rd) &&
                               !(wb_reg_write_fwd  && wb_rd_addr_fwd  == id_auipc_rd);

    wire idiom4_hazard_clear = 1'b1;

    logic id_bound_active;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) id_bound_active <= 1'b0;
        else if (!stall_pc_ifid) begin
            if (id_is_fisol_bound) id_bound_active <= 1'b1;
            else if (id_is_fisol_off) id_bound_active <= 1'b0;
        end
    end
    wire [6:0] id_funct7 = id_instr[31:25];
    wire [31:0] id_imm_next = {{20{id_instr_next[31]}}, id_instr_next[31:20]};

    wire idiom5_pattern_match = id_lookahead_valid
        && (((id_opcode == 7'b0110011) && (id_funct3 == 3'b000) && (id_funct7 == 7'b0000000))
            || ((id_opcode == 7'b0010011) && (id_funct3 == 3'b000)))
        && (id_next_opcode == 7'b0000011)
        && (id_next_funct3 == 3'b010)
        && (id_rd_addr != 5'd0)
        && (id_addi_rs1 == id_rd_addr)
        && (id_imm_next == 32'd0);

    wire idiom5_hazard_clear = !(ex_reg_write      && ex_rd_addr      == id_rs1_addr) &&
                               !(mem_reg_write_fwd && mem_rd_addr_fwd == id_rs1_addr) &&
                               !(wb_reg_write_fwd  && wb_rd_addr_fwd  == id_rs1_addr) &&
                               !((id_opcode == 7'b0110011) &&
                                 (   (ex_reg_write      && ex_rd_addr      == id_rs2_addr)
                                  || (mem_reg_write_fwd && mem_rd_addr_fwd == id_rs2_addr)
                                  || (wb_reg_write_fwd  && wb_rd_addr_fwd  == id_rs2_addr)));

    assign fuse_idiom1 = FUSION_EN && idiom1_pattern_match && idiom1_hazard_clear && !id_bound_active;
    assign fuse_idiom2 = FUSION_EN && idiom2_pattern_match && idiom2_hazard_clear && !id_bound_active;
    assign fuse_idiom3 = FUSION_EN && idiom3_pattern_match && idiom3_hazard_clear && !id_bound_active;
    assign fuse_idiom4 = FUSION_EN && idiom4_pattern_match && idiom4_hazard_clear && !id_bound_active;
    assign fuse_idiom5 = FUSION_EN && idiom5_pattern_match && idiom5_hazard_clear && !id_bound_active;

    wire [31:0] fusion_add_result = (id_opcode == 7'b0110011) ? (id_rs1_data + id_rs2_data)
                                                                : (id_rs1_data + id_imm);

    wire [31:0] fusion_imm20 = {id_instr[31:12], 12'b0};
    wire [31:0] fusion_imm12 = {{20{id_instr_next[31]}}, id_instr_next[31:20]};
    wire [31:0] fusion_result_imm = fusion_imm20 + fusion_imm12;
    wire any_fuse_imm = fuse_idiom1 || fuse_idiom2;
    wire [31:0] id_imm_final = any_fuse_imm ? fusion_result_imm : id_imm;

    logic        stall_idex, flush_ex;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)           ex_ifault <= 1'b0;
        else if (flush_ex)    ex_ifault <= 1'b0;
        else if (!stall_idex) ex_ifault <= id_ifault;
    end

    wire fusion_active /*verilator public_flat_rw*/ = (fuse_idiom1 || fuse_idiom2 || fuse_idiom3 || fuse_idiom4 || fuse_idiom5) && !stall_idex && !flush_ex;

    logic        ex_pend2_valid, mem_pend2_valid, wb_pend2_valid;
    logic [4:0]  ex_pend2_addr, mem_pend2_addr, wb_pend2_addr;
    logic [31:0] ex_pend2_data, mem_pend2_data, wb_pend2_data;
    logic        ex_fuse4_valid, ex_fuse4_bne;
    logic [31:0] ex_fuse4_target;
    wire  [31:0] fused_jalr_base = id_pc + fusion_imm20;

    wire [31:0] fusion_branch_imm =
        {{19{id_instr_next[31]}}, id_instr_next[31], id_instr_next[7],
         id_instr_next[30:25], id_instr_next[11:8], 1'b0};
    wire [31:0] fusion_branch_target = (id_pc + 32'd4) + fusion_branch_imm;
    wire fuse4_is_bne = id_next_funct3[0];

    logic        pend2_fire_valid;
    logic        stall_memwb;

    logic        pend2_active;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) pend2_active <= 1'b0;
        else if ((fuse_idiom3 || fuse_idiom5) && !stall_pc_ifid && !flush_ex) pend2_active <= 1'b1;
        else if (pend2_fire_valid) pend2_active <= 1'b0;
    end

    logic [4:0]  pend2_fire_addr;
    logic [31:0] pend2_fire_data;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) pend2_fire_valid <= 1'b0;
        else if (!stall_memwb) begin
            pend2_fire_valid <= wb_pend2_valid;
            pend2_fire_addr  <= wb_pend2_addr;
            pend2_fire_data  <= wb_pend2_data;
        end
    end

    logic [4:0]  wb_rd_addr_for_rf;
    logic        wb_reg_write_for_rf;
    logic [31:0] wb_rd_data_for_rf;

    regfile_pipelined u_regfile (
        .clk(clk), .rs1_addr(id_rs1_addr), .rs2_addr(id_rs2_addr),
        .rs1_data(id_rs1_data), .rs2_data(id_rs2_data),
        .rd_we(wb_reg_write_for_rf), .rd_addr(wb_rd_addr_for_rf), .rd_data(wb_rd_data_for_rf)
    );

    logic [31:0] ex_pc, ex_rs1_data, ex_rs2_data, ex_imm, ex_instr;
    logic [4:0]  ex_rs1_addr, ex_rs2_addr;
    logic        ex_mem_read, ex_mem_write, ex_mem_unsigned;
    logic [1:0]  ex_mem_width, ex_result_src;
    logic [3:0]  ex_alu_op;
    logic        ex_alu_src_a_pc, ex_alu_src_b_imm;
    logic        ex_is_muldiv, ex_is_branch, ex_is_jal, ex_is_jalr;
    logic [2:0]  ex_muldiv_op;
    logic        ex_illegal_instr;
    logic        ex_is_csr;
    logic [3:0]  ex_sys_op;
    logic [1:0]  ex_csr_op;
    logic [11:0] ex_csr_addr;
    logic        ex_is_fisol_bound, ex_is_fisol_off;

    id_ex_reg u_id_ex (
        .clk(clk), .rst_n(rst_n), .stall(stall_idex), .clear(flush_ex),
        .pc_in(fuse_idiom3 ? (id_pc + 32'd4) : id_pc),
        .rs1_data_in(fuse_idiom3 ? fused_jalr_base : id_rs1_data),
        .rs2_data_in(id_rs2_data),
        .imm_in(fuse_idiom3 ? fusion_imm12 : id_imm_final),
        .rs1_addr_in(fuse_idiom3 ? id_auipc_rd : id_rs1_addr), .rs2_addr_in(id_rs2_addr),
        .rd_addr_in((fuse_idiom3 || fuse_idiom5) ? id_addi_rd : id_rd_addr),
        .instr_in(id_instr),
        .reg_write_in(fuse_idiom3 ? 1'b1 : id_reg_write),
        .mem_read_in(fuse_idiom5 ? 1'b1 : id_mem_read), .mem_write_in(id_mem_write),
        .mem_width_in(fuse_idiom5 ? 2'b10 : id_mem_width),
        .result_src_in(fuse_idiom3 ? 2'b10 : fuse_idiom5 ? 2'b01 : id_result_src), .mem_unsigned_in(id_mem_unsigned),
        .alu_op_in(id_alu_op), .alu_src_a_pc_in(id_alu_src_a_pc), .alu_src_b_imm_in(id_alu_src_b_imm),
        .is_muldiv_in(id_is_muldiv), .is_branch_in(id_is_branch), .is_jal_in(id_is_jal),
        .is_jalr_in(fuse_idiom3 ? 1'b1 : id_is_jalr),
        .muldiv_op_in(id_muldiv_op), .illegal_instr_in(id_illegal_instr), .sys_op_in(id_sys_op), .is_csr_in(id_is_csr),
        .csr_op_in(id_csr_op), .csr_addr_in(id_csr_addr),
        .is_fisol_bound_in(id_is_fisol_bound), .is_fisol_off_in(id_is_fisol_off),
        .pend2_valid_in(fuse_idiom3 || fuse_idiom5),
        .pend2_addr_in(fuse_idiom3 ? id_auipc_rd : id_rd_addr),
        .pend2_data_in(fuse_idiom3 ? fused_jalr_base : fusion_add_result),
        .fuse4_valid_in(fuse_idiom4), .fuse4_bne_in(fuse4_is_bne), .fuse4_target_in(fusion_branch_target),

        .pc_out(ex_pc), .rs1_data_out(ex_rs1_data), .rs2_data_out(ex_rs2_data), .imm_out(ex_imm),
        .rs1_addr_out(ex_rs1_addr), .rs2_addr_out(ex_rs2_addr), .rd_addr_out(ex_rd_addr),
        .instr_out(ex_instr),
        .reg_write_out(ex_reg_write), .mem_read_out(ex_mem_read), .mem_write_out(ex_mem_write),
        .mem_width_out(ex_mem_width), .result_src_out(ex_result_src), .mem_unsigned_out(ex_mem_unsigned),
        .alu_op_out(ex_alu_op), .alu_src_a_pc_out(ex_alu_src_a_pc), .alu_src_b_imm_out(ex_alu_src_b_imm),
        .is_muldiv_out(ex_is_muldiv), .is_branch_out(ex_is_branch), .is_jal_out(ex_is_jal), .is_jalr_out(ex_is_jalr),
        .muldiv_op_out(ex_muldiv_op), .illegal_instr_out(ex_illegal_instr), .sys_op_out(ex_sys_op), .is_csr_out(ex_is_csr),
        .csr_op_out(ex_csr_op), .csr_addr_out(ex_csr_addr),
        .is_fisol_bound_out(ex_is_fisol_bound), .is_fisol_off_out(ex_is_fisol_off),
        .pend2_valid_out(ex_pend2_valid), .pend2_addr_out(ex_pend2_addr), .pend2_data_out(ex_pend2_data),
        .fuse4_valid_out(ex_fuse4_valid), .fuse4_bne_out(ex_fuse4_bne), .fuse4_target_out(ex_fuse4_target)
    );

    logic [1:0]  fwd_a_sel, fwd_b_sel;
    logic        muldiv_busy, muldiv_done;
    logic [31:0] muldiv_result_bus;
    logic        stall_exmem;
    logic        muldiv_active;

    hazard_unit u_hazard (
        .ex_rs1_addr(ex_rs1_addr), .ex_rs2_addr(ex_rs2_addr),
        .mem_rd_addr(mem_rd_addr_fwd), .mem_reg_write(mem_reg_write_fwd),
        .wb_rd_addr(wb_rd_addr_fwd), .wb_reg_write(wb_reg_write_fwd),
        .id_rs1_addr(id_rs1_addr), .id_rs2_addr(id_rs2_addr),
        .ex_rd_addr(ex_rd_addr), .ex_mem_read(ex_mem_read),
        .mem_rd_addr_raw(mem_rd_addr), .mem_mem_read(mem_mem_read),
        .pc_redirect(pc_redirect),
        .muldiv_busy(muldiv_active || d_wait),
        .pend2_stall(pend2_active),
        .fwd_a_sel(fwd_a_sel), .fwd_b_sel(fwd_b_sel),
        .stall_pc_ifid(stall_pc_ifid), .stall_idex(stall_idex),
        .stall_exmem(stall_exmem), .stall_memwb(stall_memwb),
        .flush_id(flush_id), .flush_ex(flush_ex)
    );

    logic [31:0] mem_alu_result_fwd, wb_data_fwd;
    logic [31:0] fwd_a_val, fwd_b_val;
    always_comb begin
        unique case (fwd_a_sel)
            2'b01:   fwd_a_val = mem_alu_result_fwd;
            2'b10:   fwd_a_val = wb_data_fwd;
            default: fwd_a_val = ex_rs1_data;
        endcase
        unique case (fwd_b_sel)
            2'b01:   fwd_b_val = mem_alu_result_fwd;
            2'b10:   fwd_b_val = wb_data_fwd;
            default: fwd_b_val = ex_rs2_data;
        endcase
    end

    logic [31:0] alu_a, alu_b, alu_result;
    assign alu_a = ex_alu_src_a_pc ? ex_pc : fwd_a_val;
    assign alu_b = ex_alu_src_b_imm ? ex_imm : fwd_b_val;
    alu u_alu (.a(alu_a), .b(alu_b), .alu_op(ex_alu_op), .result(alu_result));

    wire fuse4_branch_taken = ex_fuse4_bne ? (alu_result != 32'b0) : (alu_result == 32'b0);

    logic muldiv_start;
    /* verilator lint_off UNUSEDSIGNAL */
    logic        wb_is_fisol_bound, wb_is_fisol_off;
    /* verilator lint_on UNUSEDSIGNAL */

    assign muldiv_start = ex_is_muldiv && !muldiv_busy && !muldiv_done && !d_wait && !mem_flt_now;

    wire muldiv_op_en = muldiv_active;

    wire br_cmp_op_en = BR_CMP_EN && ex_is_branch;
    wire isol_active /*verilator public_flat_rw*/ = ISOL_EN && !muldiv_op_en && !br_cmp_op_en;

    logic [31:0] muldiv_a_gated, muldiv_b_gated;
    isol_gate u_isol_gate_a (.clk(clk), .en(!ISOL_EN || muldiv_op_en), .d(fwd_a_val), .q(muldiv_a_gated));
    isol_gate u_isol_gate_b (.clk(clk), .en(!ISOL_EN || muldiv_op_en), .d(fwd_b_val), .q(muldiv_b_gated));

    muldiv_iter u_muldiv (
        .clk(clk), .rst_n(rst_n), .start(muldiv_start), .op_en(muldiv_op_en),
        .a(muldiv_a_gated), .b(muldiv_b_gated), .op(ex_muldiv_op),
        .busy(muldiv_busy), .done(muldiv_done), .result(muldiv_result_bus)
    );

    assign muldiv_active = muldiv_busy || muldiv_start;

    logic branch_taken;
    always_comb begin
        unique case (ex_instr[14:12])
            3'b000:  branch_taken = (fwd_a_val == fwd_b_val);
            3'b001:  branch_taken = (fwd_a_val != fwd_b_val);
            3'b100:  branch_taken = ($signed(fwd_a_val) <  $signed(fwd_b_val));
            3'b101:  branch_taken = ($signed(fwd_a_val) >= $signed(fwd_b_val));
            3'b110:  branch_taken = (fwd_a_val <  fwd_b_val);
            3'b111:  branch_taken = (fwd_a_val >= fwd_b_val);
            default: branch_taken = 1'b0;
        endcase
    end

    logic        trap_taken;
    /* B8a: CSR access check (priv/read-only) and 'does this CSR op write' (csrrs/csrrc rs1=x0 does not) */
    logic        csr_illegal, ex_csr_wr, ex_csr_bad;
    /* verilator lint_off UNUSEDSIGNAL */
    logic [31:0] csr_mstatus, csr_sscratch, csr_scause, csr_stval;
    /* verilator lint_on UNUSEDSIGNAL */
    logic [31:0] csr_medeleg, csr_stvec, csr_sepc;
    assign ex_csr_wr  = (ex_csr_op == 2'b01) || (ex_rs1_addr != 5'd0);
    assign ex_csr_bad = ex_is_csr && csr_illegal;

    /* B8b: exceptions and xRET are decided for the instruction in EX. */
    logic        trap_to_s, mret_ok, sret_ok, sfence_ok;
    logic [31:0] trap_cause, trap_tval;
    logic [31:0] mepc, mcause, mtval, mtvec;
    trap_unit u_trap (
        .illegal_instr(ex_illegal_instr | ex_csr_bad), .sys_op(ex_sys_op), .priv(csr_priv),
        .medeleg(csr_medeleg), .faulting_instr(ex_instr),
        .ifault(ex_ifault), .ifault_va(ex_pc),
        .trap_taken(trap_taken), .trap_to_s(trap_to_s), .trap_cause(trap_cause), .trap_tval(trap_tval),
        .mret_ok(mret_ok), .sret_ok(sret_ok), .sfence_ok(sfence_ok)
    );
    /* synchronous exceptions always use the tvec base (vectored mode is interrupts only) */
    wire [31:0] trap_target = (trap_to_s ? csr_stvec : mtvec) & ~32'h3;
    /* B9b: a MEM-stage data page fault (cause 13/15) has priority over everything in EX */
    logic [3:0]  d_cause;
    wire         memf_to_s  = (csr_priv != 2'b11) && csr_medeleg[{1'b0, d_cause}];
    wire [31:0]  memf_target = (memf_to_s ? csr_stvec : mtvec) & ~32'h3;
    wire         ex_trap_go  = trap_taken && !stall_exmem && !mem_flt_now;


    logic [31:0] csr_rdata_ex;
    logic [31:0] csr_wdata_ex;
    /* B8b (D6): software CSR writes commit at the end of EX. Trap entry and xRET
     * also happen in EX, so every older CSR write is already architectural. */
    wire ex_csr_we = ex_is_csr && ex_csr_wr && !ex_csr_bad && !stall_exmem && !mem_flt_now;
    csr_file u_csr_file (
        .clk(clk), .rst_n(rst_n),
        .csr_raddr(ex_csr_addr), .csr_rdata(csr_rdata_ex),
        .csr_we(ex_csr_we), .csr_waddr(ex_csr_addr), .csr_wdata(csr_wdata_ex),
        .csr_is_write(ex_csr_wr), .csr_illegal(csr_illegal),
        .trap_valid(mem_flt_now || ex_trap_go), .trap_to_s(mem_flt_now ? memf_to_s : trap_to_s),
        .trap_epc(mem_flt_now ? (mem_pc_plus4 - 32'd4) : ex_pc),
        .trap_cause(mem_flt_now ? {28'b0, d_cause} : trap_cause), .trap_tval(mem_flt_now ? mem_alu_result : trap_tval),
        .mret_valid(mret_ok && !stall_exmem && !mem_flt_now), .sret_valid(sret_ok && !stall_exmem && !mem_flt_now),
        .muldiv_active(muldiv_start), .isol_active(isol_active),
        .fusion_active(fusion_active),
        .priv(csr_priv), .mepc(mepc), .mcause(mcause), .mtval(mtval), .mtvec(mtvec),
        .mstatus(csr_mstatus), .medeleg(csr_medeleg), .stvec(csr_stvec),
        .sscratch(csr_sscratch), .sepc(csr_sepc), .scause(csr_scause), .stval(csr_stval), .satp(csr_satp)
    );

    assign mmu_sfence_valid  = sfence_ok && !stall_exmem && !mem_flt_now;
    assign mmu_sfence_rs1_x0 = (ex_rs1_addr == 5'd0);
    assign mmu_sfence_rs2_x0 = (ex_rs2_addr == 5'd0);
    assign mmu_sfence_vaddr  = fwd_a_val;
    assign mmu_sfence_asid   = fwd_b_val[8:0];

    logic        mem_is_csr_out;
    logic [11:0] mem_csr_addr_out;
    logic [31:0] mem_muldiv_result;
    logic        wb_is_csr;
    logic [11:0] wb_csr_addr_out;
    logic [31:0] wb_muldiv_result;

    always_comb begin
        unique case (ex_csr_op)
            2'b01:   csr_wdata_ex = fwd_a_val;
            2'b10:   csr_wdata_ex = csr_rdata_ex | fwd_a_val;
            2'b11:   csr_wdata_ex = csr_rdata_ex & ~fwd_a_val;
            default: csr_wdata_ex = 32'b0;
        endcase
    end

    logic [31:0] redirect_target;
    /* B9a: a satp write or sfence.vma changes how younger fetches translate -> refetch the
     * next instruction (D7). ex_csr_we / mmu_sfence_valid already exclude stalled cycles. */
    wire ex_satp_wr    = ex_csr_we && (ex_csr_addr == 12'h180);
    wire ex_flush_next = ex_satp_wr || mmu_sfence_valid;
    wire ex_redirect = (ex_is_branch && branch_taken) || (ex_fuse4_valid && fuse4_branch_taken) || ex_is_jal || ex_is_jalr || trap_taken || mret_ok || sret_ok || ex_flush_next;
    /* B9b: while MEM waits for a walk the EX instruction is held, so it must not redirect (or be flushed) yet */
    assign pc_redirect = mem_flt_now || (ex_redirect && !d_wait);
    always_comb begin
        if (mem_flt_now)         redirect_target = memf_target;
        else if (trap_taken)     redirect_target = trap_target;
        else if (mret_ok)        redirect_target = mepc;
        else if (sret_ok)        redirect_target = csr_sepc;
        else if (ex_flush_next)  redirect_target = ex_pc + 32'd4;
        else if (ex_is_jalr)     redirect_target = (fwd_a_val + ex_imm) & ~32'd1;
        else if (ex_fuse4_valid) redirect_target = ex_fuse4_target;
        else                     redirect_target = ex_pc + ex_imm;
    end
    assign pc_next = pc_redirect ? redirect_target : ((stall_pc_ifid || if_bubble) ? pc : pc + 32'd4);

    assign dbg_trap_taken = mem_flt_now || (trap_taken && !d_wait);
    assign dbg_mepc   = mepc;
    assign dbg_mcause = mcause;
    assign dbg_mtval  = mtval;

    logic [31:0] mem_rs2_data, mem_imm_out, mem_instr;
    logic        mem_reg_write, mem_mem_write, mem_mem_unsigned, mem_is_muldiv;
    logic [1:0]  mem_mem_width, mem_result_src;
    logic        mem_is_fisol_bound, mem_is_fisol_off;

    logic [31:0] ex_alu_result_final, ex_muldiv_result_final;
    assign ex_alu_result_final    = ex_is_csr ? csr_rdata_ex : alu_result;
    assign ex_muldiv_result_final = ex_is_csr ? csr_wdata_ex : muldiv_result_bus;

    ex_mem_reg u_ex_mem (
        .clk(clk), .rst_n(rst_n), .stall(stall_exmem), .clear(1'b0),
        .alu_result_in(ex_alu_result_final), .muldiv_result_in(ex_muldiv_result_final),
        .rs2_data_in(fwd_b_val), .pc_plus4_in(ex_pc + 32'd4), .imm_in(ex_imm),
        .rd_addr_in(ex_rd_addr), .instr_in(ex_instr),
        .reg_write_in(ex_reg_write && !trap_taken && !mem_flt_now), .mem_read_in(ex_mem_read && !trap_taken && !mem_flt_now), .mem_write_in(ex_mem_write && !trap_taken && !mem_flt_now),
        .mem_width_in(ex_mem_width), .result_src_in(ex_result_src),
        .mem_unsigned_in(ex_mem_unsigned), .is_muldiv_in(ex_is_muldiv),
        .is_csr_in(ex_is_csr && ex_csr_wr && !ex_csr_bad && !mem_flt_now), .csr_addr_in(ex_csr_addr),
        .is_fisol_bound_in(ex_is_fisol_bound), .is_fisol_off_in(ex_is_fisol_off),
        .pend2_valid_in(ex_pend2_valid), .pend2_addr_in(ex_pend2_addr), .pend2_data_in(ex_pend2_data),

        .alu_result_out(mem_alu_result), .muldiv_result_out(mem_muldiv_result),
        .rs2_data_out(mem_rs2_data), .pc_plus4_out(mem_pc_plus4), .imm_out(mem_imm_out),
        .rd_addr_out(mem_rd_addr), .instr_out(mem_instr),
        .reg_write_out(mem_reg_write), .mem_read_out(mem_mem_read), .mem_write_out(mem_mem_write),
        .mem_width_out(mem_mem_width), .result_src_out(mem_result_src),
        .mem_unsigned_out(mem_mem_unsigned), .is_muldiv_out(mem_is_muldiv),
        .is_csr_out(mem_is_csr_out), .csr_addr_out(mem_csr_addr_out),
        .is_fisol_bound_out(mem_is_fisol_bound), .is_fisol_off_out(mem_is_fisol_off),
        .pend2_valid_out(mem_pend2_valid), .pend2_addr_out(mem_pend2_addr), .pend2_data_out(mem_pend2_data)
    );
    assign mem_rd_addr_fwd = mem_rd_addr;
    assign mem_reg_write_fwd = mem_reg_write;
    always_comb begin
        unique case (mem_result_src)
            2'b00:   mem_alu_result_fwd = mem_is_muldiv ? mem_muldiv_result : mem_alu_result;
            2'b01:   mem_alu_result_fwd = 32'hDEADBEEF;
            2'b10:   mem_alu_result_fwd = mem_pc_plus4;
            2'b11:   mem_alu_result_fwd = mem_imm_out;
            default: mem_alu_result_fwd = 32'hDEADBEEF;
        endcase
    end

    /* ================= B9b: data-side translation (D1: lookup in MEM from the registered address) =================
     * hit   -> d_pa is used this cycle, no stall
     * miss  -> d_wait: the WHOLE pipe freezes (same path as muldiv_busy) until the walker answers; the EX
     *          instruction is held (no redirect/CSR/sfence/muldiv-start while d_wait)
     * fault -> mem_flt_now: cause 13/15, tval = VA, epc = the MEM instruction; no store, no load writeback;
     *          every EX action is suppressed that cycle and the redirect goes to the trap vector.
     * The pipe is frozen while a walk is outstanding, so the MEM request is stable (B7 contract) without
     * an orphan state. satp/priv/mstatus cannot change under a walk: CSR writes commit in EX and EX is held. */
    wire        d_mem_op   = mem_mem_read || mem_mem_write;
    wire [1:0]  d_eff_priv = csr_mstatus[17] ? csr_mstatus[12:11] : csr_priv;   /* MPRV ? MPP : priv */
    wire        d_xl_en    = csr_satp[31] && (d_eff_priv != 2'b11);
    wire        d_eff_s_w  = (d_eff_priv == 2'b01);
    logic        d_done, d_fault;
    logic [31:0] d_pa;
    assign d_wait       = d_mem_op && d_xl_en && !d_done;
    assign mem_flt_now  = d_mem_op && d_xl_en && d_done && d_fault && !muldiv_busy;
    wire  [31:0] mem_pa = d_xl_en ? d_pa : mem_alu_result;

    /* verilator lint_off UNUSEDSIGNAL */
    logic [31:0] mem_rdata_raw;
    /* verilator lint_on UNUSEDSIGNAL */
    logic [31:0] mem_rdata_raw_d;
    localparam logic [31:0] UART_TXDATA_ADDR = 32'h8000_0000;
    /* verilator lint_off UNUSEDSIGNAL */
    wire  [31:0] dmem_off = mem_pa - MEM_BASE;
    /* verilator lint_on UNUSEDSIGNAL */
    wire  is_uart_txdata = (mem_pa == UART_TXDATA_ADDR);
    logic [1:0] dmem_byte_sel_d;
    always_ff @(posedge clk) begin
        if (!stall_memwb) begin
            mem_rdata_raw_d <= dmem[dmem_off[16:2]];
            dmem_byte_sel_d <= dmem_off[1:0];
        end
    end
    assign mem_rdata_raw = mem_rdata_raw_d >> (8*dmem_byte_sel_d);


    logic [31:0] mem_wdata_trunc;
    always_comb begin
        unique case (mem_mem_width)
            2'b00:   mem_wdata_trunc = {24'b0, mem_rs2_data[7:0]};
            2'b01:   mem_wdata_trunc = {16'b0, mem_rs2_data[15:0]};
            default: mem_wdata_trunc = mem_rs2_data;
        endcase
    end

    logic [3:0]  dmem_byte_we;
    logic [31:0] dmem_wdata_shifted;
    always_comb begin
        dmem_byte_we = 4'b0000;
        dmem_wdata_shifted = 32'b0;
        if (mem_mem_write && !is_uart_txdata && !mem_flt_now) begin
            unique case (mem_mem_width)
                2'b00: begin
                    dmem_byte_we = 4'b0001 << dmem_off[1:0];
                    dmem_wdata_shifted = {24'b0, mem_rs2_data[7:0]} << (8*dmem_off[1:0]);
                end
                2'b01: begin
                    dmem_byte_we = 4'b0011 << dmem_off[1:0];
                    dmem_wdata_shifted = {16'b0, mem_rs2_data[15:0]} << (8*dmem_off[1:0]);
                end
                default: begin
                    dmem_byte_we = 4'b1111;
                    dmem_wdata_shifted = mem_rs2_data;
                end
            endcase
        end
    end
    always_ff @(posedge clk) begin
        if (!stall_exmem) begin
            if (dmem_byte_we[0]) dmem[dmem_off[16:2]][7:0]   <= dmem_wdata_shifted[7:0];
            if (dmem_byte_we[1]) dmem[dmem_off[16:2]][15:8]  <= dmem_wdata_shifted[15:8];
            if (dmem_byte_we[2]) dmem[dmem_off[16:2]][23:16] <= dmem_wdata_shifted[23:16];
            if (dmem_byte_we[3]) dmem[dmem_off[16:2]][31:24] <= dmem_wdata_shifted[31:24];
        end
    end

    assign dbg_mem_pc     = mem_pc_plus4 - 32'd4;
    assign dbg_mem_instr  = mem_instr;
    assign dbg_mem_we     = mem_mem_write && !stall_exmem && !mem_flt_now;
    assign dbg_mem_addr   = mem_alu_result;
    assign dbg_mem_wdata  = mem_wdata_trunc;
    assign dbg_mem_width  = mem_mem_width;

    logic [31:0] wb_mem_rdata;
    logic [31:0] wb_alu_result, wb_pc_plus4, wb_imm_out, wb_instr;
    logic [4:0]  wb_rd_addr;
    logic        wb_reg_write;
    logic [1:0]  wb_result_src;
    logic        wb_is_muldiv;

    logic [1:0] wb_mem_width;
    logic       wb_mem_unsigned;
    mem_wb_reg u_mem_wb (
        .clk(clk), .rst_n(rst_n), .stall(stall_memwb), .clear(1'b0),
        .alu_result_in(mem_alu_result), .muldiv_result_in(mem_muldiv_result),
        .pc_plus4_in(mem_pc_plus4), .imm_in(mem_imm_out), .rd_addr_in(mem_rd_addr), .instr_in(mem_instr),
        .reg_write_in(mem_reg_write && !mem_flt_now), .result_src_in(mem_result_src), .is_muldiv_in(mem_is_muldiv),
        .is_csr_in(mem_is_csr_out), .csr_addr_in(mem_csr_addr_out),
        .is_fisol_bound_in(mem_is_fisol_bound), .is_fisol_off_in(mem_is_fisol_off),
        .mem_width_in(mem_mem_width), .mem_unsigned_in(mem_mem_unsigned),
        .pend2_valid_in(mem_pend2_valid), .pend2_addr_in(mem_pend2_addr), .pend2_data_in(mem_pend2_data),

        .alu_result_out(wb_alu_result), .muldiv_result_out(wb_muldiv_result),
        .pc_plus4_out(wb_pc_plus4), .imm_out(wb_imm_out), .rd_addr_out(wb_rd_addr), .instr_out(wb_instr),
        .reg_write_out(wb_reg_write), .result_src_out(wb_result_src), .is_muldiv_out(wb_is_muldiv),
        .is_csr_out(wb_is_csr), .csr_addr_out(wb_csr_addr_out),
        .is_fisol_bound_out(wb_is_fisol_bound), .is_fisol_off_out(wb_is_fisol_off),
        .mem_width_out(wb_mem_width), .mem_unsigned_out(wb_mem_unsigned),
        .pend2_valid_out(wb_pend2_valid), .pend2_addr_out(wb_pend2_addr), .pend2_data_out(wb_pend2_data)
    );
    always_comb begin
        unique case (wb_mem_width)
            2'b00:   wb_mem_rdata = wb_mem_unsigned ? {24'b0, mem_rdata_raw[7:0]}
                                                     : {{24{mem_rdata_raw[7]}}, mem_rdata_raw[7:0]};
            2'b01:   wb_mem_rdata = wb_mem_unsigned ? {16'b0, mem_rdata_raw[15:0]}
                                                     : {{16{mem_rdata_raw[15]}}, mem_rdata_raw[15:0]};
            default: wb_mem_rdata = mem_rdata_raw_d;
        endcase
    end
    assign wb_rd_addr_fwd = wb_rd_addr;
    assign wb_reg_write_fwd = wb_reg_write;

    logic [31:0] wb_rd_data;
    always_comb begin
        unique case (wb_result_src)
            2'b00:   wb_rd_data = wb_is_muldiv ? wb_muldiv_result : wb_alu_result;
            2'b01:   wb_rd_data = wb_mem_rdata;
            2'b10:   wb_rd_data = wb_pc_plus4;
            2'b11:   wb_rd_data = wb_imm_out;
            default: wb_rd_data = 32'hDEADBEEF;
        endcase
    end
    assign wb_data_fwd = wb_rd_data;
    assign wb_rd_addr_for_rf   = pend2_fire_valid ? pend2_fire_addr : wb_rd_addr;
    assign wb_reg_write_for_rf = pend2_fire_valid ? 1'b1 : (wb_reg_write && !stall_memwb);
    assign wb_rd_data_for_rf   = pend2_fire_valid ? pend2_fire_data : wb_rd_data;

    assign dbg_wb_pc        = wb_pc_plus4 - 32'd4;
    assign dbg_wb_instr     = wb_instr;
    assign dbg_wb_reg_we    = wb_reg_write && (wb_rd_addr != 5'd0) && !stall_memwb;
    assign dbg_wb_reg_addr  = wb_rd_addr;
    assign dbg_wb_reg_wdata = wb_rd_data;

    assign dbg_pend2_fire = pend2_fire_valid;
    assign dbg_pend2_addr = pend2_fire_addr;
    assign dbg_pend2_data = pend2_fire_data;

    /* ================= B9a: MMU instance, walker memory port, counters ================= */
    logic        mmu_mem_rd, mmu_mem_rvalid;
    logic [31:0] mmu_mem_addr, mmu_mem_rdata;
    /* verilator lint_off UNUSEDSIGNAL */
    /* verilator lint_on UNUSEDSIGNAL */

    sv32_mmu_top #(.I_ENTRIES(4), .D_ENTRIES(4), .ARB_MODE(0)) u_mmu (
        .clk(clk), .rst_n(rst_n),
        .satp_ppn(mmu_ppn), .satp_asid(mmu_asid),
        .i_req_valid(i_req_valid), .i_xlate_en(i_xlate_en), .i_va(i_va), .i_eff_s(i_eff_s),
        .i_done(i_done), .i_pa(i_pa), .i_fault(i_fault), .i_cause(i_cause),
        /* B9b: data side, MEM stage */
        .d_req_valid(d_mem_op), .d_xlate_en(d_xl_en), .d_va(mem_alu_result), .d_store(mem_mem_write), .d_eff_s(d_eff_s_w),
        .d_sum(csr_mstatus[18]), .d_mxr(csr_mstatus[19]),
        .d_done(d_done), .d_pa(d_pa), .d_fault(d_fault), .d_cause(d_cause),
        .walk_kill(ex_satp_wr), .dbg_stale_drop_cnt, .dbg_stale_fill_cnt,
        .sf_v(mmu_sfence_valid), .sf_va_v(!mmu_sfence_rs1_x0), .sf_va(mmu_sfence_vaddr),
        .sf_asid_v(!mmu_sfence_rs2_x0), .sf_asid(mmu_sfence_asid),
        .mem_rd(mmu_mem_rd), .mem_addr(mmu_mem_addr), .mem_rvalid(mmu_mem_rvalid), .mem_rdata(mmu_mem_rdata)
    );

    /* Walker memory port: a third read port on dmem (page tables live in dmem, like data).
     * Response: rvalid one cycle after mem_rd (PTW needs >= 1). Arbitration against MEM:
     * the walker never stalls MEM and MEM never stalls the walker; instead, if MEM commits a
     * store to the SAME word in the cycle of the walker read, the stored bytes are merged
     * into the word the walker sees, so the walker observes the memory state after that
     * store (same write-enable condition as the dmem write above). */
    wire  [31:0] w_off = mmu_mem_addr - MEM_BASE;
    logic [31:0] w_word;
    always_comb begin
        w_word = dmem[w_off[16:2]];
        if (!stall_exmem && (dmem_off[16:2] == w_off[16:2])) begin
            if (dmem_byte_we[0]) w_word[7:0]   = dmem_wdata_shifted[7:0];
            if (dmem_byte_we[1]) w_word[15:8]  = dmem_wdata_shifted[15:8];
            if (dmem_byte_we[2]) w_word[23:16] = dmem_wdata_shifted[23:16];
            if (dmem_byte_we[3]) w_word[31:24] = dmem_wdata_shifted[31:24];
        end
    end
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) mmu_mem_rvalid <= 1'b0;
        else        mmu_mem_rvalid <= mmu_mem_rd;
    end
    always_ff @(posedge clk) mmu_mem_rdata <= w_word;

    /* debug counters */
    logic if_wait_q, d_wait_q;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            dbg_itlb_hit_cnt <= 32'b0; dbg_itlb_miss_cnt <= 32'b0; dbg_ptw_rd_cnt <= 32'b0; if_wait_q <= 1'b0;
            dbg_dtlb_hit_cnt <= 32'b0; dbg_dtlb_miss_cnt <= 32'b0; d_wait_q <= 1'b0;
        end else begin
            if_wait_q <= if_wait;
            d_wait_q  <= d_wait;
            if (d_mem_op && d_xl_en && d_done && !d_fault && !d_wait_q && !stall_exmem) dbg_dtlb_hit_cnt <= dbg_dtlb_hit_cnt + 32'd1;
            if (d_wait && !d_wait_q)                    dbg_dtlb_miss_cnt <= dbg_dtlb_miss_cnt + 32'd1;
            if (if_ok && fetch_xlate && !stall_pc_ifid) dbg_itlb_hit_cnt  <= dbg_itlb_hit_cnt  + 32'd1;
            if (if_wait && !if_wait_q)                  dbg_itlb_miss_cnt <= dbg_itlb_miss_cnt + 32'd1;
            if (mmu_mem_rd)                             dbg_ptw_rd_cnt    <= dbg_ptw_rd_cnt    + 32'd1;
        end
    end

`ifdef B9A_TAP
    /* windowed per-cycle tap, default OFF. Build with -DB9A_TAP; run with +tap_lo=<cycle> +tap_hi=<cycle>.
     * Output goes to stderr (redirect to /dev/null unless debugging). */
    integer tap_cyc, tap_lo, tap_hi;
    initial begin
        tap_cyc = 0; tap_lo = 0; tap_hi = 0;
        if (!$value$plusargs("tap_lo=%d", tap_lo)) tap_lo = 0;
        if (!$value$plusargs("tap_hi=%d", tap_hi)) tap_hi = 0;
    end
    always @(posedge clk) begin
        tap_cyc <= tap_cyc + 1;
        if (tap_cyc >= tap_lo && tap_cyc < tap_hi)
            $fwrite(32'h80000002, "TAP cyc=%0d pc=%08x va=%08x xl=%b done=%b flt=%b wait=%b orph=%b drop=%b fhold=%b rd=%b stall=%b kill=%b\n",
                    tap_cyc, pc, i_va, i_xlate_en, i_done, i_fault, if_wait, if_orphan, if_drop, if_fhold, mmu_mem_rd, stall_pc_ifid, if_kill);
        if (tap_cyc >= tap_lo && tap_cyc < tap_hi)
            $fwrite(32'h80000002, "DTAP cyc=%0d mpc=%08x va=%08x xl=%b op=%b done=%b flt=%b wait=%b fltnow=%b rd=%b stall_exmem=%b redir=%b\n",
                    tap_cyc, mem_pc_plus4 - 32'd4, mem_alu_result, d_xl_en, d_mem_op, d_done, d_fault, d_wait, mem_flt_now, mmu_mem_rd, stall_exmem, pc_redirect);
    end
`endif
endmodule
