"""Generate a cycle-by-cycle comparison bench for the original and ASIC RTL."""
from pathlib import Path
import re
import struct
import sys

binary = Path(sys.argv[1]).read_bytes()
binary += bytes(-len(binary) % 4)
if len(binary) > 131072:
    raise ValueError('Program exceeds the default 128 KiB memory window')
Path('imem_init.hex').write_text(''.join(f'{word:08x}\n' for (word,) in struct.iter_unpack('<I', binary)))
header = Path('../../rtl/core/core_top_pipelined.sv').read_text().split('\n);', 1)[0]
ports = re.findall(r'\boutput logic\s+(\[\d+:\d+\])?\s*(\w+)', header)
assert len(ports) == 30, len(ports)
import os
_f = os.environ.get('FUSION', '0')
assert _f in ('0', '1'), _f
params = f'#(.FUSION_EN({_f}), .ISOL_EN({_f}), .BR_CMP_EN(0))'
text = ['''module compare;
    bit clk = 0;
    bit rst_n = 0;
    always #5 clk = ~clk;
    wire [14:0] ia, inext, da, wa;
    wire [3:0] bytes_we;
    wire [31:0] write_data;
    logic [31:0] imem [0:32767], dmem [0:32767];
    initial begin
        $readmemh("imem_init.hex", imem);
        $readmemh("imem_init.hex", dmem);
    end
    always @(posedge clk)
        for (int lane = 0; lane < 4; lane++)
            if (bytes_we[lane]) dmem[da][8*lane+:8] <= write_data[8*lane+:8];
''']
for width, port in ports:
    text.append(f'    wire {width} ref_{port}, dut_{port};')
for module, instance, prefix, memory in [
    ('core_top_pipelined', 'reference_core', 'ref', []),
    ('rv32_sv32_asic', 'asic_core', 'dut', [
        '.imem_word_addr(ia)', '.imem_next_word_addr(inext)', '.dmem_word_addr(da)', '.ptw_word_addr(wa)',
        '.imem_word_rdata(imem[ia])', '.imem_next_word_rdata(imem[inext])',
        '.dmem_word_rdata(dmem[da])', '.ptw_word_rdata(dmem[wa])',
        '.dmem_write_bytes(bytes_we)', '.dmem_write_data(write_data)',
    ]),
]:
    connections = ['.clk', '.rst_n', *memory, *(f'.{p}({prefix}_{p})' for _, p in ports)]
    text.append(f'    {module} {params} {instance}(\n        ' + ',\n        '.join(connections) + '\n    );')
text.append('''    initial begin
        repeat (4) @(negedge clk);
        rst_n = 1;
        for (int cycle = 0; cycle < 2000000; cycle++) begin
            @(posedge clk);
            if (dut_dbg_mem_we && dut_dbg_mem_addr == 32'h80000000)
                $write("%c", dut_dbg_mem_wdata[7:0]);
            #1;
''')
for _, port in ports:
    text.append(f'            if (ref_{port} !== dut_{port}) $fatal(1, "Mismatch: {port}, cycle %0d", cycle);')
text.append('''        end
        if (dut_dbg_itlb_miss_cnt == 0 || dut_dbg_dtlb_miss_cnt == 0 || dut_dbg_ptw_rd_cnt == 0)
            $fatal(1, "Paging was not exercised");
        $display("COMPARE PASS: 2000000 cycles, ITLB misses %0d, DTLB misses %0d, PTW reads %0d",
                 dut_dbg_itlb_miss_cnt, dut_dbg_dtlb_miss_cnt, dut_dbg_ptw_rd_cnt);
        $finish;
    end
endmodule''')
Path('compare.sv').write_text('\n'.join(text) + '\n')
