create_clock -name osc_50m -period 20.000 -waveform {0.000 10.000} [get_ports {osc_50m}]

// The user-specified ceiling is 1.2 Gbps/lane: a 600 MHz forwarded DDR clock.
// 1:16 deserialization divides that clock by eight, yielding a 75 MHz word
// clock carrying four chronological DSI bytes per cycle across two lanes.
create_clock -name dsi_hs_clk_target600 -period 1.666667 -waveform {0.000 0.833333} [get_ports {dsi_mipi_clk_p}]
create_generated_clock -name dsi_word_clk_target75 -source [get_ports {dsi_mipi_clk_p}] -master_clock dsi_hs_clk_target600 -divide_by 8 [get_nets {u_legacy_core/dsi_byte_clk}]

set_clock_groups -asynchronous -group [get_clocks {osc_50m}] -group [get_clocks {dsi_hs_clk_target600 dsi_word_clk_target75}]
