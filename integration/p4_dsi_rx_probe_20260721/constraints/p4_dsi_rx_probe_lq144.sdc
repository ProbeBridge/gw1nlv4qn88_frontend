create_clock -name osc_50m -period 20.000 -waveform {0.000 10.000} [get_ports {osc_50m}]

// Initial 80 Mbps/lane bring-up with 30% frequency margin: 104 Mbps/lane,
// 52 MHz forwarded HS clock and 13 MHz recovered byte clock. Gowin reports
// the CLKDIV clock as uncreated unless the internal net is named explicitly.
create_clock -name dsi_hs_clk_margin52 -period 19.231 -waveform {0.000 9.615} [get_ports {dsi_hs_clk_p}]
create_clock -name dsi_byte_clk_margin13 -period 76.924 -waveform {0.000 38.462} [get_nets {dsi_byte_clk}]

set_clock_groups -asynchronous -group [get_clocks {osc_50m}] -group [get_clocks {dsi_hs_clk_margin52 dsi_byte_clk_margin13}]
