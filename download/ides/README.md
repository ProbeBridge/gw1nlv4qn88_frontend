# Gowin IDES / DDR IP Reference Notes

Date: 2026-06-28

This directory contains small local reference extracts for the Gowin DDR IP used to generate IDES8 input logic.

## Files

- `gowin_ddr.ipspec`
  - Source: `C:\Gowin\Gowin_V1.9.12.03_x64\IDE\ipcore\DDR\ddr.ipspec`
  - Purpose: documents the `io_ddr` IP core support list and target module name.
  - Relevant point: the DDR IP lists `GW1N-4-*` as supported, which covers the current GW1N-LV4 QN88 target family.

- `gowin_ddr_help.html`
  - Source: `C:\Gowin\Gowin_V1.9.12.03_x64\IDE\ipcore\DDR\doc\ddr_help.html`
  - Purpose: describes the DDR IP options.
  - Relevant points: DDR can be configured as Input/Output/Tristate/Bidirectional; ratio includes 8; the IP can generate CLKDIV.

## Main Project Instance

The generated project instance is under `src/gowin_ddr/`:

- `src/gowin_ddr/gowin_ddr.ipc`
  - `target_device=gw1n4-004`
  - `type=io_ddr`
  - `DDR_MODE=Input`
  - `DATA_WIDTH=16`
  - `RATIO=8`
  - `CLKDIV=true`

- `src/gowin_ddr/gowin_ddr.v`
  - Instantiates one `CLKDIV` with `DIV_MODE="4"`.
  - Instantiates sixteen `IDES8` cells.
  - Maps each channel input bit to eight sample outputs, forming `q[127:0]`.

## Related Full Documents

The full official documents already stored under `download/` remain the primary reference:

- `UG289E_Gowin_Programmable_IO_GPIO_User_Guide.pdf`
  - IDES8 functional description and clocking.
  - States that IDES8 performs 1:8 serial-to-parallel conversion and that `PCLK` is usually obtained from `FCLK/4`.

- `DS100E_GW1N_series_FPGA_Products_Data_Sheet.pdf`
  - Gearbox maximum serial input rates.
  - For GW1N-4 C7/I6, 1:8/1:10 `FMAXIDESx` is listed as 1100 Mbps.

- `UG286E_Gowin_Clock_User_Guide.pdf`
  - CLKDIV clocking reference.

## Design Interpretation

For the current 16-channel LA frontend, `ides_fclk` is the high-speed IOLOGIC clock. The fabric processing domain should be the IDES8 parallel output clock, named `sample_clk` or `ides_pclk` in future RTL. RLE should run in that parallel output domain, not in the high-speed serial `ides_fclk` domain.
