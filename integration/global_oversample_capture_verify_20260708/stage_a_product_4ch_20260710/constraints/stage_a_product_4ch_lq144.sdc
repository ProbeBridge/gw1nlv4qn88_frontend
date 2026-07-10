create_clock -name osc_50m -period 20.000 -waveform {0.000 10.000} [get_ports {osc_50m}]
create_clock -name spi_sck -period 1000.000 -waveform {0.000 500.000} [get_ports {spi_sck}]
create_clock -name sys_clk_100 -period 10.000 -waveform {0.000 5.000} [get_pins {u_sys_pll/rpll_inst/CLKOUT}]
create_clock -name capture_pclk_100 -period 10.000 -waveform {0.000 5.000} [get_pins {u_sample_clock/u_sample_rpll/rpll_inst/CLKOUTD}]

set_clock_groups -asynchronous -group [get_clocks {osc_50m}] -group [get_clocks {spi_sck}]
set_clock_groups -asynchronous -group [get_clocks {sys_clk_100}] -group [get_clocks {capture_pclk_100}]
set_clock_groups -asynchronous -group [get_clocks {spi_sck}] -group [get_clocks {sys_clk_100}] -group [get_clocks {capture_pclk_100}]
