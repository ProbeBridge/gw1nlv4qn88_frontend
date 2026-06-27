create_clock -name fclk -period 10.000 -waveform {0.000 5.000} [get_ports {fclk}]

create_clock -name pclk -period 40.000 -waveform {0.000 20.000} [get_nets {pclk_d}]
