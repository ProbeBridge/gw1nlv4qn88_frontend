create_clock -name fclk -period 5.000 -waveform {0.000 2.500} [get_ports {fclk}]

create_clock -name pclk -period 20.000 -waveform {0.000 10.000} [get_nets {pclk_out_d}]
