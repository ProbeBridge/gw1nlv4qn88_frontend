create_clock -name osc_50m -period 20.000 -waveform {0.000 10.000} [get_ports {osc_50m}]

# SPI is a 50 MHz-domain oversampled asynchronous interface, not a fabric
# clock. The two-stage input synchronizers and Mode-0 MISO edge scheduling are
# covered by phase-sweep simulation and board validation. With this 50 MHz
# system clock, 12 MHz is the P4-specific RTL qualification target; a conventional
# SPI-clocked input/output-delay model would create false synchronous signoff.
set_false_path -from [get_ports {spi_cs_n spi_sck spi_mosi}]

create_clock -name sample_fclk_80 -period 12.500 -waveform {0.000 6.250} [get_pins {u_sample_clock/u_sample_rpll/CLKOUT}]
create_clock -name sample_pclk_20 -period 50.000 -waveform {0.000 25.000} [get_pins {u_sample_clock/u_sample_pclk_div4/clkdiv_inst/CLKOUT}]

create_clock -name csi_hs_500 -period 2.000 -waveform {0.000 1.000} [get_pins {u_csi_data_clk_dcs/CLKOUT}]
create_clock -name csi_hs_phase_90_500 -period 2.000 -waveform {0.500 1.500} [get_pins {u_csi_clock_clk_dcs/CLKOUT}]
create_clock -name csi_byteclk_125 -period 8.000 -waveform {0.000 4.000} [get_pins {u_csi_encoder_clock/rpll_inst/CLKOUTD}]

set_clock_groups -asynchronous -group [get_clocks {osc_50m}] -group [get_clocks {sample_fclk_80 sample_pclk_20}] -group [get_clocks {csi_hs_500 csi_hs_phase_90_500 csi_byteclk_125}]

# The two CSI DCS outputs are held at ground while phy_reset_n releases, then
# remain stopped for four byte-clock cycles. Limit the exception to the three
# encrypted serializer reset endpoints; no phy_reset_n data path is exempted.
set_false_path -setup -from [get_pins {phy_reset_n_s0/Q}] -to [get_pins {u_mipi_tx/DPHY_TX_INST/u_oserx4x8/U5_OSER80/RESET u_mipi_tx/DPHY_TX_INST/u_oserx4x8/U5_OSER81/RESET u_mipi_tx/DPHY_TX_INST/u_oserx4x8/U6_OSER8/RESET}]

report_timing -setup -from_clock [get_clocks {osc_50m}] -to_clock [get_clocks {osc_50m}] -max_paths 50 -max_common_paths 1
report_timing -setup -from_clock [get_clocks {csi_byteclk_125}] -to_clock [get_clocks {csi_byteclk_125}] -max_paths 50 -max_common_paths 1
report_timing -setup -from_clock [get_clocks {sample_pclk_20}] -to_clock [get_clocks {sample_pclk_20}] -max_paths 50 -max_common_paths 1
