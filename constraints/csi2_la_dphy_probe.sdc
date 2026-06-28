create_clock -name byteclk -period 10.000 [get_ports {byteclk}]
create_clock -name clk_bit -period 1.250 [get_ports {clk_bit}]
create_clock -name clk_bit_90 -period 1.250 [get_ports {clk_bit_90}]
