create_clock -name sys_clk -period 47.619 -waveform {0.000 23.810} [get_nets {sys_clk}]
create_clock -name spi_sck -period 1000.000 -waveform {0.000 500.000} [get_ports {spi_sck}]

set_clock_groups -asynchronous -group [get_clocks {sys_clk}] -group [get_clocks {spi_sck}]
