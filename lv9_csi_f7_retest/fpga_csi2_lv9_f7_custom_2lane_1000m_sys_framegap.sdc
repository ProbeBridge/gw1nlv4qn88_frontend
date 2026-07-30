create_clock -name osc_50m -period 20.000 -waveform {0.000 10.000} [get_ports {osc_50m}]
create_clock -name spi_sck -period 1000.000 -waveform {0.000 500.000} [get_ports {spi_sck}]
create_clock -name clk_hs_500 -period 2.000 -waveform {0.000 1.000} [get_pins {u_shell/u_data_clk_dcs/CLKOUT}]
create_clock -name clk_hs_phase_90_500 -period 2.000 -waveform {0.500 1.500} [get_pins {u_shell/u_clock_clk_dcs/CLKOUT}]
# Use the timing-closure target that passed the GW1N-9C PnR sweep.  The
# generated clock remains 125 MHz; 7.915 ns is a deliberate 1.07% constraint
# margin over the functional 8.000 ns period.
create_clock -name byteclk_125 -period 7.915 -waveform {0.000 3.958} [get_pins {u_tx_pll/rpll_inst/CLKOUTD}]

set_clock_groups -asynchronous -group [get_clocks {osc_50m}] -group [get_clocks {spi_sck}] -group [get_clocks {clk_hs_500 clk_hs_phase_90_500 byteclk_125}]
set_false_path -from [get_pins {u_shell/phy_reset_n_s0/Q}] -setup
