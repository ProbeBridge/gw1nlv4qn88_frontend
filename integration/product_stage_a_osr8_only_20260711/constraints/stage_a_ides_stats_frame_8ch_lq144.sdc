create_clock -name osc_50m -period 20.000 -waveform {0.000 10.000} [get_ports {osc_50m}]
create_clock -name spi_sck -period 1000.000 -waveform {0.000 500.000} [get_ports {spi_sck}]

set_input_delay -clock spi_sck 100.000 [get_ports {spi_cs_n spi_mosi}]
set_output_delay -clock spi_sck 100.000 [get_ports {spi_miso}]

create_clock -name sample_pll_clkout_max400 -period 2.500 -waveform {0.000 1.250} [get_pins {u_sample_clock/u_sample_rpll/rpll_inst/CLKOUT}]
create_clock -name sample_pll_clkoutd_max20 -period 50.000 -waveform {0.000 25.000} [get_pins {u_sample_clock/u_sample_rpll/rpll_inst/CLKOUTD}]
create_clock -name sample_fclk_max400 -period 2.500 -waveform {0.000 1.250} [get_pins {u_sample_clock/u_fclk_dcs/CLKOUT}]
create_clock -name sample_pclk_max100 -period 10.000 -waveform {0.000 5.000} [get_pins {u_sample_clock/u_pclk_div4/clkdiv_inst/CLKOUT}]

create_clock -name encoder_fast_75m -period 13.333 -waveform {0.000 6.667} [get_pins {u_fast_clock/u_fast_rpll/rpll_inst/CLKOUT}]

set_clock_groups -asynchronous -group [get_clocks {osc_50m}] -group [get_clocks {sample_pll_clkout_max400 sample_pll_clkoutd_max20 sample_fclk_max400 sample_pclk_max100}] -group [get_clocks {encoder_fast_75m}]

report_timing -setup -from_clock [get_clocks {encoder_fast_75m}] -to_clock [get_clocks {encoder_fast_75m}] -max_paths 50 -max_common_paths 1
report_timing -setup -from_clock [get_clocks {sample_pclk_max100}] -to_clock [get_clocks {sample_pclk_max100}] -max_paths 50 -max_common_paths 1
