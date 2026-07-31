create_clock -name osc_50m -period 20.000 -waveform {0.000 10.000} [get_ports {osc_50m}]
create_clock -name spi_sck -period 1000.000 -waveform {0.000 500.000} [get_ports {spi_sck}]
create_clock -name sample_fclk_400 -period 2.500 -waveform {0.000 1.250} [get_pins {u_product/u_sample_clock/u_sample_rpll/rpll_inst/CLKOUT}]

# The physical SDIV4 output is 100 MHz; 7.692 ns enforces 30% fabric margin.
create_clock -name sample_pclk_margin130 -period 7.692 -waveform {0.000 3.846} [get_pins {u_product/u_sample_clock/u_sample_rpll/rpll_inst/CLKOUTD}]

create_clock -name clk_hs_500 -period 2.000 -waveform {0.000 1.000} [get_pins {u_product/u_csi_shell/u_data_clk_dcs/CLKOUT}]
create_clock -name clk_hs_phase_90_500 -period 2.000 -waveform {0.500 1.500} [get_pins {u_product/u_csi_shell/u_clock_clk_dcs/CLKOUT}]

# This is the exact 1.07% closure target used by the validated LV9 CSI image.
create_clock -name byteclk_125 -period 7.915 -waveform {0.000 3.958} [get_pins {u_product/u_tx_pll/rpll_inst/CLKOUTD}]

# The physical encoder clock is byteclk/2 = 62.5 MHz. 11.2 ns asks PNR
# for 89.3 MHz, preserving 30% period margin at the shipped frequency.
create_clock -name encoder_margin89 -period 11.200 -waveform {0.000 5.600} [get_pins {u_product/gen_capture_pipeline.u_encoder_clock/u_encoder_bufg/O}]

set_clock_groups -asynchronous -group [get_clocks {osc_50m}] -group [get_clocks {spi_sck}] -group [get_clocks {sample_fclk_400 sample_pclk_margin130}] -group [get_clocks {encoder_margin89}] -group [get_clocks {clk_hs_500 clk_hs_phase_90_500 byteclk_125}]
set_false_path -from [get_pins {u_product/u_csi_shell/phy_reset_n_s0/Q}] -setup
set_false_path -from [get_pins {u_product/u_sample_clock/sample_reset_pipe_1_s0/Q}] -setup

report_timing -setup -from_clock [get_clocks {sample_pclk_margin130}] -to_clock [get_clocks {sample_pclk_margin130}] -max_paths 50 -max_common_paths 1
report_timing -setup -from_clock [get_clocks {encoder_margin89}] -to_clock [get_clocks {encoder_margin89}] -max_paths 50 -max_common_paths 1
report_timing -setup -from_clock [get_clocks {byteclk_125}] -to_clock [get_clocks {byteclk_125}] -max_paths 50 -max_common_paths 1
