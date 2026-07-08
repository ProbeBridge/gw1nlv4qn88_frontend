# SPI slave LQ144 probe debug, 2026-07-08 12:28

## Corrected device

Use B-version device `GW1N-4B / GW1N-LV4LQ144C6/I5`, not QN88.

The LQ144 SPI probe target is:

- project: `fpga_spi_slave_lq144_probe.gprj`
- build script: `scripts/run_gowin_spi_slave_lq144_probe.ps1`
- top: `src/rtl/spi_slave_lq144_probe_top.v`
- constraints: `constraints/spi_slave_lq144_probe.cst`
- bitstream: `impl/pnr/fpga_spi_slave_lq144_probe.fs`
- Gowin device setting: `set_device -name GW1N-4B GW1N-LV4LQ144C6/I5`
- project device id: `gw1n4b-011`

## Pin definition

Board pin assignment:

- pin3: `spi_cs_n`
- pin4: `cs_out`, LA5016 CH0, JTAGSEL_N strap pin, idle high
- pin6: `spi_sck`
- pin7: `sck_out`, LA5016 CH1
- pin8: `spi_mosi`
- pin9: `mosi_out`, LA5016 CH2
- pin10: `spi_miso`
- pin11: `miso_out`, LA5016 CH3
- pin12: `irq`
- pin15: `irq_out`, LA5016 CH4

Do not use LQ144 JTAG pins as GPIO:

- TMS: pin13
- TCK: pin14
- TDI: pin16
- TDO: pin18

The Gowin option `-use_jtag_as_gpio 1` is enabled, but this probe does not place any user signal on pins 13/14/16/18.

## PnR result

Gowin PnR passes for `GW1N-4B / GW1N-LV4LQ144C6/I5`.

Resource snapshot:

- Logic: 355/4608, 8%
- Register: 415/3756, 12%
- I/O Port: 10/120, 9%

All requested probe pins are placed in Bank3 as `LVCMOS33`.

Only warning observed:

- `PR1014`: generic routing resource used to clock `sck_out_d`; acceptable for the mirror/debug output in this 1 MHz SPI bring-up probe.

No `PR1118` warning is emitted in the LQ144 build, because TCK/TMS/TDI/TDO are not used as GPIO.

## Current board state

FT232 programmer cable enumeration works:

- `Gowin USB Cable(FT2CH)/0/7201/null`
- `Gowin USB Cable(FT2CH)/1/7202/null`
- `Gowin USB Cable(WINUSB)/0/450/null`

But FPGA JTAG scan currently fails:

- `--location 7201`: no valid JTAG target
- `--location 7202`: no valid JTAG target
- default scan: no valid JTAG target

LA5016 static capture after power restore shows CH0..CH4 high. In this wiring, CH0 is FPGA pin4/JTAGSEL_N.

Evidence:

- `capture/spi_slave_lq144_probe_20260708_1224/lq144_static_after_power_restore.sr`

## Blocker

The LQ144 bitstream is ready, but board programming cannot continue until FT232 JTAG scan sees the FPGA again. Since the programmer enumerates the cable but cannot see a device, check hardware-level JTAG conditions:

- FPGA core/VCCIO rails actually powered.
- JTAGSEL_N strap level for configuration/JTAG access.
- FT232 TCK/TMS/TDI/TDO wiring to LQ144 pins 14/13/16/18.
- Common ground and VIO level.

Once scan returns device ID again, run:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\program_fpga_ft232_bound.ps1 `
  -FsFile impl\pnr\fpga_spi_slave_lq144_probe.fs `
  -Operation SramJtag1149 `
  -Frequency 10MHz
```

Then verify through:

```powershell
python G:\agent_test_project\daplinkv2_hw\code\hbprobe\tools\hbprobe_fpga_spi.py config --clock 1000000 --mode 0
python G:\agent_test_project\daplinkv2_hw\code\hbprobe\tools\hbprobe_fpga_spi.py read 0x00000000
```
