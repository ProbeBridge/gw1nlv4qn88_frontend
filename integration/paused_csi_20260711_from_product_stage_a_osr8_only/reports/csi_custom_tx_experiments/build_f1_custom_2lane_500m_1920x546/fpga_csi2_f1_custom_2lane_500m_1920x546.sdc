create_clock -name osc_50m -period 20.000 -waveform {0.000 10.000} [get_ports {osc_50m}]
create_clock -name spi_sck -period 1000.000 -waveform {0.000 500.000} [get_ports {spi_sck}]
create_clock -name clk_hs_250 -period 4.000 -waveform {0.000 2.000} [get_pins {u_shell/u_data_clk_dcs/CLKOUT}]
create_clock -name clk_hs_phase_90_250 -period 4.000 -waveform {1.000 3.000} [get_pins {u_shell/u_clock_clk_dcs/CLKOUT}]
create_clock -name byteclk_62p5 -period 16.000 -waveform {0.000 8.000} [get_pins {u_tx_pll/rpll_inst/CLKOUTD}]

set_clock_groups -asynchronous -group [get_clocks {osc_50m}] -group [get_clocks {spi_sck}] -group [get_clocks {clk_hs_250 clk_hs_phase_90_250 byteclk_62p5}]
set_false_path -from [get_pins {u_shell/phy_reset_n_s0/Q}] -setup
