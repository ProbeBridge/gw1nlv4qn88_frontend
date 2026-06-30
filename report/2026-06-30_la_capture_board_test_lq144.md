# LQ144 LA Capture Board-Test Verification

Date: 2026-06-30
Target: GW1N-LV4LQ144C6/I5
Top: `la_capture_board_test_lq144`

## Goal

This board-test target verifies the first practical bring-up path:

```text
20 MHz osc -> rPLL 200 MHz -> IDES8/CLKDIV -> pclk 50 MHz
  -> sample-major/channel-major path
  -> ping-pong raw buffer
  -> RAW/RLE mix encoder
  -> 8-bit strobed parallel output for PC logic-analyzer capture
```

The design also includes a runtime `test_mode` mux. When `test_mode=1`, the IDES8 output is bypassed and a pclk-domain 16-bit counter pattern drives the same downstream ping-pong and encoder path. When `test_mode=0`, the selected data comes from the real IDES8 output.

## Current Pin Policy

- `osc_20m`: pin 56, Bank2 GCLKT_5.
- LA input placeholders: 16 TLVDS-capable P/N pairs are reserved. The current IDES8 IP samples the P-side pins directly; N-side pins are preserved as threshold/reference placeholders.
- MIPI LP placeholders: Bank0 pins 134/133, 132/131, 130/129.
- MIPI HS placeholders: adjacent Bank1 TLVDS-capable pairs 84/83, 82/81, 80/79.
- PC logic-analyzer output: Bank0 `par_d[7:0]`, `par_clk`, `par_valid`, and three status pins.
- ESP32-P4 strap policy: keep only IO36 pulled up, and IO35 pulled up with a push button to GND. Do not reserve or require any other P4 strap pins for FPGA control, debug, PARLIO, CSI, or SPI/SWJ planning.

The current electrical IO type is `LVCMOS18` for PnR/board-test safety. This is not yet a true TLVDS input electrical validation.

## Simulation

Command:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_board_test_lq144_sim.ps1
```

Result:

```text
PASS tb_la_capture_board_test_lq144 byte_count=1402 overflow=0
PASS board stream packets=3 rle=3 first_seq=0 last_seq=2
```

Generated artifacts:

- `wave/la_capture_board_test_lq144/la_capture_board_test_lq144.vcd`
- `wave/la_capture_board_test_lq144/la_capture_board_test_lq144.sr`
- `wave/la_capture_board_test_lq144/la_capture_board_test_lq144.dsl`
- `wave/la_capture_board_test_lq144/la_capture_board_test_lq144_parallel8.csv`

## PnR Result

Command:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_gowin_la_capture_board_test_lq144.ps1
```

PnR completed and generated a bitstream under `impl/pnr/`.

Resource summary:

```text
Logic:    1966/4608  43%
Register: 1320/3756  36%
I/O Port: 60/120     50%
IOLOGIC:  32/100     32%   (16 IDES8)
BSRAM:    8/10       80%   (8 SDPX9B)
CLKDIV:   1/6
rPLL:     1/2
```

Timing summary:

```text
Setup violated endpoints: 0
Hold violated endpoints:  0
ides_pclk constraint:     50.000 MHz
ides_pclk actual Fmax:    61.553 MHz
Worst setup slack:        +3.754 ns
```

Tracked report artifacts:

- `report/artifacts/la_capture_board_test_lq144/fpga_la_capture_board_test_lq144.rpt.txt`
- `report/artifacts/la_capture_board_test_lq144/fpga_la_capture_board_test_lq144.timing_paths`
- `report/artifacts/la_capture_board_test_lq144/gw_sh.log`

## Notes and Limits

- The successful PnR proves that the LQ144 pin plan, 20 MHz -> 200 MHz rPLL, 16 IDES8 cells, 8-BSRAM raw ping-pong buffer, RLE replay encoder, and 8-bit strobed output can fit and close at the 50 MHz pclk target.
- The current `test_mode=1` board-test intentionally pauses capture between blocks while the encoder drains, so it is a stable PC logic-analyzer bring-up mode, not a continuous full-rate bandwidth proof.
- The raw ping-pong implementation consumes 8 of 10 BSRAM blocks. This is acceptable for the focused board-test but leaves little room for SWJ FIFOs or deeper frame buffering.
- The next electrical validation step is to replace the direct P-side sampled inputs with a true TLVDS/differential input path, or regenerate the Gowin DDR IP if the tool supports a differential input configuration that still maps into IDES8.
