create_clock -name osc_50m -period 20.000 [get_ports {osc_50m}]
create_clock -name ides_fclk -period 2.000 [get_nets {ides_fclk}]
create_clock -name ides_pclk -period 8.000 [get_nets {par_clk_d}]
