# LQ144 Board Bring-Up Checklist

This checklist is for the first real board validation of
`la_capture_board_test_lq144`. It verifies the downstream LA path before relying
on real external IDES8 input data.

## Bitstream

Build:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_gowin_la_capture_board_test_lq144.ps1
```

Expected timing result:

```text
setup/hold violations: 0 / 0
ides_pclk: 50 MHz constraint, 89.482 MHz actual
enc_clk:   50 MHz constraint, 65.431 MHz actual
BSRAM:     4/10
```

Program this file with Gowin Programmer:

```text
impl\pnr\fpga_la_capture_board_test_lq144.fs
```

Keep `test_mode=1` for the first board test. This bypasses real IDES8 input and
feeds the encoder from the internal 16-bit counter source.

## LA Connections

Connect the external logic analyzer to the 16-bit validation output:

```text
par_clk    -> analyzer clock / trigger reference
par_valid  -> optional trigger or validity marker
par_d[0]   -> D0
par_d[1]   -> D1
...
par_d[15]  -> D15
GND        -> analyzer ground
```

LQ144 pin locations from `constraints/la_capture_board_test_lq144.cst`:

```text
par_d[0]       pin 142
par_d[1]       pin 141
par_d[2]       pin 140
par_d[3]       pin 139
par_d[4]       pin 138
par_d[5]       pin 137
par_d[6]       pin 136
par_d[7]       pin 135
par_d[8]       pin 134
par_d[9]       pin 133
par_d[10]      pin 132
par_d[11]      pin 131
par_d[12]      pin 130
par_d[13]      pin 129
par_d[14]      pin 84
par_d[15]      pin 83
par_clk        pin 128
par_valid      pin 126
status_lock    pin 124
status_overflow pin 123
```

Use short ground-return wiring for the 16-bit output bundle. For DuPont-wire
bring-up, start at the board-test 50 MHz output and avoid long parallel runs.

## Capture Settings

Recommended first capture:

```text
channels:    par_clk, par_valid, par_d[15:0]
threshold:   board IO midpoint, normally 0.9 V for 1.8 V LVCMOS or 1.65 V for 3.3 V level-shifted signals
samplerate:  200 MS/s minimum, 500 MS/s preferred if the analyzer supports 18 channels
trigger:     par_valid rising edge, or par_clk rising edge if valid is not routed
samples:     1M to 4M samples for first capture
```

The output stream is 16-bit little-endian. Each asserted `par_valid` cycle
contains one 16-bit word. In byte order, the stream is:

```text
low byte of par_d, then high byte of par_d
```

Expected packet types:

```text
03 RAW16
04 MIX16
7f OVERFLOW16
```

For `test_mode=1`, the expected result is at least one MIX16 packet, continuous
counter samples, and `status_overflow=0`.

## Simulation Reference

Regenerate the golden waveform and decoder files:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_board_test_lq144_sim.ps1
```

Expected output:

```text
PASS tb_la_capture_board_test_lq144 byte_count=1402 word_count=701 overflow=0
PASS board stream packets=2 mix=2 first_seq=0 last_seq=1 first_counter=0x000a last_counter=0x0293
```

Generated reference files:

```text
wave\la_capture_board_test_lq144\la_capture_board_test_lq144.vcd
wave\la_capture_board_test_lq144\la_capture_board_test_lq144.sr
wave\la_capture_board_test_lq144\la_capture_board_test_lq144.dsl
wave\la_capture_board_test_lq144\la_capture_board_test_lq144_parallel8.csv
wave\la_capture_board_test_lq144\la_capture_board_test_lq144_parallel16.csv
wave\la_capture_board_test_lq144\la_capture_board_test_lq144_parallel16_decoder.json
```

Open the `.dsl` in DSView to inspect the reference parallel decoder setup.

## Decode Captured Data

If the logic-analyzer software can export a CSV with these columns:

```text
time_ps,word_hex,lane0_hex,lane1_hex
```

convert it to `.sr` and `.dsl`:

```powershell
python scripts\board_parallel16_csv_to_sr.py captured_parallel16.csv captures board_capture
python skill\sr_to_dsview_fast.py captures\board_capture.sr -o captures\board_capture.dsl --decoder-json captures\board_capture_parallel16_decoder.json --force
```

To verify packet contents, also export byte order as:

```text
time_ps,byte_hex
```

Then run:

```powershell
python scripts\verify_board_test_stream.py captured_parallel8.csv
```

Expected pass shape:

```text
PASS board stream packets=<n> mix=<m> first_seq=<seq0> last_seq=<seqN> first_counter=0x.... last_counter=0x....
```

## After Counter Mode Passes

Only after `test_mode=1` passes on hardware:

```text
1. Switch to test_mode=0.
2. Feed low-speed known patterns into la_din_p[15:0].
3. Confirm channel order, sample order, and edge phase.
4. Increase input frequency gradually.
```

Do not use this 50 MHz board-test image as proof of the final 2 Gbps transport
path. It validates the current counter/IDES-bypass to encoder to 16-bit debug
output chain.

## 1G Selftest Encoder FIFO Dump

Use this target when the available external logic analyzer has only 16 channels.
It keeps the internal 1GS/s-equivalent counter path and encoder, then dumps the
encoder output FIFO through a low-speed 8-bit source-synchronous debug port.
This is not the final high-bandwidth transport. It is for confirming:

```text
counter source -> channel-major path -> IIR filter -> RAW/MIX encoder -> output FIFO -> 8-bit debug dump
```

Build:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_gowin_la_capture_1g4b_parlio_fifo_lq144.ps1
```

Program this file with Gowin Programmer:

```text
impl\pnr\fpga_la_capture_1g4b_parlio_fifo_lq144.fs
```

Latest timing result:

```text
target:       GW1N-4B / GW1N-LV4LQ144C6/I5
setup/hold:   0 / 0 violated endpoints
ides_pclk:    125.000 MHz constraint, 128.727 MHz actual
enc_clk:      62.500 MHz constraint, 78.476 MHz actual
BSRAM:        5/10
```

The 8-bit debug output uses low byte first for each 16-bit encoder word. The
logic analyzer should sample `par_d[7:0]` on the rising edge of `par_clk`, and
use `par_valid=1` to qualify bytes.

The debug output FIFO is a one-slot-empty 512-entry BSRAM ring, so its usable
capacity is 511 16-bit words. This keeps the FIFO control path short enough for
the 125 MHz validation clock; the default MIX selftest uses far less than this
capacity.

LQ144 wiring list from `constraints/la_capture_1g4b_parlio_fifo_lq144.cst`:

```text
LA channel       FPGA signal         LQ144 pin
----------       -----------         ---------
CH0              par_d[0]            142
CH1              par_d[1]            141
CH2              par_d[2]            140
CH3              par_d[3]            139
CH4              par_d[4]            138
CH5              par_d[5]            137
CH6              par_d[6]            136
CH7              par_d[7]            135
CH8              reset_n             97
CH9              par_clk             128
CH10             par_valid           126
CH11             status_lock         124
CH12             status_overflow     123
CH13             status_input_xor    122
GND              board GND           GND
```

Suggested analyzer setup:

```text
threshold:    board IO midpoint, normally 0.9 V for 1.8 V LVCMOS
clock:        external/source-synchronous, rising edge of par_clk
valid gate:   par_valid high
trigger:      reset_n rising edge, or status_lock high then par_valid rising edge
channels:     CH0..CH13 plus GND
samples:      enough for at least 398 bytes in default MIX mode
```

`reset_n` is the external active-low reset input on LQ144 pin 97. With the
button wired to pull this line low, trigger on the release rising edge to start
the analyzer near the beginning of the capture/encoder stream.

The same pin can be driven from DAPLink nRESET. OpenOCD/CMSIS-DAP
`DAP_ResetTarget` drives reset low for about 10 ms and then releases it high,
which can be used as both the FPGA reset and the analyzer trigger reference.

Reference simulation:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_1g4b_parlio_fifo_lq144_sim.ps1 -ForceRaw 0
powershell -ExecutionPolicy Bypass -File scripts\run_1g4b_parlio_fifo_lq144_sim.ps1 -ForceRaw 1
```

Expected pass shape:

```text
MIX: PASS 1g4b selftest packets=1 raw=0 mix=1 first_sample=0x0000 last_sample=0x01ff samples=512
RAW: PASS 1g4b selftest packets=1 raw=1 mix=0 first_sample=0x0000 last_sample=0x01ff samples=512
```

Generated default MIX reference files:

```text
wave\la_capture_1g4b_parlio_fifo_lq144\la_capture_1g4b_parlio_fifo_lq144.vcd
wave\la_capture_1g4b_parlio_fifo_lq144\la_capture_1g4b_parlio_fifo_lq144.sr
wave\la_capture_1g4b_parlio_fifo_lq144\la_capture_1g4b_parlio_fifo_lq144.dsl
wave\la_capture_1g4b_parlio_fifo_lq144\la_capture_1g4b_parlio_fifo_lq144_parallel8.csv
wave\la_capture_1g4b_parlio_fifo_lq144\la_capture_1g4b_parlio_fifo_lq144_parallel8_decoder.json
```
