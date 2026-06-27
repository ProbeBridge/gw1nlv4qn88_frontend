# FIFO HS, IDES References, and 1GS/s Capture Policy

Date: 2026-06-28

## FIFO HS Support on GW1N-LV4 QN88

Short answer: FIFO HS is supported by the installed Gowin IP metadata for the GW1N family, and a QN88-targeted generated FIFO HS probe completed PnR. However, the performance tables in the public FIFO HS guide should not be read as a QN88 timing guarantee.

Evidence checked:

- `C:\Gowin\Gowin_V1.9.12.03_x64\IDE\ipcore\FIFO_HS\fifo_hs.ipspec`
  - Lists `GW1N-*` as supported.
  - Therefore the IP generator declares support for GW1N-4 family devices, including the current `GW1N-LV4QN88C6/I5` part.

- `download/text/IPUG760E_Gowin_FIFO_HS_IP_User_Guide.txt`
  - The performance/resource tables use `GW1N-4-144` examples.
  - This is a published performance example, not proof that only 144-pin packages support FIFO HS.

- Tool probe:
  - Created a QN88 project with `create_project -pn GW1N-LV4QN88C6/I5`.
  - Ran `create_ipc -name fifo_hs -module_name FIFO_HS_QN88`.
  - Ran `generate_target [get_ips FIFO_HS_QN88]`.
  - The generated IPC records `target_device=gw1n4-004`, `BSRAM=true`, `SSRAM=false`.
  - The generated synthesis resource XML reports `Register=28`, `Lut=19`, `Bsram=1`.

- Minimal PnR probe:
  - Target: `GW1N-LV4QN88C6/I5`.
  - FIFO: QN88-generated default FIFO HS.
  - Result: PnR and bitstream completed.
  - Resource summary: Logic 28/4608, Register 33/3624, I/O Port 4/71, BSRAM 1/10 with one SDPB.
  - Timing summary: 0 setup violated endpoints, 0 hold violated endpoints under the simple 8.000 ns write clock and 12.500 ns read clock probe constraints.

Important caveat:

- Reusing the installed example FIFO_HS Verilog generated for a different sample project failed on QN88 with `ERROR (RP0007): There is no SSRAM resource in current device`.
- That failure came from using the wrong pre-generated example output. It is not a valid reason to reject FIFO HS on QN88.
- Production use must generate FIFO HS for the exact target device and selected BSRAM options, or use a controlled custom BSRAM async FIFO wrapper.

## IDES / DDR IP References Added

Additional IDES-related reference extracts were added under `download/ides/`:

- `download/ides/gowin_ddr.ipspec`
  - Copied from the installed Gowin DDR IP metadata.
  - Shows the `io_ddr` IP target module `Gowin_DDR`.
  - Lists `GW1N-4-*` support.

- `download/ides/gowin_ddr_help.html`
  - Copied from the installed Gowin DDR IP help.
  - Describes DDR IP options: mode, data width, ratio, IODELAY, and CLKDIV.

- `download/ides/README.md`
  - Summarizes how these files map to the current project.

Existing full official documents remain the primary source:

- `download/UG289E_Gowin_Programmable_IO_GPIO_User_Guide.pdf`
  - IDES8 description and clocking.
  - IDES8 performs 1:8 serial-to-parallel conversion.
  - `PCLK` is usually obtained from `FCLK/4`.

- `download/DS100E_GW1N_series_FPGA_Products_Data_Sheet.pdf`
  - Gearbox max serial rate.
  - For GW1N-4 C7/I6, 1:8/1:10 IDESx maximum serial input rate is listed as 1100 Mbps.

- `download/UG286E_Gowin_Clock_User_Guide.pdf`
  - CLKDIV reference.

Project instance:

- `src/gowin_ddr/gowin_ddr.ipc`
  - `target_device=gw1n4-004`
  - `DDR_MODE=Input`
  - `DATA_WIDTH=16`
  - `RATIO=8`
  - `CLKDIV=true`

- `src/gowin_ddr/gowin_ddr.v`
  - Instantiates one `CLKDIV` with `DIV_MODE="4"`.
  - Instantiates sixteen `IDES8` cells.

## 1GS/s Product Policy

The 1GS/s mode should not be described as guaranteed continuous lossless 16-channel capture.

Accepted policy:

- If the user needs guaranteed behavior at very high sample rates, the user should reduce channel count.
- A 1GS/s mode can still exist as an experience/advanced feature when the user knows that only a small number of channels are high-frequency or active.
- The system should not promise successful continuous sampling for arbitrary 16-channel high-entropy input at 1GS/s.
- When compression/output budget is exceeded, the FPGA must set an overflow flag in the frame header so the PC side can report the loss explicitly.

Reason:

- 16 channels at 1GS/s produce 2 GB/s raw input.
- With an 80 MB/s sustained ESP32-P4 PARLIO receive path, average output must be <=4% of raw input.
- This requires a 25:1 average compression ratio.
- RLE can meet this only for signals with long runs. It cannot guarantee lossless output for worst-case toggling data.

## Required Frame Header Behavior

Each frame header should carry explicit status bits, at minimum:

- `overflow`: frame payload was truncated, dropped, or could not represent all captured samples.
- `mode`: RLE/raw/truncated/metadata-only.
- `active_channel_mask`: channels enabled for this frame.
- `sample_rate_code`: selected sample rate or divider.
- `frame_seq`: monotonic frame sequence counter.
- `sample_count` or block count represented by the frame.

Recommended behavior:

- If RLE records exceed the frame budget, stop emitting more payload for that frame, set `overflow=1`, and close the frame cleanly.
- Do not silently wrap, overwrite, or emit ambiguous partial data.
- The PC decoder should treat any frame with `overflow=1` as visibly incomplete.

## Clocking Conclusion

The high-speed IDES clock and the fabric processing clock must be named distinctly in RTL and documentation:

- `ides_fclk`: high-speed IOLOGIC clock, e.g. 500 MHz for 1GS/s DDR-equivalent input.
- `sample_clk` / `ides_pclk`: IDES8 parallel output clock, normally `ides_fclk/4`, e.g. 125 MHz.
- `tx_clk`: PARLIO transmit clock.

RLE should run in the `sample_clk` domain as a 16-lane parallel update pipeline. It should not run in the 500 MHz `ides_fclk` domain.

## Next Implementation Impact

The next RTL pass should add frame header/status handling before optimizing compression:

1. Define a stable frame header word layout with overflow/status bits.
2. Add frame-budget counters to the RLE/frame writer.
3. Add simulation cases for incompressible input and assert that overflow is marked in the emitted frame header.
4. Add PC-side/sigrok/HBView-visible decode expectations so overflow is visible during waveform inspection.
5. Generate exact QN88 FIFO HS variants only from the target device settings if FIFO HS is used in production.
