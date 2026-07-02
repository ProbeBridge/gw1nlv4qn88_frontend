create_clock -name osc_50m -period 20.000 [get_ports {osc_50m}]
create_clock -name ram_clk -period 3.333 [get_nets {ram_clk}]
