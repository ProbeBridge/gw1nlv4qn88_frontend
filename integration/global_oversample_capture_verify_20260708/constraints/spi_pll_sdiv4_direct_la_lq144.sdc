create_clock -name osc_50m -period 20.000 [get_ports {osc_50m}]
create_clock -name spi_sck_ext -period 1000.000 [get_ports {spi_sck}]

set_clock_groups -asynchronous -group [get_clocks {osc_50m}] -group [get_clocks {spi_sck_ext}]
