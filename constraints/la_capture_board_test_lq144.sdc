create_clock -name osc_20m -period 50.000 [get_ports {osc_20m}]
create_clock -name ides_fclk -period 5.000 [get_nets {ides_fclk}]
create_clock -name ides_pclk -period 20.000 [get_nets {ides_pclk}]
