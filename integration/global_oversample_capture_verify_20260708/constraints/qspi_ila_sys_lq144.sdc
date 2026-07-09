create_clock -name sys_clk -period 50.000 -waveform {0.000 25.000} [get_ports {osc_20m}]
create_clock -name qspi_sck -period 1000.000 -waveform {0.000 500.000} [get_ports {qspi_sck}]

set_clock_groups -asynchronous -group [get_clocks {sys_clk}] -group [get_clocks {qspi_sck}]
