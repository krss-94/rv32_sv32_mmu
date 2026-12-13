# Units: ps. Exploratory first target.
set period 2000
create_clock -name clk -period $period [get_ports clk]
set_clock_uncertainty -setup 20 [get_clocks clk]
set_clock_uncertainty -hold 5 [get_clocks clk]
set memory_inputs [get_ports {*_word_rdata[*]}]
set_input_delay -clock clk -max [expr {0.35 * $period}] $memory_inputs
set_input_delay -clock clk -min 20 $memory_inputs
set_output_delay -clock clk -max [expr {0.15 * $period}] [all_outputs]
set_output_delay -clock clk -min -10 [all_outputs]
set_false_path -from [get_ports rst_n]
