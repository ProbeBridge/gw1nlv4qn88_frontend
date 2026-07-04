create_clock -name wr_clk_125m -period 8.000 [get_ports {wr_clk}]
create_clock -name rd_clk_250m -period 4.000 [get_ports {rd_clk}]
