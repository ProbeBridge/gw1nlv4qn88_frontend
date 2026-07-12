# Stage-A 8-Channel LV4 Validation (2026-07-12)

## Build

- Device: `GW1N-LV4LQ144C6/I5`
- Bitstream: `impl/pnr/fpga_stage_a_ides_stats_frame_8ch_lq144.fs`
- VERSION / BUILD_ID: `0xa8 / 0x3c`
- Encoder clock: 75 MHz, 32-bit port bandwidth 2.4 Gbps
- Resources: Logic 3005/4608, Register 1896/3756, CLS 1897/2304,
  BSRAM 6/10
- Timing: setup TNS 0, hold TNS 0, encoder Fmax 75.662 MHz

## SRAM Programming

Programmed through the HBProbe CMSIS-DAP and the local OpenOCD Gowin driver:

```powershell
python skill/program_gowin_gw1n_ram_openocd.py `
  integration/product_stage_a_osr8_only_20260711/impl/pnr/fpga_stage_a_ides_stats_frame_8ch_lq144.fs
```

OpenOCD identified JTAG ID `0x1100381b`, transferred 221368 bytes, read user
code `0x000035c9`, and reported final SRAM status `0x0001f020`.

The reusable HBProbe programmer was then validated at the firmware's maximum
10 MHz SWJ request rate. The same image loaded successfully in about 0.82 s
with the same ID, user code, and final SRAM status.

## SPI Validation

The synthetic `0x00ff` capture produced group 0 and group 1 frames in order.
All eight decoded counter16 channels matched. Channel 4 had 64 runs and used
RAW; channel 5 had 32 runs and used a 64-byte RLE payload. Result:

- `board_validation/captures/stage_a_8ch_lv4_synthetic_spi_validation_20260712.json`

The real IDES `0x00ff` capture also produced both groups correctly. All inputs
were stable low during the test, so each channel encoded as one 128-byte RLE
run. Result:

- `board_validation/captures/stage_a_8ch_lv4_ides_spi_validation_20260712.json`

The host validator was updated from the obsolete 15-run policy to the current
dual-sideband policy: RLE is valid for 1..63 runs (2..126 bytes), and 64 or
more runs use RAW. Its 12 unit tests pass, including an explicit 63-run case.
