create_clock -name osc_50m -period 20.000 -waveform {0.000 10.000} [get_ports {osc_50m}]
create_clock -name spi_sck -period 1000.000 -waveform {0.000 500.000} [get_ports {spi_sck}]
create_clock -name clk_hs_400 -period 2.500 -waveform {0.000 1.250} [get_pins {u_shell/u_data_clk_dcs/CLKOUT}]
create_clock -name clk_hs_phase_90_400 -period 2.500 -waveform {0.625 1.875} [get_pins {u_shell/u_clock_clk_dcs/CLKOUT}]
create_clock -name byteclk_100 -period 10.000 -waveform {0.000 5.000} [get_pins {u_tx_pll/rpll_inst/CLKOUTD}]

set_clock_groups -asynchronous -group [get_clocks {osc_50m}] -group [get_clocks {spi_sck}] -group [get_clocks {clk_hs_400 clk_hs_phase_90_400 byteclk_100}]
set_false_path -from [get_pins {u_shell/phy_reset_n_s0/Q}] -setup
