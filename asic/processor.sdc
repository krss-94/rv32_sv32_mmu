create_clock -name clk -period 20.000 [get_ports clk]
set_clock_uncertainty -setup 0.200 [get_clocks clk]
set_clock_uncertainty -hold 0.050 [get_clocks clk]
# Budget for the external combinational memory and receiver. Use a common
# reference clock; integration must account for external address-to-data delay.
set memory_inputs [get_ports {*_word_rdata[*]}]
set_input_delay -clock clk -max 7.000 $memory_inputs
set_input_delay -clock clk -min 0.200 $memory_inputs
set_output_delay -clock clk -max 3.000 [all_outputs]
set_output_delay -clock clk -min -0.100 [all_outputs]
set_load 5.0 [all_outputs]
set_input_transition 0.100 $memory_inputs
# Async assertion. Deassertion is an interface requirement: held away from
# active clock edges by external reset control. Recovery/removal is not signed off.
set_false_path -from [get_ports rst_n]
