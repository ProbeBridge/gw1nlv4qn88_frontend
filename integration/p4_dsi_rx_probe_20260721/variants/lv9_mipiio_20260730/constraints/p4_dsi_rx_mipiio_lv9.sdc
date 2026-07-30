create_clock -name osc_50m -period 20.000 -waveform {0.000 10.000} [get_ports {osc_50m}]

// Initial 80 Mbps/lane bring-up with the validated 30% margin:
// 52 MHz forwarded HS clock and 13 MHz recovered byte clock.
create_clock -name dsi_hs_clk_margin52 -period 19.231 -waveform {0.000 9.615} [get_ports {dsi_mipi_clk_p}]
create_generated_clock -name dsi_byte_clk_margin13 -source [get_ports {dsi_mipi_clk_p}] -master_clock dsi_hs_clk_margin52 -divide_by 4 [get_nets {u_legacy_core/dsi_byte_clk}]

set_clock_groups -asynchronous -group [get_clocks {osc_50m}] -group [get_clocks {dsi_hs_clk_margin52 dsi_byte_clk_margin13}]

