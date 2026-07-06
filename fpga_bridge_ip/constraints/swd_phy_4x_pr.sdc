create_clock -name pclk -period 12.500 -waveform {0.000 6.250} [get_ports {pclk}]
create_clock -name fclk -period 6.250 -waveform {0.000 3.125} [get_ports {fclk}]
