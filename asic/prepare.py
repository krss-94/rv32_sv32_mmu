"""Generate the ASIC memory-boundary variant from the immutable B11c snapshot."""
from pathlib import Path

root = Path(__file__).resolve().parent
source = root / 'rtl/core/core_top_pipelined.sv'
rtl = source.read_text()


def replace(old, new):
    global rtl
    if rtl.count(old) != 1:
        raise ValueError(f'Expected one B11c source anchor: {old}')
    rtl = rtl.replace(old, new)


replace('module core_top_pipelined #(', 'module rv32_sv32_asic #(')
replace('    input  logic rst_n,', '''    input  logic rst_n,

    output logic [14:0] imem_word_addr, imem_next_word_addr,
    input  logic [31:0] imem_word_rdata, imem_next_word_rdata,
    output logic [14:0] dmem_word_addr, ptw_word_addr,
    input  logic [31:0] dmem_word_rdata, ptw_word_rdata,
    output logic [3:0] dmem_write_bytes,
    output logic [31:0] dmem_write_data,''')
start = rtl.index('    localparam int MEM_WORDS')
end = rtl.index('    logic [31:0] pc, pc_next;', start)
rtl = rtl[:start] + rtl[end:]
replace("    parameter MEM_BYTES = 32'h0002_0000,\n", '')
replace('    logic [31:0] pc_d, if_instr_r, if_instr_next_r;', '''    assign imem_word_addr = imem_off[16:2];
    assign imem_next_word_addr = imem_off_next[16:2];

    logic [31:0] pc_d, if_instr_r, if_instr_next_r;''')
replace('imem[imem_off[16:2]]', 'imem_word_rdata')
replace('imem[imem_off_next[16:2]]', 'imem_next_word_rdata')
replace('    logic [1:0] dmem_byte_sel_d;', '''    assign dmem_word_addr = dmem_off[16:2];
    logic [1:0] dmem_byte_sel_d;''')
replace('mem_rdata_raw_d <= dmem[dmem_off[16:2]];', 'mem_rdata_raw_d <= dmem_word_rdata;')
start = rtl.index('    always_ff @(posedge clk) begin\n        if (!stall_exmem) begin\n            if (dmem_byte_we[0])')
end = rtl.index('    assign dbg_mem_pc', start)
rtl = rtl[:start] + '''    assign dmem_write_bytes = stall_exmem ? 4'b0 : dmem_byte_we;
    assign dmem_write_data = dmem_wdata_shifted;

''' + rtl[end:]
replace('    logic [31:0] w_word;', '''    assign ptw_word_addr = w_off[16:2];
    logic [31:0] w_word;''')
replace('w_word = dmem[w_off[16:2]];', 'w_word = ptw_word_rdata;')
target = root / 'rtl/rv32_sv32_asic.sv'
if not target.exists() or target.read_text() != rtl:
    target.write_text(rtl)
