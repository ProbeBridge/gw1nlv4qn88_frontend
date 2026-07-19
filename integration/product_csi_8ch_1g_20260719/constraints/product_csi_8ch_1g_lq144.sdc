create_clock -name osc_50m -period 20.000 -waveform {0.000 10.000} [get_ports {osc_50m}]
create_clock -name spi_sck -period 1000.000 -waveform {0.000 500.000} [get_ports {spi_sck}]

set_input_delay -clock spi_sck 100.000 [get_ports {spi_cs_n spi_mosi}]
set_output_delay -clock spi_sck 100.000 [get_ports {spi_miso}]

create_clock -name sample_fclk_80 -period 12.500 -waveform {0.000 6.250} [get_pins {u_sample_clock/u_sample_rpll/rpll_inst/CLKOUT}]
create_clock -name sample_pclk_20 -period 50.000 -waveform {0.000 25.000} [get_pins {u_sample_clock/u_sample_pclk_div4/clkdiv_inst/CLKOUT}]

create_clock -name csi_hs_500 -period 2.000 -waveform {0.000 1.000} [get_pins {u_csi_data_clk_dcs/CLKOUT}]
create_clock -name csi_hs_phase_90_500 -period 2.000 -waveform {0.500 1.500} [get_pins {u_csi_clock_clk_dcs/CLKOUT}]
create_clock -name csi_byteclk_125 -period 8.000 -waveform {0.000 4.000} [get_pins {u_csi_encoder_clock/rpll_inst/CLKOUTD}]
create_clock -name encoder_div_in_166m667 -period 6.000 -waveform {0.000 3.000} [get_pins {u_csi_encoder_clock/rpll_inst/CLKOUTD3}]
create_clock -name encoder_fast_83m333 -period 12.000 -waveform {0.000 6.000} [get_pins {u_csi_encoder_clock/u_fast_div/CLKOUT}]

set_clock_groups -asynchronous -group [get_clocks {osc_50m}] -group [get_clocks {spi_sck}] -group [get_clocks {sample_fclk_80 sample_pclk_20}] -group [get_clocks {csi_hs_500 csi_hs_phase_90_500 csi_byteclk_125}] -group [get_clocks {encoder_div_in_166m667 encoder_fast_83m333}]

set_false_path -from [get_pins {phy_reset_n_s0/Q}] -setup
set_false_path -from [get_pins {fast_reset_pipe_2_s0/Q}] -setup

report_timing -setup -from_clock [get_clocks {encoder_fast_83m333}] -to_clock [get_clocks {encoder_fast_83m333}] -max_paths 50 -max_common_paths 1
report_timing -setup -from_clock [get_clocks {csi_byteclk_125}] -to_clock [get_clocks {csi_byteclk_125}] -max_paths 50 -max_common_paths 1
report_timing -setup -from_clock [get_clocks {sample_pclk_20}] -to_clock [get_clocks {sample_pclk_20}] -max_paths 50 -max_common_paths 1
