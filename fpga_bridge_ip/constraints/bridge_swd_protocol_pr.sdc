create_clock -name osc_50m -period 20.000 -waveform {0.000 10.000} [get_ports {osc_50m}]
create_clock -name spi_sck -period 12.500 -waveform {0.000 6.250} [get_ports {spi_sck}]
create_clock -name fclk -period 6.250 -waveform {0.000 3.125} [get_nets {fclk}]
create_clock -name pclk -period 12.500 -waveform {0.000 6.250} [get_nets {pclk}]
create_clock -name ctrl_clk -period 25.000 -waveform {0.000 12.500} [get_nets {ctrl_clk}]

set_clock_groups -asynchronous -group [get_clocks {spi_sck}] -group [get_clocks {ctrl_clk}] -group [get_clocks {pclk fclk}]
