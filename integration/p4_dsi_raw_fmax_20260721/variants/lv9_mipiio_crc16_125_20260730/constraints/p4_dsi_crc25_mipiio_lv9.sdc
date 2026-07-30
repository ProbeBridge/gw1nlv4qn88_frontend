create_clock -name osc_50m -period 20.000 -waveform {0.000 10.000} [get_ports {osc_50m}]

// 1 Gbps/lane exploratory implementation target: a 500 MHz forwarded DDR
// clock and a divide-by-4 125 MHz byte clock.
create_clock -name dsi_hs_clk_target500 -period 2.000 -waveform {0.000 1.000} [get_ports {dsi_mipi_clk_p}]
create_generated_clock -name dsi_byte_clk_target125 -source [get_ports {dsi_mipi_clk_p}] -master_clock dsi_hs_clk_target500 -divide_by 4 [get_nets {u_legacy_core/dsi_byte_clk}]

set_clock_groups -asynchronous -group [get_clocks {osc_50m}] -group [get_clocks {dsi_hs_clk_target500 dsi_byte_clk_target125}]
