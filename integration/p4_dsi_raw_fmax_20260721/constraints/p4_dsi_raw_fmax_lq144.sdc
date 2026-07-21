create_clock -name osc_50m -period 20.000 -waveform {0.000 10.000} [get_ports {osc_50m}]

// Exploratory 1 Gbps/lane target without production timing margin. D-PHY is
// DDR at a 500 MHz forwarded clock and emits a 125 MHz 1:8 byte clock.
create_clock -name dsi_hs_clk_target500 -period 2.000 -waveform {0.000 1.000} [get_ports {dsi_hs_clk_p}]
create_generated_clock -name dsi_byte_clk_target125 -source [get_ports {dsi_hs_clk_p}] -master_clock dsi_hs_clk_target500 -divide_by 4 [get_nets {dsi_byte_clk}]

// This enable is asynchronous control into the protected RX clock gate. The
// exact hierarchy is confirmed in the d5/22 and d5/23 routed timing netlists.
set_false_path -to [get_pins {u_mipi_rx/DPHY_RX_INST/u_idesx8/u_DHCEN/CE}]

set_clock_groups -asynchronous -group [get_clocks {osc_50m}] -group [get_clocks {dsi_hs_clk_target500 dsi_byte_clk_target125}]
