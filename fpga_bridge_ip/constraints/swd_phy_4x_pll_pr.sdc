create_clock -name osc_50m -period 20.000 -waveform {0.000 10.000} [get_ports {osc_50m}]
create_clock -name fclk -period 6.250 -waveform {0.000 3.125} [get_nets {fclk}]
create_clock -name pclk -period 12.500 -waveform {0.000 6.250} [get_nets {pclk}]
