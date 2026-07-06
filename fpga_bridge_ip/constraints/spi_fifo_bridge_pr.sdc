create_clock -name sys_clk -period 12.500 -waveform {0.000 6.250} [get_ports {sys_clk}]
create_clock -name spi_sck -period 12.500 -waveform {0.000 6.250} [get_ports {spi_sck}]

set_clock_groups -asynchronous -group [get_clocks {sys_clk}] -group [get_clocks {spi_sck}]
