# SPI slave QN88 board debug, 2026-07-08 12:15

## Scope

Current board SPI debug only, using the user-specified FPGA pin definition:

- FPGA pin3: CS
- FPGA pin4: CS_OUT / LA5016 CH0
- FPGA pin6: SCK
- FPGA pin7: SCK_OUT / LA5016 CH1
- FPGA pin8: MOSI
- FPGA pin9: MOSI_OUT / LA5016 CH2
- FPGA pin10: MISO
- FPGA pin11: MISO_OUT / LA5016 CH3
- FPGA pin12: INT
- FPGA pin15: INT_OUT / LA5016 CH4

P4 side uses GP-SPI3:

- IO7: CS
- IO8: SCK
- IO5: MOSI
- IO4: MISO
- IO6: IRQ

## Implementation changes

- `hbprobe_fpga_spi.c` now explicitly takes over P4 IO4/5/6/7/8 before GP-SPI3 init:
  - `gpio_hold_dis`
  - `gpio_reset_pin`
  - disable interrupts
  - set CS/SCK/MOSI idle output levels
  - set MISO/IRQ as inputs
- Gowin build script enables dual-purpose FPGA pins as GPIO:
  - `-use_jtag_as_gpio 1`
  - `-use_sspi_as_gpio 1`
  - `-use_mspi_as_gpio 1`
  - `-use_done_as_gpio 1`
  - `-use_reconfign_as_gpio 1`
- `INT` on FPGA pin12 was omitted from this QN88 probe top, because Gowin reports `Can't find pad location '12' in current package`.

## Board result

1. Exact-pin build with `CS_OUT=CS` was built and programmed through FT232/JTAG.
2. P4 USB-to-SPI control path worked and GP-SPI3 initialized successfully.
3. SPI register reads returned all `0xff`:
   - ID register expected `0xa5`, observed `0xff`.
   - version expected `0x01`, observed `0xff`.
   - scratch readback expected written value, observed `0xff`.
4. LA5016 triggered capture on CH0 showed:
   - CH0/CS_OUT toggles low/high.
   - CH1/SCK_OUT, CH2/MOSI_OUT, CH3/MISO_OUT, CH4/INT_OUT stay high.

Evidence:

- `capture/spi_slave_qn88_probe_20260708_121030/p4_spi_triggered_20260708_121030.sr`
- `capture/spi_slave_qn88_probe_20260708_121030/p4_spi_triggered_20260708_121030.dsl`
- `capture/spi_slave_qn88_probe_20260708_121030/p4_spi_triggered_20260708_121030.vcd`
- `capture/spi_slave_qn88_probe_20260708_121030/p4_spi_triggered_20260708_121030.spi_decode.txt`

The VCD contains only:

```text
#0      CH0..CH4 high
#98815  CH0 low
#103717 CH0 high
```

## Current blocker

After the exact-pin bitstream set JTAG pins as user GPIO, the FT232 JTAG scan no longer finds the FPGA. Attempts made:

- P4 IO7 forced low: LA confirms CH0/pin4 is low, but FT232 scan still fails.
- P4 IO5 forced low: LA confirms CH2/pin9 remains high, so RECONFIG_N was not pulled low through the old bitstream.
- FT232 scan at 10 MHz and 2.5 MHz both fail.

Relevant logs:

- `reports/program_fpga_ft232_bound/scan_20260708_121201.log`
- `reports/program_fpga_ft232_bound/scan_20260708_121251.log`

## Technical conclusion

Using FPGA pin4 as `CS_OUT` is unsafe with this pin set because pin4 is JTAGSEL_N on GW1N-LV4 QN88. When CS is asserted low, the design drives JTAGSEL_N low while also using JTAG-multiplexed pins for SPI/SPI mirrors. Gowin emits `PR1118` for this exact condition.

The current board is stuck in a state where JTAG programming is unavailable from FT232. A FPGA power cycle or hardware RECONFIG_N assertion is required before the diagnostic bitstream can be programmed.

## Next step after hardware reset

Program the diagnostic build where pin4 is held high instead of mirroring CS:

- pin4/JTAGSEL_N fixed high
- SPI pins unchanged
- trigger LA on CH1/SCK_OUT instead of CH0

If CH1/CH2 then toggle and register reads still return `0xff`, continue debugging SPI mode/slave timing. If reads succeed, the final pin plan must avoid driving JTAGSEL_N low during active SPI.
