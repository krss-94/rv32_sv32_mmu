/* Exception classifier and delegation decision (B8b). Purely combinational,
 * evaluated in EX for the instruction currently there. It decides WHETHER a
 * synchronous exception or an xRET happens and WHERE it goes; csr_file.sv
 * (sole writer of mstatus/priv/xepc/xcause/xtval) does the state update.
 *
 *   illegal_instr : decode-illegal OR CSR access check failed (computed by core)
 *   sys_op        : decoder's exact-match SYSTEM funct3=000 ops
 *                   [0]=ecall [1]=mret [2]=sret [3]=sfence.vma
 *   Privilege misuse (mret below M, sret/sfence.vma in U) is added to illegal here.
 *   Delegation: to S iff priv != M and medeleg[cause] (priv spec 3.1.8).
 *   Causes: illegal=2, ecall from U/S/M = 8/9/11 (= 8 + priv), B9a: fetch page fault=12 (tval = fetch VA).
 *   tval: faulting instruction bits for illegal, 0 for ecall (matches Spike).
 */
module trap_unit (
    input  logic        illegal_instr,
    input  logic [3:0]  sys_op,
    input  logic [1:0]  priv,
    input  logic [31:0] medeleg,
    input  logic [31:0] faulting_instr,
    input  logic        ifault,       /* B9a: instruction in EX is a fetch-fault bubble */
    input  logic [31:0] ifault_va,    /* its fetch VA (= ex_pc) */

    output logic        trap_taken,
    output logic        trap_to_s,
    output logic [31:0] trap_cause,
    output logic [31:0] trap_tval,
    output logic        mret_ok,
    output logic        sret_ok,
    output logic        sfence_ok
);
    wire is_m = (priv == 2'b11);
    wire is_u = (priv == 2'b00);

    wire mret_bad   = sys_op[1] && !is_m;
    wire sret_bad   = sys_op[2] && is_u;
    wire sfence_bad = sys_op[3] && is_u;
    wire illegal_any = illegal_instr || mret_bad || sret_bad || sfence_bad;
    wire ecall       = sys_op[0] && !illegal_any && !ifault;

    /* fetch page fault (cause 12) has the highest priority: the instruction was never fetched */
    assign trap_taken = ifault || illegal_any || ecall;
    assign trap_cause = ifault ? 32'd12 : illegal_any ? 32'd2 : (32'd8 + {30'b0, priv});
    assign trap_tval  = ifault ? ifault_va : illegal_any ? faulting_instr : 32'b0;
    assign trap_to_s  = !is_m && medeleg[trap_cause[4:0]];

    assign mret_ok   = sys_op[1] && is_m;
    assign sret_ok   = sys_op[2] && !is_u;
    assign sfence_ok = sys_op[3] && !is_u;
endmodule
