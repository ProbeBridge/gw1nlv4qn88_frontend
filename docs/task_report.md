
## LA frontend 16bit implementation and topology fix

- Time: 2026-06-27 17:50:04
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Downloaded official Gowin documents into download/ and extracted text into download/text/. Fixed the implementation topology so sample_major and channel_major remain internal datapath signals from IDES/transpose into the RLE placeholder; the Gowin top module now exposes only din[15:0], fclk, reset, calib, pclk, and probe[7:0]. Ran Gowin implementation for the 16bit IDES8 path with top la_frontend_16bit_impl_top. PnR completed and generated bitstream. Resource result: Logic 85/4608 (2%), Register 136/3624 (4%), IO Port 28/71 (40%), IOLOGIC 32/56 with 16 IDES8, CLKDIV 1/6. Timing result is not final because no SDC clock constraints were present; Gowin warned fclk and generated pclk clock were not created. 1bitx16 comparison is not complete: existing generated Gowin IP modules both use module name Gowin_DDR, so distinct generated IP names are required. Official Tcl docs show create_ipc/generate_target flow, but a temporary io_ddr CLI probe returned license verification failed before command validation; do not hand-edit generated IP as a substitute.

## Transpose simulation

- Time: 2026-06-27 17:53:25
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Installed Icarus Verilog and ran scripts/run_transpose_sim.ps1. Result: PASS la_sample_to_channel_major. The testbench covers zero, all-ones, fixed patterns, and 128 random sample-major frames against the expected channel-major transpose relation channel_major[ch*8+bit] = sample_major[bit*16+ch].

## 16bit constrained timing pass

- Time: 2026-06-27 18:10:50
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Added constraints/la_frontend_16bit.sdc and referenced it from fpga_la_frontend_16bit.gprj. The SDC constrains fclk at 10.000 ns and pclk at 40.000 ns on net pclk_d. Reran Gowin implementation for the 16bit variant with gw_sh.exe; synthesis, placement, routing, timing analysis, and bitstream generation completed. The previous TA1132 uncreated-clock warnings for fclk and generated pclk are no longer present. Resource result remains Logic 85/4608 (2%), Register 136/3624 (4%), IO Port 28/71 (40%), IOLOGIC 32/56 with 16 IDES8, CLKDIV 1/6. Timing paths report worst setup slack 26.434 ns and worst hold slack 1.328 ns under this clock-only baseline. Reran scripts/run_transpose_sim.ps1; result PASS la_sample_to_channel_major. Remaining timing work: add board-level pin/input/output delay constraints when board timing is known.

## 1bitx16 implementation comparison

- Time: 2026-06-27 18:19:40
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Confirmed src/gowin_ddr_input1bit/gowin_ddr.v is the existing 1-bit IDES8 IP. Updated the 1bitx16 wrapper to instantiate that Gowin_DDR module 16 times and generate the shared pclk with a wrapper-level CLKDIV DIV_MODE=4. Updated fpga_la_frontend_1bitx16.gprj to reference only the 1-bit IP plus RTL files and added constraints/la_frontend_1bitx16.sdc with fclk 10.000 ns and pclk 40.000 ns on pclk_d. Ran scripts/run_gowin_impl.ps1 -Variant 1bitx16; synthesis, placement, routing, timing analysis, and bitstream generation completed with no WARN/ERROR lines in reports/gowin_1bitx16/gw_sh.log. Result: Logic 84/4608 (2%), Register 136/3624 (4%), IO Port 28/71 (40%), IOLOGIC 32/56 with 16 IDES8, CLKDIV 1/6. Timing paths report worst setup slack 26.346 ns and worst hold slack 1.281 ns. Compared to 16bit baseline, 1bitx16 saves only 1 LUT and does not reduce registers, IO, IOLOGIC, CLKDIV, or timing risk. Current recommendation: keep 16bit generated IP as the simpler baseline unless later board/IP constraints expose a specific reason to prefer 1bitx16.

## GW1N-LV2 RLE and PARLIO streaming plan

- Time: 2026-06-27 19:38:37
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

For a possible GW1N-LV2 QN88 target, reserve two BSRAM blocks for SPI-to-SWD bridge FIFOs: one TX command FIFO from ESP32-P4 to FPGA and one RX result FIFO from FPGA to ESP32-P4. Keep the logic-analyzer output path as FPGA source-synchronous clk + 16-bit data into ESP32-P4 PARLIO RX, assuming the P4 side can continuously receive about 80 MB/s and therefore does not need FPGA-side backpressure. Recommended RLE architecture: keep 8-bit channel byte as the compression unit, use streaming per-channel RLE state in FFs, and optionally spend one remaining BSRAM as a 16-bit RLE record FIFO to trade FF/register pressure for BSRAM. Do not use large raw-block ping-pong buffers or PARLIO deep FIFOs on LV2. Expected RLE shape: IDES/transpose -> 16-channel byte RLE state -> record writer -> optional 1x BSRAM record FIFO -> 16-bit PARLIO streamer. Compared with a no-FIFO streaming encoder, the 1-BSRAM record FIFO may not greatly reduce LUTs, but should reduce FF/register queueing and make burst record scheduling cleaner. Current recommendation for LV2: 16bit IDES baseline, 8-bit streaming RLE, at most 1 BSRAM for RLE records, 2 BSRAM reserved for SWD TX/RX FIFOs, no PARLIO BSRAM FIFO.

## GW1N-LV2 QN88 official documentation reassessment

- Time: 2026-06-27 19:54:33
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Downloaded and reviewed official Gowin documents for the GW1N-2 / GW1N-LV2 QN88 reassessment. Local PDFs and extracted text are under download/ and download/text/. Key document-backed facts: DS100E Table 1-1 lists GW1N-2 as 2304 LUT4s, 2016 FFs, 18Kbit SSRAM, 72Kbit BSRAM total, 4 BSRAM blocks, 96Kbit user flash, no multipliers/DSP, one hard MIPI D-PHY RX core, one PLL, and 1.2V LV core. DS100E Table 1-2 lists QN88 as 58 maximum user I/Os and 17 true LVDS pairs for GW1N-2. DS100E Table 1-3 lists QN88 as supporting JTAG, I2C, Autoboot, SSPI, MSPI, Dual Boot, Serial, and CPU configuration modes, with the DS100 note that GW1N-2 loading frequency is only 2.5MHz when MODE[2] is fixed high. UG171E confirms QN88 has LV and UV variants; for the LV version VCC is 1.14V to 1.26V, VCCIO0..5 are 1.14V to 3.6V, VCCD/VCCIOD are internally shorted and are 1.14V to 1.26V, VCCX is 1.71V to 3.6V, and if the hard MIPI core is unused VCCD/VCCIOD may be left floating or tied to 1.2V. UG171E also notes EPAD to GND is strongly recommended and GCLKT, not GCLKC alone, is the single-ended global clock input. UG285E confirms each BSRAM can be used as 16Kbit or 18Kbit, including 1K x 16 and 1K x 18 configurations, and dual/semi-dual port modes have independent read/write clocks. UG285E also warns that true dual-port simultaneous read/write of the same address is not allowed and read-before-write in dual-port mode is not supported on 55nm devices, so FIFO wrappers must avoid ambiguous same-address access. UG289E confirms GW1N-2 is listed for IDES8 support and describes IDES8 as a 1-to-8 deserializer. UG286E confirms CLKDIV support for GW1N-2. ER172 lists production version A errata: SSPI mode not supported yet, with detail saying QN48/QN48M packages, and I2C background upgrade eFlash not supported yet. This appears mostly relevant to configuration/update strategy rather than the user SPI-to-SWD datapath, but the chip version/package should be checked.

Updated assessment for GW1N-LV2 QN88: the 3-BSRAM allocation remains the right default if LV2 is chosen: 1 BSRAM for SPI-to-SWD TX command FIFO, 1 BSRAM for SWD RX result FIFO, and 1 BSRAM for an RLE record FIFO. The fourth BSRAM should be held as reserve rather than planned into the primary datapath. The RLE FIFO should be an 18-bit wide record FIFO (1K x 18, or 512 two-word records if using two words per record) and must remain a record/burst smoother, not a raw sample buffer and not backpressure. No PARLIO BSRAM FIFO should be added because the ESP32-P4 PARLIO RX path is assumed to sustain 80 MB/s. The RLE unit should still use 8-bit channel bytes as the compression granularity; larger 16/24/32/48/64-bit groups can be frame/packing choices at the output layer, not separate wide compare state, because wider state increases LUT/FF pressure on LV2.

The main risk is not BSRAM but LUT/FF closure. Current LV4 baseline is only 85 LUT / 136 REG for IDES8 plus transpose placeholder, but a real SPI-to-SWD batch engine, command parser, trigger matcher, RLE encoder, record FIFO control, and PARLIO streamer are likely in the rough range of 1500-2700 LUT and 1200-2400 FF before PnR. Since GW1N-2 has only 2304 LUT and 2016 FF, the upper end does not fit. Therefore the LV2 plan must be kept intentionally narrow: no full CMSIS-DAP implementation in FPGA, no adaptive/multiformat RLE, no large trigger sequencer, no raw block buffers, and no extra FIFO layers. Recommended next engineering step is to create a GW1N-LV2 QN88 implementation target with skeleton modules for SPI-to-SWD FIFOs, a minimal SWD batch executor, trigger bit insertion, 1-BSRAM RLE record FIFO, and 16-bit PARLIO output, then run Gowin PnR early to replace these estimates with device-specific numbers. The existing LV4 16-bit IDES8 result is a useful baseline, but the 16-bit generated IP should be regenerated or at least rebuilt against GW1N-2/QN88 before relying on compatibility.

## LV2 skeleton with JTAG-capable SWJ bridge

- Time: 2026-06-27 20:46:59
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Updated the LV2 resource skeleton and design notes after adding JTAG support to the SPI-to-SWD bridge plan. The bridge is now treated as SPI-to-DAP/SWJ: the same SPI command FIFO and result FIFO can carry SWD and JTAG batch words. SWD uses SWCLK plus bidirectional SWDIO; JTAG reuses TCK/TMS and adds TDI/TDO, so the LV2 top-level resource skeleton now includes jtag_tdi and jtag_tdo. The skeleton is still a resource-fit model, not a complete protocol implementation.

Removed the earlier rationale for package-level probe pins from the design direction. RLE correctness should be verified in simulation by producing waveform/packet traces and decoding them with sigrok-compatible tooling, not by spending FPGA package pins on debug probes. The LV2 skeleton exposes only real interfaces: 16 capture inputs, fclk/reset, SPI, SWJ/JTAG target pins, pclk, and 16-bit PARLIO data.

Ran scripts/run_gowin_lv2_skeleton.ps1 on GW1N-LV2QN88C7/I6 (GW1N-2C QFN88-LV). The script enables Gowin dual-purpose JTAG/SSPI/MSPI/I2C pins as GPIO because JTAG support plus 16-bit PARLIO exceeds the 43 regular-I/O default. PnR, timing, bitstream generation, and power analysis completed. Resource result: Logic 522/2304 (23%), LUT/ALU 498 with 428 LUT and 70 ALU, logic FF 408/2016 (21%), I/O Port 45/58 (78%), IOLOGIC 32/55 with 16 IDES8, BSRAM 3/4 with 3 SDPX9B, CLKDIV 1/8. Timing result: 0 setup violated endpoints, 0 hold violated endpoints, pclk constrained at 25 MHz with reported Fmax 63.066 MHz. Important warning: PR1118 says that when both JTAG pins and JTAGSEL_N are used as GPIO, the board/design must account for the logic relationship between MODE pins, JTAG pins, and JTAGSEL_N. This is a board-level configuration risk, not a PnR failure.

Updated practical conclusion: LV2 can fit the early skeleton with 3 BSRAM FIFOs and JTAG-capable SWJ pins, but IO and bank placement are now tight. The temporary pinout uses 45 user I/Os and fills bank 0 and bank 1, so final PCB pin planning must be done before relying on this package. The fourth BSRAM remains reserve. The next implementation step should be a real SWJ command format plus simulation tests that generate VCD/sigrok-readable traces for SWD, JTAG, trigger header marking, and RLE frame/record decoding.

## Simulation protocol decode flow

- Time: 2026-06-27 20:58:18
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Added the first simulation-based protocol decode flow so debug pins are not used for RLE observation. The flow now produces VCD waveforms and machine-decodable CSV traces, then checks decoded protocol content against deterministic expected data.

Implemented src/rtl/la_rle_stream_encoder.v as a simulation-oriented 16-bit PARLIO/RLE stream encoder. It emits RLE records as two 16-bit words: 0xA... record header followed by 0x5Axx value word. Trigger is no longer embedded in an arbitrary RLE record; it is emitted as an independent 0xF001 control mark so the PC-side frame/header layer can handle trigger annotation separately from compression records.

Added sim/tb_la_rle_stream_encoder.v and scripts/run_rle_sim.ps1. The testbench writes reports/sim/tb_la_rle_stream_encoder.vcd, reports/sim/tb_la_rle_stream_encoder_words.csv, and reports/sim/tb_la_rle_stream_encoder.sr. scripts/verify_rle_records.py decodes the output stream and checks it against the expected channel-major input pattern. Result: PASS RLE events: 81 records, 1 trigger marks.

Added sim/tb_protocol_trace.v and scripts/run_protocol_trace_sim.ps1 for the broader protocol trace requested by the user. The testbench exports one VCD containing SPI input, IDES8-equivalent channel-major frames, SWD/JTAG pins, and PARLIO/RLE output. It also writes protocol_spi.csv, protocol_ides8.csv, protocol_swj.csv, and protocol_parlio.csv. scripts/decode_protocol_trace.py decodes and cross-checks: SPI input commands, IDES8-equivalent channel-major frames and trigger, SWD shifted word, JTAG TMS/TDI/TDO, and RLE/PARLIO events. Result: PASS protocol trace decode: SPI, IDES8-equivalent, SWD, JTAG, RLE/PARLIO. It also emits reports/sim/protocol_parlio.sr for PulseView/sigrok inspection. PulseView is installed at C:\Program Files (x86)\sigrok\PulseView\pulseview.exe, but this Windows package does not include sigrok-cli, so the automated path currently uses Python decoders as the deterministic oracle and emits .sr artifacts for manual PulseView inspection.

Important next step: replace the current protocol trace generator with the real bridge RTL as it is implemented. The decoder scripts should remain as the regression oracle: input SPI decode, IDES8/transpose decode, SWD/JTAG decode, and PARLIO/RLE decode must all agree on the same expected operation stream.

## LV4 RLE buffer skeleton simulation and PnR

- Time: 2026-06-28 06:47:11
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Changed the active resource target back to GW1N-LV4 QN88. Wrote `report/2026-06-28_lv4_rle_buffer_plan.md` with the agreed LV4 plan: raw ping-pong buffers, RLE/staging path, frame FIFO, PARLIO TX, and SWJ FIFOs. The report records the 400 MB/s raw input estimate at fclk=100 MHz / pclk=25 MHz and the required average compression ratio of 20% or better for continuous 80 MB/s PARLIO output.

Added a first LV4 RLE resource skeleton and simulation flow. The main simulation does not instantiate Gowin IDES8; it generates equivalent IDES `sample_major/q[127:0]` frames, transposes them to channel-major form, then exercises raw ping-pong buffering, RLE statistics/staging skeleton, frame FIFO, and PARLIO TX output. Generated key waveform/capture artifacts under `caputure/lv4_skeleton/`, including VCD, PARLIO CSV, `.sr`, `.dsl`, and sigrok-cli decoded text files. The `.dsl` files are generated with `D:\hbpn\tools\sr_to_dsview_fast.py` and embed HBView/DSView built-in `parallel` decoder JSON; no custom PARLIO decoder is used.

Simulation result: `PASS tb_lv4_rle_resource_skeleton`. The generated PARLIO lo/hi `.sr` and `.dsl` files each contain 4288 samples. `sigrok-cli` built-in `parallel` decoder successfully produced `decoded_parlio_lo.txt` and `decoded_parlio_hi.txt`.

Ran Gowin implementation for `fpga_la_frontend_lv4_rle_skeleton.gprj` with top `la_lv4_rle_resource_skeleton_top`. PnR and bitstream generation completed. Resource result: Logic 1070/4608 (24%), Register 916/3624 (26%), IO Port 48/71 (68%), IOLOGIC 32/56 with 16 IDES8, BSRAM 6/10 with 6 SDPX9B, CLKDIV 1/6. The current PnR validates area direction but not timing signoff: timing analysis reports 21 setup-violated endpoints and 293 hold-violated endpoints because the rough skeleton still mixes fclk-side raw-buffer writes with pclk-side emission without final CDC constraints or a disciplined handshake. Two second-stage placeholder FIFOs were optimized away, so the full planned 8-BSRAM budget still needs a follow-up resource pass with real FIFO cascading or forced use.

## LV4 CDC timing closure plan

- Time: 2026-06-28 07:21:11
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Explained CDC as clock-domain crossing between fclk capture/RLE logic and pclk PARLIO transmit logic. Current LV4 skeleton timing violations come from rough cross-domain raw-buffer emit/control paths and incomplete CDC constraints. Recommended next implementation keeps raw ping-pong and RLE entirely in fclk, writes final 16-bit frame words into an async frame FIFO, and lets pclk PARLIO read only that FIFO. Next pass should refactor into explicit fclk modules, async frame FIFO, and pclk TX module; add randomized clock-ratio CDC simulation; update SDC with async clock grouping/false paths for CDC; rerun sim and Gowin timing.

## LV4 maximum FCLK and RLE clocking assessment

- Time: 2026-06-28 07:34:06
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Added Gowin FIFO IP references IPUG105 and IPUG760 to download/ and extracted text into download/text/. Reviewed DS100 gearbox timing and UG289 IDES8 clocking. For GW1N-4 C7/I6, DS100 lists 1:8/1:10 IDES maximum serial input rate as 1100 Mbps, so 1 Gsample/s per channel is plausible at the device-spec level but still requires IO standard, pin placement, SI, and timing validation. UG289 states IDES8 PCLK is usually FCLK/4, so a 1 Gsample/s target corresponds to ides_fclk=500MHz but sample-side fabric clock=125MHz. RLE should not run at 500MHz; it should run as a 16-lane parallel update pipeline at the IDES parallel output clock. At 16ch 1 Gsample/s raw input is 2 GB/s, so an 80 MB/s PARLIO path requires <=4 percent average output, meaning overflow/truncation or triggered-window policy is mandatory for incompressible data.

## FIFO HS QN88 support, IDES docs, and 1GS/s overflow policy

- Time: 2026-06-28 07:45:12
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Checked FIFO_HS IP support for GW1N-LV4 QN88. The installed fifo_hs.ipspec declares GW1N-* supported; IPUG760 tables use GW1N-4-144 as performance examples, not as the only supported package. A copied pre-generated FIFO_HS example failed on QN88 because it inferred SSRAM unavailable on the target, so example outputs must not be reused across devices. Generated a fresh FIFO_HS_QN88 IPC under a QN88 project; target_device=gw1n4-004, BSRAM=true, SSRAM=false, generated successfully. A minimal QN88 PnR probe using the generated FIFO_HS completed bitstream with 1 BSRAM and 0 setup/hold violated endpoints under simple probe clocks. Added IDES/DDR IP reference extracts under download/ides from the installed Gowin DDR IP metadata and help. Recorded the accepted 1GS/s policy: users should reduce channel count for guaranteed capture; full-rate mode may be an advanced/experience feature when only few channels are high frequency; on compression/output overflow the frame header must carry an overflow flag for PC-side reporting.

## ESP32-P4 CSI RX and Gowin FPGA CSI TX assessment

- Time: 2026-06-28 08:01:37
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Downloaded and archived ESP32-P4 CSI documents, a full shallow ESP-IDF clone, an IDF CSI/DMA source snapshot, Gowin MIPI D-PHY RX/TX Advance, DSI/CSI-2 TX, and DSI/CSI-2 RX documents. Added installed Gowin MIPI IP metadata/help snapshots under download/gowin_mipi/installed_ip_snapshot. Wrote report/2026-06-28_esp32p4_csi_fpga_tx_assessment.md.

Key conclusion: ESP32-P4 CSI RX is 2 lanes at up to 1.5 Gbps/lane, about 375 MB/s raw before CSI-2 packet overhead. Given the user-provided P4 DMA2D-to-PSRAM benchmark of 600-700 MB/s, P4 memory movement should not be the first bottleneck. ESP-IDF exposes custom CSI-2 data type 0x30..0x37 and 8bpp-style receive configuration, so LA frames can be transported as fixed-size byte containers with headers, CRC, payload_len, and overflow/drop flags.

FPGA direction: keep capture/RLE/frame builder, replace or augment PARLIO output with frame FIFO -> CSI containerizer -> Gowin MIPI DSI/CSI-2 TX IP in CSI-2 mode -> Gowin MIPI D-PHY TX Advance 2-lane 8:1 -> ESP32-P4 CSI RX. Start at 800 Mbps/lane, then validate 1.0, 1.2, and 1.5 Gbps/lane. Main blocker is not P4 bandwidth but exact GW1N-LV4 QN88 MIPI IO/package/board feasibility. Next task should generate the exact QN88 Gowin MIPI IP and build a minimal PnR/link probe before committing the full LA path to CSI.

## QN88 MIPI TX probe and LV4 timing closure

- Time: 2026-06-28 08:30:55
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Built and ran a QN88 MIPI TX probe and fixed the previous LV4 RLE skeleton timing closure issue. LV4 RTL change moved raw buffer read/write control into the pclk domain and removed the fclk-domain pclk edge detector that caused fclk/pclk timing paths through raw BSRAM. scripts/run_lv4_skeleton_sim.ps1 now regenerates VCD, CSV, SR, DSL, and sigrok-cli built-in parallel decoder text in one run. Simulation result: PASS tb_lv4_rle_resource_skeleton. Gowin LV4 skeleton PnR result: bitstream completed, 0 setup violated endpoints, 0 hold violated endpoints, Logic 1066/4608, Register 881/3624, IO 48/71, IOLOGIC 32/56 with 16 IDES8, BSRAM 6/10.

Added QN88 MIPI TX probe files: generated ELVDS MIPI_TX_QN88 IP snapshot, mipi_tx_qn88_probe_top, constraints, project, and scripts/run_gowin_mipi_tx_qn88_probe.ps1. The script attempted true MIPI IO for MIPI_TX_QN88; Gowin reported MIPI IO out of range for Lane0/Lane1 and generated ELVDS instead. The DSI/CSI-2 TX packetizer create_ipc did not produce a usable IPC/properties through Tcl despite installed metadata. ELVDS D-PHY TX PnR completed with 0 setup/hold violations at 1.25 ns clk_bit constraints, using 31 logic, 24 registers, 17 IO, 6 IOLOGIC including 3 OSER8, and 0 BSRAM.

Critical decision: Do not proceed with direct FPGA CSI TX to ESP32-P4 CSI RX on current GW1N-LV4 QN88. The P4 CSI bandwidth remains attractive, but this exact QN88 target does not expose true MIPI IO TX through Gowin MIPI_TX_Advance; PnR reports HS outputs as LVCMOS33D/ELVDS-style, not P4-compatible MIPI D-PHY. Keep PARLIO as the reliable current link, or choose a MIPI-capable package/device or external MIPI bridge for a CSI variant.

## GUI CSI TX IP probe

- Time: 2026-06-28 09:20:31
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Reviewed GUI-exported MIPI_DSI_CSI2_TX_Top and MIPI_TX_Advance_Top, added a minimal CSI TX packetizer-to-DPHY probe, ran Gowin implementation at 100 MHz, 70 MHz, and 66.667 MHz byte clock profiles. The 100 MHz profile failed timing with 150 setup endpoints and byteclk Fmax 73.227 MHz; 70 MHz remained marginal with one -0.009 ns setup violation; 66.667 MHz closed timing with 0 setup/hold violations and byteclk Fmax 70.521 MHz. Report written to report/2026-06-28_gui_csi_tx_ip_probe.md.

## CSI clock-lane LP and timing closure analysis

- Time: 2026-06-28 11:49:14
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Added a clock-lane-LP MIPI TX Advance probe using MIPI_TX_Advance_Top2. Verified the LP-clock GUI packetizer path closes at 66.667 MHz byteclk with byteclk Fmax 74.338 MHz, 0 setup/hold violations, and worst setup slack +1.548 ns. The 100 MHz stress point still fails inside the encrypted Gowin MIPI_DSI_CSI2_TX_Top packetizer BSRAM/FIFO control path, so clock-lane LP is required for protocol compatibility but not a timing fix. Recommended baseline is 66.667 MHz for bring-up, with a custom LA-specific CSI-2 packetizer feeding MIPI_TX_Advance_Top2 for 100 MHz+ targets.

## I_BYTE_CLK 50 MHz default and bandwidth

- Time: 2026-06-28 11:59:05
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Checked Gowin MIPI DSI/CSI-2 TX and D-PHY TX Advance documents. IPUG1037 lists I_BYTE_CLK Frequency as 10.0 to 160.0 MHz and describes it as the reference for converting D-PHY timing parameters, so the GUI default 50 MHz is not a hard stable-frequency limit. For the current 2-lane 8:1 export, 50 MHz gives 16 bits per byte clock, i.e. 100 MB/s theoretical CSI long-packet payload input. Effective encoded LA payload approaches 100 MB/s with large frames, about 99.32 MB/s for 2048-byte CSI-framed payloads ignoring D-PHY transition gaps. Current measured project timing remains: 66.667 MHz closes, 100 MHz fails inside encrypted Gowin packetizer BSRAM/FIFO control path.

## 100 MHz MIPI TX closure options

- Time: 2026-06-28 12:03:37
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Answered whether disabling the rest of the LA design could make 100 MHz byte clock pass. The current fpga_csi_tx_gui_ip_lpclk_probe project is already a minimal MIPI-only implementation containing MIPI_DSI_CSI2_TX_Top, MIPI_TX_Advance_Top2, a tiny fixed payload wrapper, and SDC. The 100 MHz failure therefore is not caused by LA/RLE/frame logic. Recommended routes are: try reduced-feature packetizer variants only as a quick check, use 16:1 mode at lower fabric clock if the GUI supports it for GW1N-LV4QN88, or replace the encrypted Gowin packetizer with a small pipelined LA-specific CSI-2 formatter feeding MIPI_TX_Advance_Top2 directly.

## D-PHY timing parameters and custom packetizer rationale

- Time: 2026-06-28 12:10:00
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Explained that TLPX/THS-PREPARE/THS-ZERO/THS-TAIL/THS-EXIT are D-PHY TX transition timing parameters converted to cycles from I_BYTE_CLK. They can reduce per-packet LP/HS overhead if shortened within spec, but they do not change the payload lane rate or fix the observed 100 MHz fabric timing failure. The current critical path is inside encrypted MIPI_DSI_CSI2_TX_Top from BSRAM/FIFO output to packetizer counter/offset control registers. The custom LA-specific packetizer differs by removing generic DSI/video/multi-mode buffering and using a fully pipelined streaming CSI-2 formatter feeding MIPI_TX_Advance_Top2, with every BSRAM/FIFO output registered before control decisions.

## Custom CSI-2 packetizer 100 MHz probe

- Time: 2026-06-28 12:30:14
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Implemented a minimal LA-specific CSI-2 packetizer feeding MIPI_TX_Advance_Top2 directly, without Gowin MIPI_DSI_CSI2_TX_Top. Simulation passed and checker confirmed 78 CSI-2 bytes for FS + custom long packet + CRC + FE. Exported key waveforms to caputure/csi2_la_packetizer as VCD, CSV, SR, and DSL with built-in parallel decoder configuration. Gowin PnR for GW1N-LV4QN88C6/I5 at 100 MHz byteclk completed bitstream with 0 setup and 0 hold violated endpoints, byteclk Actual Fmax 129.361 MHz, worst setup slack +2.270 ns, worst hold slack +0.708 ns, resource 239 logic, 112 registers, 3 OSER8, 0 BSRAM. This confirms the encrypted Gowin CSI packetizer was the 100 MHz fabric timing bottleneck; remaining risk is hardware/electrical validation of the QN88 D-PHY/ELVDS-style output path to ESP32-P4 CSI RX.

## TLVDS vs ELVDS byteclk sweep

- Time: 2026-06-28 13:51:33
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Added and evaluated the user-exported TLVDS MIPI_TX_Advance variant. TLVDS initially failed because QN88 has only 11 true-LVDS output pairs and none in Bank0; fixed this by constraining HS_CLK to 17/18, HS_DATA0 to 19/20, and HS_DATA1 to 25/26 in Bank2, while moving LP/control/debug pins away from Bank2 true-LVDS resources. TLVDS now PnR passes at 100, 110, and 115 MHz. Timing sweep result: 100 MHz is the recommended baseline; TLVDS 115 MHz passes with only +0.057 ns setup slack and is too marginal; 125 MHz and above fail setup timing in byteclk packetizer CRC/control paths. 200 MHz is not a realistic target because 8:1 mode would be 1.6 Gbps/lane, above Gowin GPIO soft-DPHY 1.2 Gbps/lane guidance and above ESP32-P4 CSI RX target, and it also fails fabric timing. Conclusion: use TLVDS over ELVDS for the QN88 CSI experiment if the board can route the fixed true-LVDS Bank2 pairs and the external MIPI emulation network is acceptable; keep 100 MHz byteclk for bring-up.

## Pipelined CSI2 packetizer timing closure

- Time: 2026-06-28 14:14:22
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Implemented a pipelined CSI-2 LA packetizer: payload prefetch/skid, registered payload_ready, parallel CRC16 equations, precomputed ECC, emit output stage, frame_number_tx, and narrowed payload counter. Simulation passed and regenerated VCD/CSV/SR/DSL in caputure/csi2_la_packetizer. Gowin PnR: TLVDS 125 MHz passed with Fmax 130.389 MHz and worst slack +0.331 ns; TLVDS 130 MHz passed with +0.085 ns; TLVDS 150 MHz failed; ELVDS 125/150 failed in this run and is not the recommended QN88 path. Recommended CSI TX byteclk remains TLVDS 125 MHz.

## CSI resource and 1.5G lane limit assessment

- Time: 2026-06-28 14:35:42
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Evaluated current TLVDS CSI TX probe resource usage and ESP32-P4 1.5G/lane feasibility. Current TLVDS 125 MHz uses 253/4608 logic (6%), 163/3624 FF (5%), 177/2304 CLS (8%), 18/71 IOs (26%), 6/56 IOLOGIC (11%), 3 OSER8, and 0 BSRAM. Resource capacity is not the blocker; timing and OSER/TLVDS serial rate are. ESP32-P4 CSI supports 2 lanes up to 1.5 Gbps/lane and IDF PLL ranges cover 1450-1500 Mbps, but GW1N-LV4QN88 C6/I5 current TLVDS soft-DPHY reaches a practical 125 MHz byteclk / 1.0 Gbps/lane point, 130 MHz is marginal, and 150 MHz fails. Reaching P4 1.5G x2 would require 187.5 MHz byteclk in 8:1 mode and exceeds current LV4/TLVDS capability; recommendation remains TLVDS 125 MHz and focus on RLE/frame FIFO/P4 RX integration.

## GCLK pin reservation plan

- Time: 2026-06-28 16:07:57
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

The current TLVDS CSI TX probe consumes all package GCLK pins because it exposes byteclk, clk_bit, and clk_bit_90 as top-level external clock inputs and constrains them to pins 11, 52, and 35. This is only acceptable for a focused timing/resource stress probe.

Final LA integration must reserve at least one package GCLK pin for an external active oscillator or precision sample reference, because the LA sample-rate accuracy must come from that external reference. The final top should use a single external reference clock such as osc_ref/sample_ref, then generate MIPI sclk/byteclk, clk_bit, and clk_bit_90 internally through the MIPI TX internal PLL or a Gowin PLL/clock wrapper. Top-level board pins for clk_bit and clk_bit_90 must be removed from the final design.

Target final package GCLK rule: prefer 1/3 used, allow 2/3 only after explicit review, reject 3/3. The earlier 125 MHz TLVDS packetizer timing result remains useful as a byte-clock stress result, but the GCLK pin usage from that probe is not a valid final integration resource result. Next step is a single-reference-clock integration probe and PnR rerun.

## GW1N-4 QN88 pinout and next steps

- Time: 2026-06-28 16:25:13
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Added official UG105E GW1N-4 Pinout PDF and XLSX to download/, extracted PDF text to download/text/, and generated derived QN88 CSV files from the main pin-list tables under download/derived/. The official Gowin database lists both PDF and XLSX for UG105 version 1.8.5E. The official XLSX is now present in the repo and is the preferred table source; the PDF-derived and XLSX-derived CSVs agree on the QN88 facts used for planning.

Key QN88 facts from UG105: 71 user I/O rows; bank distribution is Bank0 20, Bank1 15, Bank2 23, Bank3 13. Single-ended global-clock candidates are only GCLKT pins 11 (GCLKT_6, Bank3), 35 (GCLKT_4, Bank2), and 52 (GCLKT_3, Bank1). UG105 notes GCLKC is not a global clock when used single-ended, so pins 36 and 51 are not extra single-ended GCLK inputs. Recommended external active oscillator/sample reference pin is 11 because it preserves Bank2 TLVDS pairs and avoids consuming the Bank1 true-LVDS pair 52/51.

True-LVDS pair budget from the derived QN88 table: 11 complete pairs total: Bank1 has 2, Bank2 has 7, Bank3 has 2. The current TLVDS CSI probe fixed HS clock/data pairs to 17/18, 19/20, and 25/26, which is a good Bank2 placement, but the synthetic probe also consumed GCLK pins 11/52/35 as byteclk/clk_bit/clk_bit_90. That must not continue into final integration.

Recommended next step: build a QN88 pin-budget integration probe with exactly one external clock, osc_ref/sample_ref on pin 11, and internally generated MIPI byte/bit/90-degree clocks through MIPI TX internal PLL or a Gowin PLL wrapper. The probe should include 16 LA inputs, reset/control, ESP32-P4 control pins, fixed TLVDS CSI HS pins, required CSI LP pins/resistor-network assumptions, and a minimal packetizer/static payload source. Do not add broad debug buses. Continue the CSI path only after this probe closes PnR with package GCLK usage reduced to 1/3 or explicitly reviewed 2/3; otherwise return to LV4 PARLIO as the reliable product baseline and keep CSI/TLVDS experimental.

## LQ144 board-test capture path

- Time: 2026-06-30 11:14:25
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Added a dedicated `la_capture_board_test_lq144` target for real board bring-up. The path is `20 MHz osc -> rPLL 200 MHz -> Gowin IDES8/CLKDIV -> pclk 50 MHz -> sample-major/channel-major -> 64-frame ping-pong raw buffer -> RAW/RLE mix encoder -> 8-bit strobed parallel output`. Runtime `test_mode=1` bypasses the IDES8 output with a pclk-domain 16-bit counter pattern so the PC logic analyzer can verify the downstream buffer/encoder/output path first; `test_mode=0` selects real IDES8 samples. Simulation passed and generated VCD/SR/DSL under `wave/la_capture_board_test_lq144`; the decoder reconstructed 3 RLE packets and the counter sequence. Gowin PnR for GW1N-LV4LQ144C6/I5 completed bitstream with 0 setup and 0 hold violated endpoints. Resource result: Logic 1966/4608, Register 1320/3756, I/O 60/120, IOLOGIC 32/100 with 16 IDES8, BSRAM 8/10, CLKDIV 1/6, rPLL 1/2. Timing result: `ides_pclk` constrained to 50 MHz, actual Fmax 61.553 MHz, worst setup slack +3.754 ns.

The LQ144 CST reserves 16 TLVDS-capable P/N LA pairs, with the current IDES8 IP sampling the P-side pins directly and N-side pins held as threshold/reference placeholders. MIPI LP placeholders are constrained to Bank0, and MIPI HS placeholders are constrained to adjacent Bank1 TLVDS-capable pairs. The current electrical IO type remains LVCMOS18, so this is not yet a true TLVDS input electrical validation. In `test_mode=1`, capture is intentionally paused between blocks while the encoder drains; this is a stable board-test mode, not a continuous full-rate no-overflow proof.

## LQ144 1GS/s-equivalent downstream self-test

- Time: 2026-06-30 12:32:00
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Added `la_capture_1g4b_selftest_lq144` to validate the downstream chain without real IDES8 input sampling. The path is `50 MHz osc on IOR9A -> rPLL 500 MHz -> CLKDIV/4 pclk 125 MHz -> pclk-domain 16-bit counter expanded to 8 samples per pclk -> sample-major/channel-major transpose -> 4-BSRAM address-partitioned ping-pong raw buffer -> RAW packet streamer -> 8-bit strobed parallel output`. The first two-phase 250 MHz 64-bit BSRAM write attempt did not close timing, so the passing design uses four SDPX9B blocks as one 128-bit-wide pclk-domain memory with the ping-pong bank encoded in the address high bit. Icarus and ModelSim 2020.1 from `C:\intelFPGA\20.1` both pass and generate VCD/SR/DSL under `wave/la_capture_1g4b_selftest_lq144`; the decoder reconstructs two RAW packets and 1024 consecutive counter samples. The overflow flag is expected because continuous RAW 1GS/s x16 input exceeds the 8-bit debug output drain rate. Gowin PnR for GW1N-LV4LQ144C6/I5 completed bitstream with 0 setup and 0 hold violated endpoints. Resource result: Logic 345/4608, Register 362/3756, I/O 60/120, BSRAM 4/10, CLKDIV 1/6, rPLL 1/2. Timing result: `ides_pclk` constrained to 125 MHz, actual Fmax 129.690 MHz, worst setup slack +0.289 ns, worst hold slack +0.596 ns.

## LQ144 1GS/s self-test with RLE/RAW encoder

- Time: 2026-06-30 13:45:00
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Replaced the `la_capture_1g4b_selftest_lq144` RAW-only packet streamer with `la_raw_rle_mix_encoder8`. The encoder now has `enable`, runtime `force_raw`, and synthesis-time `FORCE_RAW_ONLY` controls. The self-test top adds `COUNTER_START`, `CAPTURE_BLOCKS`, and `FORCE_RAW` parameters so a short capture window can be tested repeatedly with different counter starts, and the testbench/scripts expose `-ForceRaw 1|0`.

The first integration duplicated the first frame because `la_sample_to_channel_major` is one pclk behind the generated sample-major source. The fix delays encoder start by one pclk, advances the counter while either a start is pending or capture is active, and limits capture by a `capture_start_count` rather than encoder `block_seq`. Additional timing-oriented changes inside the encoder register BSRAM write controls, pipeline the RLE BSRAM read/byte-select path, split RLE compare from state branching, and emit RAW payload bytes from a 128-bit shift register instead of a dynamic byte mux.

Corrected the encoder from block-level RAW/RLE selection to true per-channel MIX_BLOCK. `type=0x02` carries a 16-bit RLE channel mask followed by per-channel payloads: RAW channels emit `BLOCK_FRAMES` bytes, and RLE channels emit `record_count` plus 2-byte `(run_len,value)` records. In this earlier replay-style version, the 1G counter test automatic mix emitted mask `0xffe7`, so ch3/ch4 were RAW and the other channels were RLE.

Simulation passed in both modes for that replay-style version. Icarus and ModelSim `ForceRaw=1` produced one RAW packet, 1034 output bytes, and 512 reconstructed samples from `0x0000` to `0x01ff`. Icarus and ModelSim `ForceRaw=0` produced one MIX packet, 234 output bytes, mask `0xffe7`, and the same reconstructed counter range. VCD/SR/DSL were regenerated under `wave/la_capture_1g4b_selftest_lq144`. The existing `la_capture_board_test_lq144` simulation also passed after the encoder changes, producing 5 MIX packets within the same byte-count-limited testbench window.

Gowin PnR is not timing-clean for this full encoder in the 125 MHz self-test clock domain. The latest run completed bitstream generation but reports 1027 setup-violated endpoints, 0 hold violations, and `ides_pclk` actual Fmax 72.350 MHz against the 125.000 MHz constraint. Resource use is Logic 1539/4608, Register 1021/3756, I/O 60/120, BSRAM 8/10, CLKDIV 1/6, and rPLL 1/2. This result is acceptable as a functional simulation milestone, but not as a 1GS/s MIX bitstream for board testing. Next timing step should either run this encoder at the board-test 50 MHz pclk, split capture and encode into separate slower domains/FIFO, or build a simpler force-RAW-only 125 MHz streamer for the immediate 1G downstream electrical check.

## Per-channel IIR glitch filter simulation

- Time: 2026-06-30 18:10:00
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Added `src/rtl/la_iir_glitch_filter16.v` and inserted it between `la_sample_to_channel_major` and `la_raw_rle_mix_encoder8` in the 1G downstream self-test target. Default `FILTER_RATE_SEL=0` keeps all channels in 1 GS/s raw pass-through mode, so the existing encoder path remains byte-transparent. Low-speed modes use a saturating IIR accumulator per channel: 500 MS/s uses 2-sample windows, 250 MS/s uses 4-sample windows, and 125 MS/s uses 8-sample windows. The filtered output bit is expanded across its source window so the current fixed 8-sample-per-pclk encoder interface remains intact.

The added unit test `sim/tb_la_iir_glitch_filter16.v` verifies 125 MS/s glitch rejection, stable high/low threshold crossing, 250/500 MS/s partial-window transitions, and 1 GS/s raw pass-through. `scripts/run_iir_glitch_filter_sim.ps1` now produces VCD/SR/DSL artifacts under `wave/la_iir_glitch_filter`. The test passes:

```text
PASS tb_la_iir_glitch_filter16 cycles=10
wave/la_iir_glitch_filter/la_iir_glitch_filter.vcd
wave/la_iir_glitch_filter/la_iir_glitch_filter.sr
wave/la_iir_glitch_filter/la_iir_glitch_filter.dsl
```

Because the filter adds one registered stage after the existing transpose stage, the self-test top now delays encoder start by two pclk cycles. Icarus simulation passes after this alignment fix in both encoder modes:

```text
ForceRaw=0: PASS, 1 MIX packet, 426 bytes, samples 0x0000..0x01ff
ForceRaw=1: PASS, 1 RAW packet, 1034 bytes, samples 0x0000..0x01ff
```

The latest regenerated `wave/la_capture_1g4b_selftest_lq144` VCD/SR/DSL files are from the final automatic MIX run.

## Raw ping-pong buffer reduced to 4 BSRAM

- Time: 2026-06-30 17:55:00
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Changed `la_raw_rle_mix_encoder8` from two independent 128-bit raw banks to one 128-bit raw RAM with the bank encoded in address bit 8. The memory now uses one `la_board_raw_bank128` instance, which maps to four SDPX9B blocks total:

```text
write address = {wr_bank, cap_frame[7:0]}
read address  = {enc_bank, rd_addr_r[7:0]}
```

This keeps the logical ping-pong behavior while reducing raw-buffer BSRAM use from 8 to 4. The current self-test remains at `BLOCK_FRAMES=64`; a later 256-frame production block needs an updated packet-header convention because the current `block_frames` field is 8 bits.

Functional verification passed after the RAM merge:

```text
Icarus ForceRaw=0: PASS, 1 MIX packet, 234 bytes, samples 0x0000..0x01ff
Icarus ForceRaw=1: PASS, 1 RAW packet, 1034 bytes, samples 0x0000..0x01ff
```

Gowin implementation completed bitstream generation with the expected BSRAM reduction:

```text
Logic:    1473/4608, 32%
Register: 1011/3756, 27%
BSRAM:    4/10
CLKDIV:   1/6
rPLL:     1/2
```

Timing is still not closed for the full 125 MHz MIX encoder:

```text
ides_pclk constraint: 125.000 MHz
ides_pclk actual Fmax: 61.097 MHz
setup violated endpoints: 683
hold violated endpoints: 0
worst setup slack: -8.367 ns
worst path: encoder/pending_count_ch[7] -> encoder/enc_payload_len in E_SUM
```

So this step resolves the BSRAM budget issue but not the realtime encoder architecture. The next implementation step should pipeline or replace the `E_SUM` decision logic, then move toward the one-pass encoder required for sustained 16ch * 1GS/s input.

## 4-BSRAM encoder timing repair pass

- Time: 2026-06-30 18:12:00
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Pipelined the worst local timing paths in `la_raw_rle_mix_encoder8` after the 4-BSRAM raw-buffer merge. The original `E_SUM` path from `pending_count_ch` through payload-length arithmetic into `enc_payload_len` was split into registered `E_SUM`, `E_SUM_COST`, `E_SUM_ACC`, and `E_SUM_COMMIT` stages. The capture RAM write enable/address/data path was registered, and `la_capture_1g4b_selftest_lq144` reduced its external encoder-enable delay by one cycle to preserve first-sample alignment. The MIX RAW-channel byte mux was also split into half/word/pair select stages. A separate attempt to split the RLE `pending_count_ch[scan_ch]` output mux was tested and reverted because PnR got worse.

Final functional regression passes:

```text
IIR unit test: PASS
Icarus ForceRaw=1: PASS, 1 RAW packet, 1034 bytes, samples 0x0000..0x01ff
Icarus ForceRaw=0: PASS, 1 MIX packet, 234 bytes, samples 0x0000..0x01ff
ModelSim ForceRaw=1: PASS, 1 RAW packet, 1034 bytes, samples 0x0000..0x01ff
ModelSim ForceRaw=0: PASS, 1 MIX packet, 234 bytes, samples 0x0000..0x01ff
Board-test Icarus: PASS, 5 MIX packets
```

Gowin PnR still fails the 125 MHz target, but timing improved materially:

```text
ides_pclk constraint: 125.000 MHz
ides_pclk actual Fmax: 92.894 MHz
setup violated endpoints: 371
hold violated endpoints: 0
endpoints TNS: -380.652 ns
Logic: 1641/4608, 36%
Register: 1158/3756, 31%
BSRAM: 4/10
```

The remaining worst paths are dynamic per-channel replay/output selects, especially `pending_count_ch` and `scan_ch` fan-in toward `out_data` or `scan_ch`. This proves the `E_SUM` bottleneck can be removed, but the current block replay encoder is still not the right final architecture for sustained 16ch * 1GS/s. The next serious implementation step should be the one-pass realtime encoder: collect RLE/RAW statistics and compact per-channel state during buffer fill, then emit bounded-depth preformatted data from the selected bank.

## Constant-channel MIX encoder pass

- Time: 2026-06-30 18:45:00
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Reworked `la_raw_rle_mix_encoder8` into the bounded form that fits the current GW1N-LV4 budget: RAW is always available, and automatic MIX uses RLE only for channels that are constant across the whole 64-frame block. RLE channels emit exactly one record, `record_count=1`, `(run_len=64,value=first_byte)`. Any channel with a byte change in the block is emitted as RAW. The RLE value is read back from raw buffer frame 0 through the existing staged byte-select path, avoiding the previous 16-way constant-value mux. The raw ping-pong buffer remains four SDPX9B blocks total.

This is smaller than the earlier multi-record per-channel RLE attempt. Register/LUT record tables either exceeded the LV4 budget or failed timing badly, and SSRAM/RAM16-style storage is not available as a practical resource on this target. The resulting encoder still exercises the final RAW/RLE packet contract and gives deterministic random-data fallback, but it is not a complete high-entropy compressor.

Final functional regression:

```text
IIR unit test: PASS
Icarus ForceRaw=0: PASS, 1 MIX packet, 426 bytes, mask 0xfe07, samples 0x0000..0x01ff
Icarus ForceRaw=1: PASS, 1 RAW packet, 1034 bytes, samples 0x0000..0x01ff
ModelSim ForceRaw=0: PASS, 1 MIX packet, 426 bytes, mask 0xfe07, samples 0x0000..0x01ff
ModelSim ForceRaw=1: PASS, 1 RAW packet, 1034 bytes, samples 0x0000..0x01ff
Board-test Icarus: PASS, 2 MIX packets, first_counter=0x0008
```

The final `wave/la_capture_1g4b_selftest_lq144` VCD/SR/DSL files are from the automatic MIX run. The final `wave/la_capture_board_test_lq144` and `wave/la_iir_glitch_filter` artifacts were also regenerated.

Gowin PnR completed bitstream generation, but timing still fails at the 125 MHz pclk target:

```text
ides_pclk constraint: 125.000 MHz
ides_pclk actual Fmax: 92.571 MHz
setup violated endpoints: 135
hold violated endpoints: 0
endpoints TNS: -143.370 ns
Logic: 694/4608, 16%
Register: 626/3756, 17%
CLS: 510/2304, 23%
BSRAM: 4/10
```

The current result is a good functional and resource milestone, not a signoff 1GS/s board image. The remaining timing failures are pclk-domain FSM/control paths, not BSRAM capacity. For a timing-clean board bitstream, the next step should either use the known RAW-only 125 MHz path for electrical bring-up, or split capture and packet output so the 125 MHz side only fills raw banks/short status while the encoder/output FSM drains through an elastic FIFO at a lower clock.

## 125 MHz MIX encoder timing pass

- Time: 2026-07-01 06:36:13
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Committed local EasyEDA task report archive first, rebased on origin/main, then tested 125 MHz 1G downstream MIX timing repairs. Implemented staged constant-channel payload summary, Gowin/Synplify one-hot encoding on enc_state, an explicit BSRAM read-data register before RAW/channel byte selection, and removed the top-level block_seq debug XOR path. Functional checks passed: run_1g4b_selftest_lq144_sim.ps1 -ForceRaw 1, run_1g4b_selftest_lq144_sim.ps1 -ForceRaw 0, run_board_test_lq144_sim.ps1, and run_iir_glitch_filter_sim.ps1. Gowin PnR still does not meet 125 MHz, but improves from the previous 92.571 MHz / 135 setup-violated endpoints to 118.366 MHz / 23 setup-violated endpoints, 0 hold violations, Logic 724/4608, Register 792/3756, BSRAM 4/10. Remaining worst paths are small negative-slack pclk-domain output/control paths, mainly E_CH_RAW_EMIT/E_RLE_CONST_VALUE to scan_rle_shift, hdr_idx decode, and a small payload length path. A direct mask lookup and extra advance-state experiment were tested but worsened PnR, so the checked working tree keeps the best shift-register version. Current conclusion: local pipelining materially improves timing but is not signoff; to close 125 MHz reliably, split 125 MHz capture/statistics from packet output through a lower-speed/elastic output micro-engine, or keep RAW-only for 125 MHz electrical bring-up and run MIX at a lower packetizer clock.

## 16-bit unit MIX encoder and output FIFO pass

- Time: 2026-07-01 07:53:51
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Implemented the first 16-bit parallel output architecture for the agreed 2-byte / 16-sample minimum coding unit. The old 8-bit encoder instance is replaced by `la_raw_rle_mix_encoder16` plus a 512x18 synchronous output FIFO (`la_sync_fifo18`). Encoder packets are written as 16-bit words into the FIFO, then drained continuously on `par_clk=ides_pclk` through `par_valid/par_d[15:0]`. CSI/MIPI placeholder pins were removed from the active top-level path; the LQ144 selftest and board-test tops now expose a 16-bit parallel interface first.

Current pipeline:
1. IDES/channel-major side still forms one 128-bit channel-major frame per `ides_pclk` cycle: 16 channels * 8 samples.
2. The encoder combines two adjacent 8-sample frames into one 16-sample/channel unit. This is now the minimum payload granularity.
3. During capture, raw frames are written into the existing 4-BSRAM ping-pong raw banks. At the same time, the encoder records whether each channel remains constant across the block.
4. After a block is closed, the output FSM chooses RAW16 or MIX16. RAW16 emits the header plus 16-bit sample units channel-by-channel. MIX16 emits a 16-bit RLE mask, then per channel either one block-constant RLE record (`record_count=1`, `run_len_units=32`, `value16`) or the channel RAW16 unit stream.
5. Every encoded 16-bit word is written into the output FIFO. The output FIFO is drained by the 16-bit parallel port. FIFO high-water is treated as stream overflow/status: if compression or downstream drain cannot keep up, acquisition stops and reports overflow instead of changing the 1GS/s * 16ch target.

Implementation details:
- Added `src/rtl/la_sync_fifo18.v` (18-bit FIFO, one SDPX9B BSRAM).
- Added `src/rtl/la_raw_rle_mix_encoder16.v` (RAW16/MIX16 packetizer, 16-sample units, output FIFO writer).
- Updated `la_capture_1g4b_selftest_lq144` and `la_capture_board_test_lq144` for 16-bit `par_d` output.
- Updated LQ144 CST/SDC/Gowin projects and removed active CSI placeholder ports from this first output stage.
- Updated Icarus/ModelSim scripts, CSV-to-SR conversion, and stream verifiers for RAW16/MIX16.
- Timing repair attempts kept in the final source: removed per-output-state FIFO almost-full branches from the hot path, latched stream overflow centrally, and changed RAW16 shift control to registered `raw_shift_load/raw_shift_step` pulses. A forced 39-bit explicit one-hot FSM experiment was tested but reverted because Gowin PnR worsened to about -7 ns worst slack.

Functional verification passed on final source:
```text
run_1g4b_selftest_lq144_sim.ps1 -ForceRaw 0: PASS, MIX16, 398 bytes / 199 words, overflow=0, samples 0x0000..0x01ff
run_1g4b_selftest_lq144_sim.ps1 -ForceRaw 1: PASS, RAW16, 1034 bytes / 517 words, overflow=0, samples 0x0000..0x01ff
run_board_test_lq144_sim.ps1: PASS, 3 MIX16 packets, 1400 bytes / 700 words, overflow=0, first_counter=0x0008, last_counter=0x0f5d
```

Gowin PnR final result:
```text
1G selftest LQ144: bitstream generated but timing FAILS
  ides_pclk constraint: 125.000 MHz
  Actual Fmax: 92.890 MHz
  Setup violated endpoints: 673
  Hold violated endpoints: 0
  Worst setup slack: -2.765 ns
  Resource: Logic 1068/4608 (24%), Register 1241/3756 (34%), CLS 914/2304 (40%), BSRAM 5/10, I/O 56/120

Board-test LQ144: bitstream generated and timing PASSES
  ides_pclk constraint: 50.000 MHz
  Actual Fmax: 64.621 MHz
  Setup/Hold violated endpoints: 0/0
  Worst listed setup slack: +4.525 ns
  Resource: Logic 1561/4608 (34%), Register 1904/3756 (51%), CLS 1341/2304 (59%), IOLOGIC 32/100, BSRAM 5/10, I/O 56/120
```

Current blocker for the 1GS/s product target is still pclk-domain timing closure, not the output architecture contract. The remaining 125 MHz failing paths are inside the combined capture/encoder/output FSM: summary/count decision into state transition, FIFO write-data muxing, `cap_write_next`/capture overflow control, and staged raw-bank read address/control. This confirms that a 16-bit output FIFO followed by parallel output is architecturally acceptable, but the current single-clock, block-replay MIX encoder is not yet timing-clean at 125 MHz on GW1N-LV4.

Next required implementation direction is to split the pclk capture/statistics front end from the packet output micro-engine more aggressively: keep the 125 MHz side limited to raw-bank fill, constant-channel status, block descriptors, and FIFO/error flags; move packet replay/write formatting behind a narrower registered descriptor boundary, or use a separate/lower-speed output micro-engine with enough elastic buffering. The product target remains 1GS/s * 16ch real-time capture; if compression/downstream output cannot keep up, FIFO overflow must stop acquisition and report the error to the PC side.

## 7-BSRAM descriptor-buffer encoder experiment

- Time: 2026-07-01 09:58:40
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Implemented the agreed 7-BSRAM experiment in `la_raw_rle_mix_encoder16`. The raw ping-pong buffer still consumes four SDPX9B blocks, the 16-bit encoder output FIFO consumes one SDPX9B block, and two new token descriptor banks consume two more SDPX9B blocks. Total planned memory use is therefore 7/10 BSRAM, leaving three BSRAM for later SWD/JTAG/SPI support or other small FIFOs.

The two token banks store one descriptor per channel for the closed raw bank. During capture close, a descriptor builder writes `{is_rle_const, value16}` entries into the inactive token bank while the next capture can proceed. Header-level packet metadata is held in pending registers rather than in token RAM. The MIX packetizer reads token descriptors for constant-channel RLE value output, so RLE value replay no longer needs to re-read raw frames and run the staged channel byte select path.

Also added a one-cycle `emit_word/emit_valid` stage before the output FIFO. This cuts the direct encoder-state-to-FIFO-write-data path. A separate test of a `cap_last_r` last-frame flag was rejected because it worsened placement/routing despite removing the direct `cap_frame -> flush_valid` comparator path. A forced 39-bit explicit one-hot encoder state experiment was also rejected; Gowin implemented it with worse decode/routing and Fmax fell sharply. The misleading one-hot attribute on the 6-bit state register was removed; Gowin PnR results were unchanged with or without it.

Functional verification passed:

```text
run_1g4b_selftest_lq144_sim.ps1 -ForceRaw 0: PASS, MIX16, 398 bytes / 199 words, overflow=0, samples 0x0000..0x01ff
run_1g4b_selftest_lq144_sim.ps1 -ForceRaw 1: PASS, RAW16, 1034 bytes / 517 words, overflow=0, samples 0x0000..0x01ff
run_board_test_lq144_sim.ps1: PASS, 2 MIX16 packets in the fixed window, byte_count=1402, word_count=701, first_counter=0x0008, last_counter=0x0089
run_iir_glitch_filter_sim.ps1: PASS
```

Gowin 1G selftest PnR still fails the 125 MHz pclk target:

```text
ides_pclk constraint: 125.000 MHz
Actual Fmax: 90.123 MHz
Setup violated endpoints: 256
Hold violated endpoints: 0
Endpoints TNS: -298.550 ns
Resource: Logic 1273/4608 (28%), Register 1413/3756 (38%), CLS 978/2304 (43%), BSRAM 7/10, I/O 56/120
Worst paths: cap_frame -> flush_valid, enc_state -> emit_word/emit_valid, pending_const_mask CE, output FIFO level counter
```

Conclusion: the 7-BSRAM descriptor split is functionally valid and proves the memory budget shape, but it does not close 125 MHz timing. Compared with the previous 5-BSRAM 16-bit FIFO pass, the extra token BSRAM removes one RLE replay mux but adds descriptor-builder control and more placement pressure. The current blocker remains pclk-domain control/output timing, not raw-buffer bandwidth. The next architectural step should not be "add more BSRAM"; it should split the 125 MHz capture/statistics boundary from a simpler packet/output micro-engine, or constrain the first board test to a timing-clean RAW/selftest path while the full MIX packetizer is reworked.

## Unit-major MIX16 raw replay experiment

- Time: 2026-07-01 12:13:15
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Changed MIX16 RAW subpayload ordering from channel-major RAW replay to unit-major RAW replay. Packet order is now:

```text
uint16 rle_channel_mask
for each RLE channel in channel order:
  uint16 record_count
  uint16 run_len_units
  uint16 value16
for unit_idx in 0..31:
  for each RAW channel in ascending channel order:
    uint16 value16
```

The verifier scripts were updated to decode that format. This avoids a large channel-major emitter buffer: the encoder holds two 128-bit raw frames, keeps a compact RAW channel list, and uses a small registered selector pipeline to emit one 16-bit RAW word per pclk cycle after fill latency. A BSRAM-based unit emitter was intentionally not used because writes would be byte/word-granular and would waste scarce BSRAM ports.

Functional verification on the final source:

```text
run_1g4b_selftest_lq144_sim.ps1 -ForceRaw 0: PASS, MIX16, 398 bytes / 199 words, samples 0x0000..0x01ff
run_1g4b_selftest_lq144_sim.ps1 -ForceRaw 1: PASS, RAW16, 1034 bytes / 517 words, samples 0x0000..0x01ff
run_board_test_lq144_sim.ps1: PASS, 3 MIX16 packets, byte_count=1400, word_count=700, first_counter=0x0008, last_counter=0x0551
run_iir_glitch_filter_sim.ps1: PASS
```

The final `wave/la_capture_1g4b_selftest_lq144` VCD/SR/DSL artifacts are from the MIX16 run. Force-RAW was also checked, but the final copied wave set is MIX.

Gowin PnR still fails the 125 MHz target, although bitstream generation succeeds:

```text
ides_pclk constraint: 125.000 MHz
Actual Fmax: 93.727 MHz
Worst setup slack: -2.669 ns
Setup violated endpoints: 386
Hold violated endpoints: 0
Endpoints TNS: -680.890 ns
Resource: Logic 1445/4608 (32%), Register 1387/3756 (37%), CLS 1091/2304 (48%), BSRAM 7/10, I/O 56/120
Worst path family: enc_state/descriptor control into scan_ch and scan_rle_shift in the pclk-domain block summary and replay FSM
```

Experiments tried and rejected in this pass: direct next-channel muxing was functionally correct but timed worse; token read registering and issue/emit down-counters did not close timing; a manual 44-bit one-hot state encoding made PnR substantially worse and was reverted. Current conclusion is unchanged: the unit-major packet format and 7-BSRAM memory budget are viable, but the monolithic pclk-domain capture/descriptor/packet FSM is not a 125 MHz signoff architecture. The next step should split block close/descriptor generation from packet replay with a narrow registered descriptor boundary, or move packet replay into a separate micro-engine clock domain with explicit credits/overflow.

## Compact descriptor CDC encoder timing closure

- Time: 2026-07-01 13:03:57
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Reworked `la_raw_rle_mix_encoder16` so the 125 MHz capture/statistics side is now materially smaller. The cap domain writes the 4-wide 128-bit raw bank, updates constant-channel statistics, and pushes one compact async descriptor per completed block:

```text
{flags[7:0], seq[15:0], const_mask[15:0], slot[2:0]}
```

Packet replay now runs in `enc_clk`. The encoder computes MIX/RAW payload size from the descriptor mask, builds the RAW-channel list in the slower domain, and reads the first two raw frames to get the RLE constant value. This replaces the previous 7-BSRAM token descriptor bank experiment. Current memory use is:

```text
4 BSRAM  raw ping-pong bank, 512 x 128 bit
1 BSRAM  16-bit encoder output FIFO
0 BSRAM  token banks
```

Functional verification after the change:

```text
run_1g4b_selftest_lq144_sim.ps1 -ForceRaw 0: PASS, MIX16, 398 bytes / 199 words, samples 0x0000..0x01ff
run_1g4b_selftest_lq144_sim.ps1 -ForceRaw 1: PASS, RAW16, 1034 bytes / 517 words, samples 0x0000..0x01ff
run_board_test_lq144_sim.ps1: PASS, 2 MIX16 packets, byte_count=1402, word_count=701, first_counter=0x0009, last_counter=0x02a5
run_iir_glitch_filter_sim.ps1: PASS
```

The final selftest wave set in `wave/la_capture_1g4b_selftest_lq144` is the MIX16 run and includes VCD/SR/DSL.

Gowin 1G selftest PnR now closes timing:

```text
Device: GW1N-LV4LQ144C6/I5
Bitstream generation: success
ides_pclk constraint: 125.000 MHz
ides_pclk actual Fmax: 127.755 MHz
enc_clk constraint: 62.500 MHz
enc_clk actual Fmax: 71.928 MHz
Setup/Hold violated endpoints: 0 / 0
TNS: 0.000 ns
Resource: Logic 1520/4608 (33%), Register 1510/3756 (41%), CLS 1318/2304 (58%), BSRAM 5/10, I/O 56/120
```

Conclusion: the agreed architectural split is the first timing-clean 1GS/s downstream selftest implementation with RLE/RAW mix enabled. The 7-BSRAM token-bank direction is superseded for this target because it added cap-domain descriptor timing pressure without improving signoff. The next hardware-facing step is board validation of `ides8/counter -> raw bank -> compact descriptor -> MIX/RAW encoder -> 16-bit parallel output`, then bring the same compact descriptor boundary into the real IDES8 input top.

## 2Gbps encoder output requirement

- Time: 2026-07-01 13:24:20
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Updated the requirement after review: the encoder/output side must be able to deliver at least 2Gbps of compressed stream bandwidth. With the current 16-bit parallel validation port, that means `par_clk` must be 125MHz:

```text
16 bit * 125 MHz = 2.000 Gbps
```

The previous timing-clean compact-descriptor result used `enc_clk=62.5MHz`, so it only provided 1Gbps and is not sufficient as a final product architecture.

Experiment performed:

```text
la_capture_1g4b_selftest_lq144: enc_clk changed to ides_pclk/par_clk_d, 125MHz
SDC: 125MHz clock constrained on par_clk_d
la_raw_rle_mix_encoder16: payload decision split across extra states
la_sync_fifo_small: added for same-clock descriptor FIFO in the 1G selftest path
```

Functional simulation still passes:

```text
run_1g4b_selftest_lq144_sim.ps1 -ForceRaw 0: PASS, MIX16, 398 bytes / 199 words, samples 0x0000..0x01ff
run_1g4b_selftest_lq144_sim.ps1 -ForceRaw 1: PASS, RAW16, 1034 bytes / 517 words, samples 0x0000..0x01ff
```

Gowin PnR does not close at 125MHz:

```text
Device: GW1N-LV4LQ144C6/I5
Bitstream generation: success
Timing: FAIL
ides_pclk/par_clk_d constraint: 125.000 MHz
Actual Fmax after payload split: 95.232 MHz
Actual Fmax after sync descriptor FIFO: 97.387 MHz
Setup/Hold violated endpoints: 593 / 0
TNS: -543.449 ns
Resource after sync descriptor FIFO: Logic 1512/4608 (33%), Register 1487/3756 (40%), BSRAM 5/10
Worst path families: RAW replay selected_unit pipeline, frame latch control, free_count/start_capture control
```

Conclusion: simply raising the existing packet replay FSM to 125MHz is not viable on GW1N-LV4. The next implementation must treat 2Gbps as a first-class architecture constraint: either make the output micro-engine a true one-16-bit-word-per-125MHz-cycle pipeline with much simpler state/control, or keep a slower control engine but emit two 16-bit words per cycle into a 32-bit internal FIFO followed by a 125MHz 16-bit output shifter. The current 62.5MHz signoff build is useful for low-risk board bring-up only, not final bandwidth signoff.

## 2Gbps packed-output implementation

- Time: 2026-07-01 13:44:22
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Implemented the agreed Option B path:

```text
cap_clk / ides_pclk 125 MHz:
  capture, IIR/filter, 4-wide 128-bit raw bank write, constant-channel statistic

enc_clk 62.5 MHz:
  compact descriptor read
  MIX/RAW decision
  packet replay with up to two 16-bit words emitted per cycle
  34-bit packed async FIFO write: {count[1:0], high[15:0], low[15:0]}

out_clk / ides_pclk 125 MHz:
  simple packed-word reader and 16-bit output shifter
  par_clk = 125 MHz, par_d[15:0] = 2Gbps validation stream
```

Important RTL changes:

```text
la_raw_rle_mix_encoder16:
  separate cap_clk, enc_clk, out_clk
  registered capture start pulse to shorten 125MHz free-slot/start paths
  emit_count/emit_word0/emit_word1 interface for one or two 16-bit words per enc_clk
  RAW16 replay emits two adjacent channel words per cycle
  MIX16 raw-channel replay emits two raw channels per cycle
  RLE count/length are emitted as a pair
  output FIFO is now a shallow 34-bit packed FIFO plus 125MHz half-word shifter

la_async_fifo_small:
  read side uses registered rd_can_read to remove the old empty_r feedback critical path
```

Functional verification:

```text
run_1g4b_selftest_lq144_sim.ps1 -ForceRaw 0:
  PASS, MIX16, 398 bytes / 199 words, overflow=0, samples 0x0000..0x01ff

run_1g4b_selftest_lq144_sim.ps1 -ForceRaw 1:
  PASS, RAW16, 1034 bytes / 517 words, overflow=0, samples 0x0000..0x01ff
```

Gowin PnR on `GW1N-LV4LQ144C6/I5`:

```text
Bitstream generation: success
Timing: PASS
ides_pclk constraint: 125.000 MHz
ides_pclk actual Fmax: 128.039 MHz
enc_clk constraint: 62.500 MHz
enc_clk actual Fmax: 62.723 MHz
Setup/Hold violated endpoints: 0 / 0
TNS: 0.000 ns
Resource: Logic 1876/4608 (41%), Register 1805/3756 (49%), CLS 1665/2304 (73%), BSRAM 4/10, I/O 56/120
```

This is the first timing-clean implementation whose validation output port can run at 2Gbps. The remaining architectural caveat is average drain rate under continuous capture: the replay engine now has a 2-word/cycle emission datapath, but packet overhead and raw-bank read cycles still consume encoder cycles. The next verification step should add multi-block pressure tests for low-entropy patterns whose compressed stream is near 2Gbps, then tune the replay scheduler if the raw ring fills before output credit is exhausted.

Board-test follow-up: the 20MHz LQ144 board-test top remains a lower-speed
bring-up target, not a 2Gbps validation-port target. In this target both
`ides_pclk` and `enc_clk` are 50MHz, so the 16-bit parallel output is a
100MB/s debug stream. Current simulation now passes with the MIX16 encoder:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_board_test_lq144_sim.ps1
PASS tb_la_capture_board_test_lq144 byte_count=1402 word_count=701 overflow=0
PASS board stream packets=2 mix=2 first_seq=0 last_seq=1 first_counter=0x000a last_counter=0x0293
```

Current Gowin PnR for `la_capture_board_test_lq144` also closes:

```text
Target: GW1N-LV4LQ144C6/I5
Bitstream generation: success
Setup/Hold violated endpoints: 0 / 0
ides_pclk constraint/actual: 50.000 / 89.482 MHz
enc_clk constraint/actual: 50.000 / 65.431 MHz
Resource: Logic 2477/4608 (54%), Register 2639/3756 (71%), BSRAM 4/10, IOLOGIC 32/100, I/O 56/120
```

This target is suitable for the immediate PC logic-analyzer board check at
50MHz parallel output. It should not be used as proof that the final 2Gbps
transport path drains every compressed stream; that proof remains with the
1G selftest and the later CSI/PARLIO transport target.

## Encoder raw-tail replay pipeline

- Time: 2026-07-01 14:13:05
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

The previous 2Gbps packed-output implementation closed timing but left `enc_clk` almost exactly on the limit:

```text
enc_clk constraint: 62.500 MHz
enc_clk actual Fmax: 62.723 MHz
Worst enc path: raw_issue_count -> raw_list_ch -> frame byte select -> emit_word1
```

The MIX16 raw-tail replay path is now pipelined over the existing `E_CH_RAW_SEL64/SEL32/SEL16` states:

```text
E_CH_RAW_SEL64:
  issue up to two raw-channel indexes from raw_ch_list

E_CH_RAW_SEL32:
  select the 32-bit frame0/frame1 group for each channel

E_CH_RAW_SEL16:
  select the byte inside each 32-bit group and emit one/two 16-bit words
```

This keeps the external packet format unchanged. The RAW tail remains unit-major:

```text
for unit_idx in 0..31:
  for ch in raw_channels_ascending:
    uint16 value16
```

Functional verification:

```text
run_1g4b_selftest_lq144_sim.ps1 -ForceRaw 0:
  PASS, MIX16, 398 bytes / 199 words, overflow=0, samples 0x0000..0x01ff

run_1g4b_selftest_lq144_sim.ps1 -ForceRaw 1:
  PASS, RAW16, 1034 bytes / 517 words, overflow=0, samples 0x0000..0x01ff
```

The first PnR after adding the replay pipeline improved `enc_clk` to 69.411MHz but exposed a 125MHz selftest-start path from `warmup_done/source_advance` into `start_capture_cond`. The selftest top now uses registered `capture_enable_d` for encoder enable and advances the counter only on `capture_enable_d || capture_active`, preserving the `0x0000..0x01ff` golden sequence while removing that start-control path.

Final Gowin PnR on `GW1N-LV4LQ144C6/I5`:

```text
Bitstream generation: success
Timing: PASS
ides_pclk constraint: 125.000 MHz
ides_pclk actual Fmax: 133.038 MHz
enc_clk constraint: 62.500 MHz
enc_clk actual Fmax: 70.681 MHz
Setup/Hold violated endpoints: 0 / 0
TNS: 0.000 ns
Resource: Logic 1982/4608 (44%), Register 1949/3756 (52%), CLS 1720/2304 (75%), BSRAM 4/10, I/O 56/120
```

Result: the encoder replay domain now has meaningful timing margin instead of a near-zero pass. The tradeoff is lower MIX raw-tail replay throughput because each two-word raw-channel pair consumes three encoder cycles. This is acceptable for timing exploration and low-entropy RLE-heavy cases, but it weakens the previous average-drain-rate assumption. The next pressure test should measure multi-block occupancy for compressed streams near 2Gbps and decide whether to add a small predecoded raw-channel table or a wider raw-tail emitter to recover throughput without rebuilding the long mux path.

## Multi-block pressure simulation

- Time: 2026-07-01 14:21:02
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Added `sim/tb_la_encoder_pressure16.v` and `scripts/run_encoder_pressure16_sim.ps1`. The pressure bench directly instantiates `la_raw_rle_mix_encoder16` with:

```text
cap_clk = 125 MHz
enc_clk = 62.5 MHz
out_clk = 125 MHz
BLOCK_FRAMES = 64
raw ring slots = 8
```

It parameterizes the number of nonconstant RAW channels. Channels below `RawChannels` toggle every captured frame; the remaining channels stay constant and are eligible for RLE. This isolates encoder drain behavior without writing large waveform files.

While adding this test, a real slot-accounting bug was found and fixed:

```text
start_capture_r could stay high for two cap_clk cycles because start_capture_cond did not gate on !start_capture_r.
This could double-decrement free_count for one capture start.
Fix: start_capture_cond now includes !start_capture_r, making start_capture_pulse single-cycle.
```

Standard regression after the fix:

```text
run_1g4b_selftest_lq144_sim.ps1 -ForceRaw 0:
  PASS, MIX16, 398 bytes / 199 words, overflow=0, samples 0x0000..0x01ff

run_1g4b_selftest_lq144_sim.ps1 -ForceRaw 1:
  PASS, RAW16, 1034 bytes / 517 words, overflow=0, samples 0x0000..0x01ff
```

Pressure results:

```text
All RLE, request 8 blocks:
  captured_blocks=8, overflow=0, max_used_slots=6, min_free_slots=2, out_words=432

All RLE, request 10 blocks:
  captured_blocks=10, overflow=0, max_used_slots=7, min_free_slots=1, out_words=540

All RLE, request 12 blocks:
  captured_blocks=12, overflow=0, max_used_slots=8, min_free_slots=0, out_words=648

All RLE, request 13 blocks:
  captured_blocks=12, overflow=1, first_overflow_block=12, max_used_slots=8

All RLE, request 32 blocks:
  captured_blocks=12, overflow=1, first_overflow_block=12, max_used_slots=8

1 RAW channel + 15 RLE channels, request 32 blocks:
  captured_blocks=8, overflow=1, first_overflow_block=8, max_used_slots=8

Force RAW, request 16 blocks:
  captured_blocks=8, overflow=1, first_overflow_block=8, max_used_slots=8
```

Interpretation:

```text
All-RLE output size is 108 bytes/block.
At 64 captured frames/block and 125 MHz pclk, one block arrives every 512 ns.
108 bytes * 8 / 512 ns = 1.6875 Gbps.
```

So the all-RLE case is below the 2Gbps output-port limit, but it still cannot run indefinitely because the encoder spends too many cycles on descriptor read, first-frame readback, payload decision, per-channel RLE sequencing, and packet headers. Current code is timing-clean but not yet throughput-clean for the product rule "compressed stream <= 2Gbps must not backpressure capture".

Final Gowin PnR after the single-cycle start fix:

```text
Bitstream generation: success
Timing: PASS
ides_pclk constraint: 125.000 MHz
ides_pclk actual Fmax: 131.941 MHz
enc_clk constraint: 62.500 MHz
enc_clk actual Fmax: 75.631 MHz
Setup/Hold violated endpoints: 0 / 0
TNS: 0.000 ns
Resource: Logic 1970/4608 (43%), Register 1949/3756 (52%), CLS 1726/2304 (75%), BSRAM 4/10, I/O 56/120
```

Next architecture work should target average encoder cycles per block, not Fmax. To sustain all-RLE at 1GS/s x 16ch, the all-RLE packet path must approach the output-limited minimum of 54 words / 2 words-per-cycle = 27 `enc_clk` cycles per block. Current overhead makes the safe burst length 12 blocks. Candidate fixes are:

```text
1. Fast all-RLE path:
   skip the 16-cycle payload scan when const_mask == 16'hffff;
   emit payload_len+mask as one pair;
   stream RLE count/len/value words through a two-word sequencer.

2. Store per-slot first_unit[15:0] in a compact descriptor side buffer:
   avoids reading raw frame 0/1 before RLE replay;
   costs storage but removes several enc_clk cycles per block.

3. Raise enc_clk only after the fast path:
   latest PnR Fmax is 75.631 MHz, but the generated PLL currently provides 62.5 MHz;
   using CLKOUTD /7 would request 71.4 MHz and needs a separate timing signoff.
```

## 2Gbps encoder codec direction

- Time: 2026-07-01
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

The current MIX16 block replay encoder is timing-clean but not throughput-clean. It can overflow even when the generated compressed bit rate is below the 2Gbps physical output limit because too many cycles are spent scanning descriptors, reading raw frames back, and replaying per-channel packets.

New architecture direction: replace the product encoder path with a byte-plane delta/event codec, working name `BPD2`.

```text
input per pclk: 16 channel bytes = 16 channels * 8 samples
output limit: 16-bit word * 125 MHz = 2Gbps
therefore: at most two changed channel bytes per pclk group can be carried
```

The codec should compare each channel byte against `prev_byte[ch]`, build `chg_mask[15:0]`, and emit word-aligned tokens directly from the capture pclk stream. Primary modes are:

```text
RUN:
  no channel byte changed, emit only a run count when the run closes.

BPD_FIXED_MASK:
  frame header declares active channel mask and group count.
  payload bytes are packed two per 16-bit word with no per-pclk metadata.
  This is required for exact 2Gbps payload modes such as two continuously
  changing 1GS/s channels.

BPD_EVENT:
  emit changed-channel mask and changed bytes for sparse or mixed activity.
  Short bursts above two changed bytes can be buffered; sustained rates above
  one 16-bit word per pclk must overflow cleanly.

RAW_ESCAPE:
  debug/fallback microblock, allowed to overflow when incompressible.
```

This follows the same engineering lesson as word-aligned bitmap compression and FPGA trace compression: use fixed-width records, local delta/event coding, and simple line-rate packing instead of a general-purpose dictionary or delayed block replay compressor. The first implementation step should be a Python codec model and standalone `la_bpd2_encoder16` pressure bench before touching the board self-test top.

References reviewed for this decision:

```text
FastBit WAH overview:
  https://sdm.lbl.gov/fastbit/compression.html
Variable Word Length Word-Aligned Hybrid Compression:
  https://dbis.cs.tu-dortmund.de/storages/dbis-cs/r/papers/2020/vwlwah/vwlwah-submission.pdf
ZipCPU AXI-stream RLE logic analyzer discussion:
  https://zipcpu.com/blog/2020/08/31/run-length-encoding.html
NOEL-V trace encoder delta address discussion:
  https://odr.chalmers.se/bitstreams/2976e7a8-6460-4186-90dd-c9678e4c9530/download
```

## BPD2 prototype simulation

- Time: 2026-07-01
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Added the first executable BPD2 model and standalone RTL prototype:

```text
scripts/model_bpd2_codec.py
src/rtl/la_bpd2_encoder16.v
sim/tb_la_bpd2_encoder16.v
scripts/run_bpd2_encoder16_sim.ps1
```

The prototype has a single 125MHz-style clock, accepts 16 channel bytes per pclk group, and emits a 16-bit token stream with one-word-per-cycle dequeue. It contains a 32-word register token FIFO with multi-word enqueue for headers and short event bursts.

Implemented modes:

```text
FIXED_MASK:
  1 active channel -> two groups packed per word, 1Gbps payload
  2 active channels -> one word per group, 2Gbps payload
  >2 active channels -> overflow

EVENT:
  0 changed bytes -> RUN
  1 changed byte -> ONE token
  2 changed bytes -> TWO descriptor + payload word
  >2 changed bytes -> overflow in this prototype
```

Python model command:

```text
python scripts\model_bpd2_codec.py --groups 1024
```

Key model result:

```text
two_fast_fixed: payload_words=1024 for 1024 pclk groups, 2.000Gbps
two_fast_event: expected overflow, about 4Gbps because it needs metadata every group
random16_event: expected overflow
```

RTL simulation command:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_bpd2_encoder16_sim.ps1 -Vcd
```

RTL results:

```text
PASS static_event, overflow=0, out_words=6, max_fifo=4
PASS sparse_event, overflow=0, out_words=144, max_fifo=4
PASS one_fast_event, overflow=0, out_words=1029, max_fifo=4
PASS one_fast_fixed, overflow=0, out_words=517, max_fifo=4
PASS two_fast_fixed, overflow=0, out_words=1029, max_fifo=4
PASS two_fast_event_overflow, overflow=1, out_words=63, in_groups=30, max_fifo=32
PASS random16_event_overflow, overflow=1
PASS three_fast_fixed_overflow, overflow=1
```

Interpretation: the BPD2 direction solves the specific 2Gbps encoder-output problem when the full-rate case uses a frame-level fixed mask. `two_fast_fixed` produces exactly one payload word per pclk group and does not accumulate FIFO backlog. Per-pclk self-describing two-channel event coding does not fit 2Gbps and must overflow or switch to fixed-mask framing. This prototype is not yet integrated into the IDES/IIR/selftest top and has not gone through Gowin PnR.

## BPD2 fixed2 2Gbps PnR

- Time: 2026-07-01
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Added the standalone BPD2 fixed-mask PnR target:

```text
src/rtl/la_bpd2_encoder16.v
  generic la_bpd2_encoder16 remains for RUN/EVENT functional simulation
  added la_bpd2_fixed2_encoder16 as the signed 2Gbps hot path

src/rtl/la_bpd2_selftest_lq144.v
constraints/la_bpd2_selftest_lq144.cst
constraints/la_bpd2_selftest_lq144.sdc
fpga_la_bpd2_selftest_lq144.gprj
scripts/run_gowin_la_bpd2_selftest_lq144.ps1
```

The generic BPD2 EVENT/RUN encoder was pipelined and functionally still passes `scripts\run_bpd2_encoder16_sim.ps1`, but it did not meet 125MHz when included in the standalone PnR target. The PnR progression was:

```text
generic token FIFO version:       46.936 MHz
registered stage + 8-word queue:  59.133 MHz
4-word burst serializer:          72.354 MHz
stage-to-emit pipeline:           84.957 MHz
fixed-only generic path:         110.628 MHz
dedicated fixed2 path:           130.332 MHz, PASS
```

Final signed target is `BPD_FIXED_MASK` with exactly two fast channels. The standalone top fixes the two channels to ch0/ch1 for this proof; in the product path these should come from a frame-stable configuration register. If arbitrary 16:1 byte selection is too slow after integration, pre-register the selected bytes in the capture stage before the fixed2 encoder.

Final verification:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_bpd2_encoder16_sim.ps1
  PASS tb_la_bpd2_encoder16

powershell -ExecutionPolicy Bypass -File scripts\run_gowin_la_bpd2_selftest_lq144.ps1
  Bitstream generation: success
  Device: GW1N-LV4LQ144C6/I5
  par_clk_d constraint: 125.000 MHz
  par_clk_d actual Fmax: 130.332 MHz
  Setup/Hold violated endpoints: 0 / 0
  TNS: 0.000 ns
  Resource: Logic 132/4608 (3%), Register 117/3756 (4%), CLS 88/2304 (4%), BSRAM 0
```

Conclusion: the deterministic two-channel fixed-mask path now satisfies the 2Gbps encoder output requirement. Do not treat the generic EVENT/RUN prototype as 125MHz-signed yet; keep it as a functional model until it receives deeper pipelining or a separate lower-rate operating mode.

## Tile-hybrid five-step execution

- Time: 2026-07-01
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Executed the agreed five-step encoder experiment as an independent tile-hybrid
prototype:

```text
1. 4-BSRAM raw ring + tile descriptor
2. 4-channel-group RAW fallback replay
3. per-channel byte-RLE / constant-run classification
4. edge-position RLE from raw-ring replay
5. fixed2 high-speed special path
```

Added files:

```text
src/rtl/la_bram_fifo16.v
src/rtl/la_tile_hybrid_encoder16.v
src/rtl/la_tile_hybrid_selftest_lq144.v
sim/tb_la_tile_hybrid_encoder16.v
scripts/run_tile_hybrid_encoder16_sim.ps1
scripts/run_gowin_la_tile_hybrid_selftest_lq144.ps1
constraints/la_tile_hybrid_selftest_lq144.cst
constraints/la_tile_hybrid_selftest_lq144.sdc
fpga_la_tile_hybrid_selftest_lq144.gprj
```

The current implementation stores every 32-pclk tile in a 4-wide 128-bit raw
ring and records compact per-channel statistics. Capture-side storage of edge
positions was intentionally removed after two failed timing experiments:

```text
dynamic edge-position append:
  very long cap_frame -> descriptor paths

edge bitmap per channel:
  large bitmap scan mux and still poor timing

current version:
  capture only counts edges
  packetizer later replays the raw ring and regenerates edge positions
```

Functional simulation:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_tile_hybrid_encoder16_sim.ps1

PASS hybrid_tile words=87 edge_ch4=1 raw_group0=1
PASS fixed2 words=41
PASS tb_la_tile_hybrid_encoder16
```

Gowin result:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_gowin_la_tile_hybrid_selftest_lq144.ps1

Device: GW1N-LV4LQ144C6/I5
Bitstream generation: success
Resource: Logic 904/4608 (20%), Register 458/3756 (13%), BSRAM 5/10 (50%)
Timing constraint: par_clk_d 125.000 MHz
Actual Fmax: 68.255 MHz
Setup/Hold violated endpoints: 272 / 0
Worst setup slack: about -6.651 ns
```

Status:

```text
Functional RTL exists and simulation passes.
The Gowin flow can complete synthesis, place/route, and bitstream generation.
The design is not timing-closed at 125MHz, so it is not ready as the 1GS/s * 16ch
product encoder path.
```

Main remaining problems:

```text
1. Capture-side edge tracker still has a long cap_frame -> edge_count path.
2. Packetizer raw/edge replay paths still feed the output FIFO with too much
   same-cycle logic.
3. The current single tracker bank creates a one-cycle tile-boundary bubble.
4. This selftest lets Gowin sweep inactive tracker channels, so a full 16-channel
   product build may be harder than the current 68.255MHz result.
```

Next action:

```text
Pipeline the edge tracker, pipeline raw/edge replay before FIFO write, and
replace the single tracker bank with ping-pong tracker banks. Re-run PnR only
after all 16 channel trackers are preserved in the selftest or product top.
```

## Tile-hybrid timing optimization follow-up

- Time: 2026-07-01
- Target: `fpga_la_tile_hybrid_selftest_lq144.gprj`

Implemented the agreed optimization pass on the tile-hybrid prototype:

```text
kept:
  ping-pong tracker banks
  packetizer FIFO credit register
  edge replay row/group/byte pipeline split
  raw replay latch before FIFO emission
  edge work mask filtered by nonzero edge count

tried and reverted:
  shift-mask edge replay
  extra edge-start state
  three-stage tracker pop pipeline
```

Final verification:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_tile_hybrid_encoder16_sim.ps1
  PASS hybrid_tile words=87 edge_ch4=1 raw_group0=1
  PASS fixed2 words=41
  PASS tb_la_tile_hybrid_encoder16

powershell -ExecutionPolicy Bypass -File scripts\run_gowin_la_tile_hybrid_selftest_lq144.ps1
  Bitstream generation: success
  Device: GW1N-LV4LQ144C6/I5
  Resource: Logic 1063/4608 (24%), Register 715/3756 (20%), BSRAM 5/10 (50%)
  par_clk_d constraint: 125.000 MHz
  par_clk_d actual Fmax: 91.259 MHz
  Setup/Hold violated endpoints: 280 / 0
  TNS: -418.929 ns
  Worst setup slack: -2.958 ns
```

Current status: functional simulation and bitstream generation pass, but the
generic tile-hybrid encoder is still not timing-closed at 125MHz. The remaining
critical paths are packet/capture control paths around `edge_ch -> raw_rd_addr`,
`pkt_state -> edge_ch` enables, header/FIFO payload generation, output FIFO
level feedback, and tracker edge-count updates.

Recommended next action: keep the timing-clean BPD2 fixed2 path as the signed
2Gbps baseline, and treat tile-hybrid as an exploratory generic encoder. To make
tile-hybrid signoff-capable, the next change should split packet replay into
smaller independent micro-engines or move the generic path to a lower guaranteed
rate instead of continuing local retiming in the current single packet FSM.

## 4-way codec candidate selector scaffold

- Time: 2026-07-01 20:56:32
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

- Added `src/rtl/la_codec_candidate_selector.v` as a one-cycle, timing-simple selector for up to four parallel codec/stat candidates.
- Selection contract: each candidate reports `valid`, `realtime_ok`, estimated `cost`, and opaque `meta`; the selector chooses the lowest-cost candidate among those that are valid and real-time safe. Ties resolve to the lower candidate index for deterministic replay. If no candidate qualifies, `overflow_required` is asserted so capture can stop/report to PC instead of silently violating the 2Gbps output budget.
- This is an architectural boundary only. It does not change the signed BPD2 fixed2 encoder or the existing tile-hybrid/MIX paths yet; future work can connect BPD_FIXED2, BPD_EVENT, MIX16/RAW, and RAW_ESCAPE estimators as independent candidate producers.
- Added `sim/tb_la_codec_candidate_selector.v` and `scripts/run_codec_candidate_selector_sim.ps1`.
- Verification:
  - `powershell -ExecutionPolicy Bypass -File scripts\run_codec_candidate_selector_sim.ps1`: PASS (`no_valid_requires_overflow`, `single_candidate`, `cheapest_candidate`, `ignore_not_realtime`, `tie_breaks_low_id`, `valid_but_not_realtime_overflows`).
  - `powershell -ExecutionPolicy Bypass -File scripts\run_bpd2_encoder16_sim.ps1`: PASS existing BPD2 cases, including fixed2 and expected overflow cases.
  - `powershell -ExecutionPolicy Bypass -File scripts\run_tile_hybrid_encoder16_sim.ps1`: PASS existing hybrid/fixed2 functional cases.
  - `powershell -ExecutionPolicy Bypass -File scripts\run_encoder_pressure16_sim.ps1`: still reproduces the known MIX pressure overflow case (`first_overflow_block=12`, `max_used_slots=8`), unchanged by this selector work.
- No Gowin PnR run in this step because the new selector is not yet wired into a board/selftest top. The current timing-signed BPD2 fixed2 path remains the 2Gbps baseline.

Next recommended step: connect the selector to a small BPD2 candidate-estimator wrapper first: candidate 0 = fixed2 frame mode, candidate 1 = event mode when sparse, candidate 2 = raw/escape. Keep the 16-bit output backend shared and only instantiate full emit engines for selected modes that need dedicated replay.

## BPD2 candidate estimator wrapper

- Time: 2026-07-01 21:03:45
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

- Added `src/rtl/la_bpd2_candidate_estimator16.v` as the first BPD2 candidate-estimator wrapper around `la_codec_candidate_selector`.
- Candidate mapping is now explicit and leaves the fourth lane open for later encoder/stat experiments:
  - candidate 0: `BPD_FIXED2`, valid when `fixed_mask` has exactly two active channels; cost = 1 word/group, real-time safe at the 2Gbps 16-bit output limit.
  - candidate 1: `BPD_EVENT`, valid when changed-channel count is 0..2; cost includes the pending RUN close word when `event_run_pending` is set.
  - candidate 2: `RAW_ESCAPE`, valid as a fallback/debug candidate with default cost 8 words for 16 channel bytes; it is not real-time safe unless enough output/FIFO credit is supplied.
  - candidate 3: external future candidate input, intended for later MIX/tile/stat variants without changing the selector boundary.
- Added `realtime_credit_words`: a candidate can be selected if its current cost fits `1 + credit` output words. This keeps the hard line-rate rule for sustained traffic while allowing sparse EVENT bursts to consume accumulated slack.
- `la_codec_candidate_selector` was adjusted so `in_valid` refreshes the combinational best-candidate calculation in simulation even when candidate inputs are already stable from reset.
- Added `sim/tb_la_bpd2_candidate_estimator16.v` and `scripts/run_bpd2_candidate_estimator16_sim.ps1`.
- Verification:
  - `powershell -ExecutionPolicy Bypass -File scripts\run_bpd2_candidate_estimator16_sim.ps1`: PASS (`static_event_zero_cost`, `one_changed_event`, `two_changed_fixed2_wins`, `two_changed_no_credit_overflows`, `two_changed_with_credit_event`, `run_plus_event_no_credit_overflows`, `raw_escape_not_realtime`, `external_fourth_candidate`).
  - `iverilog -g2012 -Wall ... tb_la_bpd2_candidate_estimator16`: PASS with no warnings.
  - `powershell -ExecutionPolicy Bypass -File scripts\run_codec_candidate_selector_sim.ps1`: PASS.
  - `powershell -ExecutionPolicy Bypass -File scripts\run_bpd2_encoder16_sim.ps1`: PASS existing BPD2 baseline.
  - `powershell -ExecutionPolicy Bypass -File scripts\run_tile_hybrid_encoder16_sim.ps1`: PASS existing tile-hybrid functional baseline.
- No Gowin PnR run in this step because this wrapper is still an estimator/selection boundary and is not wired into a board/selftest top. The signed 2Gbps data emitter remains `la_bpd2_fixed2_encoder16`.

Next recommended step: add a stateful BPD2 front-end wrapper that maintains `prev_channel_major`, event RUN credit, and selected-mode descriptors across a frame/microblock, then connect only the selected descriptor stream to a shared 16-bit output backend. Keep fixed2 as the dedicated fast emitter for exact 2Gbps payload frames.

## Adaptive VCD/Rice encoder validation plan

- Time: 2026-07-01 21:26:08
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Agreed validation plan for adding binary VCD-like event coding and Rice/counter coding to the adaptive LA encoder.

Scope and product constraint:

```text
Input target: 1GS/s * 16ch = 16Gbps raw sample stream
Validation output target: 16-bit parallel at 125MHz = 2Gbps
Required sustained compression for full-rate 16ch capture: at least 8:1
Overflow policy: if no selected mode can fit output budget plus FIFO credit, assert overflow, stop sampling, and report to PC.
```

Layer 1: Python golden model first.

```text
Extend scripts/model_bpd2_codec.py with these candidate models:
  BPD_FIXED2
  binary EVENT/VCD-like: delta/run + changed mask + changed values
  BUS_COUNTER16: start + step + count when a configured 16-bit bus is an exact counter/stride
  BUS_DELTA_RICE: predictor residual encoded with conservative Rice bit count
  MIX16_CONST_RAW
  RAW_ESCAPE
```

Required traces:

```text
static16
one_fast_channel
two_fast_channels
counter16
sparse_bus
spi_like
uart_like
random16
```

Golden-model metrics:

```text
raw_bytes
encoded_words
encoded_bytes
payload_words
words_per_group
gbps_at_125m
compression_ratio
selected_mode
overflow_expected
bit-exact decode result where the model emits reconstructable records
```

Counter16 acceptance in the model:

```text
encoded bitrate <= 2Gbps
compression ratio >= 8:1
bit-exact reconstruction over 512, 1024, 8192, and 65536 samples
random/incompressible streams must overflow instead of selecting an unsafe mode
```

Layer 2: RTL candidate-estimator verification.

```text
Extend la_bpd2_candidate_estimator16 or a successor wrapper so candidates report:
  valid
  realtime_ok
  cost_words
  mode
  meta
```

Selection expectations:

```text
counter16 -> BUS_COUNTER16 or BUS_DELTA_RICE
two_fast_channels -> BPD_FIXED2
sparse_bus -> EVENT/VCD-like
random16 -> overflow_required
```

The estimator must use conservative `cost_words = ceil(bit_count / 16)` for Rice and event formats. A variable-length candidate is selectable only when `cost_words <= output_budget + realtime_credit_words`.

Layer 3: RTL encoder/decoder simulation.

```text
For each selected mode:
  RTL encoder emits 16-bit words to CSV
  Python decoder reconstructs channel/sample data
  decoder compares bit-exact against the original synthetic trace
```

First real emitter to implement should be BUS_COUNTER16 because it directly proves the counter16 problem:

```text
header: mode, width=16, start, step, count
payload: optional Rice residual words for non-exact counter segments
```

Layer 4: pressure and signoff.

```text
Run long windows: 1024, 8192, 65536 groups/samples as appropriate.
Track: output FIFO max level, raw/input backlog, overflow flag, selected-mode histogram.
Pass: compressible streams do not overflow; incompressible streams overflow cleanly with PC-visible status.
```

Gowin signoff target after each real emitter is added:

```text
Top: la_adaptive_codec_selftest_lq144 or equivalent
par_clk: 125MHz
Fmax >= 125MHz
setup/hold violated endpoints = 0 / 0
resource use remains inside GW1N-LV4 budget
```

Implementation sequence:

```text
1. Extend Python model and record counter16 compression numbers.
2. Add/extend RTL estimator so selector can choose EVENT/VCD-like and BUS_COUNTER16/RICE.
3. Add BUS_COUNTER16 emitter and decoder oracle.
4. Add EVENT/VCD-like emitter if the model shows it is useful for sparse buses.
5. Add Rice residual only after the fixed counter/stride path is proven; Rice must stay a bus-specific candidate, not the default LA encoder.
```

## Adaptive codec Python model pass

- Time: 2026-07-01 21:32:10
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Implemented Layer 1 of the adaptive VCD/Rice validation plan: the Python golden model now evaluates multiple candidate codecs and performs an adaptive selection under the 2Gbps output budget.

Changed files:

```text
scripts/model_bpd2_codec.py
scripts/run_adaptive_codec_model.ps1
```

Model candidates now include:

```text
BPD_FIXED_MASK
BPD_EVENT
EVENT_VCD_MASK
BUS_COUNTER16
BUS_DELTA_RICE
MIX16_CONST_RAW
RAW_ESCAPE
```

The model reconstructs counter16 bitplanes back into 16-bit samples for the BUS_COUNTER16 exact-stride check. BUS_DELTA_RICE uses conservative `ceil(bit_count / 16)` word costing across Rice `k=0..8`. Adaptive selection only accepts candidates that are lossless, have no modeled overflow, and fit at most one 16-bit word per pclk group on average.

Verification commands:

```text
python -m py_compile scripts\model_bpd2_codec.py
python scripts\model_bpd2_codec.py --groups 1024 --mode all --self-check
python scripts\model_bpd2_codec.py --groups 64 --mode adaptive --candidates --self-check
powershell -ExecutionPolicy Bypass -File scripts\run_adaptive_codec_model.ps1
```

Key selected-mode results:

```text
groups=64, samples=512:
  counter16 -> BUS_COUNTER16 step=1, 6 words / 12 bytes, ratio 85.33:1, 0.188Gbps
  MIX16_CONST_RAW candidate for counter16: 199 words, ratio 2.57:1, 6.062Gbps, overflow
  random16 -> OVERFLOW

groups=128, samples=1024:
  counter16 -> BUS_COUNTER16 step=1, 6 words / 12 bytes, ratio 170.67:1, 0.094Gbps
  random16 -> OVERFLOW

groups=1024, samples=8192:
  counter16 -> BUS_COUNTER16 step=1, 6 words / 12 bytes, ratio 1365.33:1, 0.012Gbps
  two_fast_channels -> BPD_FIXED_MASK, 1029 words, 2.000Gbps
  sparse_bus -> BPD_EVENT, 146 words, 0.275Gbps
  spi_like -> EVENT_VCD_MASK, 452 words, 0.873Gbps
  uart_like -> BPD_EVENT, 158 words, 0.299Gbps
  random16 -> OVERFLOW

groups=8192, samples=65536:
  counter16 -> BUS_COUNTER16 step=1, 6 words / 12 bytes, ratio 10922.67:1, 0.001Gbps
  two_fast_channels -> BPD_FIXED_MASK, 8197 words, 2.000Gbps
  random16 -> OVERFLOW
```

Result: the model confirms that the old MIX16 path is not sufficient for full-rate counter16 (`~2.57:1`, above 2Gbps), while a configured BUS_COUNTER16 candidate easily satisfies the required `>=8:1` compression and `<=2Gbps` output target. EVENT/VCD-like coding is useful for sparse protocol-like traces, but is not the right answer for full counter16.

Next step: extend the RTL candidate estimator with BUS_COUNTER16 and EVENT_VCD_MASK cost lanes, keeping the current selector contract. Do not add a full Rice emitter yet; first prove the exact counter/stride candidate in RTL.

## Adaptive estimator BUS_COUNTER16 and EVENT_VCD lanes

- Time: 2026-07-01 21:38:12
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Implemented Layer 2 estimator work for the adaptive VCD/Rice plan. The RTL candidate estimator now exposes cost lanes for the next adaptive modes without adding a real output emitter yet.

Changed files:

```text
src/rtl/la_bpd2_candidate_estimator16.v
sim/tb_la_bpd2_candidate_estimator16.v
```

Estimator changes:

```text
Added inputs:
  event_vcd_enable
  bus_counter16_enable
  bus_prev_sample[15:0]
  bus_curr_sample[15:0]
  bus_expected_sample[15:0]

Added modes:
  MODE_EVENT_VCD  = 4'h4
  MODE_COUNTER16  = 4'h5
```

The top-level selector still has four lanes. To preserve that boundary, candidate 2 is now an internal auxiliary lane:

```text
candidate 0: BPD_FIXED2
candidate 1: BPD_EVENT
candidate 2: AUX = BUS_COUNTER16 first, else EVENT_VCD_MASK, else RAW_ESCAPE
candidate 3: external future candidate
```

Cost rules in this estimator step:

```text
BPD_EVENT:
  unchanged, valid for 0..2 changed channel bytes only

EVENT_VCD_MASK:
  valid for any nonzero changed-channel mask
  cost = 1 changed-mask word + ceil(changed_count / 2) payload words
  plus one word if a pending run must be closed

BUS_COUNTER16:
  valid when bus_curr_sample == bus_expected_sample
  cost = 0 per group in the estimator; frame/header cost is handled by the later emitter/front-end
  meta carries the observed bus step = bus_curr_sample - bus_prev_sample

RAW_ESCAPE:
  remains the debug/fallback candidate with configured RAW_ESCAPE_WORDS cost
```

Verification commands:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_bpd2_candidate_estimator16_sim.ps1
iverilog -g2012 -Wall -DSIM -DNO_VCD -I src\rtl -y src\rtl -s tb_la_bpd2_candidate_estimator16 -o reports\sim\bpd2_candidate_estimator16\tb_la_bpd2_candidate_estimator16_wall.vvp src\rtl\la_codec_candidate_selector.v src\rtl\la_bpd2_candidate_estimator16.v sim\tb_la_bpd2_candidate_estimator16.v
powershell -ExecutionPolicy Bypass -File scripts\run_codec_candidate_selector_sim.ps1
powershell -ExecutionPolicy Bypass -File scripts\run_bpd2_encoder16_sim.ps1
```

Estimator simulation passed these cases:

```text
static_event_zero_cost
one_changed_event
two_changed_fixed2_wins
two_changed_no_credit_overflows
two_changed_with_credit_event
run_plus_event_no_credit_overflows
raw_escape_not_realtime
raw_escape_with_credit
event_vcd_three_changed_with_credit
counter16_aux_wins
counter16_mismatch_overflows
external_fourth_candidate
```

Result: the RTL estimator can now select BUS_COUNTER16 for exact stride/counter samples, can select EVENT_VCD_MASK for a three-channel changed mask when credit is available, and still overflows cleanly when counter matching fails and no real-time candidate fits. This is still an estimator-only boundary; no BUS_COUNTER16 or EVENT_VCD output emitter has been added yet.

Next step: add a stateful front-end wrapper that derives `bus_curr_sample` / `bus_expected_sample` from configured bus channels across a frame, maintains counter validity, and emits a BUS_COUNTER16 descriptor only after the exact-stride condition is proven for the selected window.

## Adaptive RTL continuation

- Time: 2026-07-01 22:02:08
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Continuing Layer 2 work: connect stateful counter/VCD estimator signals toward encoder descriptor generation, preserving 2-4 candidate expansion space.

## Adaptive BUS_COUNTER16 RTL emitter

- Time: 2026-07-01 22:10:58
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Implemented the first real Layer 3 RTL emitter for the adaptive codec path: a standalone stateful `la_bpd2_adaptive_encoder16` wrapper around the existing candidate estimator.

Changed files:

```text
src/rtl/la_bpd2_adaptive_encoder16.v
sim/tb_la_bpd2_adaptive_encoder16.v
scripts/run_bpd2_adaptive_encoder16_sim.ps1
scripts/check_bpd2_adaptive_counter16.py
```

Current scope:

```text
input: one pclk group = 16 channel bytes = 8 consecutive 16-bit bus samples
counter detector: reconstructs all 8 bus samples from channel_major each group
exact-stride rule: first group infers start and step; every later sample must equal expected + step
output token stream: 16-bit words with out_valid/out_ready
BUS_COUNTER16 descriptor: F0B2, F510, start, step, count_lo, count_hi
```

The module instantiates `la_bpd2_candidate_estimator16` and exposes estimator decision/candidate status plus per-lane group counters. This preserves the intended expansion shape where 2-4 candidate statistics/encoders can run in parallel and a later selector can choose the final coding plan. The currently implemented real emitter only commits BUS_COUNTER16 after the full frame/window has proven exact. If the counter check fails, the module asserts `overflow` and emits no descriptor; this matches the product rule that incompressible or unsupported streams stop capture and report an error rather than silently exceeding the 2Gbps output limit.

Important implementation detail:

```text
The estimator's BUS_COUNTER16 lane only checks the configured sample presented to it for cost selection.
The new wrapper separately checks all 8 samples in the pclk group.
The corrupt-sample test intentionally changes sample3 while leaving the group tail compatible; estimator AUX still counts the group, but the stateful wrapper rejects the frame and raises overflow.
```

Verification commands:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_bpd2_adaptive_encoder16_sim.ps1
C:\iverilog\bin\iverilog.exe -g2012 -Wall -DSIM -DNO_VCD -I src\rtl -y src\rtl -s tb_la_bpd2_adaptive_encoder16 -o reports\sim\bpd2_adaptive_encoder16\tb_la_bpd2_adaptive_encoder16_wall.vvp src\rtl\la_codec_candidate_selector.v src\rtl\la_bpd2_candidate_estimator16.v src\rtl\la_bpd2_adaptive_encoder16.v sim\tb_la_bpd2_adaptive_encoder16.v
python -m py_compile scripts\check_bpd2_adaptive_counter16.py scripts\model_bpd2_codec.py
powershell -ExecutionPolicy Bypass -File scripts\run_bpd2_candidate_estimator16_sim.ps1
powershell -ExecutionPolicy Bypass -File scripts\run_bpd2_encoder16_sim.ps1
powershell -ExecutionPolicy Bypass -File scripts\run_codec_candidate_selector_sim.ps1
powershell -ExecutionPolicy Bypass -File scripts\run_adaptive_codec_model.ps1
```

New simulation cases:

```text
counter_step1_64_groups -> descriptor start=0000 step=0001 samples=512
counter_step3_17_groups -> descriptor start=1234 step=0003 samples=136
counter_step1_output_stall -> descriptor survives out_ready stalls
counter_corrupt_overflow -> no descriptor, overflow=1
```

The runner now writes `reports/sim/bpd2_adaptive_encoder16/adaptive_counter16_words.csv` and then runs `scripts/check_bpd2_adaptive_counter16.py`. The Python checker decoded 3 BUS_COUNTER16 descriptors and reconstructed the expected sample sequences bit-exact.

Result: the counter16 product case now has a real RTL output descriptor path, not only a cost model. It still is not connected to the board/selftest top and does not yet emit BPD_FIXED2, BPD_EVENT, EVENT_VCD, RAW_ESCAPE, or Rice residual payloads. The next implementation step should add either BPD_FIXED2 passthrough into this adaptive wrapper or a small per-frame selector that can choose between the existing BPD2 fixed/event emitter and the new BUS_COUNTER16 descriptor emitter.

## Adaptive BPD_FIXED2 stream path

- Time: 2026-07-02 06:37:43
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Extended the standalone adaptive RTL wrapper so the frame can now select a real BPD_FIXED2 streaming emitter or the existing BUS_COUNTER16 descriptor emitter.

Changed files:

```text
src/rtl/la_bpd2_adaptive_encoder16.v
sim/tb_la_bpd2_adaptive_encoder16.v
scripts/run_bpd2_adaptive_encoder16_sim.ps1
```

Architecture decision:

```text
BPD_FIXED2 is a real-time stream path, not a post-frame fallback.
BUS_COUNTER16 can be committed after the frame because its output is only a 6-word descriptor.
Two-channel BPD_FIXED2 is exactly 1 output word per pclk group, i.e. the full 2Gbps budget.
Therefore a design that waits until frame end and then chooses BPD_FIXED2 would need to buffer the full 2Gbps stream, which is not scalable on GW1N-LV4.
```

Current frame selection rule in `la_bpd2_adaptive_encoder16`:

```text
bus_counter16_enable=1 -> use BUS_COUNTER16 stateful detector and end-of-frame descriptor
bus_counter16_enable=0 and fixed2_enable=1 -> use BPD_FIXED2 stream path
neither enabled -> overflow/error
```

The BPD_FIXED2 path reuses the existing `la_bpd2_encoder16` with `fixed_mode=1`. This keeps the exact same token contract already covered by the BPD2 encoder regression:

```text
F0B2, F101, fixed_mask, frame_groups, payload..., F0E0
```

The wrapper now has a `frame_groups` input for the fixed-mode header. It still exposes the estimator selected candidate and per-lane counters, so an upstream/statistical controller can later run 2-4 candidate statistics in parallel and choose which real emitter to arm for the next frame/window.

New adaptive-wrapper simulation cases:

```text
counter_step1_64_groups      -> BUS_COUNTER16 descriptor, 6 words
counter_step3_17_groups      -> BUS_COUNTER16 descriptor, step=3
counter_step1_output_stall   -> BUS_COUNTER16 descriptor survives output stalls
counter_corrupt_overflow     -> exact-counter violation, no descriptor, overflow=1
fixed1_stream                -> BPD_FIXED2 stream, mask=0001, 8 groups, 9 words
fixed2_stream                -> BPD_FIXED2 stream, mask=0003, 8 groups, 13 words
fixed1_output_stall          -> 0.5 word/group fixed stream survives ready stalls
```

A deliberate `fixed2_output_stall` experiment was rejected: two-channel fixed2 is already exactly 1 word/group, so any sustained `out_ready` bubble makes the downstream port slower than 2Gbps and must overflow. This confirms that the output FIFO/parallel port must sustain one 16-bit word per 125MHz cycle for the two-channel fixed case.

Verification commands:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_bpd2_adaptive_encoder16_sim.ps1
C:\iverilog\bin\iverilog.exe -g2012 -Wall -DSIM -DNO_VCD -I src\rtl -y src\rtl -s tb_la_bpd2_adaptive_encoder16 -o reports\sim\bpd2_adaptive_encoder16\tb_la_bpd2_adaptive_encoder16_wall.vvp src\rtl\la_codec_candidate_selector.v src\rtl\la_bpd2_candidate_estimator16.v src\rtl\la_bpd2_encoder16.v src\rtl\la_bpd2_adaptive_encoder16.v sim\tb_la_bpd2_adaptive_encoder16.v
python -m py_compile scripts\check_bpd2_adaptive_counter16.py scripts\model_bpd2_codec.py
powershell -ExecutionPolicy Bypass -File scripts\run_bpd2_candidate_estimator16_sim.ps1
powershell -ExecutionPolicy Bypass -File scripts\run_bpd2_encoder16_sim.ps1
powershell -ExecutionPolicy Bypass -File scripts\run_codec_candidate_selector_sim.ps1
powershell -ExecutionPolicy Bypass -File scripts\run_adaptive_codec_model.ps1
```

Results: all commands passed, and the Python descriptor checker still decoded 3 BUS_COUNTER16 descriptors bit-exact from the adaptive-wrapper CSV output.

Remaining limitation: this is still a standalone RTL wrapper, not wired to the 16-bit parallel board/selftest top. It also does not yet implement BPD_EVENT, EVENT_VCD, RAW_ESCAPE, or Rice emitters inside the adaptive wrapper. The next useful step is to add a small stats-to-arm controller: run candidate statistics over a short previous window, arm exactly one real-time emitter for the next window, and overflow if the armed emitter's assumptions are violated.

## Adaptive encoder output FIFO and PnR blocker

- Time: 2026-07-02 07:27:20 +08:00
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Implemented the requested output-FIFO-facing adaptive encoder behavior and wired it into the LQ144 BPD2 selftest project for real Gowin place-and-route validation.

Changed RTL/test/project files:

```text
src/rtl/la_bpd2_adaptive_encoder16.v
src/rtl/la_bpd2_candidate_estimator16.v
src/rtl/la_bpd2_selftest_lq144.v
sim/tb_la_bpd2_adaptive_encoder16.v
sim/tb_la_bpd2_candidate_estimator16.v
scripts/check_bpd2_adaptive_counter16.py
fpga_la_bpd2_selftest_lq144.gprj
```

Functional changes:

```text
1. la_bpd2_adaptive_encoder16 now owns a small output FIFO.
2. Both BUS_COUNTER16 descriptor words and BPD_FIXED2 stream words write through that FIFO.
3. The external out_valid/out_data path reads from the FIFO; output_fifo_level is exposed.
4. If BPD_FIXED2 or the output FIFO cannot keep up, the encoder asserts overflow, stops the active frame, drains remaining buffered words, then emits an error frame.
5. Error frame format is: F0B2, F0EF, reason, in_groups_lo, in_groups_hi.
6. Error reasons currently implemented:
   0001 no enabled mode
   0002 BUS_COUNTER16 exact-stride mismatch
   0003 stream/output FIFO overflow
   0004 restart while busy
```

The selftest top now instantiates the adaptive wrapper instead of the older fixed2-only encoder. `test_mode=0` drives the BPD_FIXED2 stream path; `test_mode=1` drives the BUS_COUNTER16 descriptor path. The Gowin project explicitly includes the candidate selector, candidate estimator, and adaptive encoder sources so synthesis cannot silently use the old fixed-only path. Estimator/status outputs are tied into status logic to prevent the estimator/selector from being swept out during PnR.

Focused timing fixes attempted before stopping:

```text
1. Replaced the counter16 all-sample serial expected-value loop with parallel adjacent-delta checks.
2. Added a candidate-estimator register stage before the selector.
3. Replaced serial popcount functions with explicit balanced popcount trees.
4. Registered the current group's expected sample7 for the estimator path.
5. Replaced the 128-bit group equality with byte compares plus a balanced AND tree.
```

Simulation/compile verification:

```text
C:\iverilog\bin\iverilog.exe -g2012 -Wall -DSIM -DNO_VCD -I src\rtl -y src\rtl -s tb_la_bpd2_adaptive_encoder16 -o reports\sim\tb_la_bpd2_adaptive_encoder16_check.vvp sim\tb_la_bpd2_adaptive_encoder16.v
C:\iverilog\bin\iverilog.exe -g2012 -Wall -DSIM -DNO_VCD -I src\rtl -y src\rtl -s la_bpd2_selftest_lq144 -o reports\sim\la_bpd2_selftest_lq144_check.vvp src\rtl\la_bpd2_selftest_lq144.v
powershell -ExecutionPolicy Bypass -File scripts\run_bpd2_adaptive_encoder16_sim.ps1
powershell -ExecutionPolicy Bypass -File scripts\run_bpd2_candidate_estimator16_sim.ps1
powershell -ExecutionPolicy Bypass -File scripts\run_codec_candidate_selector_sim.ps1
powershell -ExecutionPolicy Bypass -File scripts\run_bpd2_encoder16_sim.ps1
python -m py_compile scripts\check_bpd2_adaptive_counter16.py scripts\model_bpd2_codec.py
```

All simulation and compile checks passed. The adaptive regression now includes `fixed2_output_fifo_overflow`, which intentionally stalls the output side until the FIFO/stream path overflows, then verifies the trailing error frame. The Python checker also verifies that `counter_corrupt_overflow` emits the expected `F0B2,F0EF,0002,0010,0000` error frame.

Gowin PnR was run after simulation:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_gowin_la_bpd2_selftest_lq144.ps1
```

Result: PnR completed and generated a bitstream/report, but timing did not close. This implementation must not be treated as signoff for the 125 MHz pclk / 1GS/s x 16ch product target.

Final PnR timing summary from `impl\pnr\fpga_la_bpd2_selftest_lq144_tr_content.html`:

```text
Clock: par_clk_d
Constraint: 125.000 MHz / 8.000 ns
Actual Fmax: 51.761 MHz
Setup violated endpoints: 1341
Hold violated endpoints: 0
Setup TNS: -7651.681
```

Resource summary from `impl\pnr\fpga_la_bpd2_selftest_lq144.rpt.txt`:

```text
Logic:    2053/4608, 45%  (1375 LUT, 678 ALU)
Register: 1050/3756, 28%  (1032 logic FF, 18 I/O FF)
CLS:      1343/2304, 59%
I/O Port: 24/120, 20%
CLKDIV:   1/6
rPLL:     1/2
BSRAM:    0
```

The final worst paths are still inside the adaptive encoder/statistics fabric:

```text
Worst path 1:
  start: encoder/prev_channel_major_88_s1
  end:   encoder/estimator/candidate_meta_flat_r_94_s1
  slack: -11.319 ns
  arrival: 21.559 ns

Worst path 3:
  start: channel_major_33_s0
  end:   encoder/counter16_valid_so_far_s1
  slack: -11.153 ns
  arrival: 21.393 ns
```

Conclusion:

```text
The output FIFO/error-frame behavior is functionally working in simulation, and the selftest project now exercises the adaptive wrapper through Gowin PnR. However, the current single-cycle 16-sample counter/statistics fabric is still far from 125 MHz on GW1N-LV4. More codec features should not be added until this timing blocker is removed.
```

Recommended next step:

```text
Split the 125 MHz real-time path from the statistics/selection path.

The pclk path should only do bounded, shallow work per group:
  - register the incoming channel_major group,
  - push or emit through the already-armed real encoder,
  - detect FIFO overflow and stop capture.

Counter/event/VCD/Rice statistics should move to a staged pipeline or to a previous-window statistics controller. It can still support 2-4 parallel candidate statistics/encoders, but candidate selection must arm the next window/frame rather than feed a deep same-cycle decision path. The next PnR target should be a minimal always-armed BUS_COUNTER16 or BPD_FIXED2 path at 125 MHz before reconnecting multi-candidate adaptive selection.
```

## 2026-07-02 channel-tile64 2-BSRAM/300MHz raw-bank experiment

Implemented a focused storage experiment for the proposed layout:

```text
capture pclk 125MHz
  -> 128-bit sample-major group
  -> 16x 8-bit channel-major bytes
  -> accumulate 8 bytes per channel
  -> write 16 channel rows, each row 64-bit, into a 2x SDPX9B 64-bit raw bank
```

Added `la_channel_tile64_bank64`, `la_board_raw_bank64_dc`, a 50MHz-to-300MHz rPLL wrapper, a LQ144 selftest top, Icarus simulation script, and a Gowin implementation target. The unit simulation passes:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_channel_tile64_bank64_sim.ps1
PASS tb_la_channel_tile64_bank64 chunks=12 rows=192 crc=0000
```

The first PnR attempt used SDPX9B bypass read mode (`READ_MODE=0`). It generated a bitstream but did not close timing:

```text
Logic:    810/4608 (18%)
Register: 959/3756 (26%)
BSRAM:    2/10
CLKDIV:   1/6
rPLL:     2/2
Setup/Hold violated endpoints: 469 / 0
par_clk_d constraint/actual: 125.000 / 100.797 MHz
ram_clk constraint/actual: 300.030 / 121.766 MHz
```

The worst `ram_clk` paths were from SDPX9B `DO` to fabric registers. UG285 states that SDPB/SDPX9B supports bypass and pipeline read modes, with the output pipeline register controlled by `READ_MODE`; DS100 lists the GW1N-4 C6/I5 bypass clock-to-output path as about 3.460 ns and the output-register clock-to-output path as about 0.827 ns. Therefore the local dual-clock RAM wrapper was parameterized and this experiment was rerun with `READ_MODE=1`, adding one read-latency cycle and one metadata pipeline stage.

Simulation still passes after enabling pipeline read, but PnR remains far from 300MHz:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_gowin_la_channel_tile64_selftest_lq144.ps1
Bitstream generation: success

Logic:    810/4608 (18%)
Register: 969/3756 (26%)
BSRAM:    2/10
CLKDIV:   1/6
rPLL:     2/2

Setup/Hold violated endpoints: 629 / 0
par_clk_d constraint/actual: 125.000 / 100.394 MHz
ram_clk constraint/actual: 300.030 / 132.190 MHz
Worst ram_clk setup slack: about -4.232 ns
```

The pipeline-read change removed the pure BSRAM-output bottleneck, but the remaining failing paths are still inside the 300MHz RAM service domain: snapshot-slot selection, 4-lane staged muxing into `wr_pipe_word*`, `wr_pipe_addr` to `ram_wr_data`, and chunk/readback control. This confirms that the 2-BSRAM/64-bit/300MHz approach has good theoretical bandwidth but is not a practical timing-closure direction on this small GW1N-LV4 design in the current architecture. It also consumes both PLLs in the selftest target, leaving no PLL margin for later MIPI/CSI or other clocks.

Recommended next storage step:

```text
Move back to a lower-frequency wide-bank structure:
  - keep pclk-domain capture at 125MHz,
  - use four SDPX9B blocks as one 128-bit raw bank,
  - write channel-major rows in wider groups instead of servicing a narrow 64-bit bank at 300MHz,
  - keep encoder/output clocking separate, but do not depend on a 300MHz raw-bank service clock for the first signed architecture.

The 2-BSRAM/300MHz branch should remain as a measured rejected prototype unless a later floorplanned primitive-level implementation proves otherwise.
```

## 2026-07-02 BSRAM 300MHz microtest follow-up

The 300MHz raw-bank result was decomposed into smaller tests to check whether
the failure was caused by resource pressure, routing congestion, the BSRAM
primitive itself, or the surrounding RAM-service logic.

First, a read-register microtest kept only two SDPX9B blocks, simple LFSR-style
read/write addresses, and one fabric register that samples the 64-bit RAM read
data. Icarus syntax checking passed, but Gowin PnR did not close timing:

```text
Target: GW1N-LV4LQ144C6/I5
Resource: Logic 3/4608, Register 17/3756, BSRAM 2/10, rPLL 1/2
ram_clk constraint/actual: 300.030 / 255.615 MHz
Setup/Hold violated endpoints: 6 / 0
Worst setup examples:
  wr_addr_0_s0 -> rd_addr_0_s0: about -0.579 ns
  rd_addr_7_s0 -> rd_addr_8_s0: about -0.429 ns
  raw_bank/ram0/ram/DO[18] -> rd_hold_18_s0: about -0.012 ns
```

This test is intentionally tiny, so the result supports the user's concern:
the blocker is not LUT/FF capacity. Even a stripped 300MHz path has very little
margin once a real read-data fabric register and address sequencing are present.

Then a write-only microtest was reduced further: read address is constant, two
SDPX9B blocks are preserved, and the design only drives write address/data into
the 64-bit bank while exporting a small status vector. This version does close:

```text
Target: GW1N-LV4LQ144C6/I5
Resource: Logic 2/4608, Register 9/3756, BSRAM 2/10, rPLL 1/2
ram_clk constraint/actual: 300.030 / 304.620 MHz
Setup/Hold violated endpoints: 0 / 0
Worst setup slack: +0.050 ns
Worst hold slack: +0.791 ns
```

Conclusion:

```text
The Gowin BSRAM 380MHz headline is not the same thing as a signed product
datapath. A near-primitive write-only path can close at 300MHz on this part, but
with only about 50ps worst setup slack. The moment a useful read path, address
sequence, channel mux, slot control, or encoder replay boundary is added, the
available margin disappears.
```

The practical recommendation is unchanged:

```text
Do not make the first product architecture depend on a 2-BSRAM 64-bit raw bank
serviced at 300MHz. Keep the 4-BSRAM 128-bit pclk-domain raw bank as the
signoff-oriented direction, and treat any later 2-BSRAM/300MHz retry as a
floorplanned primitive-level experiment rather than the main product path.
```

## 2026-07-02 low-speed PARLIO FIFO dump target

Implemented `la_capture_1g4b_parlio_fifo_lq144` for the next board validation
step with a 16-channel PC logic analyzer. This target keeps the 1GS/s-equivalent
counter to channel-major to IIR filter to RAW/MIX16 encoder path, then dumps the
encoder output through one extra 512x16 BSRAM FIFO and an 8-bit
source-synchronous debug port.

The debug output uses only 13 analyzer channels:

```text
par_d[7:0], par_clk, par_valid, status_lock, status_overflow, status_input_xor
```

The first TX implementation dropped every second 16-bit encoder word. The byte
stream showed `aa55, 0000, 0184...` instead of the expected
`aa55, 044c, 0000...`. Root cause was the direct BSRAM-read to output path and
strobe/data phasing. The TX was rewritten as an explicit state machine and a
registered load stage was inserted before `par_d`.

Final simulation results:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_1g4b_parlio_fifo_lq144_sim.ps1 -ForceRaw 0
PASS tb_la_capture_1g4b_parlio_fifo_lq144 byte_count=398 overflow=0
PASS 1g4b selftest packets=1 raw=0 mix=1 first_seq=0 last_seq=0 first_sample=0x0000 last_sample=0x01ff samples=512

powershell -ExecutionPolicy Bypass -File scripts\run_1g4b_parlio_fifo_lq144_sim.ps1 -ForceRaw 1
PASS tb_la_capture_1g4b_parlio_fifo_lq144 byte_count=1034 overflow=0
PASS 1g4b selftest packets=1 raw=1 mix=0 first_seq=0 last_seq=0 first_sample=0x0000 last_sample=0x01ff samples=512
```

The default MIX run generated all required waveform artifacts:

```text
wave\la_capture_1g4b_parlio_fifo_lq144\la_capture_1g4b_parlio_fifo_lq144.vcd
wave\la_capture_1g4b_parlio_fifo_lq144\la_capture_1g4b_parlio_fifo_lq144.sr
wave\la_capture_1g4b_parlio_fifo_lq144\la_capture_1g4b_parlio_fifo_lq144.dsl
```

Gowin build result:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_gowin_la_capture_1g4b_parlio_fifo_lq144.ps1
target:       GW1N-LV4LQ144C6/I5
setup/hold:   0 / 0 violated endpoints
ides_pclk:    125.000 MHz constraint, 125.961 MHz actual
enc_clk:      62.500 MHz constraint, 62.858 MHz actual
resource:     Logic 2113/4608, Register 2043/3756, BSRAM 5/10
bitstream:    impl\pnr\fpga_la_capture_1g4b_parlio_fifo_lq144.fs
```

The board wiring list and capture settings were added to
`docs/lq144_board_bringup.md`.

## 2026-07-02 GW1N-4B reset/debug FIFO and channel-tile128 follow-up

The LQ144 board target is now treated as the actual `GW1N-4B /
GW1N-LV4LQ144C6/I5` device. The 1G PARLIO FIFO dump target was updated
accordingly:

```text
fpga_la_capture_1g4b_parlio_fifo_lq144.gprj: GW1N-4B / gw1n4b-011
scripts\run_gowin_la_capture_1g4b_parlio_fifo_lq144.ps1: set_device GW1N-4B
gowin_rpll_50m_to_500m.v: rPLL DEVICE = GW1N-4B
reset_n: LQ144 pin 97
```

The PARLIO debug FIFO had previously appeared as the worst timing path even
though it only drains encoder words to a slow validation port. The reason was
not BSRAM data bandwidth; it was FIFO control logic. The initial full/empty
and level implementations let pointer/occupancy comparisons feed back into
`rd_valid`, `full`, or `level` in the same 125 MHz cycle. Gowin then reported
paths such as pointer/level control into `tx8/fifo` flags.

The FIFO was changed to a one-slot-empty 512-entry ring:

```text
usable capacity: 511 x 16-bit words
functional full/empty: registered pointer flags
fifo_level: real only under SIM; constant in synthesis
```

This preserves the default MIX and force-RAW debug simulations:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_1g4b_parlio_fifo_lq144_sim.ps1 -ForceRaw 0
PASS tb_la_capture_1g4b_parlio_fifo_lq144 byte_count=398 overflow=0
PASS 1g4b selftest packets=1 raw=0 mix=1 first_seq=0 last_seq=0 first_sample=0x0000 last_sample=0x01ff samples=512

powershell -ExecutionPolicy Bypass -File scripts\run_1g4b_parlio_fifo_lq144_sim.ps1 -ForceRaw 1
PASS tb_la_capture_1g4b_parlio_fifo_lq144 byte_count=1034 overflow=0
PASS 1g4b selftest packets=1 raw=1 mix=0 first_seq=0 last_seq=0 first_sample=0x0000 last_sample=0x01ff samples=512
```

The current GW1N-4B PnR result for the PARLIO FIFO dump target is:

```text
setup/hold violated endpoints: 0 / 0
ides_pclk constraint/actual:   125.000 / 128.727 MHz
enc_clk constraint/actual:     62.500 / 78.476 MHz
resource: Logic 2089/4608, Register 2035/3756, I/O 48/120, BSRAM 5/10
```

For the storage architecture follow-up, a new 4-BSRAM channel-tile prototype
was added:

```text
src\rtl\la_channel_tile64_bank128.v
src\rtl\la_channel_tile64_bank128_selftest_lq144.v
sim\tb_la_channel_tile64_bank128.v
scripts\run_channel_tile64_bank128_sim.ps1
scripts\run_gowin_la_channel_tile64_bank128_selftest_lq144.ps1
```

The data layout is:

```text
input per pclk:      16 channel-major bytes = 128 bits
tile length:         8 pclk groups
stored row:          two adjacent channels x 8 bytes = 128 bits
rows per tile:       8 rows for 16 channels
write bandwidth:     one 128-bit row per pclk into four SDPX9B blocks
replay granularity:  one read returns two 64-bit contiguous channel rows
```

The first bank128 implementation used `snap0/snap1` and selected rows through
a `wr_slot/wr_pair` mux. It simulated, but PnR failed at 125 MHz:

```text
setup/hold violated endpoints: 540 / 0
par_clk_d constraint/actual:   125.000 / 89.780 MHz
worst family: wr_slot/wr_pair -> ram_wr_data
```

The implementation was then changed to a streaming queue:

```text
active_pair[0..7]: accumulates two-channel 128-bit rows during the tile
wr_queue[0..7]: loaded when the tile closes
writer: emits wr_queue[0] each pclk and shifts the queue
```

This removes the wide write-data mux. Unit simulation passes:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_channel_tile64_bank128_sim.ps1
PASS tb_la_channel_tile64_bank128 chunks=12 pairs=96 crc=0000 committed=12
```

The selftest PnR with dynamic warmup/capture gating still failed because the
warmup gate fanned into the wide queue update path:

```text
setup/hold violated endpoints: 292 / 0
par_clk_d constraint/actual:   125.000 / 109.869 MHz
worst family: warmup_count/capture_enable -> wr_queue
```

When the selftest ties capture on continuously, measuring the storage structure
itself, the target closes:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_gowin_la_channel_tile64_bank128_selftest_lq144.ps1
setup/hold violated endpoints: 0 / 0
par_clk_d constraint/actual:   125.000 / 142.891 MHz
resource: Logic 453/4608, Register 713/3756, I/O 24/120, BSRAM 4/10, CLKDIV 1/6, rPLL 1/2
```

Conclusion:

```text
The practical storage direction is the 4-BSRAM, 128-bit, pclk-domain
channel-tile bank with queue-based writes. It provides the desired replay
property: a read returns contiguous 8-byte channel data, two channels per
128-bit row. Avoid 2-BSRAM/300MHz service clocks and avoid dynamic capture
gates feeding the wide queue path. Start/stop control should be handled at a
narrow registered boundary outside the hot row-update datapath.
```

Follow-up after reviewing the replay/output boundary: a 128-bit row latch is
not useful as an output packet cache by itself, because the packet writer works
per channel and cannot safely commit final FIFO bytes until the packet decision
and length are known. Added a one-channel staging prototype instead:

```text
src\rtl\la_row128_channel_stage64.v
sim\tb_la_row128_channel_stage64.v
scripts\run_row128_channel_stage64_sim.ps1
```

The stager accepts one 128-bit row and `active_mask`. It emits the selected
64-bit channel unit, uses one 64-bit pending register only when both halves are
selected, and drops the unused half when only one channel of the pair is active.
Simulation passed:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_row128_channel_stage64_sim.ps1
PASS tb_la_row128_channel_stage64 emitted=36
```

The existing bank128 unit simulation still passes after adding an explicit
`rd_ready` issue-credit port:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_channel_tile64_bank128_sim.ps1
PASS tb_la_channel_tile64_bank128 chunks=12 pairs=96 crc=0000 committed=12
```

The 4-BSRAM selftest PnR still closes on `GW1N-4B / GW1N-LV4LQ144C6/I5`:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_gowin_la_channel_tile64_bank128_selftest_lq144.ps1
setup/hold violated endpoints: 0 / 0
par_clk_d constraint/actual:   125.000 / 142.891 MHz
resource: Logic 453/4608, Register 713/3756, I/O 24/120, BSRAM 4/10, CLKDIV 1/6, rPLL 1/2
```

Important interface note: `rd_ready` is a raw-bank read-issue credit. Since the
bank has read latency, it cannot be directly tied to the single-channel
stager's `row_ready` without an outstanding-read counter or a small row FIFO.
If the final replay path chooses to always discard the unused half-row instead
of pending it, the effective replay bandwidth is one 64-bit channel unit per
encoder cycle. That means 250MHz is exactly 16Gbps and 300MHz gives 19.2Gbps
before packet overhead or transport overflow handling.

## Bank128 replay scheduler and CM64 packet prototype

Added the first bank128 replay scheduler and channel-major packet prototype:

```text
src\rtl\la_bank128_replay_stage64.v
src\rtl\la_cm64_packet16.v
src\rtl\la_bank128_replay_packet_selftest_lq144.v
sim\tb_la_bank128_replay_stage64.v
sim\tb_la_bank128_replay_packet16.v
scripts\run_bank128_replay_stage64_sim.ps1
scripts\run_bank128_replay_packet16_sim.ps1
scripts\run_gowin_la_bank128_replay_packet_selftest_lq144.ps1
constraints\la_bank128_replay_packet_selftest_lq144.cst
constraints\la_bank128_replay_packet_selftest_lq144.sdc
fpga_la_bank128_replay_packet_selftest_lq144.gprj
```

`la_channel_tile64_bank128` now reports `rd_issued`, so the replay scheduler can
distinguish a granted read issue from merely being ready. The replay scheduler
tracks outstanding bank reads, captures the active mask at issue time, stages
returned 128-bit rows, and emits selected 64-bit channel units. The packet
writer emits a temporary CM64 packet format:

```text
0xba64, seq, raw_mask, chunk_count, total_units, then 64-bit/channel payload
```

This packet format is a validation container for channel-major replay. It does
not replace the current RAW/MIX16 debug FIFO output because RAW/MIX16 expects a
different unit-major payload order.

Simulation results:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_row128_channel_stage64_sim.ps1
PASS tb_la_row128_channel_stage64 emitted=36

powershell -ExecutionPolicy Bypass -File scripts\run_bank128_replay_stage64_sim.ps1
PASS tb_la_bank128_replay_stage64 chunks=12 emitted=108 mask=b5a3 row_level=0 outstanding=0 crc=0000

powershell -ExecutionPolicy Bypass -File scripts\run_bank128_replay_packet16_sim.ps1
PASS tb_la_bank128_replay_packet16 chunks=8 active=9 words=293
```

Gowin PnR for `la_bank128_replay_packet_selftest_lq144` still fails timing at
125MHz after two focused attempts:

```text
attempt 1, pipelined la_row128_channel_stage64:
  setup/hold violated endpoints: 1103 / 0
  par_clk_d constraint/actual:   125.000 / 92.256 MHz
  worst family: row_rd_ptr -> row FIFO output -> stage row registers

attempt 2, pipelined stager and shift-register row FIFO:
  setup/hold violated endpoints: 1288 / 0
  par_clk_d constraint/actual:   125.000 / 87.863 MHz
  worst slack:                   -3.381 ns
  worst family: stage_row_valid -> stage_load/control -> row_data_mem update
  resource: Logic 1025/4608, Register 1637/3756, BSRAM 4/10
```

Per the stop-on-failure instruction, this path was not pushed further in this
iteration. The practical takeaway is that the bank128 raw storage is still the
right primitive, but this replay scheduler moves or gates too much 128-bit data
under one control cone. The next revision should avoid a row FIFO on the hot
path: issue reads only when the downstream stage can accept a fixed-latency
return, register the BSRAM return once, and let packet backpressure stop future
read issues instead of shifting wide row registers.

## Bank128 replay packet timing closure

- Time: 2026-07-02 21:52:51
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Added docs/product_design_spec.md to freeze the product target: 1 GS/s * 16 channels remains fixed, compression selection is per microblock/frame segment, the internal encoder/output path should be 64-bit or wider, output FIFO full is an error/stop/drain/error-frame condition, and GW1N-8LQ144 is allowed only if the GW1N-4 implementation cannot fit or close timing. Reworked the bank128 replay/packet timing prototype. la_bank128_replay_stage64 now uses a single outstanding bank read and a single 128-bit return slot instead of the previous 4-deep 128-bit shift FIFO. Stage row loading is paced by a registered stage-ready observation, so row_ready from la_row128_channel_stage64 no longer controls a same-cycle 128-bit row replacement. la_cm64_packet16 was rewritten as a one-hot header/load/data packetizer using 80-bit header and 64-bit payload shift registers; unit_ready is registered. la_channel_tile64_bank128 now accumulates channel-pair rows with 8-bit shifts instead of a cap_phase byte-lane mux, and the writer-free decision used for tile loading is registered one cycle ahead. The LQ144 selftest top registers capture_enable and removes the wide debug XOR from status_input_xor. Updated tb_la_bank128_replay_stage64 to wait for drain completion with a guard instead of using a fixed 420-cycle wait. Verification: scripts/run_channel_tile64_bank128_sim.ps1 PASS, scripts/run_bank128_replay_stage64_sim.ps1 PASS emitted=108, scripts/run_bank128_replay_packet16_sim.ps1 PASS words=293. Gowin PnR command scripts/run_gowin_la_bank128_replay_packet_selftest_lq144.ps1 completed after one transient license retry. Final timing for fpga_la_bank128_replay_packet_selftest_lq144 on GW1N-LV4LQ144C6/I5: setup violated endpoints 0, hold violated endpoints 0, par_clk_d constraint 125.000 MHz, actual Fmax 126.769 MHz, worst setup slack +0.112 ns. Resource: Logic 676/4608 (15%), Register 1235/3756 (33%), I/O Port 24/120 (20%), BSRAM 4/10 (40%). Note: the current timing-clean replay/packet16 path is intentionally conservative and validates the 16-bit packet sink timing; product-level 64-bit-or-wider output FIFO and parallel estimator framework remain the next validation items.

## Candidate estimator baseline before Rice/gap expansion

- Time: 2026-07-02 21:54:10
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Started product validation item 2 after closing replay/packet timing. Existing candidate-selection baseline is clean: scripts/run_codec_candidate_selector_sim.ps1 PASS and scripts/run_bpd2_candidate_estimator16_sim.ps1 PASS. Current la_bpd2_candidate_estimator16 already evaluates fixed2, event/RLE-style, event_vcd, counter16, raw_escape, and one external candidate slot through la_codec_candidate_selector. This is enough to plug in a Rice/gap statistic as an external candidate for the next step, but the product spec ultimately wants RAW, RLE, VCD/event, Rice/gap, and BPD/delta families visible at the microblock selection layer. Next implementation step: either add a Rice/gap external estimator first, or parameterize la_codec_candidate_selector select_id width so a 5+ candidate microblock estimator can select all families directly.

## Rice/gap external candidate timing result

- Time: 2026-07-02 22:11:11
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Implemented the first Rice/gap cost estimator as an external candidate for the existing BPD2 candidate-estimator slot.

Changed files:

```text
src/rtl/la_rice_gap_candidate16.v
sim/tb_la_rice_gap_candidate16.v
scripts/run_rice_gap_candidate16_sim.ps1
src/rtl/la_bpd2_selftest_lq144.v
fpga_la_bpd2_selftest_lq144.gprj
```

`la_rice_gap_candidate16` computes a 16-channel event mask from current/previous channel-major bytes, counts changed channels, estimates Rice-coded gap bits with `RICE_K=1`, and reports cost in 16-bit output words. Its metadata is `{mode, count, rice_k, rice_gap_bits[5:0], event_mask}` with mode `4'h6`. The BPD2 LQ144 selftest now wires this candidate into the adaptive encoder external candidate port so Gowin cannot validate only the old internal fixed/event/counter candidates.

Functional verification:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_rice_gap_candidate16_sim.ps1
  PASS rice_dense_eight_beats_raw_escape
  PASS rice_sparse_three_external
  PASS rice_not_realtime_overflows
  PASS rice_tie_loses_to_event_vcd
  PASS tb_la_rice_gap_candidate16

powershell -ExecutionPolicy Bypass -File scripts\run_bpd2_adaptive_encoder16_sim.ps1
  PASS all existing adaptive fixed2/counter/overflow cases
  PASS adaptive_counter16_words.csv checker

Icarus top elaboration:
  la_bpd2_selftest_lq144 PASS with the Rice/gap source included
```

Gowin PnR was then run as required:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_gowin_la_bpd2_selftest_lq144.ps1
```

The first Rice/gap implementation inferred a latch and had an implicit truncation warning; that RTL was fixed before accepting results. The final synthesis log has no Rice/gap latch or truncation warning. The only remaining warnings are the existing rPLL `DEVICE=GW1N-4B` parameter warnings from `gowin_rpll_50m_to_500m.v`.

Final PnR result on `GW1N-LV4LQ144C6/I5`:

```text
par_clk_d constraint:       125.000 MHz / 8.000 ns
par_clk_d actual Fmax:        9.737 MHz
setup violated endpoints:     1619
hold violated endpoints:      0
setup TNS:                -10212.513 ns
worst setup slack:           -94.698 ns
worst logic level:             56

Resource:
  Logic:    2855/4608, 62%  (1869 LUT, 986 ALU)
  Register: 1203/3756, 33%  (0 latch, 1185 logic FF, 18 I/O FF)
  CLS:      1840/2304, 80%
  I/O Port:   24/120, 20%
  BSRAM:       0
```

The worst path is now product-relevant, not a debug-status artifact:

```text
From: channel_major_22_s0
To:   encoder/estimator/candidate_realtime_ok_r_3_s1
Path: channel_major -> rice_gap_candidate -> external_realtime_ok -> estimator candidate_realtime_ok register
```

Conclusion: the same-cycle Rice/gap candidate is functionally correct but absolutely not a timing-closed product path. It makes the already-problematic adaptive/statistics fabric much worse than the previous BPD2 adaptive selftest. More same-cycle codec candidates should not be added to this estimator boundary. The next implementation step must split statistics from the 125MHz real-time emit path: run Rice/VCD/BPD/raw cost statistics in a staged or previous-window pipeline, register each candidate result, and use the selected result to arm the next microblock/frame segment encoder. The 125MHz hot path should only run an already-armed bounded emitter plus output FIFO full -> stop/drain/error-frame handling.

## Output FIFO and staged stats timing validations

- Time: 2026-07-02 23:23:19
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Completed the two agreed validation prototypes for the 125 MHz product direction.

Validation 1: pure output FIFO -> 16-bit parallel output selftest

Files added:

```text
src/rtl/la_output_fifo_parallel16_selftest_lq144.v
sim/tb_la_output_fifo_parallel16_selftest_lq144.v
scripts/run_output_fifo_parallel16_sim.ps1
scripts/run_gowin_la_output_fifo_parallel16_selftest_lq144.ps1
constraints/la_output_fifo_parallel16_selftest_lq144.cst
constraints/la_output_fifo_parallel16_selftest_lq144.sdc
fpga_la_output_fifo_parallel16_selftest_lq144.gprj
```

Functional verification:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_output_fifo_parallel16_sim.ps1
  PASS tb_la_output_fifo_parallel16_selftest_lq144 words=128 last=0x0080
```

Gowin PnR on `GW1N-LV4LQ144C6/I5`:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_gowin_la_output_fifo_parallel16_selftest_lq144.ps1
par_clk_d constraint:        125.000 MHz / 8.000 ns
par_clk_d actual Fmax:       146.262 MHz
setup violated endpoints:    0
hold violated endpoints:     0
Resource:
  Logic:    82/4608, 2%   (40 LUT, 42 ALU)
  Register: 86/3756, 3%   (71 logic FF, 15 IO FF)
  CLS:      47/2304, 3%
  I/O:      24/120, 20%
  BSRAM:     1/10, 10%    (1 SDPX9B)
```

The output FIFO -> parallel16 path closes at 125 MHz. The earlier 9.737 MHz failure was not caused by reading an output FIFO into the 16-bit parallel interface; it was caused by same-cycle codec statistics/candidate logic. The FIFO prototype uses `la_sync_fifo18` level-based control; this avoids the pointer-comparison timing issue seen with the first FIFO experiment.

Validation 2: staged 16-sample codec statistics/selector pipeline

Files added/changed:

```text
src/rtl/la_codec_stats_pipeline16.v
src/rtl/la_codec_stats_pipeline16_selftest_lq144.v
src/rtl/la_codec_candidate_selector.v
sim/tb_la_codec_stats_pipeline16.v
sim/tb_la_codec_candidate_selector.v
sim/tb_la_bpd2_candidate_estimator16.v
sim/tb_la_rice_gap_candidate16.v
scripts/run_codec_stats_pipeline16_sim.ps1
scripts/run_gowin_la_codec_stats_pipeline16_selftest_lq144.ps1
constraints/la_codec_stats_pipeline16_selftest_lq144.cst
constraints/la_codec_stats_pipeline16_selftest_lq144.sdc
fpga_la_codec_stats_pipeline16_selftest_lq144.gprj
```

Implemented a staged statistics prototype over one 16-sample microblock with four candidates:

```text
id0 BPD_FIXED2     mode 0x1
id1 EVENT_VCD      mode 0x4
id2 RICE_GAP       mode 0x6
id3 RAW_ESCAPE     mode 0x3
```

The pipeline now separates byte-change mask, nibble counts, half-block Rice summaries, cross-half Rice qsum, Rice gap bits, payload/cost, realtime capacity compare, and final candidate selection. `la_codec_candidate_selector` is now a timing-oriented 4-way pipelined reduce: pair 0/1, pair 2/3, registered pair choice, then final mux. This is the structure needed for the later 2-4 parallel stats/encoder candidates: keep each candidate registered, then reduce registered costs rather than doing one large same-cycle selector.

Functional verification:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_codec_candidate_selector_sim.ps1
  PASS tb_la_codec_candidate_selector

powershell -ExecutionPolicy Bypass -File scripts\run_codec_stats_pipeline16_sim.ps1
  PASS static_rice_zero
  PASS fixed2_wins
  PASS vcd_tie_beats_rice
  PASS rice_dense_beats_raw
  PASS rice_not_realtime_overflows
  PASS tb_la_codec_stats_pipeline16

powershell -ExecutionPolicy Bypass -File scripts\run_bpd2_candidate_estimator16_sim.ps1
  PASS tb_la_bpd2_candidate_estimator16

powershell -ExecutionPolicy Bypass -File scripts\run_bpd2_adaptive_encoder16_sim.ps1
  PASS tb_la_bpd2_adaptive_encoder16
  PASS adaptive_counter16_words.csv checker

powershell -ExecutionPolicy Bypass -File scripts\run_rice_gap_candidate16_sim.ps1
  PASS tb_la_rice_gap_candidate16
```

Gowin PnR on `GW1N-LV4LQ144C6/I5`:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_gowin_la_codec_stats_pipeline16_selftest_lq144.ps1
par_clk_d constraint:        125.000 MHz / 8.000 ns
par_clk_d actual Fmax:       125.622 MHz
setup violated endpoints:    0
hold violated endpoints:     0
worst reported setup slack:  +0.040 ns
Resource:
  Logic:    822/4608, 18%  (542 LUT, 280 ALU)
  Register: 1154/3756, 31% (1136 logic FF, 18 IO FF)
  CLS:      832/2304, 37%
  I/O:       24/120, 20%
  BSRAM:      0
```

Conclusion:

- The 16-bit parallel output path is timing-clean and should not receive backpressure from the encoder; if output FIFO fills because compression is insufficient, the product behavior remains stop capture, drain remaining data, send an error frame to the PC side.
- Same-cycle adaptive statistics are not viable at 125 MHz on GW1N-4. The product path must use staged or previous-window statistics.
- A staged 16-sample statistics/selector fabric with BPD_FIXED2, VCD/event, Rice/gap, and raw escape can close 125 MHz on GW1N-4 LQ144, but with little margin (+0.040 ns). The next product integration should keep this as a pipeline, not collapse it, and should watch margin after adding real emitters and FIFO interfaces.
- For 2-4 parallel stats/encoder choices, use the same pattern: each candidate produces registered `{valid, realtime_ok, cost, meta}`, and a pipelined selector reduces costs over registered boundaries. Do not build a single-cycle multi-algorithm cost tree.

## Pattern candidate compression attempt

- Time: 2026-07-03 09:39
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

After reviewing the product direction, added a product-relevant high-compression
candidate to `la_codec_stats_pipeline16`: `MODE_PATTERN = 0x7`. This candidate
targets common logic-analyzer waveforms where every changed channel byte is one
of:

```text
0x00 static low
0xff static high
0x55 sample-rate/2 clock phase
0xaa inverted sample-rate/2 clock phase
```

The candidate reuses selector slot0 with `FIXED2`: if fixed2 is valid and
cheaper it still wins; otherwise pattern can occupy slot0. This avoids widening
the selector to five inputs. Pattern cost is estimated as:

```text
1 header word + ceil(changed_channel_count * 2 bits / 16)
```

For a 16-channel full-clock-like microblock this estimates 3 output words,
versus 8 words raw and about 9 words for VCD/event. This is exactly the kind of
compression family needed for a small-FPGA LA product; it compresses static
levels, clocks, inverted clocks, and regular byte-level square-wave patterns.

Functional verification passes:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_codec_stats_pipeline16_sim.ps1
  PASS static_rice_zero
  PASS fixed2_wins
  PASS vcd_tie_beats_rice
  PASS rice_dense_beats_raw
  PASS pattern_clock_beats_raw
  PASS rice_not_realtime_overflows
  PASS tb_la_codec_stats_pipeline16

powershell -ExecutionPolicy Bypass -File scripts\run_codec_candidate_selector_sim.ps1
  PASS tb_la_codec_candidate_selector

powershell -ExecutionPolicy Bypass -File scripts\run_bpd2_candidate_estimator16_sim.ps1
  PASS tb_la_bpd2_candidate_estimator16

powershell -ExecutionPolicy Bypass -File scripts\run_rice_gap_candidate16_sim.ps1
  PASS tb_la_rice_gap_candidate16
```

PnR result on `GW1N-LV4LQ144C6/I5` did not close at 125MHz. First run after
adding pattern failed at 108.127MHz with 27 setup endpoints. A focused selector
fix added an input pre-register stage, moving the failure closer to target but
still not passing:

```text
par_clk_d constraint:        125.000 MHz / 8.000 ns
par_clk_d actual Fmax:       119.841 MHz
setup/hold violated:         5 / 0
TNS:                         -1.097 ns
worst setup slack:           -0.344 ns
resource: Logic 830/4608, Register 1228/3756, I/O 24/120, BSRAM 0
worst family: selector pre_cost0 -> pair01_take -> stage1_pair01_meta
```

Per the stop-on-failure instruction, this iteration stops here and preserves the
failed-but-functional prototype. The next fix should not remove the pattern
candidate. It should split `la_codec_candidate_selector` one stage further:
register candidate costs/metas, compute pair winners, then select pair meta/cost
in the following cycle. That turns the current `cost compare -> meta mux ->
stage1 register` path into two short registered paths.

## Codec framework8 verification

- Time: 2026-07-03 10:25
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Added a timing-oriented validation framework for the current compression
architecture direction: collect statistics for multiple candidate families in
parallel, choose one decision at the end of the minimum unit, then dispatch the
selected mode through an encoder-facing path.

New RTL:

```text
src/rtl/la_codec_candidate_selector8.v
src/rtl/la_codec_stats_fabric8.v
src/rtl/la_codec_decision_dispatcher8.v
src/rtl/la_codec_framework8.v
src/rtl/la_codec_framework8_selftest_lq144.v
```

The framework validates eight candidate slots:

```text
0 RAW
1 STATIC
2 FIXED2 placeholder
3 EVENT_VCD
4 RICE_GAP
5 PATTERN
6 BPD placeholder
7 RLE
```

The final passing implementation required three timing fixes:

- `popcount16` is split into a partial-count stage and a final-count stage.
- The 8-way candidate selector has an additional final output stage, so the
  last compare/mux is not on the output register path.
- The dispatcher is a 1-entry pending decision queue for this validation. It is
  not the final product output FIFO.

Functional simulation passes:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_codec_framework8_sim.ps1 -Vcd
  PASS static_zero id=1 mode=0x0 cost=0 cycles=1 out=0xc010
  PASS fixed2_wins id=2 mode=0x1 cost=1 cycles=1 out=0xc121
  PASS pattern_full_clock id=5 mode=0x7 cost=3 cycles=2 out=0xfffd
  PASS rle_only_sparse id=7 mode=0x9 cost=2 cycles=2 out=0x000b
  PASS raw_not_realtime_overflow id=0 mode=0x0 cost=0 cycles=0 out=0xee00
  PASS tb_la_codec_framework8
```

Successful waveform/capture artifacts were generated and committed:

```text
wave/codec_framework8/tb_la_codec_framework8.vcd
wave/codec_framework8/tb_la_codec_framework8.sr
wave/codec_framework8/tb_la_codec_framework8.dsl
```

Gowin PnR on `GW1N-LV4LQ144C6/I5` / `GW1N-4B` passes:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_gowin_la_codec_framework8_selftest_lq144.ps1
par_clk_d constraint:        125.000 MHz / 8.000 ns
par_clk_d actual Fmax:       125.607 MHz
setup violated endpoints:    0
hold violated endpoints:     0
worst reported setup slack:  +0.039 ns
Resource:
  Logic:    777/4608, 17%
  Register: 1124/3756, 30%
  CLS:      814/2304, 36%
  I/O:       24/120, 20%
  BSRAM:      0
  CLKDIV:   1/6
  rPLL:     1/2
```

Important limitations:

- This is a framework timing validation, not final compression quality proof.
- `FIXED2` and `BPD` are candidate placeholders with simplified validity/cost
  logic.
- The dispatcher validates decision-driven mode dispatch only. The product path
  still needs a real output FIFO and a real selected-mode encoder.
- Timing margin is very small. Future real emitters must keep the same staged
  style and should not collapse estimator, selector, and packet emission into
  one cycle.

## hb_128bit_sdpb_read 250MHz read test

- Time: 2026-07-03 21:57:30
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Implemented and tested hb_ip hb_128bit_sdpb_read. Icarus simulation passes in READ_MODE=0 and READ_MODE=1. Gowin PnR on GW1N-LV9LQ144C6/I5 passes 125 MHz write / 250 MHz read constraints: rd_clk Actual Fmax 275.811 MHz, wr_clk Actual Fmax 189.657 MHz, setup/hold violated endpoints 0/0, BSRAM usage 4 SDPX9B.

## hb_128bit_sdpb_read usage document

- Time: 2026-07-03 22:04:20
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Added hb_ip/docs/hb_128bit_sdpb_read.md with module usage, READ_MODE guidance, address map, rd_start/out_valid/out_done timing, ping-pong ownership notes, and the validated 125MHz write / 250MHz read PnR result.

## sm128_to_cm128_tile16 feasibility check

- Time: 2026-07-04 08:44:46
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Evaluated a tile16 converter that maps 16 input sm128 beats into 16 channel-major rows, one channel per 128-bit row with 16 consecutive channel bytes. The timing-clean structure required two 16x128 register banks, one capturing while the other shifts out. It passed standalone GW1N-LV9LQ144C6/I5 PnR at 125MHz with setup/hold violated endpoints 0/0, Actual Fmax 127.188MHz, and worst setup slack +0.138ns, but resource use was too high: Logic 4166/8640 and Register 4507/6843. Since GW1N-4 has only about 3456 FFs and moving to GW1N-9 would materially raise BOM cost, this tile16 approach is abandoned. The uncommitted tile16 RTL/test/PR files were removed; keep tile8 as the baseline and look for a lower-FF encoder-facing layout.

## GW1N-4 hb_ip standalone tests

- Time: 2026-07-04 09:12:42
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

- Device/package used by the standalone PR tests: `GW1N-4` / `GW1N-LV4LQ144C6/I5` (`gw1n4-011`). This validates LV4 resource/timing behavior with the available LQ144 constraints; a final QN88 pinout run is still needed before package signoff.

Created standalone LV4 Gowin projects, timing constraints, pin constraints, and run scripts for the three currently relevant hb_ip blocks:

```text
hb_ip/fpga_sm128_to_cm128_tile8_pr_lv4.gprj
hb_ip/fpga_hb_ch128_stats_pr_lv4.gprj
hb_ip/fpga_hb_128bit_sdpb_read_pr_lv4.gprj
hb_ip/scripts/run_gowin_sm128_to_cm128_tile8_pr_lv4.ps1
hb_ip/scripts/run_gowin_hb_ch128_stats_pr_lv4.ps1
hb_ip/scripts/run_gowin_hb_128bit_sdpb_read_pr_lv4.ps1
```

Commands run:

```text
powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_sm128_to_cm128_tile8_pr_lv4.ps1
powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_ch128_stats_pr_lv4.ps1
powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_128bit_sdpb_read_pr_lv4.ps1
powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_ch128_rle_raw_stats_sim.ps1
```

Results:

```text
sm128_to_cm128_tile8 standalone:
  Constraint: clk_125m 125.000 MHz
  Actual Fmax: 129.993 MHz
  Setup/Hold violated endpoints: 0/0
  Worst setup slack: +0.307 ns
  Resource: Logic 1058/4608, Register 1835/3756, Logic FF 1833/3456, CLS 1085/2304, BSRAM 0

hb_ch128_stats chain (sm128_to_cm128_tile8 + hb_ch128_rle_raw_stats + PR top):
  Constraint: clk_125m 125.000 MHz
  Actual Fmax: 115.163 MHz
  Setup/Hold violated endpoints: 8/0
  TNS: -2.253 ns
  Worst setup slack: -0.683 ns
  Resource: Logic 1406/4608, Register 2543/3756, Logic FF 2543/3456, CLS 1606/2304, BSRAM 0
  Functional sim: PASS tb_hb_ch128_rle_raw_stats blocks=4 last_map=fffd

hb_128bit_sdpb_read standalone:
  Constraint: wr_clk_125m 125.000 MHz, rd_clk_250m 250.000 MHz
  Actual Fmax: wr_clk 157.811 MHz, rd_clk 275.178 MHz
  Setup/Hold violated endpoints: 0/0 on both clocks
  Worst rd_clk setup slack: +0.366 ns
  Resource: Logic 67/4608, Register 106/3756, Logic FF 105/3456, CLS 68/2304, BSRAM 4/10 SDPX9B
```

Conclusion: on GW1N-4, `sm128_to_cm128_tile8` and `hb_128bit_sdpb_read` are viable as standalone 125MHz / 250MHz IPs. The current stats chain is functionally correct but not timing-clean at 125MHz on LV4. The failing paths are inside `hb_ch128_rle_raw_stats`, mainly `si_row` selecting per-row `run_*` / `last_*` state into S0 and a secondary `change_mask64` / `popcount7` path. A quick extra register stage before S0 was tested and discarded because it increased FF pressure and moved the critical path into change-mask/popcount with worse overall PnR.

Next work: redesign stats for LV4 instead of adding broad buffering. The likely direction is to exploit fixed row order so the current row state does not need an 8-way mux every cycle, and to keep popcount/change-mask split across short registered stages. Area is already tight: the stats chain alone uses 2543/3456 logic FFs on GW1N-4, so a tile16-style 2048+ FF staging approach is not acceptable.

## hb_ch128_stats LV4 timing fix

- Time: 2026-07-04 10:18:05
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Reworked `hb_ip/rtl/hb_ch128_rle_raw_stats.v` to make the statistics pipeline fit GW1N-4 timing.

Change summary:

```text
- Replaced per-row flattened state + 8:1 select_run/select_last muxes with an 8-lane fixed-order state ring.
- S0 now reads lane0 directly; the ring shifts once per consumed row.
- The computed row state is written back into lane2, so it reaches lane0 before the same row appears again in the continuous 0..7 row stream.
- Split the popcount path by registering pair sums before the final 7-bit popcount result.
- Kept the external hb_ch128_rle_raw_stats interface and mode-map semantics unchanged.
```

Functional simulation still passes:

```text
powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_ch128_rle_raw_stats_sim.ps1
PASS tb_hb_ch128_rle_raw_stats blocks=4 last_map=fffd
```

GW1N-4 PnR was rerun:

```text
powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_ch128_stats_pr_lv4.ps1
Device/package: GW1N-4 / GW1N-LV4LQ144C6/I5
Constraint: clk_125m 125.000 MHz
Actual Fmax: 137.639 MHz
Setup/Hold violated endpoints: 0/0
TNS: 0.000 ns
Worst setup slack from timing_paths: +0.735 ns
Resource: Logic 1300/4608, Register 2429/3756, Logic FF 2429/3456, CLS 1490/2304, BSRAM 0
```

Comparison to previous baseline:

```text
Before: Fmax 115.163 MHz, setup violations 8, TNS -2.253 ns, Logic 1406, Logic FF 2543, CLS 1606
After:  Fmax 137.639 MHz, setup violations 0, TNS  0.000 ns, Logic 1300, Logic FF 2429, CLS 1490
```

Conclusion: the stats pipeline is now timing-clean at 125MHz on GW1N-4 in the standalone chain (`sm128_to_cm128_tile8 + hb_ch128_rle_raw_stats + PR top`). The important design constraint is that the input valid row stream must remain continuous in the fixed `0..7` order generated by `sm128_to_cm128_tile8`; the ring state organization intentionally relies on that order to avoid random row muxes.

## Integer-rate arbitrary-channel codec architecture

- Time: 2026-07-04 12:35:50
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

The target codec requirement was narrowed to arbitrary channel selection with sample rates that are integer divisors of the 1GHz input stream. Supported rates are products of the prime factors of 1GHz, such as 500MHz, 250MHz, 200MHz, 125MHz, 100MHz, 50MHz, 20MHz, down to 200kHz and 100kHz. This removes the need for a fractional NCO in the first product architecture.

Important architecture correction:

```text
sm128_to_cm128_tile8 + 4-BSRAM SDPB stores full oversampled raw data.
That is useful for raw/debug/bypass, but it is not the right main path for arbitrary-rate per-channel capture.
```

If the encoder reads the full oversampled raw block and then applies rate selection, filtering, and per-channel framing, the system still pays the full raw-data BSRAM and read-bandwidth cost. For low-rate or sparse-channel configurations this wastes most of the BSRAM traffic and keeps the encoder too large.

Recommended main path:

```text
1GHz sm128 input
  -> per-channel integer decimator / optional digital filter
  -> per-channel bit packer
  -> compact frame RAM / stage buffer
  -> descriptor FIFO
  -> channel frame encoder
  -> output FIFO / serializer
```

Rate model:

```text
sample_rate = 1GHz / D
D = 2^a * 5^b
```

Each enabled channel selects a `rate_id` that maps to an integer divisor `D`. Hardware uses counters or small rate tables, not a fractional phase accumulator.

Frontend module direction:

```text
hb_ch16_intdec_frame_frontend
  input:  sm128_data, cfg_ch_enable[15:0], cfg_rate_id[ch], cfg_filter_mode[ch]
  output: compact payload writes, per-channel descriptors
```

Filtering should be configuration-controlled and cheap in the first version:

```text
PICK:
  select one sample from each decimation window; this preserves normal logic-analyzer sampling semantics.

MAJORITY / integrate-and-dump:
  count ones in the decimation window and output ones >= threshold; useful for low-rate glitch rejection.

UPDOWN_IIR:
  optional later extension using a small saturating up/down counter per channel.
```

Compact channel frame descriptor:

```text
ch_id
rate_id
filter_mode
t0 / base_sample_index
sample_count
mode: RAW or RLE
payload_base
raw_words
rle_count
frame_words
```

The compact frame buffer stores already-decimated channel payloads, not full oversampled raw blocks. For example, a 256-sample channel frame needs only 16 x 16-bit payload words before compression. This is far more BSRAM-efficient than storing the whole oversampled 16-channel block.

Encoder direction:

```text
1. Read completed channel-frame descriptors.
2. Check output FIFO credit >= frame_words.
3. Emit a small per-channel frame header.
4. Emit RAW bit-packed payload directly, or emit RLE tokens generated from the compact channel payload.
```

Proposed per-channel frame format:

```text
word0  sync/type
word1  frame_words
word2  ch_id + rate_id + filter/mode flags
word3  sample_count
word4  t0 low
word5  t0 high
word6  raw_words or rle_count
payload...
```

RAW payload is bit-packed samples. RLE payload uses word-aligned tokens, for example `{run_len[14:0], value}` with long runs split across multiple tokens.

Bandwidth rule:

```text
sum(enabled channel sample rates) + frame overhead <= output bandwidth
```

The design must reject, stop, or mark overflow for configurations that exceed the physical output capacity. Arbitrary channels and rates means arbitrary legal integer-rate configurations, not a promise that every combination can stream in real time through a 2Gbps output.

Role of existing hb_ip blocks:

```text
sm128_to_cm128_tile8 + hb_128bit_sdpb_read:
  keep as raw/debug/bypass and full-rate block experiments.

hb_ch128_rle_raw_stats:
  useful proof that channel-major block statistics can close timing, but not the final arbitrary-rate main-path stats block.

New main-path modules:
  hb_ch16_intdec_frame_frontend
  hb_ch_frame_compact_buffer
  hb_ch_frame_encoder
```

Next implementation step: prototype `hb_ch16_intdec_frame_frontend` for a small integer-rate set (`/1`, `/2`, `/4`, `/5`, `/8`, `/10`, `/20`) with `PICK` mode first, then add `MAJORITY` filtering and descriptor/frame length generation.

## Mix32 encoder stage-buffer pressure bench

- Time: 2026-07-04 16:30:00
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Implemented a standalone pressure bench for the proposed encoder-side staging
path:

```text
source 32-bit BSRAM read
  -> hb_mix32_encoder_core
  -> 1x 512x36 SDPB stage buffer split into 2 or 4 logical pages
  -> dummy committed-page drain
```

Added files:

```text
src/rtl/hb_mix32_encoder_core.v
src/rtl/hb_mix32_stage_sdpb_pages.v
src/rtl/hb_mix32_encoder_perf_top_lq144.v
sim/tb_hb_mix32_encoder_pressure.v
scripts/run_hb_mix32_encoder_pressure_sim.ps1
scripts/run_gowin_hb_mix32_encoder_perf_lq144.ps1
constraints/hb_mix32_encoder_perf_lq144.cst
constraints/hb_mix32_encoder_perf_lq144.sdc
fpga_hb_mix32_encoder_perf_lq144.gprj
```

Functional simulation passes for both 4-page and 2-page stage-buffer splits:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_hb_mix32_encoder_pressure_sim.ps1 -StagePages 4
  PASS raw_random pages=4 input=512 payload=512 stage=560 frames=6 drained=6 maxq=1 stalls=56 cycles=1154
  PASS const_zero pages=4 input=512 payload=6 stage=54 frames=6 drained=6 maxq=1 stalls=61 cycles=1103
  PASS word_runs pages=4 input=512 payload=512 stage=560 frames=6 drained=6 maxq=1 stalls=61 cycles=1159
  PASS mixed_run_raw pages=4 input=512 payload=128 stage=176 frames=6 drained=6 maxq=2 stalls=61 cycles=1110
  PASS channel_interleave pages=4 input=512 payload=512 stage=560 frames=6 drained=6 maxq=1 stalls=61 cycles=1159

powershell -ExecutionPolicy Bypass -File scripts\run_hb_mix32_encoder_pressure_sim.ps1 -StagePages 2
  PASS raw_random pages=2 input=512 payload=512 stage=536 frames=3 drained=3 maxq=1 stalls=23 cycles=1191
  PASS const_zero pages=2 input=512 payload=3 stage=27 frames=3 drained=3 maxq=1 stalls=25 cycles=1067
  PASS word_runs pages=2 input=512 payload=512 stage=536 frames=3 drained=3 maxq=1 stalls=25 cycles=1194
  PASS mixed_run_raw pages=2 input=512 payload=128 stage=152 frames=3 drained=3 maxq=2 stalls=25 cycles=1098
  PASS channel_interleave pages=2 input=512 payload=512 stage=536 frames=3 drained=3 maxq=1 stalls=25 cycles=1194
```

The current timing-oriented core uses a registered input word and a two-slot
token path (`out` plus one pending token), with an added emit register stage
between token decision and stage-buffer write. This is functionally useful for
measuring pressure, but it still does not close 125MHz on GW1N-LV4:

```text
powershell -ExecutionPolicy Bypass -File scripts\run_gowin_hb_mix32_encoder_perf_lq144.ps1
Device: GW1N-4B / GW1N-LV4LQ144C6/I5
Constraint: par_clk_d 125.000MHz
Actual Fmax: 72.577MHz
Setup/Hold violated endpoints: 601/0
Setup TNS: -1325.240ns
Resource: Logic 936/4608, Register 618/3756, CLS 632/2304, BSRAM 2/10 SDPX9B, CLKDIV 1/6, rPLL 1/2
```

Worst paths are still inside the encoder token decision, from `s_data` through
byte classification/run decision into `emit*_data`. Conclusion: one cycle for
byte classification plus run decision is still too long on LV4. The next
encoder pass should split this into at least two registered stages:

```text
S0 source BSRAM read return register
S1 byte classifier: same4/value/raw_word/ch/last
S2 run-state update and token decision
S3 token-slot/stage-buffer write
```

This pressure bench supports the higher-level architecture choice of keeping a
separate encoded-frame stage buffer, but it also shows that the selected
encoder cannot be a single-cycle word classifier plus RLE/RAW token emitter at
125MHz on GW1N-LV4.

## 4ch RAW/RLE A-stage prototype test

- Time: 2026-07-04 21:40:27
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Implemented hb_ip 4-channel A-architecture prototype `hb_sm4ch_raw_rle_stage_a` with two independent 512x32 SDPX9B stage buffers: one complete RAW fallback buffer and one RLE candidate buffer. The input is sample-major sm128; channels 0..3 are extracted directly, RAW is packed as four consecutive bytes per channel word, and RLE emits 16-bit `{run_len_minus1,value}` tokens packed into 32-bit stage words while the candidate remains alive. Added a PR selftest top, simulation testbench, LV4 constraints/project, and scripts.

Functional simulation command:

```text
powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_sm4ch_raw_rle_stage_a_sim.ps1
```

Simulation result:

```text
PASS tb_hb_sm4ch_raw_rle_stage_a blocks=3
```

The test covers three cases: all-constant channels select RLE with one token/channel, run-length-4 channels select RLE with 32 tokens/channel and validate first/last packed token words, and every-byte-toggling channels abandon RLE and select RAW while RAW first/last words are checked.

Gowin PnR command:

```text
powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_sm4ch_raw_rle_stage_a_pr_lv4.ps1
```

Target: GW1N-4 / GW1N-LV4LQ144C6/I5, 125MHz `clk_125m` constraint.

First monolithic token-pack result after functional pass:

```text
Actual Fmax: 53.875MHz
Setup/Hold violated endpoints: 888/0
TNS: -5475.353ns
Worst path: sm_data_3_s0 -> dut/desc_mode_map_3_s0
Resource: Logic 2039, Register 1053, CLS 1314, BSRAM 2/10 SDPX9B
```

A quick S1/S2 split was then tested by staging RLE token events one cycle before token packing and descriptor capture. Simulation still passed, but PnR got worse:

```text
Actual Fmax: 45.878MHz
Setup/Hold violated endpoints: 1127/0
TNS: -8728.121ns
Worst path: dut/rle_token_count[0]_7_s0 -> dut/rle_q_data1[1]_3_s1/CE
Resource: Logic 1719, Register 1157, CLS 1182, BSRAM 2/10 SDPX9B
```

Conclusion: the A architecture concept is functionally valid and uses the expected two BSRAMs for 4 channels, but this RTL shape is not timing-viable on GW1N-4. The blocker is not the RAW/RLE dual-buffer idea; it is the shared variable-index token packer/queue control, which Gowin maps into a large cross-channel control cone. There is no timing margin to test B yet.

Next implementation direction: replace the shared task/indexed RLE writer with four small per-channel RLE lane modules, each with local token pending/count/word queue state and a narrow registered request interface to a separate one-word-per-clock RLE RAM arbiter. Descriptor generation must consume registered per-lane summaries, not same-cycle token-pack state. Keep RAW packer separate because it is regular and not the failing path.

## hb_sm4ch_raw_rle_stage_a small-state rewrite

- Time: 2026-07-04 22:52:04
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Rewrote hb_sm4ch_rle_lane_a from the previous deep event/compare/token pipeline into a compact run-state/token-pending/half-token packer lane. Removed the 128-bit sm_data_s core register and changed the PR top stimulus from 128-bit LFSR plus 128-bit sm_data registers to an 8-bit counter-driven combinational sm_data pattern. Simulation passed: PASS tb_hb_sm4ch_raw_rle_stage_a blocks=3. Gowin PnR on GW1N-4 now reports Logic 722/4608, FF 792/3456, CLS 628/2304, BSRAM 2/10. Fmax is 104.675MHz against 125MHz target, so this is now an area-correct baseline but not a timing-closed implementation. Current worst paths are RAW/block_done control and compact RLE pending-token paths; next step should optimize timing from this smaller baseline instead of reintroducing wide preserved pipelines.

## hb_sm4ch_raw_rle_stage_a 800MSps timing baseline

- Time: 2026-07-04 23:13:57
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Set first-stage product target to 800MS/s per channel. Since each clock processes one byte per channel, the product target is 100MHz. Starting from the compact lane rewrite, added registered raw/lane idle qualification for block_done and a small input register stage inside hb_sm4ch_rle_lane_a. Simulation passed: PASS tb_hb_sm4ch_raw_rle_stage_a blocks=3. Gowin PnR on GW1N-4 reports Fmax 116.968MHz, equivalent to about 935.7MS/s per channel, with Logic 718/4608, FF 802/3456, CLS 633/2304, BSRAM 2/10. This now exceeds the 800MS/s phase-1 target with modest margin. Remaining worst paths are single RLE RAM write mux paths such as rle_grant to rle_ram_wr_data and compact lane pending-token generation. Next decision: either continue targeted timing cleanup toward 125MHz/1GS/s or proceed to frame writer plus dual-BSRAM output FIFO throughput testing.

## hb_sm4ch stage-A frame writer integration

- Time: 2026-07-05 05:33:48
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Implemented `hb_sm4ch_stage_a_frame_writer`, an end-to-end 4-channel wrapper around `hb_sm4ch_raw_rle_stage_a`. The writer accepts `block_done`, reads selected RAW/RLE payloads from the stage RAM read ports, and writes a simple frame into two ping-pong 512x32 output BSRAM banks. Frame format is one block header, one channel header per channel, then RAW fixed 32 words/channel or RLE `ceil(token_count/2)` words/channel. RAW channel header token field is fixed to 0 because raw-mode RLE token counts are diagnostic/fallback state, not protocol payload.

Added `hb_sm4ch_stage_a_frame_writer_pr_top`, LV4 CST/SDC/Gowin project/script, and `tb_hb_sm4ch_stage_a_frame_writer`. Simulation covers constant RLE, run4 RLE, and alternating RAW frames. Verified:
- `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_sm4ch_raw_rle_stage_a_sim.ps1` -> PASS.
- `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_sm4ch_stage_a_frame_writer_sim.ps1` -> PASS.

Important implementation fix: stage RAM read data must be sampled three writer cycles after issuing an address because the writer address register and `READ_MODE=1` RAM output register stack together. The payload read valid pipe is therefore 3 stages; once filled it still writes one 32-bit payload word per clock.

Timing/resource result for the final kept version with `hb_sm4ch_stage_a_frame_writer_pr_lv4.sdc` at 10.000ns (`clk_100m`) and Gowin timing-driven options enabled:
- Actual Fmax: 89.507MHz, so it does not meet the 100MHz / 800MSps-per-channel phase-1 target.
- Resource: Logic 1231/4608 (27%), FF 1381/3456 (40%), CLS 1086/2304 (48%), BSRAM 4/10 (40%).
- Worst setup slack around -1.17ns. Worst paths are inside `hb_sm4ch_rle_lane_a`, mainly `in_byte_q/same_byte` through token/flush control into `pend_token` or `flush_pending`. Standalone stage A still reaches 116.968MHz with 2 BSRAM, so the issue is integration/layout pressure from writer + two output BSRAMs exposing the existing lane critical path.

Tried and reverted negative RTL optimizations:
- Added a token event register between run detection and pending token: simulation passed but Fmax worsened to 82.465MHz.
- Reduced `run_len` from 8 bits to 7 bits: simulation passed but Fmax worsened to 83.918MHz.
- Added `syn_keep` to lane input registers: simulation passed but Fmax only 88.784MHz and resource increased.

Conclusion: the current stage-A-plus-writer architecture is functionally correct but not timing-clean for 800MSps/channel on GW1N-4 when the output FIFO BSRAMs are included. Since isolated stage A is fast enough, the next useful step is not more small local tweaks; it should either simplify the RLE lane control more aggressively, floorplan/physically separate stage and output RAMs if Gowin constraints allow it, or change architecture so the 100MHz capture side emits much simpler per-channel records/descriptors and moves frame formatting behind a registered/elastic boundary.

## hb_sm4ch writer 100MHz timing closure

- Time: 2026-07-05 05:42:38
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

本轮针对 `hb_sm4ch_stage_a_frame_writer` 做了两处保留的时序优化：

1. 在 `hb_sm4ch_rle_lane_a` 中增加 `last_input_byte/same_byte_q`，把相邻字节比较从 token/flush 控制组合路径中提前到输入寄存阶段。这样切掉原先 `in_byte_q -> same_byte -> pend_token/flush_pending` 的关键路径。该改动单独测试时把集成 writer Fmax 从 89.507MHz 提高到约 96.849MHz。
2. 在 `hb_sm4ch_stage_a_frame_writer` 中增加 `mode_shift/token_shift`，writer 消费 block 描述符后按通道顺序移位取 mode/token count，替代 `ch_idx` 动态索引函数计算 payload words。这样移除了 `ch_idx -> ch_payload_words` 的宽 mux 路径。

保留版本已验证：

```text
powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_sm4ch_raw_rle_stage_a_sim.ps1
PASS tb_hb_sm4ch_raw_rle_stage_a blocks=3

powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_sm4ch_stage_a_frame_writer_sim.ps1
PASS tb_hb_sm4ch_stage_a_frame_writer frames=3

powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_sm4ch_stage_a_frame_writer_pr_lv4.ps1
Actual Fmax: 100.314MHz @ clk_100m 10.000ns
Worst setup slack: about +0.031ns
Resource: Logic 1240/4608, Register 1433/3756, Logic FF 1432/3456, CLS 1071/2304, BSRAM 4/10
```

结论：`hb_sm4ch_raw_rle_stage_a + frame_writer + 2-bank output BSRAM` 现在刚好达到 100MHz，也就是第一阶段每通道 800MS/s 的实时处理目标。余量只有约 0.031ns，不能视为稳健 signoff；后续如果要产品化，需要继续给 writer 描述符/overflow 控制路径留余量，或者放宽布局/约束后复跑多次 seed。

当前新的最差路径已经不在 RLE byte compare 上，而是 writer 顶层状态/overflow 相关路径，例如 `dut/state_1_s1 -> dut/overflow_s0`。这说明前两处优化方向有效，下一步若继续冲频，应优先处理 writer pending descriptor / overflow 组合控制，而不是再扩大 RLE lane 的寄存器数量。

吞吐注意事项：writer 每拍只能写一个 32-bit 输出 word。全 RAW frame 为 1 个 block header + 4 个 channel header + 4*32 个 payload word = 133 word，超过 128-cycle 捕获窗口，因此连续全 RAW 在当前 32-bit/100MHz writer 格式下不能严格实时。当前 100MHz 结论主要证明 RLE/可压缩块路径具备实时编码基础；若必须覆盖连续不可压缩 RAW，需要改变输出格式、输出宽度、writer 时钟，或接受 backpressure/overflow 策略。

## hb_sm4ch writer route-option timing margin

- Time: 2026-07-05 06:00:11
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

本轮继续优化 `hb_sm4ch_raw_rle_stage_a + hb_sm4ch_stage_a_frame_writer` 的 100MHz 时序余量。

保留改动：

- 更新 `hb_ip/scripts/run_gowin_hb_sm4ch_stage_a_frame_writer_pr_lv4.ps1`，在原有 `timing_driven=1`、`clock_route_order=1` 基础上显式加入：

```text
set_option -place_option 0
set_option -route_option 1
set_option -route_maxfan 10
```

原因：Gowin SUG100/SUG1220 文档说明 `route_option=1` 会牺牲编译速度尝试更好的 route，`route_maxfan` 可限制 route 优化中的最大扇出。实测对当前 GW1N-4 设计有效。`place_option` 必须显式固定为 0，因为 sweep 中测试过 `place_option=1`，Gowin 项目状态会保留该选项；如果脚本不重置，会复现到较差结果。

本轮测试过但不保留的 RTL/实现尝试：

1. 简化 writer pending overrun：删除同拍 `consume_pending` 特例，让 stage block 到来时只看 `pending_valid`。仿真通过，但 PnR 降到 98.519MHz，并暴露 `lane0/block_start_q -> lane3/token_count` 跨 lane route 路径。
2. 对 `block_start_q` 加 `syn_preserve`，试图阻止跨 lane 合并。仿真通过，但 PnR 明显变差，44 个 setup endpoint 失败，说明该属性会破坏 Gowin 对 lane 内部逻辑的必要优化。
3. 保留同拍消费语义，但将 overrun 延迟到 `pending_overrun_q` 再置 `overflow`。仿真通过，但 PnR 降到 98.113MHz，仍由 RLE lane block-start/tail/pend 路径失败。
4. `place_option=1 + route_option=1 + route_maxfan=10` 只得到 100.117MHz，明显差于默认 placement。

最终验证：

```text
powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_sm4ch_raw_rle_stage_a_sim.ps1
PASS tb_hb_sm4ch_raw_rle_stage_a blocks=3

powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_sm4ch_stage_a_frame_writer_sim.ps1
PASS tb_hb_sm4ch_stage_a_frame_writer frames=3

powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_sm4ch_stage_a_frame_writer_pr_lv4.ps1
Actual Fmax: 109.489MHz @ clk_100m 10.000ns
Setup/Hold violated endpoints: 0/0
Worst setup slack: about +0.867ns
Resource: Logic 1240/4608, Register 1433/3756, Logic FF 1432/3456, CLS 1071/2304, BSRAM 4/10
```

相对上一轮 100.314MHz / +0.031ns，本轮通过 route 选项把余量提高到约 +0.867ns，等效每通道约 875.9MS/s，已经更适合作为 800MS/s/channel 的阶段性实现基线。当前最差路径不再是 writer `state -> overflow/pending_*`，而是 stage 内 RLE RAM 写数据 mux，例如 `rle_grant -> rle_ram_wr_data`。

重要风险：现有两个 RTL testbench 在每个 128-byte block 后都会拉低 `in_valid` 并等待 `block_done`，而 PR top 使用 `in_valid=1'b1` 连续压力模式。因此当前功能回归还没有覆盖真正连续 block 边界。下一步应补一个 continuous-input simulation，至少覆盖 constant block、run4 block、last-byte-different block 的连续输入边界，再决定是否重构 RLE lane 的 block-end flush / next-block start 交叠逻辑。

## hb_sm4ch continuous input boundary fix

- Time: 2026-07-05 06:31:55
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

本轮按连续输入压力修复 `hb_sm4ch_raw_rle_stage_a`，并同步验证 `hb_sm4ch_stage_a_frame_writer`。

背景修正：writer/output 侧的验收目标不应按 4 通道原始 3.2Gbps 连续 RAW 输出计算。系统物理输出大约为 CSI 2Gbps + OSPI 1.28Gbps + PARLIO TX 0.64Gbps，合计约 3.92Gbps，因此 16 通道可按每 4 通道约 1Gbps 的有效输出预算划分。capture/stage 仍需每拍接收 4 个通道 byte，但 writer/output 只需要保证可压缩数据在 1Gbps/4ch 预算内实时；不可压缩或超预算输入应走 RAW fallback/overflow 策略，而不是要求无限制全 RAW 实时输出。

发现的问题：原有 testbench 在每个 128-byte block 后拉低 `in_valid` 并等待 `block_done`，没有覆盖 PR top 中 `in_valid=1'b1` 的连续 block 边界。新增连续测试后，旧 RTL 会先看到 `seq=1`，说明 `seq=0` descriptor 在连续边界丢失。根因是 RLE lane 在 block_last 后还需要几拍通过 `pend/tail/flush` 生成最终 RLE word 和 summary，但下一拍 block_start 会清掉这些状态。

保留修复：

- `hb_sm4ch_rle_lane_a` 在 block_last 时生成最多一个 final RLE word 到 lane-local `final0_*` pending 寄存器；下一拍起由原有 RLE RAM arbiter 写入旧 page。这样 block_start 可以立即初始化新 block，而旧 block 的 final word 不会丢。
- 如果 block_last 需要两个 final words 的少见组合，即 `half_valid && last byte different`，当前直接放弃 RLE，选择 RAW fallback。这个取舍避免增加第二个 final word 队列和复杂 word_count 控制；实测复杂版本会把 Fmax 拉低到 78MHz，不适合 GW1N-4。
- stage 顶层 descriptor 改成 page-indexed two-slot 状态：分别记录 `desc_valid/raw_done/rle_done/mode/counts`，按 `emit_seq[0]` 顺序发 `block_done`。RLE done 使用固定小延迟等待 final word 经 arbiter drain。
- 删除了会严重拖慢时序的 `emit_seq == desc_seq` 16-bit 比较；page ping-pong 和 `desc_valid` 已足够维持顺序，重复覆盖由 overflow 检测。

新增验证：

```text
powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_sm4ch_raw_rle_stage_a_continuous_sim.ps1
PASS tb_hb_sm4ch_raw_rle_stage_a_continuous scenarios=2

powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_sm4ch_stage_a_frame_writer_continuous_sim.ps1
PASS tb_hb_sm4ch_stage_a_frame_writer_continuous scenarios=2
```

原有回归也通过，其中 stage 回归增加了一个 `half_valid && last byte different` 的 RAW fallback 用例：

```text
powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_sm4ch_raw_rle_stage_a_sim.ps1
PASS tb_hb_sm4ch_raw_rle_stage_a blocks=4

powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_sm4ch_stage_a_frame_writer_sim.ps1
PASS tb_hb_sm4ch_stage_a_frame_writer frames=3
```

Gowin PnR 结果：

```text
powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_sm4ch_stage_a_frame_writer_pr_lv4.ps1
Actual Fmax: 102.128MHz @ clk_100m 10.000ns
Setup/Hold violated endpoints: 0/0
Worst setup slack: about +0.208ns
Resource: Logic 1621/4608, Register 1529/3756, Logic FF 1528/3456, CLS 1242/2304, BSRAM 4/10
```

结论：连续输入边界问题已修复，stage + writer 在 100MHz 目标下仍然闭合，但余量从 route-option 基线的 109.489MHz / +0.867ns 降到 102.128MHz / +0.208ns。这个结果可以作为“每 4 通道 800MS/s capture、约 1Gbps 有效输出预算”的功能基线继续推进，但不是高余量 signoff。下一步更有价值的是加入按 1Gbps/4ch drain 的 output FIFO/credit 仿真，而不是继续追求 writer 连续全 RAW 实时。

## CSI2 4-lane TX Bank0 LP PR probe

- Time: 2026-07-05 06:55:33
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Added a focused 4-lane CSI-2 TX PR probe using a locally generated 4-lane TLVDS MIPI_TX_Advance IP, a 4-lane LA packetizer, and a QN88 product-style pinout with all LP pins placed in Bank0. HS pins are HS_CLK 17/18, HS_DATA0 19/20, HS_DATA1 25/26, HS_DATA2 27/28, HS_DATA3 31/32. LP pins are Bank0 68/69 for LP_CLK, 70/71 for LP_DATA0, 72/73 for LP_DATA1, 74/75 for LP_DATA2, and 76/77 for LP_DATA3. Packetizer simulation passed and checker verified 80 CSI-2 bytes for FS + 66-byte custom long packet + CRC + FE. Initial online 32-bit CRC PR failed 125 MHz; byteclk Fmax was about 84.8 MHz with Bank0 LP after pin correction. Added COMPUTE_CRC=0/precomputed CRC mode for the output-link PR and replaced the 32-bit payload increment with an 8-bit replicated counter. Replaced the payload tail equality compare with a shift flag. With route_option=1 and route_maxfan=10, Gowin PnR at 125 MHz byteclk / 1.0 Gbps per lane / 4.0 Gbps raw completed with 0 setup and 0 hold violated endpoints; byteclk Actual Fmax 129.355 MHz, worst setup slack +0.269 ns. Resource usage: 198/4608 logic, 131/3624 registers, 131/2304 CLS, 10/56 IOLOGIC with 5 OSER8, 0 BSRAM. Bank usage: Bank0 10/20, Bank1 2/15, Bank2 11/23, Bank3 3/13. Important caveats: this is an output-link stress probe, not final integration; it still uses three external clock inputs and consumes GCLK_PIN 3/3, so final hardware still needs a single-reference-clock/internal-PLL clocking probe. The 125 MHz result assumes CRC is supplied by an earlier frame writer/stage or otherwise precomputed; online 32-bit CRC in the CSI TX hot path does not meet 125 MHz on this run.

## CSI2 4-lane TX single-ref PR probe

- Time: 2026-07-05 07:07:55
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Goal: verify a 4-lane CSI TX probe that uses only one external reference clock while keeping LP pins on Bank0 for the product pin plan.

Files added/changed:
- src/rtl/csi2_la_dphy_4lane_single_ref_probe_top.v: single-ref 4-lane top. External inputs are reset_n and osc_ref. MIPI_TX_Advance internal-PLL sclk output drives packetizer and frame trigger logic.
- scripts/run_gowin_csi2_4lane_single_ref_tx_probe.ps1: generates internal-PLL MIPI_TX_Advance, builds GW1N-LV4QN88C6/I5 project, constrains osc_ref and tx_sclk, and runs Gowin PR. The script now defaults to RefClkMHz=125 and rejects RefClkMHz != ByteClkMHz, because this IP mode expects clk_byte/ref to be the byte clock.

Commands run:
- powershell -ExecutionPolicy Bypass -File scripts\run_gowin_csi2_4lane_single_ref_tx_probe.ps1 -RefClkMHz 125
- powershell -ExecutionPolicy Bypass -File scripts\run_csi2_la_packetizer_4lane_sim.ps1

Functional check:
- Packetizer simulation passed. The checker verified 80 CSI-2 bytes for the 4-lane packet.

PR result:
- Project: reports/gowin_csi2_4lane_single_ref_tx_probe/ref125mhz_byte125mhz
- Device: GW1N-LV4QN88C6/I5
- PR passed and bitstream generated.
- Timing: 0 setup violations, 0 hold violations; tx_sclk constrained to 125 MHz, actual Fmax 144.418 MHz; worst setup slack +1.076 ns; worst hold slack +0.708 ns.
- Clock summary: osc_ref 125 MHz, tx_sclk 125 MHz, internal PLL CLKOUT/CLKOUTP 500 MHz with 90-degree phase, CLKOUTD 250 MHz, CLKOUTD3 166.667 MHz.
- Clock resources: GCLK_PIN 1/3, PRIMARY 3/8, CLKDIV 1/6, rPLL 1/2.
- Logic resources: Logic 199/4608, FF 131/3456, CLS 130/2304, IOLOGIC 10/56 with OSER8 5, BSRAM 0.
- Bank usage: Bank0 10/20 for LP, Bank2 10/23 for HS pairs, Bank3 3/13 for osc_ref and debug, Bank1 1/15 for reset_n.
- Product-style LP placement retained: LP_CLK pins 68/69, LP_DATA0 70/71, LP_DATA1 72/73, LP_DATA2 74/75, LP_DATA3 76/77, all Bank0 LVCMOS18.
- HS placement retained on Bank2: HS_CLK 17/18, DATA0 19/20, DATA1 25/26, DATA2 27/28, DATA3 31/32.

Important correction:
- A preliminary run with RefClkMHz=25 also passed PR, but the generated IP clock summary showed internal CLKOUT/CLKOUTP at only 100 MHz. That means it was not a valid 1 Gb/s-lane CSI TX clock chain; it was only an SDC-stressed packetizer timing run. For MIPI_TX_Advance internal PLL mode on this IP, the external clk_byte/ref must be the desired byte clock. For 1 Gb/s per lane in 8:1 mode, use a single 125 MHz external reference/byte clock.

Next step:
- Treat this as the output-side PR baseline. The next useful integration step is to connect the encoder/frame-writer output stream to this 4-lane packetizer interface, initially with fixed-length payload packets and COMPUTE_CRC=0/external CRC to preserve timing margin.

## LQ144 2-lane CSI integration correction

- Time: 2026-07-05 07:47:40
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Correction: product direction changed from QN88/4-lane CSI probe to GW1N-LV4LQ144C6/I5 with ESP32-P4 style 2-lane CSI. The old QN88 reports are now historical experiments only.

Implemented/updated:
- hb_ip/rtl/hb_stage_frame_to_csi2_payload.v: bridge from completed 32-bit frame-writer bank to fixed 16-bit CSI payload stream. It now registers payload_word/payload_valid at the bridge output, which removes the direct bridge-counter-to-packetizer CE timing path. Payload format is frame words low half first, zero pad to FRAME_WORD_LIMIT, then final halfword frame_words.
- hb_ip/rtl/hb_sm4ch_stage_a_csi2_packetizer.v: combines stage A frame writer, bridge, and 2-lane csi2_la_packetizer.
- hb_ip/rtl/hb_sm4ch_stage_a_csi2_lq144_top.v: LQ144 PR top using 2-lane MIPI_TX_Advance internal PLL. This is a PR/link smoke baseline with synthetic low-duty input, not final continuous-throughput packaging.
- hb_ip/scripts/run_gowin_hb_sm4ch_stage_a_csi2_lq144_pr.ps1: generates 2-lane internal-PLL MIPI TX IP for GW1N-LV4LQ144C6/I5, constrains LQ144 pins, cleans generated IP dir before regeneration, tolerates Gowin IP generator returning an error after the Verilog wrapper is produced, and forces Qt software rendering env vars.
- src/rtl/csi2_la_packetizer.v: added COMPUTE_CRC parameter and payload_crc input. Existing default remains internal CRC computation.

LQ144 pin/electrical result:
- HS 2-lane CSI on Bank2 LVDS25: HS_CLK 48/49, HS_DATA0 50/51, HS_DATA1 52/54.
- LP on Bank0 LVCMOS18: LP_CLK[0:1] 133/134, LP_DATA0[0:1] 131/132, LP_DATA1[0:1] 129/130. IP convention is [0]=N, [1]=P.
- reset_n pin 121 Bank0 LVCMOS18.
- osc_ref pin 56 Bank2 GCLKT_5 must be LVCMOS25 because Bank2 is forced to 2.5V by the LVDS25 HS lanes; the earlier LVCMOS18 constraint conflicts with Bank2 VCCIO.

Verification run:
- powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_sm4ch_raw_rle_stage_a_sim.ps1: PASS tb_hb_sm4ch_raw_rle_stage_a blocks=4
- powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_sm4ch_raw_rle_stage_a_continuous_sim.ps1: PASS tb_hb_sm4ch_raw_rle_stage_a_continuous scenarios=2
- powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_sm4ch_stage_a_frame_writer_sim.ps1: PASS tb_hb_sm4ch_stage_a_frame_writer frames=3
- powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_sm4ch_stage_a_frame_writer_continuous_sim.ps1: PASS tb_hb_sm4ch_stage_a_frame_writer_continuous scenarios=2
- powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_sm4ch_stage_a_csi2_packetizer_sim.ps1: PASS tb_hb_sm4ch_stage_a_csi2_packetizer bytes=548
- powershell -ExecutionPolicy Bypass -File scripts\run_csi2_la_packetizer_sim.ps1: PASS tb_csi2_la_packetizer and checker verified 78 CSI-2 bytes.

Gowin PR:
- 100MHz LQ144 PR: bitstream generated but timing is not closed. tx_sclk constraint 100MHz, actual Fmax 94.928MHz, setup violated endpoints 30, hold violations 0, TNS -4.172. Worst paths are bridge rd_pipe_valid/fifo waterline and remaining RLE lane grant/final summary paths.
- 90MHz LQ144 PR: timing closed. tx_sclk constraint 90.001MHz, actual Fmax 93.551MHz, setup/hold violated endpoints 0/0, TNS 0.
- Resource at 100MHz run: Logic 1734/4608 (38%), Register 1411/3756 (38%), Logic FF 1411/3456 (41%), CLS 1273/2304 (56%), I/O 18/120, IOLOGIC 6/100 with OSER8 3, BSRAM 4/10, PRIMARY 3/8, CLKDIV 1/6, rPLL 1/2.

Conclusion:
- LQ144/2-lane direction is now implemented and PR-tested. 90MHz closes, 100MHz is close but not timing clean.
- Fixed 534-byte CSI packets for each 4-channel block are only a link-integration smoke format. They waste too much bandwidth on 2-lane CSI and should not be treated as final product framing.
- Next product step should be variable-length/near-full CSI containers with payload length known before packet_start, and likely external/precomputed CRC from the frame writer rather than keeping CRC in the hot CSI path if the target byteclk increases.

## LQ144 2-lane CSI TX 125MHz link-only PR pass

- Time: 2026-07-05 08:28:53
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Goal: prove that the GW1N-LV4LQ144C6/I5 2-lane CSI TX output side can meet the required 125 MHz byte clock for 2.0 Gbps aggregate raw lane bandwidth.

Added files:
- hb_ip/rtl/hb_csi2_2lane_lq144_link_pr_top.v: link-only LQ144 top. It drives csi2_la_packetizer with a synthetic always-available 16-bit payload stream, COMPUTE_CRC=0, payload_crc=16'h0000, and a generated 2-lane MIPI_TX_Advance internal-PLL PHY.
- hb_ip/scripts/run_gowin_csi2_2lane_lq144_link_pr.ps1: focused Gowin PR script for GW1N-LV4LQ144C6/I5, default RefClkMHz=125.0, internal-PLL 2-lane MIPI TX generation, and the LQ144 CSI pin plan.

Commands run:
- powershell -ExecutionPolicy Bypass -File scripts\run_csi2_la_packetizer_sim.ps1
- powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_csi2_2lane_lq144_link_pr.ps1 -RefClkMHz 125

Functional check:
- Packetizer regression passed. The checker verified 78 CSI-2 bytes for the 2-lane packetizer baseline.

PR result:
- Report directory: hb_ip/reports/gowin_csi2_2lane_lq144_link/ref125mhz
- Device/package: GW1N-LV4LQ144C6/I5.
- Bitstream generated.
- Timing is clean at 125 MHz byteclk: setup violations 0, hold violations 0, TNS 0.000.
- tx_sclk constraint 125.000 MHz, actual Fmax 129.893 MHz, worst setup slack +0.301 ns.
- Clock summary: osc_ref 125 MHz, tx_sclk 125 MHz, MIPI internal PLL CLKOUT/CLKOUTP 500 MHz, CLKOUTD 250 MHz, CLKOUTD3 166.667 MHz. In 8:1 serialization this corresponds to 1.0 Gbps per lane, 2.0 Gbps aggregate raw for 2 lanes.
- Resource usage: Logic 185/4608 (5%), Logic FF 130/3456 (4%), CLS 136/2304 (6%), I/O 18/120, IOLOGIC 6/100 with OSER8 3, BSRAM 0, PRIMARY 3/8, CLKDIV 1/6, rPLL 1/2.
- Pin plan confirmed: HS_CLK 48/49, HS_DATA0 50/51, HS_DATA1 52/54 on Bank2 LVDS25; LP_CLK 133/134, LP_DATA0 131/132, LP_DATA1 129/130 on Bank0 LVCMOS18; osc_ref pin 56 on Bank2 GCLKT_5 as LVCMOS25; reset_n pin 121 on Bank0 LVCMOS18.

Conclusion:
- The LQ144 2-lane CSI TX physical/link side can meet the required 125 MHz byte clock and therefore can support 2.0 Gbps aggregate raw lane bandwidth.
- This does not yet prove the full encoder/backend can feed the link continuously. The prior integrated LQ144 backend closes at 90 MHz, while the 100 MHz full backend run still has setup violations. The critical product boundary should therefore be a timing-clean 125 MHz stream/containerizer interface into the CSI packetizer, with the encoder/frame writer isolated behind FIFO or staged buffering.
- Fixed 534-byte packets used in the integration smoke test are not a final product framing choice because they waste 2-lane bandwidth. The next architecture step should use variable-length or near-full CSI containers with payload length known before packet_start, and keep CRC out of the 125 MHz hot path by supplying precomputed/external CRC.

## LQ144 2-lane CSI 125MHz dynamic container boundary

- Time: 2026-07-05 08:38:51
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Goal: start the 125 MHz CSI output boundary implementation after deciding that the full encoder/backend should not sit directly in the CSI TX hot path.

Implemented files:
- hb_ip/rtl/hb_csi2_packetizer_dyn.v: 2-lane CSI-2 long-packet packetizer with payload_bytes sampled at packet_start. It keeps COMPUTE_CRC as a parameter but is intended to run with COMPUTE_CRC=0 on the 125 MHz hot path and take a precomputed/external CRC.
- hb_ip/rtl/hb_csi2_tx_containerizer.v: thin prepared-container boundary. Upstream supplies descriptor + first 16-bit payload word together, then must provide one word whenever stream_ready is high. Underflow and length_error latch for integration debug.
- hb_ip/rtl/hb_csi2_2lane_lq144_container_pr_top.v: LQ144 2-lane PR top with synthetic always-ready variable/near-full containers: 2048, 2016, 1984, and 1536 byte payloads.
- hb_ip/sim/tb_hb_csi2_tx_containerizer.v and hb_ip/scripts/run_hb_csi2_tx_containerizer_sim.ps1: regression for two variable-length packets, checking CSI word-count bytes, payload order, CRC placement, and no underflow/length error.
- hb_ip/scripts/run_gowin_csi2_2lane_lq144_container_pr.ps1: focused GW1N-LV4LQ144C6/I5 PR script for the dynamic container boundary at 125 MHz byteclk.

Commands run:
- powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_csi2_tx_containerizer_sim.ps1
- powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_csi2_2lane_lq144_container_pr.ps1 -RefClkMHz 125

Simulation result:
- PASS tb_hb_csi2_tx_containerizer frames=2 bytes=68.
- The test covers two packets with 16-byte and 24-byte payloads. It verifies the CSI long packet WC fields, first payload words, external CRC bytes, and total packet byte counts.

Timing optimization note:
- The first dynamic-length implementation generated a bitstream but did not close 125 MHz: tx_sclk actual Fmax 119.152 MHz, TNS -4.195, 16 setup violated endpoints. The slow paths were dynamic payload length compare/count control and a 16-bit containerizer remaining-word counter.
- The fix changed the packetizer payload loop from variable terminal compares to a down-counter of words remaining after the buffered payload word. The containerizer remaining-word counter was also narrowed from 16 bits to a width derived from MAX_PAYLOAD_BYTES. The simulation still passed after this change.

Final PR result:
- Report directory: hb_ip/reports/gowin_csi2_2lane_lq144_container/ref125mhz
- Device/package: GW1N-LV4LQ144C6/I5.
- Bitstream generated.
- Timing is clean at 125 MHz byteclk: setup violations 0, hold violations 0, TNS 0.000.
- tx_sclk constraint 125.000 MHz, actual Fmax 137.482 MHz, worst setup slack +0.726 ns.
- Clock summary remains the desired 2-lane CSI mode: osc_ref 125 MHz, tx_sclk 125 MHz, internal PLL CLKOUT/CLKOUTP 500 MHz, CLKOUTD 250 MHz, CLKOUTD3 166.667 MHz. This is 1.0 Gbps/lane in 8:1 mode, 2.0 Gbps aggregate raw.
- Resource usage: Logic 256/4608 (6%), Logic FF 174/3456 (6%), CLS 189/2304 (9%), I/O 18/120, IOLOGIC 6/100 with OSER8 3, BSRAM 0, PRIMARY 3/8, GCLK_PIN 1/6, CLKDIV 1/6, rPLL 1/2.

Conclusion:
- The LQ144 2-lane CSI TX side now has a timing-clean 125 MHz prepared-container boundary with runtime payload length and external CRC. This is a better product boundary than the previous fixed 534-byte frame smoke bridge.
- This still does not prove the encoder/frame writer can generate containers in real time. The next integration must build a stage/FIFO producer that can present descriptor + first word before packet_start and then sustain one 16-bit word on every stream_ready until the container ends. Any underflow would break the CSI long packet, so the producer must be prefetched and sized accordingly.

## LV9 LQ144 CSI dynamic container baseline

- Time: 2026-07-05 09:07:00
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Goal: migrate the already timing-clean LQ144 2-lane CSI dynamic prepared-container baseline from GW1N-LV4LQ144C6/I5 to GW1N-LV9LQ144C6/I5 before adding the multi-encoder/multi-egress architecture.

Implemented:
- Added hb_ip/scripts/run_gowin_csi2_2lane_lq144_container_pr_lv9.ps1.
- The script targets GW1N-9 / GW1N-LV9LQ144C6/I5 / gw1n9-008, regenerates the 2-lane internal-PLL MIPI_TX_Advance IP, and reuses the existing LQ144 CSI pin plan.
- It includes narrow setup/recovery false paths for MIPI_TX_Advance internal startup reset controls from u_mipi_tx/DPHY_TX_INST/oser_rst/reset_stop_s*/Q and reset_calib_s*/Q. These paths are inside the generated PHY reset/calibration control and are not the packetizer/container data path.

Commands run:
- powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_csi2_tx_containerizer_sim.ps1
- powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_csi2_2lane_lq144_container_pr_lv9.ps1 -RefClkMHz 125

Simulation:
- PASS tb_hb_csi2_tx_containerizer frames=2 bytes=68.

Initial LV9 PR without the MIPI reset false paths:
- Bitstream generated but timing was not clean.
- Setup violated endpoints 4, hold violated endpoints 0.
- Worst path was inside MIPI_TX_Advance startup reset/control logic, from oser_rst/reset_stop_s2 to DHCEN_bit_clk/CE across tx_sclk and the 500MHz bit clock. User packetizer/container logic was positive.

Final LV9 PR with narrow MIPI reset false paths:
- Report directory: hb_ip/reports/gowin_csi2_2lane_lq144_container_lv9/ref125mhz
- Device/package: GW1N-9 / GW1N-LV9LQ144C6/I5.
- Bitstream generated.
- Timing is clean at 125MHz byteclk: setup violations 0, hold violations 0, TNS 0.000.
- tx_sclk constraint 125.000MHz, actual Fmax 133.428MHz, worst setup slack +0.505ns.
- Clock summary: osc_ref 125MHz, tx_sclk 125MHz, MIPI PLL CLKOUT/CLKOUTP 500MHz, CLKOUTD 250MHz, CLKOUTD3 166.667MHz. LV9 MIPI IP also reports BITCLKDIV/CLKOUT at 125MHz and emits warning TA1132 that it was determined to be a clock but was not created; final analyzed timing is clean after the reset/control exception.
- Resource usage: Logic 295/8640 (4%), Logic FF 198/6480 (4%), Register 199/6843 (3%), CLS 217/4320 (6%), I/O 18/121, IOLOGIC 6/121 with OSER8 3, BSRAM 0, PRIMARY 2/8, CLKDIV 2/8, DHCEN 1/16, rPLL 1/2.
- Pin plan accepted on LV9 LQ144: HS_CLK 48/49, HS_DATA0 50/51, HS_DATA1 52/54 on Bank2 LVDS25; LP_CLK 133/134, LP_DATA0 131/132, LP_DATA1 129/130 on Bank0 LVCMOS18; osc_ref 56 Bank2 GCLKT_5 LVCMOS25; reset_n 121 Bank0 LVCMOS18.

Conclusion:
- The first LV9 migration step passes: the 2-lane CSI prepared-container boundary remains clean at 125MHz on GW1N-LV9LQ144C6/I5.
- The next verification step should add a 4-encoder mock that writes HB wire segments/descriptors into four ping-pong stage buffers, plus a central segment scheduler feeding the existing dynamic CSI container path. Do not add OSPI/PARLIO egress yet; keep each stage independently measurable.

## LV9 LQ144 4-encoder stage buffer to CSI2 path validation

- Time: 2026-07-05 10:04:16
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Implemented and verified a GW1N-LV9LQ144 PR mock path for the proposed architecture: four encoder-side ping-pong stage buffers are arbitrated by one scheduler and emitted as CSI-2 dynamic long packets through the 2-lane TX top. New RTL/script pieces include hb_4enc_stage_csi2_path.v, hb_4enc_stage_csi2_lq144_top.v, tb_hb_4enc_stage_csi2_path.v, run_hb_4enc_stage_csi2_path_sim.ps1, and run_gowin_hb_4enc_stage_csi2_lq144_pr_lv9.ps1. The Gowin script now uses route_maxfan 5 because it was the best verified PnR option for this design.

Functional simulation passed: PASS tb_hb_4enc_stage_csi2_path frames=8 starts=9 bytes=624. The 125 MHz LV9 LQ144 implementation completed successfully with 2-lane MIPI TX pins on LQ144 and LP pins kept in bank0. Resource use: Logic 768/8640 (9%), Register 757/6843 (12%), BSRAM 4/26 (16%), IOLOGIC 6/121, CLKDIV 2/8, rPLL 1/2. Timing: tx_sclk target 125.000 MHz, actual Fmax 123.650 MHz, setup violated endpoints 10, setup TNS -0.592 ns, worst slack -0.087 ns, hold violated endpoints 0.

Conclusion: the architecture is close but not yet closed at the required 125 MHz byte clock. The remaining critical paths are concentrated at the scheduler/containerizer stream boundary, especially container_started/fifo_rd_ptr into hb_halfword_stream_slice and containerizer word-count control. This suggests the next useful optimization is not adding larger buffers, but reducing the generic ready/valid boundary between scheduler and containerizer: either fuse scheduler and containerizer for a deterministic 32-bit stage read to 16-bit CSI payload emit path, or replace the generic two-entry slice with a purpose-built gearbox whose consumption cadence is fixed by the packetizer. Current result is strong enough to keep validating on GW1N-LV9LQ144, but the present mock path should be treated as near-miss timing, not final 2 Gbps closure.

## LV9 4-encoder CSI2 path timing optimization attempts

- Time: 2026-07-05 13:15:55
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Continued timing work on the GW1N-LV9LQ144 4-encoder stage-buffer to CSI2 mock path after the near-miss 125 MHz result. The kept source state is still the original scheduler + 2-entry hb_halfword_stream_slice + hb_csi2_tx_containerizer structure, with the Gowin script using route_maxfan 5. Functional simulation still passes: PASS tb_hb_4enc_stage_csi2_path frames=8 starts=9 bytes=624. The restored best PR result remains tx_sclk Fmax 123.650 MHz, setup endpoints 10, TNS -0.592 ns, worst slack -0.087 ns, hold endpoints 0.

Tried and reverted RTL changes: (1) changed hb_csi2_tx_containerizer to accept descriptor first and request the first payload word one cycle later; simulation passed, but PR degraded to about 102 MHz or routing failures because the descriptor wait state formed a worse cross-module control cone. (2) changed hb_halfword_stream_slice from a shift queue to a two-entry circular queue; simulation passed, but PR degraded to 109.910 MHz with 70 setup endpoints. (3) bypassed the stream slice and connected scheduler directly to containerizer; simulation passed, but PR degraded to 92.070 MHz with 108 setup endpoints. (4) changed scheduler container_valid generation to an explicit register; simulation passed, but route_maxfan 5 hit unrouted nets and route_maxfan 10 only reached 101.024 MHz. All four were reverted.

Tried PnR options on the restored RTL: route_maxfan sweep showed 3/5/6 all at the same best 123.650 MHz, while 7/8/9/12/16 were worse. route_option 2 was worse at 115.643 MHz. place_option 3/4 are documented in SUG1220 but this Gowin build rejects them as unknown values, so they are not usable here. serdesRetiming 1 produced no change. Synthesis maxfan 1000 and 100 also produced no change.

Conclusion: the remaining -0.087 ns is not closing through small local tweaks. The current generic scheduler/stream-slice/containerizer boundary is already near its best for this RTL shape. The next meaningful step should be architectural: either fuse scheduler and containerizer into one deterministic stage-read-to-packet-payload feeder, or reduce the problem for product validation by splitting the central writer/egress arbitration so the 125 MHz CSI hot path sees only a pre-registered payload feeder. Do not spend more time on the rejected local variants above.

## LV9 fused feeder validation and rollback

- Time: 2026-07-05 14:00:56
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Context:
- Validated an architectural fused feeder experiment that merged the 4-stage scheduler/containerizer feed into the dynamic CSI2 packetizer.
- The experiment kept simulation behavior correct but worsened place-and-route timing, so the RTL was reverted to the previous best path: hb_4stage_csi2_scheduler -> hb_halfword_stream_slice -> hb_csi2_tx_containerizer -> hb_csi2_packetizer_dyn.

Commands and results:
- powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_csi2_tx_containerizer_sim.ps1
  Result: PASS tb_hb_csi2_tx_containerizer frames=2 bytes=68.
- powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_4enc_stage_csi2_path_sim.ps1
  Result: PASS tb_hb_4enc_stage_csi2_path frames=8 starts=9 bytes=624.
- The normal LV9 PR script could not regenerate MIPI TX IP because the Gowin license server did not respond. Reused the existing matching LV9/LQ144 2-lane internal-PLL generated IP from gowin_csi2_2lane_lq144_container_lv9/ref125mhz and ran gw_sh directly on the generated run.tcl.
- Restored RTL PR result at 125 MHz constraint: Actual Fmax 123.650 MHz, 10 setup-violated endpoints, TNS -0.592 ns, worst setup slack -0.087 ns, hold violations 0.
- Resource result: Logic 768/8640, Register 757/6843, BSRAM 4/26, IOLOGIC 6/121, CLKDIV 2/8, rPLL 1/2.

Failed timing experiments in this stage:
- Fused feeder directly to packetizer: sim passed, PR Fmax 107.739 MHz, clearly worse.
- Fused feeder plus packetizer payload flag optimization: sim passed, PR Fmax 108.964 MHz, still worse.
- Packetizer payload flag optimization applied to the original baseline path: sim passed, PR Fmax 107.219 MHz, also worse than baseline.

Conclusion:
- The bottleneck is not removed by simply merging scheduler/containerizer logic; that increases routing/control pressure around the packetizer and MIPI-side placement.
- The current best known structure remains the reverted baseline with route_maxfan 5. It is very close to 125 MHz but not closed.
- Next useful step should target a more localized pre-registered CSI-side feed or FIFO/BSRAM reader boundary that isolates the packetizer from central scheduling fanout, instead of further flattening modules.

## LV9 preregistered CSI feed experiments

- Time: 2026-07-05 14:22:34
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Context:
- Tested narrower CSI-side preregistration options after the fused feeder rollback.
- Goal was to isolate the packetizer/containerizer start and payload-ready control from the central 4-stage scheduler without changing packet contents.
- All tested RTL variants passed functional simulation, but all degraded LV9/LQ144 125 MHz place-and-route timing and were reverted.

Commands and verification:
- powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_4enc_stage_csi2_path_sim.ps1
  Baseline restore result: PASS tb_hb_4enc_stage_csi2_path frames=8 starts=9 bytes=624.
- powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_csi2_tx_containerizer_sim.ps1
  Result: PASS tb_hb_csi2_tx_containerizer frames=2 bytes=68.
- Reused the existing matching LV9/LQ144 generated MIPI TX IP and ran gw_sh directly on hb_ip/reports/gowin_hb_4enc_stage_csi2_lq144_lv9/ref125mhz/run.tcl.

Timing experiments:
- 16-entry preregistered CSI feed FIFO between stream slice and containerizer: sim passed, PR Fmax 91.926 MHz, 164 setup endpoints, TNS -147.198 ns. This added a new fifo_count/backpressure control cone and worsened the original scheduler-to-slice path.
- Narrow descriptor + first-word start buffer: sim passed, PR Fmax 109.669 MHz, 77 setup endpoints, TNS -33.202 ns. This cut the startup handshake conceptually, but placement/control fanout still became much worse than baseline.
- Scheduler internal registered payload output with external slice removed: sim passed, PR Fmax 85.805 MHz, 157 setup endpoints, TNS -260.797 ns. The direct ready/control feedback into scheduler counters became much worse than the original 2-entry external slice.

Restored source state:
- Reverted to the known-best scheduler -> hb_halfword_stream_slice -> hb_csi2_tx_containerizer -> hb_csi2_packetizer_dyn path.
- Confirmed no experimental module/flags remained in hb_ip/rtl.
- Restored PR result at 125 MHz constraint: Actual Fmax 123.650 MHz, 10 setup endpoints, TNS -0.592 ns, worst setup slack -0.087 ns, hold violations 0.
- Restored resources: Logic 768/8640, Register 757/6843, BSRAM 4/26, IOLOGIC 6/121, CLKDIV 2/8, rPLL 1/2.

Conclusion:
- The current near-miss baseline is better than the tested preregistration/fifo variants. Gowin placement appears highly sensitive to this small ready/valid structure; adding conceptually cleaner isolation makes control placement worse.
- Stop trying to fix this 4-encoder mock by adding small wrappers around the scheduler/containerizer boundary.
- Next useful direction is to reduce the benchmark scope to the product-real writer boundary: generate CSI-ready packet words directly from a single encoder/stage-buffer lane first, then scale to 4 encoders only after one lane closes comfortably. This avoids optimizing a central mock scheduler shape that may not match the final writer.

## LV9 single-lane stage buffer to CSI2 validation

- Time: 2026-07-05 14:49:00
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Context:
- Implemented a reduced single-encoder/stage-buffer to CSI2 validation path to remove the 4-way central scheduler from the timing question.
- New files: hb_1enc_stage_csi2_path.v, hb_1enc_stage_csi2_lq144_top.v, tb_hb_1enc_stage_csi2_path.v, run_hb_1enc_stage_csi2_path_sim.ps1, run_gowin_hb_1enc_stage_csi2_lq144_pr_lv9.ps1.
- The kept RTL uses one mock encoder stage buffer, a local hb_1stage_csi2_stream_reader, the existing hb_halfword_stream_slice, hb_csi2_tx_containerizer, and hb_csi2_packetizer_dyn. An attempted direct-writer-to-packetizer variant was tested and removed because it was slower.

Functional verification:
- powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_1enc_stage_csi2_path_sim.ps1
- Result: PASS tb_hb_1enc_stage_csi2_path frames=8 starts=8 bytes=624.

Implementation:
- powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_1enc_stage_csi2_lq144_pr_lv9.ps1 -RefClkMHz 125
- The script targets GW1N-LV9LQ144C6/I5 and reuses the same LQ144 2-lane CSI pin plan. It now uses route_option 1 and route_maxfan 9.
- The MIPI TX IP generator succeeded in the final run. Earlier license-server failures were retried as requested; the script also has a matching generated-IP fallback for this flow.

Timing results:
- Final single-lane stream-reader + slice + containerizer result at 125 MHz constraint: Actual Fmax 121.872 MHz, 17 setup endpoints, TNS -1.864 ns, worst setup slack -0.205 ns, hold violations 0.
- Resource usage: Logic 588/8640, Register 619/6843, BSRAM 1/26, IOLOGIC 6/121, CLKDIV 2/8, rPLL 1/2.
- Main remaining paths: packetizer wait_count self/update paths, writer state into containerizer word-count controls, containerizer packet_payload_valid into packetizer payload_ready, and writer fifo_rd_ptr into the stream slice.

Rejected variant:
- Direct writer driving hb_csi2_packetizer_dyn without hb_csi2_tx_containerizer simulated correctly but was slower: first direct version reached about 110.019 MHz; a registered-payload direct version dropped to about 103.828 MHz. This confirms that coupling writer state directly into the packetizer hot path is worse than keeping the existing containerizer boundary.

PnR sweep:
- route_maxfan 5: about 110.237 MHz.
- route_maxfan 6: about 120.899 MHz.
- route_maxfan 8: 121.872 MHz, TNS -2.210 ns.
- route_maxfan 9 / route_option 1: 121.872 MHz, TNS -1.864 ns, kept as script default.
- route_option 0/2 and larger/smaller maxfan cases were worse.

Conclusion:
- Removing the 4-way scheduler did not make the path close comfortably; the single-lane writer is still below 125 MHz. The earlier 4-encoder result at 123.650 MHz was not simply a central-scheduler problem.
- The packetizer/containerizer/control timing is now the dominant issue. Do not scale this to 4 encoders yet.
- Next useful work should focus on the CSI hot path itself: simplify or pipeline hb_csi2_packetizer_dyn wait/payload_ready generation and reduce containerizer word-count control fanout, then rerun the single-lane benchmark before returning to multi-encoder arbitration.

## LV9 fixed-rate writer to CSI2 and ZipCPU RLE comparison

- Time: 2026-07-05 15:11:39
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Context:
- User requirement: writer->CSI TX 2-lane line speed at 2Gbps is a product requirement. Input rate may be reduced, but the output line-rate boundary must not be relaxed.
- Reused hb_csi2_2lane_lq144_container_pr_top.v as the minimal fixed-rate single-writer/container test. This top removes encoder and stage-buffer reads, drives hb_csi2_tx_containerizer with container_valid=1 and stream_valid=1, then drives hb_csi2_packetizer_dyn and the 2-lane MIPI_TX_Advance IP.

Command run:
- powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_csi2_2lane_lq144_container_pr_lv9.ps1 -RefClkMHz 125

Result:
- Device/package: GW1N-LV9LQ144C6/I5.
- Bitstream generated.
- tx_sclk constraint: 125.000MHz byteclk, equivalent to 1.0Gbps/lane raw HS rate and 2.0Gbps over two lanes.
- Actual Fmax: 139.308MHz on this run.
- Setup violated endpoints: 0. Hold violated endpoints: 0. TNS: 0.000ns.
- Worst setup slack: +0.822ns on the reported tx_sclk data path table.
- Resource usage: Logic 300/8640, Register 200/6843, IOLOGIC 6/121, CLKDIV 2/8, rPLL 1/2, BSRAM 0.

Interpretation:
- The fixed single-writer/container -> CSI2 boundary can meet the required 2-lane 2Gbps line rate on LV9 LQ144.
- This is not the same as the single stage-buffer writer result. The stage-buffer version still failed 125MHz with Actual Fmax 121.872MHz, 17 setup endpoints, TNS -1.864ns, and worst slack -0.205ns.
- Therefore the immediate timing problem is not the CSI TX packetizer/container boundary. It is the extra stage-buffer read/control/slice logic coupled into that boundary.
- Next architecture work should preserve the clean fixed-rate CSI boundary and insert only registered, CSI-ready words into it, instead of letting stage-buffer read pointers and frame-writer state reach packetizer/container hot paths.

ZipCPU RLE comparison:
- Reference reviewed: https://zipcpu.com/blog/2020/08/31/run-length-encoding.html .
- ZipCPU's design is a streaming AXI-style RLE encoder for a logic-analyzer stream. It treats one 32-bit output word as either a data word or a run-count word by reserving the top bit; the example input payload is 31-bit data plus trigger metadata. It uses valid/ready flow control, a skid buffer, trigger handling, overflow handling, and formal checks.
- Our current A-stage design is deliberately different: it is multi-channel and block/stage-buffer based. Each channel lane emits fixed 16-bit {run_len,value} tokens into a bounded RLE candidate RAM while RAW is written in parallel as the non-expanding fallback. The frame writer later chooses RAW or RLE per channel/block.
- The largest architectural difference is backpressure. ZipCPU can use AXI handshaking and report overflow if the stream cannot be accepted. Our capture-side encoder must continue accepting one byte/channel/clk, so it cannot depend on output readiness. That is why RAW+RLE parallel staging is heavier but safer for realtime capture.
- ZipCPU's data/run word split avoids expanding ordinary non-run samples into count/value pairs. Our current A-stage RLE candidate can expand in the RLE RAM, but expansion is capped by the per-channel 128-byte budget and abandoned because RAW is already stored.
- Useful lesson from ZipCPU: keep the realtime encoder as a small streaming state machine with an elastic/skid boundary and make overflow explicit. Risky part for us: adopting a direct AXI-stream RLE output at the capture point would reintroduce backpressure or dropped data unless it is paired with a guaranteed fallback path or a fast enough downstream credit system.

Recommended next step:
- Do not spend effort optimizing the CSI packetizer itself for this question; it has margin in the fixed-writer test.
- Redesign the stage-buffer-to-CSI connection so the stage side produces pre-registered, CSI-ready 16-bit payload words or container descriptors across an elastic boundary. Then rerun the single-stage-buffer PR and compare against the 139.308MHz fixed boundary.

## FIFO32 to CSI2 2Gbps boundary validation

- Time: 2026-07-05 15:41:37
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Context:
- Implemented the first staged boundary requested by the user: a minimal 32-bit payload FIFO source feeding the existing 2-lane CSI2 packetizer at 125MHz byteclk.
- Goal is to prove the 2Gbps line-rate output path before adding RLE/RAW mix frame-buffer writer and then encoder output.
- Kept hb_csi2_packetizer_dyn's existing interface: payload_word stream plus separate payload_crc. The FIFO stores payload only; payload_bytes and payload_crc are descriptor fields.

Implemented files:
- hb_ip/rtl/hb_fifo32_to_csi2_path.v
- hb_ip/rtl/hb_fifo32_to_csi2_lq144_top.v
- hb_ip/sim/tb_hb_fifo32_to_csi2_path.v
- hb_ip/scripts/run_hb_fifo32_to_csi2_path_sim.ps1
- hb_ip/scripts/run_gowin_hb_fifo32_to_csi2_lq144_pr.ps1

Architecture:
- Mock 512x32 BSRAM payload FIFO source initializes one near-full 2048-byte payload frame and replays it for PR stress.
- hb_fifo32_to_csi2_reader reads 32-bit FIFO words, buffers them in a 4-entry 32-bit queue, and presents registered 16-bit payload_word/payload_valid to hb_csi2_packetizer_dyn.
- The first direct version with combinational fifo_rd_en and combinational payload_word/valid only reached 107.120MHz on LV9. Registering fifo_rd_en and the payload output boundary fixed the timing issue.
- The path intentionally bypasses hb_csi2_tx_containerizer for this focused FIFO-to-packetizer boundary, while still keeping one registered payload stage so packetizer hot paths are not driven directly by FIFO queue state.

Functional verification:
- Command: powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_fifo32_to_csi2_path_sim.ps1
- Result: PASS tb_hb_fifo32_to_csi2_path frames=4 bytes=312.
- The test uses 64-byte payload frames, checks total CSI bytes, long-packet header, first payload bytes, and the externally supplied CRC bytes.

LV9 LQ144 PR:
- Command: powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_fifo32_to_csi2_lq144_pr.ps1 -Target lv9 -RefClkMHz 125
- Device/package: GW1N-LV9LQ144C6/I5.
- Bitstream generated.
- Timing clean at 125MHz tx_sclk: setup endpoints 0, hold endpoints 0, TNS 0.000ns.
- Actual Fmax: 131.211MHz. Worst setup slack: +0.379ns.
- Resource usage: Logic 444/8640, Register 394/6843, BSRAM 1/26, IOLOGIC 6/121, CLKDIV 2/8, rPLL 1/2.

LV4 LQ144 PR:
- Initial LV4 script run failed because LV9-specific MIPI reset false-path constraints do not match the LV4 generated IP hierarchy. The script now only applies those reset false paths for LV9.
- With route_maxfan 10, LV4 generated a bitstream but narrowly missed 125MHz: Actual Fmax 124.776MHz, setup endpoints 2, TNS -0.029ns, worst slack -0.014ns.
- Command for the kept passing run: powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_fifo32_to_csi2_lq144_pr.ps1 -Target lv4 -RefClkMHz 125 -RouteMaxfan 9
- Device/package: GW1N-LV4LQ144C6/I5.
- Bitstream generated.
- Timing clean at 125MHz tx_sclk: setup endpoints 0, hold endpoints 0, TNS 0.000ns.
- Actual Fmax: 128.128MHz. Worst setup slack: +0.195ns.
- Resource usage: Logic 398/4608, Register 369/3756, BSRAM 1/10, IOLOGIC 6/100, CLKDIV 1/6, rPLL 1/2.

Conclusion:
- A simple 32-bit FIFO payload source can feed 2-lane CSI2 at the required 125MHz byteclk / 2Gbps line rate.
- The result is strong enough to keep GW1N-LV4LQ144 as a candidate for the output boundary, provided the upstream frame writer also presents a registered FIFO-style boundary and does not couple stage-buffer control directly into packetizer logic.
- Next step should be RLE/RAW mix stage frame buffer -> 32-bit FIFO at 125MHz. The FIFO-to-CSI boundary should be treated as closed and kept simple.

## Stage frame to FIFO32 LV4 boundary validation

- Time: 2026-07-05 17:41:59
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Context:
- Implemented the second staged boundary after FIFO32->CSI2: completed 4-channel RAW/RLE mix stage frame buffer -> 32-bit FIFO writer.
- This intentionally excludes the encoder/RLE-capture hot path. It validates only the formatter that reads already-completed RAW/RLE stage RAM plus descriptor metadata and writes compact frame words to a FIFO at 125MHz.

Implemented files:
- hb_ip/rtl/hb_sm4ch_stage_frame_to_fifo.v
- hb_ip/sim/tb_hb_sm4ch_stage_frame_to_fifo.v
- hb_ip/scripts/run_hb_sm4ch_stage_frame_to_fifo_sim.ps1
- hb_ip/scripts/run_gowin_hb_sm4ch_stage_frame_to_fifo_pr_lv4.ps1

Architecture:
- Mock stage source owns two 512x32 BSRAMs: one RAW stage RAM and one RLE stage RAM.
- Source emits four descriptor patterns repeatedly: all-RLE single-token channels, all-RLE 32-token channels, all-RAW channels, and a RAW/RLE mixed frame.
- Writer emits the same compact frame format used by the earlier stage-A frame writer:
  - block header: {8'ha5, mode_map[3:0], page, 3'b000, seq[15:0]}
  - channel header: {6'b110000, ch[1:0], mode, 7'd0, payload_words[7:0], tokens}
  - payload: RAW fixed 32 words/channel, RLE ceil(tokens/2) words/channel.
- Output side writes to a 512x32 BSRAM FIFO sink. A small read tap is mixed into status so the output BSRAM is not optimized away; final PR confirms 3 BSRAM total.

Functional verification:
- Command: powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_sm4ch_stage_frame_to_fifo_sim.ps1
- Result: PASS tb_hb_sm4ch_stage_frame_to_fifo frames=4 fifo_words=299.
- The first four completed frames account for 297 frame words: 9, 69, 133, and 86 words. The displayed 299 current FIFO words is expected because the continuous descriptor source had already started the fifth frame by the end of the test.
- The test checks the first frame header, channel headers, RLE payload words, mode maps, and per-frame word counts.

LV4 LQ144 PR:
- Command: powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_sm4ch_stage_frame_to_fifo_pr_lv4.ps1 -ClkMHz 125 -RouteMaxfan 9
- Device/package: GW1N-LV4LQ144C6/I5.
- Bitstream generated.
- Timing clean at 125MHz clk: setup endpoints 0, hold endpoints 0, TNS 0.000ns.
- Actual Fmax: 134.632MHz. Worst setup slack: +0.572ns.
- Resource usage: Logic 288/4608, Register 243/3756, BSRAM 3/10.
- BSRAM allocation in this benchmark: RAW stage RAM, RLE stage RAM, output FIFO sink RAM.

Conclusion:
- The completed-stage-frame -> 32-bit FIFO boundary is timing-clean on GW1N-LV4LQ144 at 125MHz with low LUT/FF usage.
- Combined with the previous FIFO32->CSI2 result, the output side now has two validated boundaries on LV4: frame FIFO write at 32-bit/125MHz and CSI drain at 2-lane/125MHz byteclk.
- Next step should be reconnecting the real hb_sm4ch_raw_rle_stage_a encoder output to this simpler FIFO writer boundary, while preserving the registered FIFO-style interface and avoiding direct coupling from RLE lane state into the CSI packetizer path.

## Real stage-A to FIFO32 LV4 validation

- Time: 2026-07-05 18:21:21
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Added and validated the real `hb_sm4ch_raw_rle_stage_a -> hb_sm4ch_stage_frame_to_fifo -> FIFO32 BSRAM sink` path for the 4-channel stage-A encoder experiment.

Files added/updated:
- `hb_ip/rtl/hb_sm4ch_stage_frame_to_fifo.v`: added `hb_sm4ch_stage_a_to_fifo_path`, `hb_sm4ch_stage_a_pattern_source`, and `hb_sm4ch_stage_a_to_fifo_pr_top`; split writer channel load from channel header emission so the header/length path is registered.
- `hb_ip/rtl/hb_sm4ch_raw_rle_stage_a.v`: simplified `hb_sm4ch_rle_lane_a` into direct run detect + half-token pack + one output word register; RLE now abandons the candidate when the shared RLE write port cannot keep up, leaving RAW as the fallback. Added per-lane `syn_keep=1` on input pipeline controls to prevent Gowin from merging the four lane controls into a high-fanout cross-lane net. Moved final-token/summary generation one cycle after `block_last`.
- `hb_ip/sim/tb_hb_sm4ch_stage_a_to_fifo.v`
- `hb_ip/scripts/run_hb_sm4ch_stage_a_to_fifo_sim.ps1`
- `hb_ip/scripts/run_gowin_hb_sm4ch_stage_a_to_fifo_pr_lv4.ps1`

Functional result:
- `./hb_ip/scripts/run_hb_sm4ch_stage_a_to_fifo_sim.ps1`
- PASS: `tb_hb_sm4ch_stage_a_to_fifo frames=3 fifo_words=211`
- The checked frames remain: all-RLE 9 words, run4-RLE 69 words, RAW-fallback 133 words.

LV4/LQ144 implementation result:
- `./hb_ip/scripts/run_gowin_hb_sm4ch_stage_a_to_fifo_pr_lv4.ps1 -ClkMHz 100 -RouteMaxfan 9`
- PASS for 100 MHz input clock. Actual Fmax: 115.331 MHz. Worst setup slack at 100 MHz: +1.329 ns.
- Resource at 100 MHz: Logic 1383/4608 (31%), FF 1503/3456 (44%), CLS 1152/2304 (50%), BSRAM 3/10.

125 MHz limit check:
- `./hb_ip/scripts/run_gowin_hb_sm4ch_stage_a_to_fifo_pr_lv4.ps1 -ClkMHz 125 -RouteMaxfan 9`
- Does not close 125 MHz. Actual Fmax: 119.156 MHz. Worst setup slack: -0.392 ns.
- Remaining worst setup paths are no longer the old RLE finish/summary logic. They are mainly `u_writer/ch_idx -> ch_payload_words` and `u_stage/rle_grant -> rle_ram_wr_data`.

Conclusion:
- The real encoder-to-FIFO path now meets the first-stage product target of 100 MHz, which corresponds to 800 MS/s per channel for this 4-channel stage-A encoder slice.
- It is not yet a 125 MHz / 1 GS/s per channel signed path on GW1N-LV4LQ144.
- The previously validated FIFO32 -> CSI2 2-lane path can run at 125 MHz, so the current bottleneck is inside the real stage-A encoder/writer boundary, not the CSI2 output shifter.
- If we continue chasing 125 MHz, the next focused work should be to pipeline or restructure the writer channel-length load and the shared RLE RAM write mux. A quick descriptor precompute experiment was tried and reverted because it worsened 125 MHz PnR, so the next attempt should target the actual mux/write-stage boundary rather than adding broad descriptor registers.

## Product-target 4ch stage writer 125MHz attempt

- Time: 2026-07-05 20:15:02
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

背景：按产品目标继续验证 16ch@1GS/s 架构，而不是降低到 500MS/s。目标约束为 125MHz byte clock，每 4ch 一个 stage-A/raw-rle encoder，16ch 共 4 个 encoder；BSRAM 预算为每 4ch encoder 2 块，16ch 合计 8 块，剩余 2 块给 SPI/FIFO 类缓冲。

本阶段修改：
- hb_sm4ch_stage_frame_to_fifo.v 增加 USE_SINK 参数，并新增 hb_sm4ch_stage_a_writer_pr_top。NoSink 形态移除输出 BSRAM sink，仅保留轻量 checksum sink，用于模拟产品中 writer 直接推 CSI/后级 FIFO 的路径。
- writer 通道处理状态拆分出 S_CH_LEN，将 ch_mode/ch_tokens 装载和 payload_words 计算分拍，降低 writer 控制路径组合深度。
- run_gowin_hb_sm4ch_stage_a_to_fifo_pr_lv4.ps1 增加 -NoSink，便于分别验证带输出 BSRAM sink 和产品形态 writer。

已验证命令：
- ./hb_ip/scripts/run_hb_sm4ch_raw_rle_stage_a_sim.ps1：PASS，tb_hb_sm4ch_raw_rle_stage_a blocks=4。
- ./hb_ip/scripts/run_hb_sm4ch_stage_a_to_fifo_sim.ps1：PASS，tb_hb_sm4ch_stage_a_to_fifo frames=3 fifo_words=211。
- ./hb_ip/scripts/run_hb_sm4ch_raw_rle_stage_a_continuous_sim.ps1：PASS，tb_hb_sm4ch_raw_rle_stage_a_continuous scenarios=2。
- ./hb_ip/scripts/run_gowin_hb_sm4ch_stage_a_to_fifo_pr_lv4.ps1 -ClkMHz 125 -RouteMaxfan 9 -NoSink：第一次遇到 Gowin license server 无响应，重试后完成。

Gowin 结果：
- 产品形态 NoSink top：目录 hb_ip/reports/gowin_hb_sm4ch_stage_a_writer_pr_lv4/clk125mhz；目标 125MHz，Actual Fmax 110.015MHz，setup violated endpoints 98，hold violated endpoints 0，TNS -30.837ns。
- NoSink 资源：Logic 1319/4608 (29%)，Logic FF 1471/3456 (43%)，CLS 1150/2304 (50%)，BSRAM 2/10 (20%)。按 4 个 encoder 估算刚好 8 块 BSRAM，满足“16ch encoder 总 BSRAM 不超过 8 块”的预算。
- stage-A 单独 PR：目标 125MHz，Actual Fmax 104.763MHz，setup violated endpoints 287，worst slack -1.545ns，BSRAM 2/10。典型关键路径为 lane 内部 block_last/in_valid/finish_token 到 wr_data/wr_valid/summary，以及 rle_grant 到 rle_ram_wr_data。

失败实验：
- 尝试给 RLE 写仲裁增加 rle_sel 选择寄存器，结果 Fmax 降至约 101.7MHz 或 99.6MHz，已撤回。
- 尝试在 RLE lane finish/summary 处增加 finish2 分拍，stage-A 单独 timing 变差且 FF 增加，已撤回。

当前判断：
- 去掉输出 BSRAM sink 后，资源预算方向正确，但 125MHz 仍未达成。
- 瓶颈不是 writer 读写 BSRAM，而是 hb_sm4ch_raw_rle_stage_a 的 RLE lane 当前写法：一个 lane 内同时承担 run 检测、token 判断、RAW/RLE 写、summary/overflow 统计，综合后形成较长组合路径和较多 CE 控制。
- “RLE pool 满或 RLE 写仲裁来不及时，该通道直接 RAW fallback”应定义为压缩候选失败，不是采样端丢数；若 RAW fallback 后整体 frame 超出 CSI/后级 credit，才由 writer 报 overflow/stop。

下一步建议：
- 不继续做零散小补丁。下一步应结构性重写 stage-A 的 RLE lane，保留 RAW 路径和 2 BSRAM/4ch 预算。
- 推荐流水线切分：第 1 拍只做 byte/run/change/last 事件检测；第 2 拍做 token pack/word count/RAW-vs-RLE 统计；第 3 拍输出已寄存的 rle_ram_wr_* 和 summary。目标是把当前 lane 内的长组合路径拆开，而不是继续在外层 writer 加寄存器。
- 重写后先跑 stage-A standalone 125MHz，再接 NoSink writer top；只有 stage-A standalone 超过 125MHz 后，writer->CSI2 2Gbps 路径验证才有意义。

## 4x4ch replay encoder execution plan

- Time: 2026-07-05 21:41:50
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

已将 4x4ch replay encoder 架构拆解为执行计划，文档位置：hb_ip/docs/2026-07-05_4x4ch_replay_encoder_execution_plan.md。

核心架构：
- 16ch 拆为 4 个 4ch encoder。
- 每个 4ch encoder 拥有 1 块 512x32 RAW ring BSRAM。
- BSRAM 地址为 {ch[1:0], block_id[1:0], word_idx[4:0]}，每通道 512B，分成 4 个 128B block ring。
- 采样侧只做 run_count 统计和 RAW 写入，不在热路径写 RLE token RAM。
- 判定规则为 run_count*2 < 128 选择 RLE，否则 RAW。
- replay 阶段从 RAW ring 重新生成真正 RLE token 或直接输出 RAW payload。
- 四个 encoder 后接统一 scheduler/mux，最终只放 1 个全局 CSI payload CRC 模块。

执行顺序：先完成 SM->4ch byte 抽取、RAW ring、4ch capture/stat/replay 仿真，再集成四个 encoder、全局 CRC 和 CSI 边界。Gowin license server 超时重试，不作为设计失败。

## Detailed 4x4ch replay encoder design contract

- Time: 2026-07-05 21:45:00
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

按用户提醒补充 4x4ch replay encoder 的设计细节，避免后续迭代时丢失关键约定。更新文档：hb_ip/docs/2026-07-05_4x4ch_replay_encoder_execution_plan.md。

新增/固化内容：
- RAW ring BSRAM 地址契约：addr[8:0] = {ch[1:0], block_id[1:0], word_idx[4:0]}。
- 写入调度：每 4 个 cap_clk 累积 4 个通道各 4B，再在后续 4 个 cap_clk 逐通道写入；pending write 自带 ch/block/word_idx，允许块尾写入与下一块采样重叠。
- 时钟域：cap_clk=62.5MHz 负责 SM 抽取、RAW 写入和 run_count；enc_clk=125MHz 负责 descriptor 消费、RAW 读取、replay、scheduler、CRC 和 CSI feed。
- run_count 规则：按 byte 变化计数，capture 侧可饱和到 64；run_count*2<128 选择 RLE，否则 RAW。
- descriptor 64-bit 位定义、group_payload_bytes 计算规则、descriptor FIFO/overflow 语义。
- replay 内部 32-bit payload stream 增加 keep16[1:0]，避免 RLE 奇数 token 被强制填充为有效 payload 字节。
- CSI payload V1 格式：全局 frame header、group header、channel header、RAW/RLE payload 顺序。
- scheduler 规则：四个 encoder descriptor 按 seq 对齐，V1 顺序 replay enc0..enc3，不做多 replay interleave。
- CRC 规则：V1 只保留一个全局 CSI payload CRC，更新条件为 payload_valid && payload_ready。

后续 RTL 和仿真应以该文档作为设计契约；若协议或格式变化，必须同步更新文档与测试解码逻辑。

## 4x4ch shared replay const-RLE backend validation

- Time: 2026-07-05 23:26:24
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Stage: 4x4ch shared replay backend, const-RLE V1.

Implemented direction:
- One shared replay engine for four 4ch encoder slices, matching the single CSI payload output stream.
- Four RAW-ring BSRAMs plus one BSRAM-backed grouped descriptor queue.
- V1 compression is deliberately const-RLE only: run_count == 1 emits one {127, value} token; all non-constant 128B channel blocks fall back to RAW.
- Scheduler hot path no longer performs wide seq comparison; grouped descriptor queue is the V1 ordering contract.
- Replay output staging was simplified to direct payload32 generation, and active_enc/BSRAM timing exceptions were added where the data is stable across the required cycles.

Verification:
- hb_ip\scripts\run_hb_sm4ch_capture_replay_sim.ps1 passed: tb_hb_sm4ch_capture_replay cases=4.
- hb_ip\scripts\run_hb_4enc_replay_backend_sim.ps1 passed: tb_hb_4enc_replay_backend words=62 crc=b37c.
- LV4 LQ144 PR command: powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_4enc_replay_backend_pr_lv4.ps1 -CapClkMHz 62.5 -EncClkMHz 125 -RouteMaxfan 9.

PR result:
- cap_clk 62.5MHz constraint met, actual Fmax 75.651MHz.
- enc_clk 125MHz constraint not met, actual Fmax 111.778MHz.
- setup violated endpoints 26, hold violated endpoints 0, enc_clk TNS -10.408ns.
- resources: Logic 2450/4608, Register 3018/3756, Logic FF 3018/3456, CLS 1977/2304, BSRAM 5/10, PRIMARY 3/8, LW 8/8.

Conclusion:
- Shared replay remains the right product architecture because additional replay engines do not increase the final single CSI output bandwidth.
- The current backend cannot yet prove 2-lane CSI 2Gbps line-rate feed at 125MHz.
- General RLE replay by rescanning RAW is rejected for V1; it would consume too many replay cycles on the shared CSI-drain path.
- Next work should pipeline/split the replay backend control/output path or insert a CSI-ready writer boundary, not add four independent replay engines.

## 4x4ch shared replay backend 125MHz closure

- Time: 2026-07-05 23:59:26
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Stage: shared 4x4ch replay backend timing closure for const-RLE V1.

Kept RTL changes:
- RAW replay is pipelined to issue the next RAW-ring read while emitting the current 32-bit word. This gives one 32-bit RAW word every two enc_clk cycles after read latency, matching the 16-bit CSI payload drain cadence at 125MHz.
- hb_4enc_desc_bram_queue read side now registers descriptor availability and adds a 32-bit BSRAM read-data pipeline before unpacking four 64-bit descriptors. This removed the previous BSRAM-DO-to-wide-descriptor-register timing path without adding a wide FF descriptor FIFO.
- V1 remains const-RLE only: run_count == 1 emits one {127,value} token; all non-constant 128B channel blocks fall back to RAW. General RLE replay by rescanning RAW is still rejected for the shared CSI-drain path.

Verification:
- powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_sm4ch_capture_replay_sim.ps1 -> PASS tb_hb_sm4ch_capture_replay cases=4, finish 15468000 ps.
- powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_4enc_replay_backend_sim.ps1 -> PASS tb_hb_4enc_replay_backend words=62 crc=b37c, finish 3604000 ps.
- powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_4enc_replay_backend_pr_lv4.ps1 -CapClkMHz 62.5 -EncClkMHz 125 -RouteMaxfan 9.

Final LV4 LQ144 PR result:
- cap_clk 62.5MHz constraint met, actual Fmax 72.105MHz.
- enc_clk 125MHz constraint met, actual Fmax 129.160MHz.
- setup/hold violated endpoints: 0/0, TNS 0.000ns.
- resources: Logic 2426/4608, Register 3054/3756, Logic FF 3054/3456, CLS 1969/2304, BSRAM 5/10, PRIMARY 3/8, LW 8/8.

Conclusion:
- The single shared replay engine is now timing-clean for the 125MHz 16-bit CSI payload boundary and can saturate the 2-lane CSI payload cadence when the selected frame fits the output budget.
- Continuous full RAW 16ch output is still impossible over 2-lane CSI because the payload size exceeds the 512B per 128-sample block interval budget; overflow/trigger-window/compression policy remains required.
- FF/CLS usage is tight on GW1N-4, so the next integration should preserve the registered CSI/FIFO-style boundary and avoid broad descriptor/register replication.

## 4ch SM filter/stat FIFO CM ring validation

- Time: 2026-07-06 06:19:47
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Stage: validate SM -> per-channel integer filter/decimator -> stat FIFO -> CM4 pack -> 512x36 RAW block-ring BSRAM on GW1N-LV9LQ144.

Implemented files:
- hb_ip/rtl/hb_sm4ch_filter_stat_cm_ring.v: 4ch validation slice plus PR top. RAW ring layout is addr[8:0] = {ch[1:0], slot[1:0], word_idx[4:0]}, data[31:0] = chronological CM4 bytes, data[35:32] = channel tag. Stat FIFO is 16-deep x 36b and inferred into SSRAM/RAM16. RAW ring is inferred as one SDPB BSRAM.
- hb_ip/sim/tb_hb_sm4ch_filter_stat_cm_ring.v: mixed-rate test with decim factors 1G/500M/250M/125M.
- hb_ip/scripts/run_hb_sm4ch_filter_stat_cm_ring_sim.ps1.
- hb_ip/scripts/run_gowin_hb_sm4ch_filter_stat_cm_ring_pr_lv9.ps1.

Filter note: the first attempt used an 8-step per-byte saturating IIR chain and failed timing. The kept version uses a lightweight integer batch filter for this validation: 1G bypass, 500M/250M/125M use 2/4/8-point boxcar with hold-on-tie hysteresis before byte statistics and CM4 packing. This proves the capture-side filtered/decimated architecture at 125MHz, but the final arbitrary-rate filter still needs a separate multi-stage/general-factor implementation.

Verification:
- Simulation command: powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_sm4ch_filter_stat_cm_ring_sim.ps1. Result: PASS tb_hb_sm4ch_filter_stat_cm_ring blocks=8/4/2/1 raw_words=521 fifo_level=1. No FIFO/raw overflow.
- PR command: powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_sm4ch_filter_stat_cm_ring_pr_lv9.ps1 -ClkMHz 125 -RouteMaxfan 9. License passed on attempt 1.

Final LV9 LQ144 PR result:
- Part: GW1N-LV9LQ144C6/I5, device GW1N-9.
- Constraint: clk 125.000MHz. Actual Fmax: 136.961MHz. Setup/hold violated endpoints: 0/0. TNS: 0.000ns.
- Resources: Logic 209/8640 (3%), 150 LUT + 29 ALU + 5 SSRAM(RAM16), Register 174/6843 (3%), Logic FF 170/6480 (3%), CLS 161/4320 (4%), BSRAM 1/26 (one SDPB).

Conclusion:
- The requested filter-inclusive SM-statFIFO-CM-ring validation is timing-clean on GW1N-LV9LQ144 at 125MHz for the 4ch slice.
- BSRAM/SSRAM inference is aligned with the resource strategy: one raw block-ring BSRAM per 4ch slice and small stat FIFO in SSRAM, not FF.
- Next validation should scale this to 16ch as four slices plus one shared descriptor/stat aggregation path, then connect the replay/CSI boundary without changing the RAW ring address contract.

## 4ch arbitrary 2/5 product-rate SM filter/stat CM ring validation

- Time: 2026-07-06 08:40:07
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Stage: supersedes the previous 4ch SM filter/stat FIFO CM ring validation. This pass validates arbitrary product-rate integer decimation in the 125MHz PCLK domain for rates derived from 1GHz by 2^p * 5^q. To reach 1kHz from 1GHz the implemented maximum divider is 1,000,000 = 2^6 * 5^6; the earlier shorthand 2^5 * 5^6 is only 500,000.

Implemented direction:
- `hb_sm4ch_filter_stat_cm_ring.v` now uses per-channel cascaded /5 then /2 stages, with runtime config decoded from `decim_n` into pow5/pow2.
- Supported product-rate divider set covers p=0..6 and q=0..6, including 1, 2, 4, 5, 10, 20, ... up to 1,000,000.
- The first /5 stage is specialized for fixed 8-bit input and split into pre-pop and emit stages. Later /5 stages are specialized for at-most-2-bit input. The /2 stages and final byte packer are case-based, not loop/dynamic-index based.
- Lane output is byte-valid/byte, so the outer stat FIFO and CM4 ring do not contain a variable bit packer hot path.
- Config paths from the PR selftest state machine and lane cfg registers are false-pathed in the PR script because product firmware must configure rates before capture and issue runtime clear; they are not per-sample hot paths.

Filter behavior:
- This validation uses a small cascaded local filter per /5 and /2 stage: PICK_LAST, strict local THRESHOLD/MAJORITY, ANY_HIGH, or ALL_HIGH.
- It does not implement exact full-window 20-bit threshold/majority over a 1,000,000-sample window. That direct design was tested and rejected because it creates wide hot paths and could not close timing.
- The cascaded filter changes phase/equivalent response versus a monolithic window filter, but matches the product constraint of 2/5 integer product rates at 125MHz.

Verification:
- Simulation command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_sm4ch_filter_stat_cm_ring_sim.ps1`.
- Simulation result: `PASS tb_hb_sm4ch_filter_stat_cm_ring blocks=48/9/4/2 raw_words=2092 fifo_level=0`.
- Testbench covers mixed dividers 1/5/10/20 during capture and verifies config readback for divider 1,000,000 plus threshold 500,000.
- PR command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_sm4ch_filter_stat_cm_ring_pr_lv9.ps1 -ClkMHz 125 -RouteMaxfan 9 -MaxLicenseRetries 12`.

Final LV9 LQ144 PR result:
- Part: GW1N-LV9LQ144C6/I5, device GW1N-9.
- Constraint: clk 125.000MHz. Actual Fmax: 127.622MHz.
- Setup/hold violated endpoints: 0/0. TNS: 0.000ns.
- Resources: Logic 1375/8640 (16%), Register 837/6843 (13%), Logic FF 833/6480 (13%), CLS 979/4320 (23%), BSRAM 1/26 (one SDPB), SSRAM 5 RAM16.

Conclusion:
- The 4ch front-end slice now proves SM -> arbitrary 2/5 product-rate filter/decimator -> stat FIFO -> CM4 RAW block ring at 125MHz on GW1N-LV9LQ144.
- Resource budget is compatible with four slices for 16ch on LV9: the slice uses one RAW ring BSRAM plus small SSRAM stat FIFO, not a large FF descriptor FIFO.
- Next integration should scale this exact slice to 16 channels and then attach the existing descriptor/replay/CSI boundary, preserving the RAW ring address contract and the pre-capture config/clear requirement.

## Integrate-and-dump arbitrary-divider lane feasibility check

- Time: 2026-07-06 10:43:00
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Checked the proposed replacement for the resource-heavy cascaded /5+/2 front-end lane: a per-channel integrate-and-dump lane with runtime `decim_n`, accumulated full-window majority/threshold, and byte output into the existing stat FIFO / CM RAW ring path.

Implementation status:
- Added experimental `hb_sm4ch_decim_lane_iad` in `hb_ip/rtl/hb_sm4ch_filter_stat_cm_ring.v`.
- The production/validation top remains connected to the previous `hb_sm4ch_decim_lane` cascade because the IAD candidate does not close timing.
- Added a lane-level simulation check in `tb_hb_sm4ch_filter_stat_cm_ring`: decim=5, threshold=3, eight 5-bit windows produce expected byte `0xa6`.

Verification:
- `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_sm4ch_filter_stat_cm_ring_sim.ps1`
- PASS: `tb_hb_sm4ch_filter_stat_cm_ring blocks=48/9/4/2 raw_words=2092 fifo_level=0`.

IAD PnR attempts when temporarily selected by the 4ch top:
- Direct per-byte loop: Actual Fmax 44.606MHz, Logic 2099, CLS 1270.
- Fixed small-divider case path: Actual Fmax 57.286MHz, Logic 1220, CLS 802.
- Emit/pack split: Actual Fmax 53.630MHz, Logic 1216, CLS 795.
- Countdown/precomputed remainder/compare-input pipeline variants remained far from 125MHz; best observed Fmax was about 63MHz and resource climbed back above 1000 CLS.

Restored selected LV9 validation result after reconnecting the original cascaded lane:
- `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_sm4ch_filter_stat_cm_ring_pr_lv9.ps1 -ClkMHz 125 -RouteMaxfan 9 -MaxLicenseRetries 12`
- Timing clean at 125MHz: setup/hold endpoints 0/0, Actual Fmax 127.622MHz, worst setup slack +0.164ns.
- Resources: Logic 1375/8640, Register 837/6843, CLS 979/4320, BSRAM 1/26.

Conclusion:
- A runtime-configurable per-channel arbitrary-divider full-window majority lane is not a viable drop-in replacement in this shape. It is functionally simple but creates state-dependent hot paths from divider phase/count, prefix popcount, window accumulation, threshold/mode decision, and byte packing.
- The original cascaded lane remains the only timing-clean 125MHz validation path, but its 4ch resource use is still too large for practical 16ch scaling.
- Next architecture should not keep all arbitrary-rate majority logic in four replicated hot 4ch capture slices. The viable direction is to split rate support into a very small high-rate capture path plus a slower/shared low-rate integrate engine or precomputed fixed-rate profiles, while keeping collector output as ready channel records in the RAW block ring.

## One-channel sum-carry decimator prototype check

- Time: 2026-07-06 11:28:00
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Purpose:
- Test an exact full-window sum-carry decimator lane before touching the validated 4ch capture path.
- Keep the external lane shape compatible with the current collector: one channel, `in_valid + in_byte[7:0]` in, `byte_valid + byte_out[7:0]` out, LSB-first sample order.
- Support product-rate dividers that divide 1GHz and are `<= 1,000,000`: `decim = 2^p * 5^q`, `p <= 9`, `q <= 8`.

Implementation:
- Added `hb_ip/rtl/hb_sum_decim1ch_lane.v`.
- Added `hb_sum_decim_stage`: each enabled stage groups 2 or 5 input tokens and forwards accumulated one-counts, not thresholded bits.
- Added final compare stage for `PICK_LAST`, exact `THRESHOLD`/majority, `ANY_HIGH`, and `ALL_HIGH`.
- Added `hb_sum_decim1ch_pr_top` as a synthetic PR probe that cycles several divider configs so high-order stages are not optimized away.
- Added `hb_ip/sim/tb_hb_sum_decim1ch_lane.v` and `hb_ip/scripts/run_hb_sum_decim1ch_lane_sim.ps1`.
- Added `hb_ip/scripts/run_gowin_hb_sum_decim1ch_pr_lv9.ps1`.

Functional simulation:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_sum_decim1ch_lane_sim.ps1`
- Result: PASS.
- Covered cases:
  - `decim=1` pick-last byte passthrough.
  - `decim=4` exact majority with 3-of-4 high windows. This proves it does not collapse into the old cascade's all-high behavior.
  - `decim=5`, custom threshold 2/5, `decim=10`, `decim=25`, `decim=128`, `decim=625`.
  - `ANY_HIGH` and `ALL_HIGH`.
  - Config readback for `78125`, `390625`, and `1000000`.

LV9 synthesis/PR attempt:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_sum_decim1ch_pr_lv9.ps1 -ClkMHz 125 -RouteMaxfan 9 -MaxLicenseRetries 12`
- Result: failed in synthesis before placement.
- Gowin error: `ERROR (RP0006): The number(12818(10508 LUTs, 2310 ALUs, 0 ROM16s, 0 SSRAMs)) of logic in the design exceeds the resource limit(8640) of current device`.

Conclusion:
- The sum-carry semantics are correct in simulation and fix the main correctness problem of local threshold cascades.
- The first runtime-dynamic implementation is not resource-viable: one channel already exceeds LV9 logic capacity, so LV4 and 16ch are out of reach in this form.
- The problem is the fully generic byte-parallel pass-through topology: every stage carries up to eight 20-bit tokens plus dynamic output positioning so that any divider can bypass any stage at runtime.
- A viable follow-up must not be this fully dynamic pass-through lane. The next test should either:
  - split fixed factor profiles/taps so disabled stages are not wide pass-through muxes, or
  - use a smaller high-rate exact set plus a low-rate/shared integrate engine, or
  - return to a byte-level IAD design with boundary work isolated from the normal per-byte hot path.

## One-channel hybrid exact decimator check

- Time: 2026-07-06 12:18:00
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Purpose:
- Test the proposed hybrid exact filter lane:
  - `DIV=1/2/4/5/8` fixed byte-local paths.
  - `DIV>8` one integrate-and-dump accumulator plus delayed compare.
- Avoid the failed full sum-carry design's runtime stage bypass and 8x20-bit token network.
- Keep lane I/O compatible with the current collector shape: `in_valid + in_byte[7:0]` to `byte_valid + byte_out[7:0]`.

Implemented files:
- `hb_ip/rtl/hb_hybrid_decim1ch_lane.v`
- `hb_ip/sim/tb_hb_hybrid_decim1ch_lane.v`
- `hb_ip/scripts/run_hb_hybrid_decim1ch_lane_sim.ps1`
- `hb_ip/scripts/run_gowin_hb_hybrid_decim1ch_pr_lv9.ps1`

Board/IO constraint correction:
- Updated the hybrid PR probe CST generation to match the board rule:
  - bank0 uses `LVCMOS18` for MIPI LP related pins.
  - other banks use `LVCMOS33` so the bank plan is compatible with TLVDS usage.
- Latest LV9 probe pinout confirms `reset_n` on bank0 at 1.8V, and `clk/status` probe pins on bank2/bank3 at 3.3V.

Functional simulation:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_hybrid_decim1ch_lane_sim.ps1`
- Result: PASS.
- Covered:
  - `DIV=1` pick-last passthrough.
  - `DIV=2/4/5/8` exact fixed small-divider paths.
  - `DIV=10/20/25/50/128/625` IAD path.
  - custom threshold, `ANY_HIGH`, and `ALL_HIGH`.
  - config readback for `78125`, `390625`, `1000000`.

LV9 PnR result after the byte-count/IAD compare-delay rewrite:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_hybrid_decim1ch_pr_lv9.ps1 -ClkMHz 125 -RouteMaxfan 9 -MaxLicenseRetries 12`
- Device: GW1N-LV9LQ144C6/I5.
- Constraint: 125.000MHz.
- Actual Fmax: 70.218MHz.
- Setup/hold violated endpoints: 94/0.
- TNS: -293.917ns.
- Resources: Logic 930/8640, 720 LUT + 210 ALU, Register 369/6843, CLS 605/4320, BSRAM 0, SSRAM 0.

Intermediate PnR observations:
- First hybrid version: resource was much smaller than full sum-carry, but Fmax was only 39.105MHz because byte precompute, state update, compare, and bit pack were in one cycle.
- Prefix precompute plus separate emit/pack improved Fmax to 52.772MHz.
- Replacing 20-bit dynamic `rem > 8` with precomputed byte-count/need and delaying the IAD compare improved Fmax to 70.218MHz, but still missed 125MHz.

Conclusion:
- The hybrid architecture fixes the resource explosion: one channel is now 930 logic instead of the full sum-carry lane's synthesis failure at 12818 logic.
- It is still not timing-clean at 125MHz. The remaining hot paths are fixed `/5` compare/emit and IAD boundary prefix/select/add paths.
- This result says the exact-filter hybrid is promising for area, but must be pipelined one stage deeper before it can be considered for 4ch/16ch scaling. The next concrete test should split count generation from threshold/mode compare for all fixed paths and split IAD prefix select from the 20-bit accumulated-window addition.

## One-channel fixed-profile exact decimator check

- Time: 2026-07-06 12:28:00
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Purpose:
- Test the further simplified fixed profile set requested for the product:
  - `DIV=1` for 1G.
  - `DIV=2/5/10/20/50/100` for 500M/200M/100M/50M/20M/10M.
  - `DIV=2000/5000/10000/20000/50000/100000` for 500K/200K/100K/50K/20K/10K.
- Keep exact full-window filtering semantics.
- Keep the same byte-lane shape: `in_valid + in_byte[7:0]` to `byte_valid + byte_out[7:0]`.

Implemented files:
- `hb_ip/rtl/hb_profile_decim1ch_lane.v`
- `hb_ip/sim/tb_hb_profile_decim1ch_lane.v`
- `hb_ip/scripts/run_hb_profile_decim1ch_lane_sim.ps1`
- `hb_ip/scripts/run_gowin_hb_profile_decim1ch_pr_lv9.ps1`

Implementation notes:
- `DIV=1` is direct byte passthrough because all filter modes collapse to the sample bit for a 1-sample window.
- `DIV=2` and `DIV=5` use fixed small-divider paths.
- `DIV=10/20/50/100` initially used a small sample-remainder IAD, then was rewritten to fixed phase sequences:
  - `DIV10`: 5 byte phases.
  - `DIV20`: 5 byte phases.
  - `DIV50`: 25 byte phases.
  - `DIV100`: 25 byte phases.
- `DIV>=2000` uses byte-window accumulation only, because all low-rate dividers are multiples of 8:
  - 2000 -> 250 bytes
  - 5000 -> 625 bytes
  - 10000 -> 1250 bytes
  - 20000 -> 2500 bytes
  - 50000 -> 6250 bytes
  - 100000 -> 12500 bytes
- The module still supports runtime `PICK_LAST`, `THRESHOLD`/majority, `ANY_HIGH`, `ALL_HIGH`, and a runtime threshold register.

Functional simulation:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_profile_decim1ch_lane_sim.ps1`
- Result: PASS.
- Covered every supported divider, including a real `DIV=100000` output-byte check rather than config readback only.
- Covered custom threshold on `DIV=5` and `DIV=50`, plus `ANY_HIGH` and `ALL_HIGH`.

LV9 PnR result:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_profile_decim1ch_pr_lv9.ps1 -ClkMHz 125 -RouteMaxfan 9 -MaxLicenseRetries 12`
- Device: GW1N-LV9LQ144C6/I5.
- Constraint: 125.000MHz.
- Latest actual Fmax after fixed high-rate phase rewrite: 85.358MHz.
- Setup/hold violated endpoints: 47/0.
- TNS: -76.541ns.
- Resources: Logic 689/8640, 491 LUT + 198 ALU, Register 287/6843, CLS 445/4320, BSRAM 0, SSRAM 0.
- IO constraints follow the board rule: bank0 `LVCMOS18`; other probe banks `LVCMOS33`.

Comparison:
- Full dynamic sum-carry lane: functionally correct, but failed synthesis at 12818 logic on LV9.
- Hybrid arbitrary/product lane: 930 logic, 70.218MHz after byte-count rewrite.
- Fixed profile lane: 689 logic, 85.358MHz.

Conclusion:
- Fixed profiles substantially reduce area and improve timing, but this exact-filter lane is still not 125MHz clean on LV9 in its current runtime-mode/runtime-threshold form.
- The remaining hot paths are now small fixed-profile token generation and runtime threshold/mode compare/packing, not arbitrary divider math.
- A next test should decide whether product firmware really needs runtime filter modes and custom threshold. A majority-only fixed-profile lane can remove the 17-bit runtime threshold/mode muxes and should be the next timing check before scaling to 4ch/16ch or LV4.

## One-channel majority-only and fixed-DIV decimator checks

- Time: 2026-07-06 12:43:00
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Purpose:
- Remove `PICK_LAST`, `ANY_HIGH`, `ALL_HIGH`, and custom threshold from the fixed-profile lane.
- Keep only exact full-window majority with tie-low behavior.
- Verify whether the remaining product rate set can close at the required 125MHz byte clock on the actual GW1N-LV4 target.

Implemented files:
- Runtime-profile majority-only lane:
  - `hb_ip/rtl/hb_profile_majority1ch_lane.v`
  - `hb_ip/sim/tb_hb_profile_majority1ch_lane.v`
  - `hb_ip/scripts/run_hb_profile_majority1ch_lane_sim.ps1`
  - `hb_ip/scripts/run_gowin_hb_profile_majority1ch_pr_lv9.ps1`
- Build-time fixed single-DIV timing probe:
  - `hb_ip/rtl/hb_fixed_div_majority1ch_lane.v`
  - `hb_ip/sim/tb_hb_fixed_div_majority1ch_lane.v`
  - `hb_ip/scripts/run_hb_fixed_div_majority1ch_lane_sim.ps1`
  - `hb_ip/scripts/run_gowin_hb_fixed_div_majority1ch_pr_lv9.ps1`
  - `hb_ip/scripts/run_gowin_hb_fixed_div_majority1ch_pr_lv4.ps1`

Supported divider set:
- `1, 2, 5, 10, 20, 50, 100, 2000, 5000, 10000, 20000, 50000, 100000`
- Rate mapping from 1GHz input:
  - `DIV1`: 1G
  - `DIV2/5/10/20/50/100`: 500M/200M/100M/50M/20M/10M
  - `DIV2000/5000/10000/20000/50000/100000`: 500K/200K/100K/50K/20K/10K

Functional simulation:
- Runtime-profile majority-only:
  - Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_profile_majority1ch_lane_sim.ps1`
  - Result: PASS for all supported dividers, including `DIV100000`.
- Fixed single-DIV probe:
  - Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_fixed_div_majority1ch_lane_sim.ps1`
  - Result: PASS for all supported dividers.

Runtime-profile majority-only LV9 PnR:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_profile_majority1ch_pr_lv9.ps1 -ClkMHz 125 -RouteMaxfan 9 -MaxLicenseRetries 12`
- Device: GW1N-LV9LQ144C6/I5.
- Result: bitstream completed, but timing failed.
- Constraint: 125.000MHz.
- Actual Fmax: 92.044MHz.
- Setup/hold violated endpoints: 41/0.
- TNS: -55.712ns.
- Resources: Logic 580/8640, 428 LUT + 152 ALU, Register 263/6843, CLS 387/4320, BSRAM 0.
- Main hot paths: registered byte prefix popcount/state into `cmp_ones` and fixed-profile phase output selection. Removing runtime mode/threshold reduced area but did not remove the runtime profile/state mux from the hot path.

Fixed single-DIV implementation detail:
- Each PnR build instantiates only one divider value, so Gowin can constant-propagate the profile.
- `DIV1/2/5` use dedicated fixed paths.
- `DIV10/20/50/100` use fixed byte-phase state machines, not a generic runtime phase engine.
- `DIV>=2000` uses byte-window accumulation because all low-rate dividers are multiples of 8.
- A byte popcount/prefix pre-stage is used before the high/low accumulator state update.
- This is a timing ceiling probe and a candidate per-channel specialized implementation, not a runtime-select-all-profiles lane.

Fixed single-DIV LV9 PnR summary at 125MHz:

| DIV | Actual Fmax | Logic | Reg | CLS | Setup viol |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1 | 234.338MHz | 94 | 123 | 79 | 0 |
| 2 | 234.338MHz | 104 | 124 | 79 | 0 |
| 5 | 149.269MHz | 168 | 136 | 117 | 0 |
| 10 | 128.728MHz | 209 | 151 | 143 | 0 |
| 20 | 149.425MHz | 177 | 152 | 121 | 0 |
| 50 | 130.594MHz | 243 | 158 | 168 | 0 |
| 100 | 149.024MHz | 191 | 154 | 134 | 0 |
| 2000 | 146.872MHz | 196 | 180 | 142 | 0 |
| 5000 | 161.699MHz | 195 | 180 | 140 | 0 |
| 10000 | 146.721MHz | 196 | 180 | 144 | 0 |
| 20000 | 158.571MHz | 196 | 180 | 144 | 0 |
| 50000 | 155.553MHz | 196 | 180 | 142 | 0 |
| 100000 | 148.530MHz | 199 | 180 | 145 | 0 |

Fixed single-DIV LV4 PnR summary at 125MHz:

| DIV | Actual Fmax | Logic | Reg | CLS | Setup viol |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1 | 233.028MHz | 94 | 123 | 80 | 0 |
| 2 | 233.028MHz | 104 | 124 | 77 | 0 |
| 5 | 143.919MHz | 168 | 136 | 113 | 0 |
| 10 | 130.713MHz | 209 | 151 | 145 | 0 |
| 20 | 143.014MHz | 177 | 152 | 125 | 0 |
| 50 | 126.369MHz | 243 | 158 | 162 | 0 |
| 100 | 141.938MHz | 191 | 154 | 137 | 0 |
| 2000 | 148.625MHz | 196 | 180 | 142 | 0 |
| 5000 | 151.599MHz | 195 | 180 | 140 | 0 |
| 10000 | 154.935MHz | 196 | 180 | 140 | 0 |
| 20000 | 160.867MHz | 196 | 180 | 146 | 0 |
| 50000 | 130.810MHz | 196 | 180 | 145 | 0 |
| 100000 | 154.528MHz | 199 | 180 | 144 | 0 |

Board/IO constraints:
- The LV9 and LV4 probe scripts follow the current bank rule:
  - bank0 probe reset pin uses `LVCMOS18`.
  - `clk` and `status` probe pins use `LVCMOS33`.
- This keeps the test compatible with the MIPI-LP-on-bank0 and TLVDS-compatible-other-banks plan.

Conclusion:
- The runtime-selectable majority-only profile lane is still not suitable for 125MHz: 92.044MHz on LV9 leaves a large timing gap, so running that version on LV4 is not useful.
- Exact majority filtering itself is viable. Once the divider is build-time fixed and the high-rate dividers use fixed byte-phase state machines, every supported divider closes 125MHz on GW1N-LV4LQ144C6/I5.
- The weakest LV4 fixed-DIV result is `DIV50` at 126.369MHz, so the margin is real but small.
- Resource distance to 16ch is now plausible for the filter alone but still tight for the whole product:
  - worst observed LV4 fixed lane: 243 logic and 180 registers.
  - 16 worst-case lanes would be about 3888/4608 logic and 2880/3756 registers before encoder, FIFOs, control, and output.
  - Therefore a 16ch LV4 product cannot afford a runtime-select-all-rates decimator per channel, and even fixed per-channel decimators must be integrated carefully with the encoder/resource budget.
- Practical direction:
  - Use generated/specialized fixed-DIV lanes per configured channel or per build profile.
  - Do not instantiate all 13 rate profiles per channel.
  - If runtime rate switching is required, implement it above this boundary as a configuration/build-profile choice or accept reduced channel count for runtime-flexible mode.

Correction after clarifying the rate-switching requirement:
- The required behavior is not "switch while capturing". Rate changes are made only while capture is stopped; after changing rate, capture is armed again with cleared filter/packer state.
- This removes the need for glitchless runtime state migration, but it does not by itself let Gowin optimize unused profiles away. If a single bitstream still contains all profile logic and a profile selector, the mux/select/schedule logic remains part of the implemented circuit.

Additional stopped-switching armed-profile test:
- Added `hb_ip/rtl/hb_armed_profile_majority1ch_lane.v`.
- Added `hb_ip/sim/tb_hb_armed_profile_majority1ch_lane.v`.
- Added `hb_ip/scripts/run_hb_armed_profile_majority1ch_lane_sim.ps1`.
- Added `hb_ip/scripts/run_gowin_hb_armed_profile_majority1ch_pr_lv9.ps1`.
- Added `hb_ip/scripts/run_gowin_hb_armed_profile_majority1ch_pr_lv4.ps1`.

Armed-profile semantics:
- `cfg_rate_we` is expected only while stopped.
- A config write clears all live filter and packer state.
- Capture then starts with the selected profile stable.
- The lane still supports all product dividers in one bitstream.

Functional simulation:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_armed_profile_majority1ch_lane_sim.ps1`
- Result: PASS for all supported dividers.

LV9 PnR result:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_armed_profile_majority1ch_pr_lv9.ps1 -ClkMHz 125 -RouteMaxfan 9 -MaxLicenseRetries 12`
- Device: GW1N-LV9LQ144C6/I5.
- Result: bitstream completed, but timing failed.
- Constraint: 125.000MHz.
- Actual Fmax after schedule-mask rewrite: 96.077MHz.
- Setup/hold violated endpoints: 31/0.
- TNS: -23.551ns.
- Resources: Logic 592/8640, 496 LUT + 96 ALU, Register 339/6843, CLS 380/4320, BSRAM 0.
- A previous armed-profile attempt using phase-hit comparisons reached only 85.982MHz; changing high-rate scheduling to arm-time-loaded shift masks improved the high-rate selector, but did not close timing.

Updated conclusion:
- Stopped-only switching is the correct product semantic, and it should be documented as such.
- However, a single-lane, single-bitstream "all product profiles selectable at arm time" implementation is still not 125MHz-clean in the tested RTL shape.
- The timing-clean result remains the fixed single-DIV lane: every supported divider closes 125MHz on LV4 when the divider is build-time specialized.
- The next viable product-level test should not be "one lane contains all rates". It should test either:
  - a capture configuration that synthesizes/elaborates only the selected DIV per channel, or
  - a small number of instantiated profile classes with selection behind a registered/elastic stopped boundary, then measure 4ch/16ch resource cost.

## Four-channel shared-DIV majority group check

Built and tested the next proposed compromise: every 4 channels in one group share the same stopped-time divider configuration, while each channel still performs exact full-window majority filtering and byte packing independently.

Files added:
- `hb_ip/rtl/hb_group4_shared_div_majority_filter.v`
- `hb_ip/sim/tb_hb_group4_shared_div_majority_filter.v`
- `hb_ip/scripts/run_hb_group4_shared_div_majority_filter_sim.ps1`
- `hb_ip/scripts/run_gowin_hb_group4_shared_div_majority_pr_lv4.ps1`

Supported divider set:
- `DIV1/2/5/10/20/50/100/2000/5000/10000/20000/50000/100000`.
- Configuration is expected only while stopped; `cfg_rate_we` clears group phase and channel-local filter/packer state.
- Shared per 4ch group: divider kind, threshold, high-rate schedule masks, low-rate byte counter, DIV5 tail phase.
- Per channel: byte/tail filter state, majority accumulators, compare/output pipeline, and byte packer.

Implementation iterations:
- The first 4ch shared-DIV version functionally passed but reached only 66.554MHz on LV4 because byte popcount/prefix/remainder and packer control sat in long same-cycle paths.
- Splitting byte-prefix/remainder and registering packer input improved timing to 112.494MHz, but Gowin merged identical cross-channel control registers.
- Adding local `syn_keep` only on lane control/valid copies, using a mode-specialized packer, splitting input popcount into 4-bit halves, and replacing generic `p8-prefix` remainder subtraction with direct remaining-bit popcount produced a timing-clean implementation.
- A deeper `calc` stage was tried and rejected because it created one unrouted net on LV4 despite modest resource usage.
- Final PnR required Gowin `route_option=0`; route option 1 narrowly missed timing.

Functional simulation:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_group4_shared_div_majority_filter_sim.ps1`
- Result: PASS for all supported dividers.

Final LV4 PnR:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_group4_shared_div_majority_pr_lv4.ps1 -ClkMHz 125 -RouteMaxfan 4 -PlaceOption 0 -RouteOption 0 -MaxLicenseRetries 12`
- Device/package: `GW1N-4 / GW1N-LV4LQ144C6/I5`.
- Constraint: 125.000MHz.
- Actual Fmax: 126.673MHz.
- Setup/hold violated endpoints: 0/0.
- TNS setup/hold: 0.000ns / 0.000ns.
- Worst setup slack: +0.106ns.
- Resource: Logic 1340/4608, LUT/ALU 1080/260, Register 893/3756, CLS 916/2304, BSRAM 0.

Conclusion:
- The 4ch-same-DIV rule is enough to close 125MHz for an all-supported-rate, exact-majority group on LV4.
- It is not enough to make the full 16ch product front-end area-clean by simple replication. Four such groups would extrapolate to about 5360 logic and 3664 CLS before encoder, stage buffer, frame FIFO, CSI/output, trigger/control, and CDC.
- This result is therefore useful as a timing proof and as a reduced-channel/runtime-flexible mode candidate, not as the final 16ch architecture by itself.
- For the 16ch product path, the stronger direction remains: specialize/elaborate only the selected DIV per 4ch group when possible, or remove the per-channel byte packer from the hot collector path and hand a simpler registered bit/byte stream into the downstream block-ring/encoder boundary.

## Pre-divided fixed majority-8 low-rate filter check

Tested the proposed low-rate alternative: use clocking/IDES to sample at 8x the desired output sample rate, then run only a fixed majority-8 filter. This is intentionally not equivalent to 1GS/s capture followed by a long decimation window. It is a true lower-sample-rate mode that discards sub-sample detail before the FPGA filter.

Important clocking interpretation:
- With the existing Gowin `IDES8` style, `FCLK=500MHz` and `PCLK=125MHz` produce 8 DDR samples per `PCLK`, i.e. 1GS/s.
- Therefore for target output sample rate `T`, the IDES side needs sample rate `8*T`, typically `FCLK=4*T` and `PCLK=T` in the same DDR/IDES8 scheme.
- The RTL tested here starts after that boundary: it assumes each channel already provides one 8-bit sample byte per `PCLK`.

Files added:
- `hb_ip/rtl/hb_group4_prediv8_majority_filter.v`
- `hb_ip/sim/tb_hb_group4_prediv8_majority_filter.v`
- `hb_ip/scripts/run_hb_group4_prediv8_majority_filter_sim.ps1`
- `hb_ip/scripts/run_gowin_hb_group4_prediv8_majority_pr_lv4.ps1`
- `hb_ip/scripts/run_gowin_hb_16ch_prediv8_majority_pr_lv4.ps1`

RTL shape:
- Per lane, register the incoming 8-bit sample byte locally.
- Compute 5-of-8 majority, tie-low.
- Register the majority result.
- Pack 8 output majority bits into one output byte.
- No runtime divider, no threshold register, no long counter, no high-rate schedule masks.

Functional simulation:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_group4_prediv8_majority_filter_sim.ps1`
- Result: PASS, 512 output bytes checked against a software majority-8 reference model for all 4 channels.

4ch LV4 PnR:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_group4_prediv8_majority_pr_lv4.ps1 -ClkMHz 125 -RouteMaxfan 9 -PlaceOption 0 -RouteOption 0 -MaxLicenseRetries 12`
- Device/package: `GW1N-4 / GW1N-LV4LQ144C6/I5`.
- Constraint: 125.000MHz.
- Actual Fmax: 130.953MHz.
- Setup/hold violated endpoints: 0/0.
- Worst setup slack: +0.364ns.
- Resource: Logic 166/4608, LUT/ALU 130/36, Register 277/3756, CLS 195/2304, BSRAM 0.

16ch LV4 PnR:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_16ch_prediv8_majority_pr_lv4.ps1 -ClkMHz 125 -RouteMaxfan 9 -PlaceOption 0 -RouteOption 0 -MaxLicenseRetries 12`
- Device/package: `GW1N-4 / GW1N-LV4LQ144C6/I5`.
- Constraint: 125.000MHz.
- Actual Fmax: 129.511MHz.
- Setup/hold violated endpoints: 0/0.
- Worst setup slack: +0.279ns.
- Resource: Logic 448/4608, LUT/ALU 352/96, Register 694/3756, CLS 554/2304, BSRAM 0.

Conclusion:
- The fixed majority-8 low-rate filter is area-viable and timing-clean for 16 channels at 125MHz on LV4.
- Compared with the 4ch shared-DIV all-rate filter, this is much smaller because it removes all long-window and runtime-profile logic.
- This makes the pre-divided mode a strong candidate for `100M/50M/20M/10M` and kHz-class modes if the product specification accepts true lower-rate sampling semantics.
- It does not solve clock generation by itself. A real integration still needs to validate the number of simultaneous `FCLK/PCLK` domains, `CLKDIV` usage, PLL availability, and CDC into the encoder/block-ring domain.
- If all 16 channels use the same low-rate setting, the clocking problem is straightforward. If every 4ch group can use a different low-rate setting at the same time, the next test must instantiate the real Gowin clocking/IDES boundary for multiple groups and add registered CDC or async block-ring boundaries before the encoder.

## Real PLL/CLKDIV/IDES prediv8 frontend probe

- Time: 2026-07-06 14:51:21
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Purpose:
- Add the real Gowin front-end boundary to the passing fixed majority-8 low-rate filter.
- Validate the highest-rate common-domain case: `50MHz osc -> rPLL 500MHz -> CLKDIV/4 125MHz pclk -> 16x IDES8 -> 16ch majority-8 filter`.
- Stop before the encoder/FIFO so this test isolates the clocking/IDES/filter cost.

Files added:
- `hb_ip/rtl/hb_prediv8_ides16_frontend_probe.v`
- `hb_ip/scripts/run_gowin_hb_prediv8_ides16_frontend_pr_lv4.ps1`

RTL shape:
- Top module: `hb_prediv8_ides16_frontend_pr_top`.
- Inputs: `osc_50m`, `reset_n`, `la_din_p[15:0]`, `la_ref_n[15:0]`.
- Clocking:
  - `gowin_rpll_50m_to_500m` generates `ides_fclk`.
  - `gowin_clkdiv4_local` generates `ides_pclk`.
- Capture:
  - Instantiates the existing one-bit `Gowin_DDR` IDES8 wrapper 16 times.
  - Packs each channel's IDES8 output byte into `hb_16ch_prediv8_majority_filter`.
- Output:
  - A small pclk-domain digest/status path keeps the IDES/filter datapath live for PnR.

PnR command:
- `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_prediv8_ides16_frontend_pr_lv4.ps1 -PclkMHz 125 -RouteMaxfan 9 -PlaceOption 0 -RouteOption 0 -MaxLicenseRetries 12`

Final Gowin PnR result:
- Device/package: `GW1N-4B / GW1N-LV4LQ144C6/I5`; report shows `GW1N-4`, device version `B`.
- Bitstream generated.
- I/O bank rule checked in PnR:
  - `reset_n` and `status[7:0]` are in bank0 with `LVCMOS18`.
  - `osc_50m` and all LA P/N placeholder pins are in bank1/2/3 with `LVCMOS33`.
- Timing constraints:
  - `osc_50m`: 50.000MHz.
  - `ides_fclk`: 500.000MHz.
  - `ides_pclk`: 125.000MHz.
- Setup/hold violated endpoints: 0/0.
- `ides_pclk` Actual Fmax: 135.459MHz.
- Worst setup slack: +0.618ns.
- Worst hold slack: +0.708ns.
- Worst setup path remains the majority filter path from `sample_byte` to registered `maj_bit`.

Resource:
- Logic: 320/4608, 7%.
- LUT/ALU: 224 LUT + 96 ALU.
- Register: 453/3756, 13%.
- CLS: 417/2304, 19%.
- BSRAM: 0/10.
- I/O Port: 42/120, 35%.
- IOLOGIC: 32/100, with 16 IDES8.
- Clock resources: 1/6 CLKDIV, 1/2 rPLL, 1 PRIMARY clock.

Important caveats:
- This validates one shared `FCLK/PCLK` domain for all 16 channels. It does not yet validate multiple simultaneous 4ch rate groups with separate clock domains.
- The CST now follows the board-level bank voltage rule, but the LA pins are still modeled as single-ended `LVCMOS33` placeholders. This is not yet a true TLVDS input electrical validation.
- The fabric-only 16ch prediv8 result is not directly comparable because that synthetic PR top used a 128-bit LFSR input generator; this real probe replaces that stimulus with actual IDES/PLL/CLKDIV and a smaller digest path.

Conclusion:
- The real 16ch front-end boundary plus fixed majority-8 filter is timing-clean and resource-small enough on LV4 for the common-rate mode.
- For the reduced-rate product modes, this supports the architecture where the FPGA samples at `8x` the desired logical output rate and filters each IDES byte with a fixed 5-of-8 majority.
- The remaining product risk is no longer this filter block; it is the system integration choice:
  - whether all 16 channels share one low-rate clock domain,
  - whether 4ch groups need independent simultaneous clock domains,
  - how the pclk-domain filtered output crosses into the block-ring/encoder/stage-buffer path,
  - and the final IO bank/TLVDS electrical constraints.

## Real PLL/4xCLKDIV/4x4ch IDES prediv8 frontend probe

- Time: 2026-07-06 14:57:14
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Reason for this follow-up:
- The previous real-front-end probe used all 16 IDES lanes, but it used one shared `CLKDIV/PCLK` domain.
- This test explicitly fills four 4-channel groups at once:
  - one shared 500MHz `ides_fclk`,
  - four separate `CLKDIV/4` pclk domains,
  - four 4ch IDES/filter groups,
  - all 16 LA inputs present.

Files updated/added:
- Added `hb_prediv8_ides4_frontend_group` and `hb_prediv8_ides4x4_frontend_pr_top` in `hb_ip/rtl/hb_prediv8_ides16_frontend_probe.v`.
- Added `hb_ip/scripts/run_gowin_hb_prediv8_ides4x4_frontend_pr_lv4.ps1`.

RTL shape:
- `50MHz osc -> rPLL 500MHz`.
- `ides_fclk` feeds four `gowin_clkdiv4_local` instances:
  - `ides_pclk0`
  - `ides_pclk1`
  - `ides_pclk2`
  - `ides_pclk3`
- Each group contains:
  - 4 one-bit `Gowin_DDR` IDES8 instances,
  - one `hb_group4_prediv8_majority_filter`,
  - a small local pclk-domain digest/status register.
- The four groups do not combine data into one fabric clock domain in this probe, so this validates front-end fit/timing, not encoder CDC.

PnR command:
- `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_prediv8_ides4x4_frontend_pr_lv4.ps1 -PclkMHz 125 -RouteMaxfan 9 -PlaceOption 0 -RouteOption 0 -MaxLicenseRetries 12`

Final Gowin PnR result:
- Device/package: `GW1N-4B / GW1N-LV4LQ144C6/I5`; report shows `GW1N-4`, device version `B`.
- Bitstream generated.
- Setup/hold violated endpoints: 0/0.
- PCLK Fmax results:
  - `ides_pclk0`: 147.965MHz.
  - `ides_pclk1`: 148.957MHz.
  - `ides_pclk2`: 147.529MHz.
  - `ides_pclk3`: 145.152MHz.
- Worst setup slack: +1.111ns.
- Worst hold slack: +0.545ns.

Resource:
- Logic: 506/4608, 11%.
- LUT/ALU: 362 LUT + 144 ALU.
- Register: 636/3756, 17%.
- CLS: 528/2304, 23%.
- BSRAM: 0/10.
- I/O Port: 42/120, 35%.
- IOLOGIC: 32/100, with 16 IDES8.
- Clock resources:
  - PRIMARY: 4/8.
  - CLKDIV: 4/6.
  - rPLL: 1/2.

I/O bank rule:
- `reset_n` and `status[7:0]` are in bank0 with `LVCMOS18`.
- `osc_50m` and all LA P/N placeholder pins are in bank1/2/3 with `LVCMOS33`.
- This is still a single-ended `LVCMOS33` placeholder for LA pins, not true TLVDS electrical validation.

Conclusion:
- Four filled 4ch prediv8 front-end groups fit and close timing on LV4 with clear margin.
- Clock resource pressure is now visible: this consumes 4 of 6 CLKDIV and 4 of 8 PRIMARY clock resources. That is acceptable for this front-end shape, but leaves limited clock-resource headroom for other high-speed domains.
- Compared with the one-CLKDIV 16ch probe, logic/register usage increases from 320/453 to 506/636 because control/digest and pclk domains are replicated per group. The important resources, 16 IDES8 and 1 rPLL, stay the same; CLKDIV increases from 1 to 4.
- The next unresolved item is the boundary after these four pclk domains: either keep one common rate/domain when feeding the encoder, or add explicit per-group CDC/block-ring ingress before the shared encoder/stage-buffer path.

## 4x4ch prediv8 CDC block-ring to shared encoder probe

- Time: 2026-07-06 15:19:20
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Purpose:
- Verify the architecture proposed for four independent 4ch low-rate front-end groups:
  - each group has its own `PCLK` domain,
  - each group writes filtered CM4 words into an independent 32-bit SDPB BSRAM block ring,
  - a shared encoder clock domain reads committed blocks through explicit descriptor/release CDC.
- This answers the boundary question after the previous 4xCLKDIV frontend test: the per-group block ring can be the CDC/elastic buffer before the shared encoder.
- This is still a maximum-throughput CDC/readout probe, not the final RLE/RAW mixed encoder and not the final stage-buffer/frame-FIFO path.

Files added/updated:
- Added `hb_ip/rtl/hb_prediv8_4x4_cdc_ring_probe.v`.
- Added `hb_ip/sim/tb_hb_prediv8_4x4_cdc_ring_probe.v`.
- Added `hb_ip/scripts/run_hb_prediv8_4x4_cdc_ring_probe_sim.ps1`.
- Added `hb_ip/scripts/run_gowin_hb_prediv8_4x4_cdc_ring_pr_lv4.ps1`.
- Updated `hb_ip/rtl/hb_group4_prediv8_majority_filter.v` to add one popcount pipeline stage in each majority-8 lane. This adds one fixed latency cycle but removes the remaining `sample_byte -> popcount -> compare` timing bottleneck.

RTL shape:
- Clocking:
  - `50MHz osc -> rPLL 500MHz ides_fclk`.
  - Five `CLKDIV/4` instances:
    - `ides_pclk0..3` for four 4ch capture groups.
    - `enc_clk` for the shared read/encoder domain.
- Per 4ch group:
  - 4 one-bit `Gowin_DDR` IDES8 lanes.
  - One pipelined `hb_group4_prediv8_majority_filter`.
  - One `la_board_sdp36_dc` SDPB BSRAM used as a 512x36 block ring.
  - Logical ring layout in this probe: 4 slots x 32 words, 32-bit payload plus 4 metadata bits.
  - One async commit/descriptor FIFO from `ides_pclkN` to `enc_clk`.
  - One async release FIFO from `enc_clk` back to `ides_pclkN`.
- Shared encoder-domain probe:
  - Round-robin checks registered per-group ready flags.
  - Reads one committed 32-word block from one group at a time.
  - Computes a digest and returns the slot through the release FIFO.
  - Uses a fixed 32-word block read path; the descriptor length field is not on the hot read-address path.
- Timing-oriented details:
  - BSRAM writes are scheduled one cycle before `wr_en/addr/data` are driven.
  - Release tokens update the free-slot bitmap before a later allocation; a just-released slot is not reused combinationally in the same cycle.
  - Encoder ready/full checks are registered as bitmaps before the round-robin FSM consumes them.
  - `la_ref_n` placeholder inputs are sampled into metadata so the P/N placeholder pins are preserved in PnR.

Functional simulation:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_prediv8_4x4_cdc_ring_probe_sim.ps1`
- Result: `PASS tb_hb_prediv8_4x4_cdc_ring_probe completed=464 blocks=117/117/117/117 status=14`.
- No writer overflow was observed in any of the four groups.

LV4 LQ144 PnR:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_prediv8_4x4_cdc_ring_pr_lv4.ps1 -PclkMHz 125 -EncMHz 125 -RouteMaxfan 9 -PlaceOption 0 -RouteOption 0 -MaxLicenseRetries 12`
- Device/package: `GW1N-4B / GW1N-LV4LQ144C6/I5`; report shows `GW1N-4`, device version `B`.
- Bitstream generated.
- Setup/hold violated endpoints: 0/0.
- Actual Fmax:
  - `enc_clk`: 131.996MHz.
  - `ides_pclk0`: 154.783MHz.
  - `ides_pclk1`: 151.592MHz.
  - `ides_pclk2`: 138.536MHz.
  - `ides_pclk3`: 142.362MHz.
- Worst setup slack: +0.424ns.
- Worst hold slack: +0.533ns.

Resource:
- Logic: 1102/4608, 24%.
- LUT/ALU: 974 LUT + 128 ALU.
- Register: 1720/3756, 46%.
- Logic FF: 1712/3456, 50%.
- CLS: 1300/2304, 57%.
- SSRAM/RAM16: 0.
- BSRAM: 4/10, all `SDPX9B`; one block-ring BSRAM per 4ch group.
- I/O Port: 42/120.
- I/O Buf: 42, including all 16 `la_din_p` and all 16 `la_ref_n` placeholders.
- IOLOGIC: 32/100 with 16 IDES8.
- Clock resources: PRIMARY 5/8, CLKDIV 5/6, rPLL 1/2.
- Bank rule in this probe:
  - bank0 uses `LVCMOS18` for reset/status.
  - LA placeholder pins remain `LVCMOS33` in banks 1/2/3.

Conclusion:
- The per-group block-ring architecture is valid as the CDC boundary for four simultaneous 4ch prediv8 groups on GW1N-LV4LQ144 at 125MHz.
- The collector output should be cached into the group-local block ring before the shared encoder when the four groups may have independent `PCLK` domains. This avoids per-sample CDC and keeps the shared encoder from needing large live statistics/state registers for waiting channels.
- The small commit/release FIFOs are sufficient for this probe and did not infer SSRAM; if the final design needs deeper descriptor queues, they should be deliberately implemented as RAM16 or BSRAM-backed queues instead of accidental FF queues.
- The BSRAM budget is compatible with the current direction: four group RAW block rings consume 4/10 BSRAM. A separate RLE/RAW stage buffer and a frame/output FIFO still need their own budget and timing validation.
- The main remaining product risks are no longer the frontend CDC boundary, but:
  - the real per-group RLE/RAW mixed encoder datapath,
  - ping-pong or multi-block stage-buffer commit semantics because frame length is known only at encode completion,
  - the downstream frame FIFO/CSI output boundary,
  - and clock-resource pressure, because this probe already consumes 5/6 CLKDIV resources.

## 16ch stats-driven RAW/RLE block encoder to stage-buffer probe

- Time: 2026-07-06 16:11:22
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Purpose:
- Test the next shared-encoder stage after the four per-group RAW block rings.
- Use SM-stage statistics only to decide the whole block mode:
  - RAW: copy raw block bytes from the group block rings.
  - RLE: emit one full-block token per channel.
- Do not implement block-internal RAW/RLE mixing in this probe.

Important size clarification:
- The raw block-ring contract is unchanged:
  - one BSRAM per 4ch group,
  - 2048B per group,
  - 512B per channel,
  - 4 slots per channel,
  - 128B per channel per slot.
- Encoder `RAW_WORDS_PER_CH=32` means `32 x 32-bit words = 128B` for one channel.
- Therefore a full 16ch RAW payload is `16 x 32 = 512` 32-bit words, or `2048B`. This is not 512 bytes.
- Fixed RAW order is `ch0 word0..31`, then `ch1 word0..31`, through `ch15 word0..31`.
- RLE mode emits 16 tokens, one token per channel, where each token describes that channel's 128B slot.
- Stage-buffer page/frame is a commit unit and is not the same as the raw-ring block slot. A 16ch RAW payload is 2048B before headers, so it necessarily spans several logical stage pages when the 2048B stage BSRAM is split into 4 pages.

Files added/updated:
- Added `hb_ip/rtl/hb_stat16_stage_encoder.v`.
- Added `hb_ip/sim/tb_hb_stat16_stage_encoder.v`.
- Added `hb_ip/scripts/run_hb_stat16_stage_encoder_sim.ps1`.
- Added `hb_ip/scripts/run_gowin_hb_stat16_stage_encoder_pr_lv4.ps1`.
- Updated `src/rtl/hb_mix32_stage_sdpb_pages.v` so drain tag/data are registered and aligned with the synchronous stage BSRAM read.

RTL shape:
- `hb_sm16_block_stats_decider` consumes SM16 bits and decides `block_rle`.
- `hb_stat16_stage_encoder` time-multiplexes 16 channels:
  - RLE mode writes 16 payload tokens.
  - RAW mode reads 32 32-bit words per channel from the selected raw-ring slot.
  - Channel headers were removed because the whole block mode and fixed channel order make per-channel framing redundant for this probe.
- `hb_stat16_stage_encoder_pr_top` instantiates:
  - rPLL 50MHz -> 500MHz and CLKDIV/4 -> 125MHz encoder clock,
  - four 512x36 raw-ring BSRAMs,
  - one 512x36 stage-buffer BSRAM split into logical pages,
  - the stats decider and shared encoder.

Functional simulation:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_stat16_stage_encoder_sim.ps1`
- Result: PASS.
- RLE case: `frames=1 raw=0 rle=16 drained=20 writes=20`.
- RAW case: `frames=6 raw=512 rle=0 drained=536 writes=536`.
- The RAW case now checks payload content, not only tag counts.

LV4 PnR:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_stat16_stage_encoder_pr_lv4.ps1 -ClkMHz 125 -RouteMaxfan 9 -PlaceOption 0 -RouteOption 0 -MaxLicenseRetries 12`
- Device/package: `GW1N-4B / GW1N-LV4LQ144C6/I5`.
- Bitstream generated, but timing did not close at 125MHz.
- Latest run: Actual Fmax 106.697MHz, setup/hold violated endpoints 147/0, TNS -75.203ns.
- Best observed during the cleanup iterations was about 112MHz, still below 125MHz.

Resource in latest run:
- Logic: 870/4608, 19%.
- Register: 755/3756, 21%.
- CLS: 638/2304, 28%.
- BSRAM: 5/10, all `SDPX9B`.
- Clock resources: PRIMARY 1/8, CLKDIV 1/6, rPLL 1/2.

Timing observations:
- Registering raw-ring BSRAM read data removed the original direct `raw_ring DO -> stage_buffer DI` critical path.
- Registering the stage write interface removed the direct `encoder state/data mux -> stage BSRAM DI` path.
- The remaining worst paths are now ordinary encoder/stage control paths, including page/frame counters, stage drain page state, and write-pipe data/control generation.

Conclusion:
- The 5-BSRAM shape is area-compatible with LV4: four raw rings plus one stage buffer use half the BSRAM budget.
- Functionally, the simplified block-level encoder matches the clarified contract: one 128B slot per channel, fixed 16ch RAW order, or one RLE token per channel.
- This exact debug/probe top is not 125MHz timing-clean on LV4. The next timing-clean direction should reduce or decouple stage drain/status/control logic from the encoder hot clock, or validate the encoder without the synthetic selftest/drain digest path before deciding the final frame-FIFO boundary.

## Minimal BSRAM-to-BSRAM copy probe

- Time: 2026-07-06 16:27:10
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Purpose:
- Answer whether the encoder timing miss is caused by the basic operation "read one BSRAM word and write another BSRAM word".
- Build a minimal copy datapath:
  - source 512x36 SDPX9B,
  - registered returned data,
  - destination 512x36 SDPX9B,
  - 512 continuous 32/36-bit word transfers.
- Strip away stats decision, 16ch mux, stage page commit, stage drain, digest, and frame-FIFO logic.

Files added/updated:
- Added `hb_ip/rtl/hb_bsram_copy_probe.v`.
- Added `hb_ip/sim/tb_hb_bsram_copy_probe.v`.
- Added `hb_ip/scripts/run_hb_bsram_copy_probe_sim.ps1`.
- Added `hb_ip/scripts/run_gowin_hb_bsram_copy_probe_pr_lv4.ps1`.

Important implementation detail:
- The timing-clean version uses SDPX9B `READ_MODE=1`, so the BSRAM read output is registered inside/at the RAM boundary.
- The copy engine accounts for the 2-cycle read latency with a small valid pipeline.
- Steady-state throughput remains one word per clock after pipeline fill.
- `READ_MODE=0` variants repeatedly triggered Gowin `PR0004: There are total 0 unrouted nets` before timing report generation, even at 100MHz. That failure is treated as a tool/netlist-shape issue, not a datapath timing result.

Functional simulation:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_bsram_copy_probe_sim.ps1`
- Result: `PASS tb_hb_bsram_copy_probe words=512 issued=512 captured=512 written=512`.
- The test fills source RAM, runs the copy, then reads back and checks all 512 destination words.

LV4 direct-clock PnR:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_bsram_copy_probe_pr_lv4.ps1 -ClkMHz 125 -DirectClock -RouteMaxfan 9 -PlaceOption 0 -RouteOption 0 -MaxLicenseRetries 12`
- Device/package: `GW1N-4B / GW1N-LV4LQ144C6/I5`; report shows `GW1N-4`, device version `B`.
- SDC constraint: one 8.000ns `clk_125m` base clock on the direct clock input. This run intentionally bypasses PLL/CLKDIV to isolate the copy datapath.
- Bitstream generated.
- Setup/hold violated endpoints: 0/0.
- Actual Fmax: 165.526MHz.
- TNS setup/hold: 0.000ns / 0.000ns.
- Worst setup path in this minimized run is control/address logic, e.g. `copy_engine/busy` to `copy_engine/issued` or source RAM address, not raw BSRAM DO directly feeding another BSRAM DI.

Resource:
- Logic: 125/4608, 3%.
- LUT/ALU: 107 LUT + 18 ALU.
- Register: 189/3756, 6%.
- Logic FF: 181/3456, 6%.
- CLS: 128/2304, 6%.
- BSRAM: 2/10, both `SDPX9B`.
- I/O Port: 11/120.

PLL/CLKDIV note:
- The equivalent small top using `50MHz osc -> rPLL 500MHz -> CLKDIV/4 -> 125MHz` still exits after routing with `PR0004: There are total 0 unrouted nets`, both with and without SDC.
- Since the direct-clock copy probe completes timing and an existing SDPX9B read probe also completes PnR in this environment, the remaining PLL/CLKDIV small-top issue should be treated as a Gowin flow/netlist-shape problem for this synthetic probe, not evidence that the copy datapath cannot meet 125MHz.

Conclusion:
- A pure BSRAM-to-BSRAM registered copy is not the reason the 16ch stats-driven stage encoder missed 125MHz.
- The exact encoder probe fails because the surrounding control is still too heavy in one clock domain: stats/mode decision fanout, 16ch/channel-word scheduling, page allocation/commit, stage drain/status, and synthetic digest/readback logic.
- The next encoder timing probe should keep SDPX9B `READ_MODE=1` on raw-ring and stage-buffer reads, keep a one-word-per-clock registered write pipe, and remove or decouple debug drain/status from the hot encoder clock before judging the final frame-FIFO boundary.

## Lean and fast 16ch stage encoder follow-up

- Time: 2026-07-06 16:38:43
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Purpose:
- Continue after the pure BSRAM copy probe passed 125MHz.
- Determine whether the miss comes from:
  - stage drain/status/debug logic,
  - raw-ring group muxing,
  - or the central 16ch encoder/page-control FSM itself.

Files added/updated:
- Updated `hb_ip/rtl/hb_stat16_stage_encoder.v`:
  - added `hb_stat_sdp36_rm` with configurable SDPX9B `READ_MODE`,
  - added `hb_stat16_lean_stage_buffer`,
  - added `hb_stat16_stage_encoder_lean_pr_top`,
  - added `SRC_READ_DELAY` parameter to the original encoder,
  - added experimental `hb_stat16_stage_encoder_fast` and `hb_stat16_stage_encoder_fast_pr_top`.
- Added `hb_ip/scripts/run_gowin_hb_stat16_stage_encoder_lean_pr_lv4.ps1`.
- Added `hb_ip/scripts/run_gowin_hb_stat16_stage_encoder_fast_pr_lv4.ps1`.

Baseline check:
- Existing functional simulation still passes after these additions:
  - `PASS block_rle block_rle=1 frames=1 raw=0 rle=16 drained=20 writes=20 wait=0`
  - `PASS block_raw block_rle=0 frames=6 raw=512 rle=0 drained=536 writes=536 wait=0`
  - `PASS tb_hb_stat16_stage_encoder`

Lean write-side probe:
- Shape:
  - four raw-ring SDPX9B blocks with `READ_MODE=1`,
  - one stage SDPX9B block with `READ_MODE=1`,
  - no stats decider,
  - no real stage drain/page busy feedback,
  - original 16ch encoder core retained.
- First lean result before adding the extra raw-ring mux pipeline:
  - Bitstream generated.
  - Actual Fmax: 109.345MHz.
  - Setup/hold violated endpoints: 28/0.
  - TNS: -10.421ns.
  - Resource: Logic 572, Register 456, CLS 420, BSRAM 5.
  - Worst paths were raw-ring group selection into `src_rd_data_q`; this is the 4-to-1, 32-bit mux from four group BSRAM outputs into the shared encoder.
- Adding a two-stage raw-ring mux and extending `SRC_READ_DELAY` to 3 did not help the old core:
  - Actual Fmax fell to 97.701MHz.
  - Setup/hold violated endpoints: 120/0.
  - The bottleneck shifted into the original encoder's debug/page/count control cones.

Fast payload-only probe:
- Shape:
  - same 5-BSRAM physical shape,
  - no header patching,
  - no wide debug counters,
  - page commit delayed into a separate state,
  - RAW/RLE payload writes only.
- Dynamic RAW/RLE fast-core result observed before forcing RAW-only:
  - Actual Fmax about 107.790MHz after delayed commit.
  - Setup/hold violated endpoints: 34/0.
  - Resource: Logic 521, Register 478, CLS 329, BSRAM 5.
  - Worst paths remained central FSM/page-index control, not BSRAM data copy.
- Current RAW-only fast report:
  - Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_stat16_stage_encoder_fast_pr_lv4.ps1 -ClkMHz 125 -RouteMaxfan 9 -PlaceOption 0 -RouteOption 0 -MaxLicenseRetries 12`
  - Bitstream generated.
  - Actual Fmax: 101.447MHz.
  - Setup/hold violated endpoints: 35/0.
  - TNS: -32.842ns.
  - Resource: Logic 517/4608, Register 478/3756, CLS 324/2304, BSRAM 5/10.
  - Worst paths are still state/page-index/stage-write-index control, for example `encoder/state_2` to `page_index` or `stage_wr_index`.

Interpretation:
- The pure copy datapath can run well above 125MHz when it is actually just BSRAM read-register-write.
- Removing drain/debug/status from the stage buffer is not enough.
- The central 16ch time-multiplexed encoder is now the problem: even after reducing the core, the shared FSM has to drive:
  - 4-group raw-ring selection,
  - channel/word counters,
  - page index and page commit,
  - stage write address/tag/data,
  - and final frame/page decisions.
- On GW1N-LV4, this central 16ch/page-control cone is not close enough to 125MHz. It also burns half the BSRAM budget before adding the final frame FIFO.

Design direction:
- Do not treat the final encoder as one central 16ch FSM that owns raw-ring selection and stage page control.
- The next viable architecture should push encoding down to the existing 4ch group boundary:
  - each 4ch group reads only its own raw-ring BSRAM,
  - each group emits a small encoded group chunk descriptor,
  - the shared stage/frame writer arbitrates already-registered group outputs rather than muxing raw BSRAM outputs directly,
  - final 16ch frame assembly happens from 4 group chunks.
- This matches the proven frontend partitioning and removes the worst 4-way raw-ring data mux plus much of the 16ch page FSM fanout.

## Two 8ch encoder probe

- Time: 2026-07-06 16:56:44
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Purpose:
- Test the proposal "use two encoders, each handling two 4ch raw rings / 8 channels".
- Keep the hot write side realistic enough to include:
  - four raw-ring SDPX9B blocks,
  - two parallel encoder FSMs,
  - two independent stage-buffer SDPX9B blocks.
- Avoid a shared stage write port in this probe. If two encoders share one SDP stage-buffer write port, they cannot both write in the same cycle; arbitration would largely give back the throughput gain and add a new timing cone.

Files added/updated:
- Updated `hb_ip/rtl/hb_stat16_stage_encoder.v`:
  - parameterized `hb_stat16_stage_encoder_fast` with `CHANNELS`,
  - added `hb_stat8x2_stage_encoder_fast_pr_top`.
- Added `hb_ip/scripts/run_gowin_hb_stat8x2_stage_encoder_fast_pr_lv4.ps1`.

Functional regression:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_stat16_stage_encoder_sim.ps1`
- Result:
  - `PASS block_rle block_rle=1 frames=1 raw=0 rle=16 drained=20 writes=20 wait=0`
  - `PASS block_raw block_rle=0 frames=6 raw=512 rle=0 drained=536 writes=536 wait=0`
  - `PASS tb_hb_stat16_stage_encoder`

2x8ch PnR shape:
- `50MHz osc -> rPLL 500MHz -> CLKDIV/4 -> clk_125m`.
- Encoder 0 reads raw rings 0/1 and writes stage buffer 0.
- Encoder 1 reads raw rings 2/3 and writes stage buffer 1.
- Each encoder is instantiated as `CHANNELS=8`, `RAW_WORDS_PER_CH=32`, `SRC_READ_DELAY=3`.
- This probe is RAW-only (`block_rle=0`) to stress maximum payload copy/write bandwidth.
- Physical memory use is 6 BSRAM total:
  - 4 raw rings,
  - 2 stage buffers.

Initial 125MHz PnR result:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_stat8x2_stage_encoder_fast_pr_lv4.ps1 -ClkMHz 125 -RouteMaxfan 9 -PlaceOption 0 -RouteOption 0 -MaxLicenseRetries 12`
- Bitstream generated.
- Actual Fmax: 105.895MHz.
- Setup/hold violated endpoints: 70/0.
- TNS setup/hold: -42.110ns / 0.000ns.
- Resource:
  - Logic: 838/4608, 19%.
  - LUT/ALU: 804 LUT + 34 ALU.
  - Register: 749/3756, 20%.
  - CLS: 511/2304, 23%.
  - BSRAM: 6/10, all `SDPX9B`.
  - CLKDIV: 1/6.
  - rPLL: 1/2.

PnR option sweep:
- Best observed option set: `PlaceOption=1`, `RouteOption=1`, `RouteMaxfan=6`.
- Best observed Fmax: 113.774MHz.
- Best observed TNS: -13.046ns, 43 setup endpoints.
- Best observed resource:
  - Logic: 838/4608, 19%.
  - Register: 749/3756, 20%.
  - CLS: 517/2304, 23%.
  - BSRAM: 6/10, 60%.
- Other observed Fmax values:
  - `Place=0 Route=1 Maxfan=9`: 106.572MHz.
  - `Place=1 Route=0 Maxfan=9`: 108.428MHz.
  - `Place=1 Route=1 Maxfan=9`: 112.723MHz.
  - `Place=2 Route=0 Maxfan=9`: 108.428MHz.
  - `Place=0 Route=0 Maxfan=6`: 108.515MHz.

Worst-path observations from the best run:
- The 4-to-1 raw-ring mux is no longer the dominant issue.
- Top setup paths are local to each encoder, for example:
  - `encoder/state_2` to `stat_values_shift`,
  - `encoder/state_2` to `page_index`,
  - `encoder/raw_write_idx` or `ch_idx` to page/commit control.
- Even in RAW-only synthesis, the generic fast encoder still carries enough RAW/RLE state and page-control machinery that `state[2]` remains a high-fanout control source.

Interpretation:
- Two 8ch encoders improve timing compared with the current single 16ch RAW-only fast result (about 101.447MHz -> 113.774MHz best observed), but the improvement is not enough for a 125MHz target.
- The resource cost is material:
  - BSRAM rises from 5 to 6 before adding the final frame FIFO,
  - logic/register usage rises to about 19%/20% of LV4.
- The design is now about 0.8ns short on the best run. This is close enough that a dedicated fixed-length engine may close, but the current generic RAW/RLE FSM should not be used as the final hot path.
- Important correction after design review:
  - This 2x8ch probe uses one `block_rle` mode bit for all channels in the encoder instance.
  - The intended model is different: each channel has its own 128-byte block decision.
  - For one channel block, RAW means 32 payload words and RLE means one token.
  - Therefore an 8ch encoder frame is not globally RAW or globally RLE. It is a channel-by-channel sequence whose payload length is the sum of eight independent channel block decisions.
  - The all-RAW and all-RLE lengths are only extremes: 8ch all-RAW is 256 words; 8ch all-RLE is 8 tokens.

Recommended next step:
- Keep the two-encoder or group-local idea only if each encoder/group has an independent stage buffer or a fully registered downstream arbitration boundary.
- Replace the generic fast encoder hot path with a per-channel segment engine:
  - latch the 8 channel decisions at encoder start, for example `rle_mask[7:0]` plus per-channel RLE values,
  - process channels in fixed order,
  - at each channel boundary select a fixed segment type,
  - RAW segment emits exactly 32 words from that channel's raw-ring slot,
  - RLE segment emits exactly one token,
  - stage-buffer writes are continuous and page commit is handled by a simple write pointer/page-space counter.
- This should remove the current global-mode assumption and reduce the state/page/stat-shift critical paths while preserving the intended per-channel block RAW-vs-RLE decision model.

## Per-channel rle_mask 8ch encoder probe

- Time: 2026-07-06 17:19:33
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Purpose:
- Implement the corrected model:
  - one channel owns one 128-byte block,
  - each channel block independently selects RAW or RLE,
  - the encoder processes channels in fixed order,
  - the 8ch payload length is variable: `raw_count * 32 + rle_count * 1` words.
- Isolate one 8ch encoder before duplicating it into a 2x8ch design.

Files added/updated:
- Updated `hb_ip/rtl/hb_stat16_stage_encoder.v`:
  - added `hb_stat8_mask_stage_encoder`,
  - added `hb_stat8_mask_stage_encoder_pr_top`.
- Added `hb_ip/sim/tb_hb_stat8_mask_stage_encoder.v`.
- Added `hb_ip/scripts/run_hb_stat8_mask_stage_encoder_sim.ps1`.
- Added `hb_ip/scripts/run_gowin_hb_stat8_mask_stage_encoder_pr_lv4.ps1`.

Architecture:
- One 8ch encoder reads two raw-ring SDPX9B blocks:
  - raw ring 0: channels 0..3,
  - raw ring 1: channels 4..7.
- One stage-buffer SDPX9B receives encoded payload words.
- At encoder start, `rle_mask[7:0]` and `rle_values[63:0]` are latched through the control path.
- At each channel boundary:
  - `rle_mask[ch] = 1`: emit exactly one RLE token.
  - `rle_mask[ch] = 0`: emit exactly 32 RAW words from that channel.
- RAW/RLE selection is not made per word; it is made only at channel block boundary.
- Stage commit uses a page write pointer. The optimized version lets `page_index` increment to the actual commit size, then the commit state outputs `stage_commit_words = page_index`; this removes the prior hot-path `page_index + 1 -> commit_words_q` adder.

Functional simulation:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_stat8_mask_stage_encoder_sim.ps1`
- Test mask: `8'b1010_0101`.
- This gives 4 RLE channels and 4 RAW channels:
  - expected payload words: `4 * 1 + 4 * 32 = 132`.
  - expected commits: first page 128 words, final page 4 words.
- The test also covers RAW crossing a stage page boundary and continuing the same channel after commit.
- Result: `PASS tb_hb_stat8_mask_stage_encoder writes=132 commits=2 payload=132`.

Regression:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_stat16_stage_encoder_sim.ps1`
- Result:
  - `PASS block_rle block_rle=1 frames=1 raw=0 rle=16 drained=20 writes=20 wait=0`
  - `PASS block_raw block_rle=0 frames=6 raw=512 rle=0 drained=536 writes=536 wait=0`
  - `PASS tb_hb_stat16_stage_encoder`

LV4 PnR:
- Initial pre-config-latch command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_stat8_mask_stage_encoder_pr_lv4.ps1 -ClkMHz 125 -RouteMaxfan 9 -PlaceOption 1 -RouteOption 0 -MaxLicenseRetries 12`
- Clocking: `50MHz osc -> rPLL 500MHz -> CLKDIV/4 -> clk_125m`.
- Initial pre-config-latch result:
  - Bitstream generated.
  - Actual Fmax: 128.557MHz.
  - Setup/hold violated endpoints: 0/0.
  - TNS setup/hold: 0.000ns / 0.000ns.
  - Resource: Logic 362, Register 288, CLS 221, BSRAM 3.
- Follow-up implementation correction:
  - Added true start-time latching of `rle_mask` and `rle_values`.
  - Added `CHANNEL_BASE` so the second 8ch encoder can emit global RLE channel numbers 8..15 while still using local raw-ring addresses.
- Current start-latched single-8ch top option sweep no longer closes by itself:
  - best observed Fmax: 120.550MHz with `PlaceOption=1`, `RouteOption=1`, `RouteMaxfan=6`.
  - best observed TNS: -1.078ns, 8 setup endpoints.
  - current resource: Logic 362/4608, Register 291/3756, CLS 225/2304, BSRAM 3/10.

Timing notes:
- Before the commit-size optimization, the same probe reached 124.466MHz with only three setup endpoints failing by about 0.034ns.
- After removing the hot-path `page_index + 1 -> commit_words_q` adder, the pre-config-latch top had positive slack.
- After adding true config latching, the single top becomes placement-sensitive again; the top path is FSM/counter/channel-boundary control, not BSRAM data movement.

Interpretation:
- The corrected per-channel segment model is still the right functional model, but the current start-latched single-top result shows there is not much natural slack.
- This is materially better than the prior generic/global-mode encoders:
  - single 16ch RAW-only fast probe: about 101.447MHz, 5 BSRAM,
  - two global-mode 8ch encoders: best observed 113.774MHz, 6 BSRAM,
  - corrected pre-config-latch single per-channel 8ch encoder: 128.557MHz, 3 BSRAM,
  - current start-latched single per-channel 8ch top: best observed 120.550MHz, 3 BSRAM.
- The next relevant test is to instantiate two of these corrected 8ch encoders with independent stage buffers:
  - expected memory shape: 4 raw-ring BSRAM + 2 stage-buffer BSRAM = 6 BSRAM,
  - expected logic/register roughly near double this single 8ch probe plus shared top glue,
  - actual timing must be measured because placement pressure will increase.

## 2x8ch per-channel rle_mask encoder probe

- Time: 2026-07-06 17:23:26
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Purpose:
- Test the intended 16ch encoder partition:
  - encoder 0 handles channels 0..7 from raw rings 0/1,
  - encoder 1 handles channels 8..15 from raw rings 2/3,
  - each encoder uses per-channel `rle_mask`,
  - each encoder has its own stage-buffer BSRAM.
- Avoid shared stage-write arbitration in this probe; sharing one SDP write port would serialize the two encoders.

Files added/updated:
- Updated `hb_ip/rtl/hb_stat16_stage_encoder.v`:
  - added `CHANNEL_BASE` to `hb_stat8_mask_stage_encoder`,
  - added true start-time config latching for `rle_mask` and `rle_values`,
  - added `hb_stat8x2_mask_stage_encoder_pr_top`.
- Added `hb_ip/scripts/run_gowin_hb_stat8x2_mask_stage_encoder_pr_lv4.ps1`.

Functional checks:
- `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_stat8_mask_stage_encoder_sim.ps1`
  - `PASS tb_hb_stat8_mask_stage_encoder writes=132 commits=2 payload=132`
- `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_stat16_stage_encoder_sim.ps1`
  - `PASS tb_hb_stat16_stage_encoder`

2x8ch PnR shape:
- `50MHz osc -> rPLL 500MHz -> CLKDIV/4 -> clk_125m`.
- Four raw-ring SDPX9B blocks.
- Two independent per-channel segment encoders.
- Two independent stage-buffer SDPX9B blocks.
- Physical memory use: 6 BSRAM total.

Initial 2x8ch run:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_stat8x2_mask_stage_encoder_pr_lv4.ps1 -ClkMHz 125 -RouteMaxfan 9 -PlaceOption 1 -RouteOption 0 -MaxLicenseRetries 12`
- Bitstream generated.
- Actual Fmax: 120.125MHz.
- Setup/hold violated endpoints: 11/0.
- TNS setup/hold: -2.318ns / 0.000ns.
- Resource: Logic 696, Register 545, CLS 419, BSRAM 6.

PnR option sweep:
- Passing options observed:
  - `PlaceOption=1`, `RouteOption=1`, `RouteMaxfan=6`: Actual Fmax 125.068MHz, setup/hold endpoints 0/0.
  - `PlaceOption=2`, `RouteOption=1`, `RouteMaxfan=6`: Actual Fmax 125.068MHz, setup/hold endpoints 0/0.
- Near-pass:
  - `PlaceOption=1`, `RouteOption=1`, `RouteMaxfan=9`: Actual Fmax 124.917MHz, TNS -0.005ns, 1 setup endpoint.
- Other observed values:
  - `Place=0 Route=0 Maxfan=9`: 116.941MHz, TNS -5.263ns.
  - `Place=0 Route=1 Maxfan=9`: 115.385MHz, TNS -6.084ns.
  - `Place=2 Route=0 Maxfan=9`: 120.125MHz, TNS -2.318ns.
  - `Place=0 Route=0 Maxfan=6`: 110.762MHz, TNS -10.673ns.

Best passing resource:
- Logic: 696/4608, 16%.
- LUT/ALU: 678 LUT + 18 ALU.
- Register: 545/3756, 15%.
- Logic FF: 537/3456, 16%.
- CLS: 419/2304, 19%.
- BSRAM: 6/10, all `SDPX9B`.
- CLKDIV: 1/6.
- rPLL: 1/2.

Timing interpretation:
- The corrected 2x8ch per-channel architecture can close at 125MHz on GW1N-LV4, but margin is very thin: worst setup slack in the passing report is only about 0.004ns.
- Worst paths remain local to an encoder, mainly channel-boundary and raw-segment counter enables such as `ch_idx -> raw_word_idx/chunk_issue_left`.
- BSRAM data movement is not the bottleneck.
- This validates the encoder partition direction, but the final design must keep the next boundary registered. Adding a shared writer, frame FIFO arbitration, or debug drain directly onto the hot encoder controls is likely to break the small timing margin.

Next target:
- Attach the stage-to-frame FIFO boundary as a registered, decoupled consumer of committed stage pages.
- Keep each 8ch encoder's stage buffer independent unless a later arbiter is proven timing-clean.
- Treat 6 BSRAM as already committed for raw rings plus encoder stage buffers; the remaining 4 BSRAM are the budget for final FIFO and any unavoidable CDC/packet buffering.

## 2x8ch encoder margin follow-up

- Time: 2026-07-06 17:55:21
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Reason:
- The previous passing result had only about 0.004ns worst setup slack, which is not enough for a product implementation.
- Tested two quick margin-improvement ideas:
  - add a segment-setup/page-space variant in the encoder core,
  - replace the synthetic stage readback/digest with a write-only stage stub.

Result 1: segment-setup/page-space variant:
- Functional simulation still passed:
  - `PASS tb_hb_stat8_mask_stage_encoder writes=132 commits=2 payload=132`
  - `PASS tb_hb_stat16_stage_encoder`
- PnR with the previously passing option set (`PlaceOption=1`, `RouteOption=1`, `RouteMaxfan=6`) got worse:
  - Actual Fmax: 117.546MHz.
  - Setup/hold violated endpoints: 11/0.
  - TNS setup/hold: -2.956ns / 0.000ns.
  - Resource: Logic 736, Register 583, CLS 450, BSRAM 6.
- Interpretation:
  - The added `page_space`/setup registers did not break the `page_index -> chunk counter` path as intended.
  - Gowin still optimized the control into a deeper page/chunk cone, increasing logic level to 6.
  - This variant was reverted from the source.

Result 2: write-only stage stub:
- Invalid as a timing/resource probe.
- Synthesis swept the stage BSRAMs and then the raw-ring BSRAMs because no output depended on stored RAM contents.
- Observed warnings included `stage_ram` and `raw_ring0..3` being swept.
- The resulting report had no BSRAM usage and must not be used.
- This variant was reverted from the 2x top. The unused experimental module was removed.

Current valid state after cleanup:
- Functional simulation:
  - `PASS tb_hb_stat8_mask_stage_encoder writes=132 commits=2 payload=132`
  - `PASS tb_hb_stat16_stage_encoder`
- Valid 2x8ch PnR baseline remains:
  - Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_stat8x2_mask_stage_encoder_pr_lv4.ps1 -ClkMHz 125 -RouteMaxfan 6 -PlaceOption 1 -RouteOption 1 -MaxLicenseRetries 12`
  - Actual Fmax: 125.068MHz.
  - Setup/hold endpoints: 0/0.
  - Resource: Logic 696, Register 545, CLS 419, BSRAM 6.

Updated conclusion:
- The product problem is not solved by removing the synthetic stage consumer; the stage must have a real registered read/consume path so the BSRAMs remain part of the design.
- The next useful optimization should be stage-focused but valid:
  - replace the digest stage with a committed-page reader that reads only after `stage_commit_en`,
  - register the committed page/word count into a small descriptor,
  - stream one page word per clock to a dummy frame-FIFO input register,
  - avoid any backpressure into the encoder hot path for this timing probe.
- This should test the real stage-to-frame boundary without creating a false write-only design.

## 2x8ch direct independent frame-FIFO probe

- Time: 2026-07-06 18:20:01
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Reason:
- User allowed each encoder to own an independent frame FIFO.
- This removes the stage-buffer-to-frame-FIFO copy from the hot path and avoids a shared FIFO write arbiter.
- FIFO full handling must not leave a partial frame in the FIFO.

Corrected frame granularity:
- Terminology: `u32 word` means one 32-bit word. Avoid bare `word` in new notes because Windows Calculator uses `word` for 16-bit values.
- The raw block size was not changed: one channel raw block remains 128B = 32 u32 words.
- The first direct-FIFO threshold idea of reserving 257 u32 words was an 8ch combined-frame assumption: 1 header + 8 x 32 raw u32 words.
- That is not the intended minimum encoding unit.
- The corrected probe emits one frame per channel block:
  - RAW channel frame: 1 header + 32 raw u32 words = 33 u32 words.
  - RLE channel frame: 1 header + 1 RLE token = 2 u32 words.
  - An 8ch encoder start can therefore commit up to 8 independent frames.
- The frame FIFO `almost_full` reserve is now 33 u32 words, matching the largest single channel-block frame.

Overflow behavior:
- The encoder checks `fifo_almost_full` only before starting each channel frame.
- If the flag is clear, the whole channel frame is written without checking `full` in the hot data path.
- If the flag is set:
  - no raw-ring read is issued,
  - no partial normal frame is written,
  - `capture_stop_req` and `overflow_error` are latched,
  - the encoder waits for `fifo_empty`,
  - it then writes a normal-header-format error frame.
- Error frame format reuses the normal header with `frame_type = FRAME_ERROR`; the one payload u32 word records the needed frame u32 count and flags.

Files added/updated:
- Updated `hb_ip/rtl/hb_stat16_stage_encoder.v`:
  - added `hb_stat8_mask_frame_encoder`,
  - added `hb_frame_fifo_probe`,
  - added `hb_stat8x2_mask_frame_fifo_pr_top`.
- Added `hb_ip/sim/tb_hb_stat8_mask_frame_encoder.v`.
- Added `hb_ip/scripts/run_hb_stat8_mask_frame_encoder_sim.ps1`.
- Added `hb_ip/scripts/run_gowin_hb_stat8x2_mask_frame_fifo_pr_lv4.ps1`.

Functional checks:
- `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_stat8_mask_frame_encoder_sim.ps1`
  - `PASS tb_hb_stat8_mask_frame_encoder normal_writes=140 error_writes=2`
- `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_stat8_mask_stage_encoder_sim.ps1`
  - `PASS tb_hb_stat8_mask_stage_encoder writes=132 commits=2 payload=132`

2x8ch PnR shape:
- `50MHz osc -> rPLL 500MHz -> CLKDIV/4 -> clk_125m`.
- Four raw-ring SDPX9B blocks.
- Two independent 8ch per-channel frame encoders.
- Two independent frame-FIFO SDPX9B blocks.
- Physical memory use: 6 BSRAM total.

Important implementation note:
- The FIFO probe initially generated `empty/full/almost_full` from same-cycle occupancy, which created an artificial path from `fifo_wr_en` into FIFO flag registers and dropped Fmax to about 106MHz.
- The probe now models registered FIFO flags. This matches the intended product boundary better and removes the fake same-cycle flag path.

PnR option sweep after the per-channel correction:
- `PlaceOption=1`, `RouteOption=1`, `RouteMaxfan=4`: 115.522MHz, TNS -1.328ns, 12 setup endpoints.
- `PlaceOption=1`, `RouteOption=1`, `RouteMaxfan=8`: 120.574MHz, TNS -2.860ns, 13 setup endpoints.
- `PlaceOption=1`, `RouteOption=1`, `RouteMaxfan=9`: 123.998MHz, TNS -0.711ns, 11 setup endpoints.
- `PlaceOption=0`, `RouteOption=1`, `RouteMaxfan=6`: 125.633MHz, TNS 0.000ns, 0 setup endpoints.
- `PlaceOption=1`, `RouteOption=0`, `RouteMaxfan=6`: 115.026MHz, TNS -5.614ns, 22 setup endpoints.
- `PlaceOption=0`, `RouteOption=0`, `RouteMaxfan=6`: 120.240MHz, TNS -1.401ns, 8 setup endpoints.

Best passing result:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_stat8x2_mask_frame_fifo_pr_lv4.ps1 -ClkMHz 125 -RouteMaxfan 6 -PlaceOption 0 -RouteOption 1 -MaxLicenseRetries 12`
- Actual Fmax: 125.633MHz.
- Setup/hold endpoints: 0/0.
- Worst setup slack: +0.040ns.
- Resource:
  - Logic: 700/4608, 16%.
  - LUT/ALU: 621 LUT + 79 ALU.
  - Register: 548/3756, 15%.
  - CLS: 415/2304, 19%.
  - BSRAM: 6/10, all `SDPX9B`.

Interpretation:
- The independent-frame-FIFO direction is structurally cleaner than stage-buffer plus later copy if the encoder writes per-channel frames.
- The 33-u32-word `almost_full` reserve is the correct probe assumption for a one-channel-block frame.
- Timing still has very little product margin. The passing report's worst slack is only +0.040ns, and the remaining critical paths are encoder-local channel/raw-counter enable paths.
- This is good enough to validate the architecture boundary, but not enough to freeze the RTL as product quality.
- Next optimization should target the encoder channel-boundary control:
  - precompute/latch `rle_selected` and `current_frame_rle` one cycle earlier,
  - avoid using `rle_mask_q[ch_idx]` directly on raw-counter enables,
  - split channel setup and raw-counter load into a short registered stage if one extra cycle per channel is acceptable.

## 2x8ch direct frame-FIFO channel-prep split

- Time: 2026-07-06 18:31:15
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Reason:
- The direct frame-FIFO probe passed 125MHz, but only with +0.040ns worst setup slack.
- The remaining timing pressure was local to the per-channel encoder, especially channel-boundary state and RAW counter enable paths.

RTL change:
- Added a separate `S_CH_PREP` state in `hb_stat8_mask_frame_encoder`.
- `S_CH_PREP` now:
  - latches the current channel's RAW/RLE mode into `current_frame_rle`,
  - latches the current channel's u32 payload count and u32 frame count,
  - preloads RAW counters unconditionally.
- `S_CH_START` now only checks the registered FIFO `almost_full` flag and the registered u32 frame count.
- This removes direct `rle_mask_q[ch_idx]` dependence from RAW counter load/enable paths.

Functional checks:
- `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_stat8_mask_frame_encoder_sim.ps1`
  - `PASS tb_hb_stat8_mask_frame_encoder normal_writes=140 error_writes=2`
- `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_stat8_mask_stage_encoder_sim.ps1`
  - `PASS tb_hb_stat8_mask_stage_encoder writes=132 commits=2 payload=132`
- `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_stat16_stage_encoder_sim.ps1`
  - `PASS tb_hb_stat16_stage_encoder`

PnR sweep after channel-prep split:
- `PlaceOption=0`, `RouteOption=1`, `RouteMaxfan=4`: 125.497MHz, TNS 0.000ns, 0 setup endpoints.
- `PlaceOption=0`, `RouteOption=1`, `RouteMaxfan=6`: 123.011MHz, TNS -0.129ns, 1 setup endpoint.
- `PlaceOption=0`, `RouteOption=1`, `RouteMaxfan=8`: 128.678MHz, TNS 0.000ns, 0 setup endpoints.
- `PlaceOption=1`, `RouteOption=1`, `RouteMaxfan=4`: 132.480MHz, TNS 0.000ns, 0 setup endpoints.
- `PlaceOption=1`, `RouteOption=1`, `RouteMaxfan=6`: 129.960MHz, TNS 0.000ns, 0 setup endpoints.
- `PlaceOption=1`, `RouteOption=1`, `RouteMaxfan=9`: 132.112MHz, TNS 0.000ns, 0 setup endpoints.

Final kept PnR result:
- Script default changed to `PlaceOption=1`, `RouteOption=1`, `RouteMaxfan=4`.
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_stat8x2_mask_frame_fifo_pr_lv4.ps1 -ClkMHz 125 -RouteMaxfan 4 -PlaceOption 1 -RouteOption 1 -MaxLicenseRetries 12`
- Actual Fmax: 132.480MHz.
- Setup/hold endpoints: 0/0.
- Worst setup slack: +0.452ns.
- Resource:
  - Logic: 704/4608, 16%.
  - LUT/ALU: 625 LUT + 79 ALU.
  - Register: 548/3756, 15%.
  - CLS: 439/2304, 20%.
  - BSRAM: 6/10, all `SDPX9B`.

Interpretation:
- The extra channel-prep cycle materially improves LV4 timing margin for the independent frame-FIFO architecture.
- It costs 4 additional logic cells and 24 additional CLS versus the prior direct-FIFO result, with no additional BSRAM.
- The direct-FIFO 2x8ch probe is now a stronger candidate than the independent stage-buffer copy path:
  - stage-buffer baseline: 125.068MHz, worst setup slack about +0.004ns, 6 BSRAM.
  - direct frame-FIFO baseline before split: 125.633MHz, worst setup slack +0.040ns, 6 BSRAM.
  - direct frame-FIFO after split: 132.480MHz, worst setup slack +0.452ns, 6 BSRAM.

## LV4 4group DCS clock probe validation

- Time: 2026-07-07
- Target: `GW1N-LV4LQ144C6/I5`, device `GW1N-4B`.
- Goal: test whether four 4-channel capture groups can independently select the raw sampling clock family through Gowin clock resources, so SPI rate settings can be applied per group while capture is stopped.

Rate/clock interpretation used for this validation:
- User-visible rate means final effective sample rate after filtering.
- For Gowin IDES8 DDR, raw input sample rate is `2 * FCLK`, and `PCLK = FCLK / 4`.
- Required high/mid profiles:
  - `500MS/s`: raw `1GS/s`, `FCLK=500MHz`, `PCLK=125MHz`, filter `N=2`.
  - `200MS/s`: raw `800MS/s`, `FCLK=400MHz`, `PCLK=100MHz`, filter `N=4`.
  - `100MS/s`: raw `800MS/s`, `FCLK=400MHz`, `PCLK=100MHz`, filter `N=8`.
  - `50MS/s`: raw `400MS/s`, `FCLK=200MHz`, `PCLK=50MHz`, filter `N=8`.
  - `20MS/s`: raw `160MS/s`, `FCLK=80MHz`, `PCLK=20MHz`, filter `N=8`.
  - `10MS/s`: raw `80MS/s`, `FCLK=40MHz`, `PCLK=10MHz`, filter `N=8`.

Probe RTL and scripts:
- `hb_ip/rtl/hb_pllo_4group_dcs_clock_probe.v`
  - Includes a proposed `PLLO` four-group top, a 2xrPLL four-group fallback top, and a 2xrPLL one-group control top.
- `hb_ip/sim/tb_hb_pllo_4group_dcs_clock_probe.v`
- `hb_ip/sim/tb_hb_rpll2_4group_dcs_clock_probe.v`
- `hb_ip/scripts/run_hb_pllo_4group_dcs_clock_probe_sim.ps1`
- `hb_ip/scripts/run_hb_rpll2_4group_dcs_clock_probe_sim.ps1`
- `hb_ip/scripts/run_gowin_hb_pllo_4group_dcs_clock_probe_pr_lv4.ps1`
- `hb_ip/scripts/run_gowin_hb_rpll2_4group_dcs_clock_probe_pr_lv4.ps1`
- `hb_ip/scripts/run_gowin_hb_rpll2_1group_dcs_clock_probe_pr_lv4.ps1`

Functional simulation:
- PLLO model-level simulation passed: `PASS tb_hb_pllo_4group_dcs_clock_probe changes=465 status=27`.
- rPLL2 four-group model-level simulation passed: `PASS tb_hb_rpll2_4group_dcs_clock_probe changes=533 status=27`.

Gowin implementation results:
- `2x PLLO -> 4x DCS -> 4x DHCEN -> 4x CLKDIV/4 -> 16x IDES8` is not legal on this target.
  - Synthesis fails with `ERROR (EX0312) : There is no PLLO resource in current device`.
  - Conclusion: do not base the LV4 design on PLLO A/B/C/D style multi-output assumptions. This package/device has usable rPLL resources, not PLLO resources.
- `2x rPLL -> 4x DCS -> 4x DHCEN -> 4x CLKDIV/4 -> 16x IDES8`, with product-style fixed LA pins, is not placeable.
  - Placement fails with IDES `FCLK` conflicts between groups and `CT1094` pin-placement failures on several LA inputs.
  - This is a clock-region/pin-placement conflict, not downstream encoder pressure.
- The same 2xrPLL four-group DCS design with LA pins left unconstrained passes placement but fails routing.
  - Routing fails with `ERROR (PR0004) : There are total 465 unrouted nets`.
  - Resource snapshot before failure: Logic `123/4608`, Register `59/3756`, IOLOGIC `32/100` with 16 IDES8, CLKDIV `4/6`, DCS `4/4`, DHCEN `4/12`, rPLL `2/2`.
  - This consumes all DCS and both rPLL resources before any real raw ring, encoder, SPI, or output logic is added.
- The 2xrPLL one-group DCS control probe does complete bitstream generation.
  - Resource: Logic `57/4608`, Register `30/3756`, IOLOGIC `8/100` with 4 IDES8, CLKDIV `1/6`, DCS `1/4`, DHCEN `1/12`, rPLL `2/2`.
  - Timing is not a signoff result because the DCS/CLKDIV generated-clock model is incomplete and a control path into `DHCEN.CE` is reported as a setup violation. The useful result is physical legality: one 4-channel DCS-selected group can be placed and routed.

Conclusion:
- DCS is physically usable for a small focused case, but the four independent 4-channel DCS-selected FCLK/PCLK groups are not product-viable on `GW1N-LV4LQ144C6/I5`.
- The current LV4 architecture should reject "four groups may choose arbitrary raw clock families at the same time" as a product requirement.
- A product-feasible LV4 direction is to use one shared raw sampling clock family for all 16 channels during a capture run, then support per-group or per-channel filter/decimation choices under that shared clock, with the existing per-group raw block ring acting as the CDC/elastic boundary before shared encoders.
- If exact simultaneous per-group raw clock-family mixing is mandatory, the options are to move to a larger Gowin device/package with more suitable clock/IOLOGIC resources, add an external programmable clock/muxing solution, or split capture groups across devices.

## LV4 2DCS split clock probe and rate table

- Time: 2026-07-07
- Target: `GW1N-LV4LQ144C6/I5`, device `GW1N-4B`.
- Goal: record the current user-visible sample-rate table and validate the smaller two-clock split idea after the four independent DCS groups proved non-viable.

Architecture rule captured here:
- User-visible sample rate is the filtered output rate.
- IDES8 DDR raw sample rate is `2 * FCLK`.
- `PCLK = FCLK / 4`.
- Two DCS outputs are used:
  - `DCS0 -> CH0~3`.
  - `DCS1 -> CH4~15`.
- Each DCS selects one of the two active PLL-family FCLKs in the current stopped-capture PLL profile.
- Switching PLL profile or DCS selection is only allowed while capture is stopped; after switching, IDES reset/calibration and raw-ring clearing are required.
- `filter_N` means raw samples per output sample.
- Fast special paths stay for `filter_N = 1/2/4`.
- General byte filter supports `filter_N = 8 * K`; it accumulates high-bit count per IDES8 byte and compares once per `K` bytes.

PLL families:
- `R1000`: raw `1000MS/s`, `FCLK=500MHz`, `PCLK=125MHz`.
- `R800`: raw `800MS/s`, `FCLK=400MHz`, `PCLK=100MHz`.
- `R640`: raw `640MS/s`, `FCLK=320MHz`, `PCLK=80MHz`.

Stopped-capture PLL profiles:
- `P_FAST_STD`: `R1000 + R800`.
- `P_FAST_LOW`: `R1000 + R640`.
- `P_STD_LOW`: `R800 + R640`.

Rate table to keep:

| Target rate | PLL family | Raw rate | FCLK | PCLK | `filter_N` | Filter path |
| --- | --- | --- | --- | --- | --- | --- |
| 1G | R1000 | 1000MS/s | 500MHz | 125MHz | 1 | fast bypass |
| 500M | R1000 | 1000MS/s | 500MHz | 125MHz | 2 | fast fixed |
| 400M | R800 | 800MS/s | 400MHz | 100MHz | 2 | fast fixed |
| 250M | R1000 | 1000MS/s | 500MHz | 125MHz | 4 | fast fixed |
| 200M | R800 | 800MS/s | 400MHz | 100MHz | 4 | fast fixed |
| 160M | R640 | 640MS/s | 320MHz | 80MHz | 4 | fast fixed |
| 125M | R1000 | 1000MS/s | 500MHz | 125MHz | 8 | byte filter |
| 100M | R800 | 800MS/s | 400MHz | 100MHz | 8 | byte filter |
| 80M | R640 | 640MS/s | 320MHz | 80MHz | 8 | byte filter |
| 50M | R800 | 800MS/s | 400MHz | 100MHz | 16 | byte filter |
| 40M | R640 | 640MS/s | 320MHz | 80MHz | 16 | byte filter |
| 25M | R800 | 800MS/s | 400MHz | 100MHz | 32 | byte filter |
| 20M | R640 | 640MS/s | 320MHz | 80MHz | 32 | byte filter |
| 12.5M | R800 | 800MS/s | 400MHz | 100MHz | 64 | byte filter |
| 10M | R640 | 640MS/s | 320MHz | 80MHz | 64 | byte filter |
| 5M | R640 | 640MS/s | 320MHz | 80MHz | 128 | byte filter |
| 2.5M | R640 | 640MS/s | 320MHz | 80MHz | 256 | byte filter |
| 2M | R640 | 640MS/s | 320MHz | 80MHz | 320 | byte filter |
| 1M | R640 | 640MS/s | 320MHz | 80MHz | 640 | byte filter |
| 500K | R640 | 640MS/s | 320MHz | 80MHz | 1280 | byte filter |
| 200K | R640 | 640MS/s | 320MHz | 80MHz | 3200 | byte filter |
| 100K | R640 | 640MS/s | 320MHz | 80MHz | 6400 | byte filter |
| 50K | R640 | 640MS/s | 320MHz | 80MHz | 12800 | byte filter |
| 20K | R640 | 640MS/s | 320MHz | 80MHz | 32000 | byte filter |
| 10K | R640 | 640MS/s | 320MHz | 80MHz | 64000 | byte filter |

Probe RTL and scripts:
- Updated `hb_ip/rtl/hb_pllo_4group_dcs_clock_probe.v`:
  - added `hb_rpll_50m_to_320m`,
  - added `hb_dcs_ides_digest_cluster`,
  - added `hb_rpll2_2dcs_split_clock_probe_top`.
- Added `hb_ip/sim/tb_hb_rpll2_2dcs_split_clock_probe.v`.
- Added `hb_ip/scripts/run_hb_rpll2_2dcs_split_clock_probe_sim.ps1`.
- Added `hb_ip/scripts/run_gowin_hb_rpll2_2dcs_split_clock_probe_pr_lv4.ps1`.

Functional simulation:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_rpll2_2dcs_split_clock_probe_sim.ps1`
- Result: `PASS tb_hb_rpll2_2dcs_split_clock_probe changes=679 status=8f`.

PnR validation:
- Old fixed product-style LA pinout failed placement.
  - Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_rpll2_2dcs_split_clock_probe_pr_lv4.ps1 -PclkMHz 125 -RouteMaxfan 9 -PlaceOption 0 -RouteOption 0 -MaxLicenseRetries 12`
  - Error type: `PR2045` FCLK conflict between the 12ch cluster and 4ch cluster, plus `CT1094` placement failures on `la_din_p[4]`, `la_din_p[5]`, and `la_din_p[6]`.
  - Conclusion: the existing old LA pinout cannot be used for this two-clock split architecture.
- Unconstrained LA pins passed bitstream generation.
  - Command used `-UnconstrainedLaPins`.
  - Conclusion: the `R1000/R640 + 2DCS + 4ch/12ch split` shape is physically routable on LV4 if the LA input pins are placed in compatible FCLK/HCLK regions.
- Split-compatible fixed pins passed bitstream generation.
  - Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_rpll2_2dcs_split_clock_probe_pr_lv4.ps1 -PclkMHz 125 -RouteMaxfan 9 -PlaceOption 0 -RouteOption 0 -MaxLicenseRetries 12 -SplitCompatiblePins`
  - Resource: Logic `105/4608`, Register `41/3756`, CLS `62/2304`, IOLOGIC `32/100` with 16 IDES8.
  - Clock resources: PRIMARY `3/8`, CLKDIV `2/6`, DCS `2/4`, DHCEN `2/12`, rPLL `2/2`, GCLK_PIN `1/6`.
  - `R640` PLL was accepted by the tool; timing clock summary reports `rpll_l CLKOUT=320MHz`, `CLKOUTD=40MHz`, and `CLKOUTD3=106.667MHz`.
  - PCLK datapath Fmax snapshot: CH0~3 PCLK path `152.999MHz`, CH4~15 PCLK path `139.801MHz`.
  - Timing is not signoff: the report still has stopped-state control paths from `osc_50m` into `DHCEN.CE`, DCS selection, digest, and IDES reset domains. Product RTL must add stopped-state synchronizers and timing exceptions/constraints for clock-switch controls.

Split-compatible LA pinout used by the passing run:

| Channel | Port | Pin | Bank |
| --- | --- | --- | --- |
| CH0 | `la_din_p[0]` | 27 | 3 |
| CH1 | `la_din_p[1]` | 29 | 3 |
| CH2 | `la_din_p[2]` | 80 | 1 |
| CH3 | `la_din_p[3]` | 82 | 1 |
| CH4 | `la_din_p[4]` | 62 | 2 |
| CH5 | `la_din_p[5]` | 66 | 2 |
| CH6 | `la_din_p[6]` | 64 | 2 |
| CH7 | `la_din_p[7]` | 78 | 2 |
| CH8 | `la_din_p[8]` | 75 | 2 |
| CH9 | `la_din_p[9]` | 68 | 2 |
| CH10 | `la_din_p[10]` | 70 | 2 |
| CH11 | `la_din_p[11]` | 60 | 2 |
| CH12 | `la_din_p[12]` | 52 | 2 |
| CH13 | `la_din_p[13]` | 48 | 2 |
| CH14 | `la_din_p[14]` | 46 | 2 |
| CH15 | `la_din_p[15]` | 50 | 2 |

Current conclusion:
- The two-DCS split is a plausible LV4 direction only if the board pinout follows compatible FCLK/HCLK regions.
- With the old fixed LA pinout, the design fails before encoder/raw-ring logic is even considered.
- The passing split-compatible run uses both LV4 rPLLs and half of the DCS resources, so the remaining product design must be conservative with clock resources.
- The next validation step should add the real stopped-state control synchronizers/constraints, then run the other PLL profile pairs: `R1000/R800` and `R800/R640`.

## LV4 adjusted-pin 2DCS margin revalidation

- Time: 2026-07-07 12:03
- Reason: user requested the pin adjustment method and a revalidation with 30% Fmax margin.

Pin adjustment rule:
- Do not keep the old sequential LA pinout for the two-clock split architecture.
- Keep `CH0~3` in the HCLK/FCLK region that can be driven by `DCS0`.
- Keep `CH4~15` in the separate HCLK/FCLK region that can be driven by `DCS1`.
- The validated split-compatible mapping is:
  - `CH0 -> pin 27 bank3`
  - `CH1 -> pin 29 bank3`
  - `CH2 -> pin 80 bank1`
  - `CH3 -> pin 82 bank1`
  - `CH4 -> pin 62 bank2`
  - `CH5 -> pin 66 bank2`
  - `CH6 -> pin 64 bank2`
  - `CH7 -> pin 78 bank2`
  - `CH8 -> pin 75 bank2`
  - `CH9 -> pin 68 bank2`
  - `CH10 -> pin 70 bank2`
  - `CH11 -> pin 60 bank2`
  - `CH12 -> pin 52 bank2`
  - `CH13 -> pin 48 bank2`
  - `CH14 -> pin 46 bank2`
  - `CH15 -> pin 50 bank2`
- Bank rule remains: bank0 is 1.8V for reset/status/debug; LA pins are LVCMOS33 placeholders here.

Margin probe added:
- RTL:
  - added `hb_dcs_ides_margin_cluster`,
  - added `hb_rpll2_2dcs_split_margin_probe_top`.
- Simulation testbench now instantiates both the dynamic split probe and the static margin probe.
- PnR script now supports `-MarginProbe -FmaxMargin 1.30`; in margin mode the script parses the timing report and fails if the minimum PCLK Fmax is below `PCLK * margin`.
- The margin probe statically selects the `R1000` clock family on both DCS outputs. This is the worst PCLK case: `FCLK=500MHz`, `PCLK=125MHz`.
- The probe constrains PCLK at `125MHz * 1.30 = 162.5MHz`.

Checks:
- Simulation:
  - Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_rpll2_2dcs_split_clock_probe_sim.ps1`
  - Result: `PASS tb_hb_rpll2_2dcs_split_clock_probe changes=679 status=8f margin_changes=952 margin_status=c7`
- PnR:
  - Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_rpll2_2dcs_split_clock_probe_pr_lv4.ps1 -PclkMHz 125 -RouteMaxfan 9 -PlaceOption 0 -RouteOption 0 -MaxLicenseRetries 12 -SplitCompatiblePins -MarginProbe -FmaxMargin 1.30`
  - Bitstream generation completed.
  - Script margin check passed: required minimum PCLK Fmax `>=162.5MHz`.
  - Reported PCLK Fmax:
    - `pclk_4ch_margin`: constraint `162.496MHz`, actual Fmax `217.628MHz`.
    - `pclk_12ch_margin`: constraint `162.496MHz`, actual Fmax `233.863MHz`.
  - Setup/hold violated endpoints: `0/0`.

Resource result for the margin probe:
- Logic: `72/4608`.
- Register: `64/3756`.
- CLS: `48/2304`.
- IOLOGIC: `32/100` with 16 IDES8.
- Clock resources: GCLK_PIN `1/6`, CLKDIV `2/6`, DCS `2/4`, DHCEN `2/12`, rPLL `2/2`.

Interpretation:
- The adjusted pinout passes physical implementation and gives more than 30% margin for the light PCLK-domain clock/IDES digest path at the worst `PCLK=125MHz` case.
- This validates the pin-region plan for the two-DCS split frontend.
- It does not yet prove that the full byte filter, raw rings, frame FIFO, and encoder together have 30% product margin. Those blocks must be added back incrementally under the same split-compatible pinout and the same `>=162.5MHz` PCLK margin rule.

## LV4 TLVDS P/N 2DCS revalidation

- Time: 2026-07-07
- Reason: user clarified that `CH0~15` must use TLVDS-capable differential pin pairs, with the channel input on the P pin and the reference/threshold voltage on the matching N pin.

Clarifications:
- `DCS` is an internal Gowin clock-selection resource. It does not consume external package pins.
- `DCS` still consumes internal clock resources and is constrained by clock/HCLK/FCLK regions.
- External pins remain the oscillator/reference clock, LA P/N pairs, reset/status/SPI/control pins, and any product output pins.
- The earlier split-compatible P-only pinout result is now superseded for product pin planning. The validated result below uses both P and N pins as real top-level inputs.

RTL changes:
- Added `hb_tlvds_ides8_1bit`, which connects `TLVDS_IBUF -> IDES8`.
- Updated the 2DCS split dynamic probe and margin probe to expose `la_ref_n[15:0]`.
- Removed normal fabric use of the raw `la_din_p[]` and `la_ref_n[]` top-level ports. LA P/N ports now only feed `TLVDS_IBUF`, and downstream digest/status logic uses IDES output data.
- This fixed the Gowin implementation error `ERROR (CV0015) : Port 'la_din_p[15]' could not connect other instance except via a buf which should connect PAD`.

Validated TLVDS P/N split-compatible pinout:

| Channel | P port | P pin | P bank | N/reference port | N pin | N bank |
| --- | --- | --- | --- | --- | --- | --- |
| CH0 | `la_din_p[0]` | 27 | 3 | `la_ref_n[0]` | 28 | 3 |
| CH1 | `la_din_p[1]` | 29 | 3 | `la_ref_n[1]` | 30 | 3 |
| CH2 | `la_din_p[2]` | 80 | 1 | `la_ref_n[2]` | 79 | 1 |
| CH3 | `la_din_p[3]` | 82 | 1 | `la_ref_n[3]` | 81 | 1 |
| CH4 | `la_din_p[4]` | 58 | 2 | `la_ref_n[4]` | 59 | 2 |
| CH5 | `la_din_p[5]` | 62 | 2 | `la_ref_n[5]` | 63 | 2 |
| CH6 | `la_din_p[6]` | 64 | 2 | `la_ref_n[6]` | 65 | 2 |
| CH7 | `la_din_p[7]` | 66 | 2 | `la_ref_n[7]` | 67 | 2 |
| CH8 | `la_din_p[8]` | 70 | 2 | `la_ref_n[8]` | 71 | 2 |
| CH9 | `la_din_p[9]` | 75 | 2 | `la_ref_n[9]` | 72 | 2 |
| CH10 | `la_din_p[10]` | 78 | 2 | `la_ref_n[10]` | 76 | 2 |
| CH11 | `la_din_p[11]` | 38 | 2 | `la_ref_n[11]` | 39 | 2 |
| CH12 | `la_din_p[12]` | 42 | 2 | `la_ref_n[12]` | 43 | 2 |
| CH13 | `la_din_p[13]` | 48 | 2 | `la_ref_n[13]` | 49 | 2 |
| CH14 | `la_din_p[14]` | 50 | 2 | `la_ref_n[14]` | 51 | 2 |
| CH15 | `la_din_p[15]` | 52 | 2 | `la_ref_n[15]` | 54 | 2 |

Functional simulation:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_rpll2_2dcs_split_clock_probe_sim.ps1`
- Result: `PASS tb_hb_rpll2_2dcs_split_clock_probe changes=676 status=4f margin_changes=742 margin_status=77`.

TLVDS P/N margin PnR:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_rpll2_2dcs_split_clock_probe_pr_lv4.ps1 -PclkMHz 125 -RouteMaxfan 9 -PlaceOption 0 -RouteOption 0 -MaxLicenseRetries 12 -SplitCompatiblePins -MarginProbe -FmaxMargin 1.30`
- Result: bitstream generation completed.
- Margin rule: minimum PCLK Fmax must be `>= 125MHz * 1.30 = 162.5MHz`.
- Reported PCLK Fmax:
  - `pclk_4ch_margin`: constraint `162.496MHz`, actual Fmax `217.723MHz`.
  - `pclk_12ch_margin`: constraint `162.496MHz`, actual Fmax `221.680MHz`.
- Setup/hold violated endpoints on these PCLK domains: `0/0`.
- Resource snapshot:
  - Logic `66/4608`.
  - Register `64/3756`.
  - CLS `46/2304`.
  - IOLOGIC `32/100`, including 16 IDES8.
  - Clock resources: GCLK_PIN `2/6`, CLKDIV `2/6`, DCS `2/4`, DHCEN `2/12`, rPLL `2/2`.

TLVDS P/N dynamic PnR:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_rpll2_2dcs_split_clock_probe_pr_lv4.ps1 -PclkMHz 125 -RouteMaxfan 9 -PlaceOption 0 -RouteOption 0 -MaxLicenseRetries 12 -SplitCompatiblePins`
- Result: bitstream generation completed.
- Timing is still not product signoff in dynamic mode. The report has DCS/CLKDIV generated-clock warnings and stopped-control paths from `osc_50m` into pclk/reset/digest controls.
- Dynamic timing snapshot reports generated PCLK at `80MHz` and PCLK datapath Fmax of `139.179MHz` for the 4ch cluster and `142.857MHz` for the 12ch cluster. The margin probe above remains the relevant 125MHz PCLK margin check.

Electrical/pin-report observation:
- The PnR pin report recognizes the P/N pair relationship and reports the LA pins as differential `LVDS25`.
- Bank1 LA pairs are reported with Bank Vccio `3.3`; Bank2/Bank3 LA pairs are reported with Bank Vccio `2.5`.
- Local Gowin references support the intended 3.3V non-Bank0 input plan:
  - `DS100E_GW1N_series_FPGA_Products_Data_Sheet`, Table 2-2, lists `LVDS25` input as Differential `(TLVDS)` with Bank VCCIO `2.5/3.3`.
  - The installed Gowin `GW1N-4B/input.csv` iotable lists `LVDS25` as `True LVDS`, Differential, Banks `ALL`, Bank VCCIO `2.5/3.3`, with the note that differential voltage input bank VCCIO must be equal to or larger than the IO type voltage.
  - `SUG100_Gowin_Software_User_Guide` notes that, when no Bank VCCIO constraint is added, the ports report can show voltage values that do not match the intended Bank VCCIO.
- Therefore this run proves the internal architecture and P/N placement legality, and local Gowin data indicates that `LVDS25` input on 3.3V banks is allowed. It is still not final board-voltage signoff until the product project explicitly records or validates the actual bank VCCIO plan: Bank0 `1.8V`, Bank1/2/3 `3.3V`.

Current conclusion:
- DCS does not create an external-pin-budget problem.
- The 2DCS split frontend with true TLVDS P/N LA inputs is place-and-route legal on `GW1N-LV4LQ144C6/I5` under the validated split-compatible pinout.
- The light IDES digest path has more than 30% PCLK Fmax margin at the worst `PCLK=125MHz` case.
- Remaining product risks are bank-voltage/IO-standard signoff, stopped-capture PLL/DCS switching synchronization and timing constraints, then incremental reintegration of byte filter, raw block rings, frame FIFO, and encoders under the same `>=162.5MHz` PCLK margin rule.

## LV4 TLVDS 2DCS bank-signoff and frontend ring probe

- Time: 2026-07-07
- Reason: user approved four validations: final bank/pin plan, explicit bank/IO recording in the Gowin constraints, minimal TLVDS P/N + 2DCS + IDES8 PnR, and then a more realistic `TLVDS -> IDES8 -> filter_N/fast path -> raw block ring` PnR with 30% PCLK Fmax margin.

Bank/IO result:
- The probe now emits `IO_PORT "la_*" IO_TYPE=LVDS25` when run with `-ConstrainLaLvds25`.
- The probe now emits two Bank1/2/3 3.3V anchors when run with `-Bank33Anchors`:
  - `bank33_anchor[0]` on pin 44, Bank2, `LVCMOS33`.
  - `bank33_anchor[1]` on pin 23, Bank3, `LVCMOS33`.
- Latest pin report confirms:
  - `reset_n` and status pins in Bank0 use `LVCMOS18`, BankVccio `1.8`.
  - all LA P/N pins use differential `LVDS25`, with BankVccio `3.3`.
  - both Bank2/Bank3 anchors use `LVCMOS33`, BankVccio `3.3`.
- This supersedes the earlier observation where Bank2/Bank3 could report `2.5` without explicit 3.3V anchors. The product CST should keep this explicit bank-voltage convention: Bank0 `1.8V`; Bank1/2/3 `3.3V`.

Minimal TLVDS P/N + 2DCS + IDES8 margin PnR:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_rpll2_2dcs_split_clock_probe_pr_lv4.ps1 -PclkMHz 125 -RouteMaxfan 9 -PlaceOption 0 -RouteOption 0 -MaxLicenseRetries 12 -SplitCompatiblePins -MarginProbe -FmaxMargin 1.30 -ConstrainLaLvds25 -Bank33Anchors`
- Result: bitstream generation completed, margin check passed.
- Required PCLK Fmax: `>=162.5MHz`.
- Reported PCLK Fmax:
  - `pclk_4ch_margin`: `217.723MHz`.
  - `pclk_12ch_margin`: `221.680MHz`.
- Setup/hold violated endpoints: `0/0`.
- Resource snapshot: Logic `68/4608`, Register `64/3756`, CLS `48/2304`, IOLOGIC `32/100`, CLKDIV `2/6`, DCS `2/4`, DHCEN `2/12`, rPLL `2/2`.

Frontend ring probe implementation:
- Added `hb_rpll2_2dcs_frontend_ring_probe_top`.
- The clock split remains two DCS-selected clock domains:
  - CH0~3 on the 4ch DCS/PCLK branch.
  - CH4~15 on the 12ch DCS/PCLK branch.
- Four `hb_frontend_ring_group4` instances cover all 16 channels.
- Each 4ch group is `TLVDS_IBUF -> IDES8 -> optional DIV8 majority byte filter -> la_board_sdp36 raw block ring`.
- Raw ring mapping is one `la_board_sdp36` per 4ch group: 512 x 36-bit physical RAM, logically four 128-u32 slots. One u32 carries one byte from each of the 4 channels.
- `FILTER_DIV=1` uses the fast path and writes one u32 per PCLK.
- `FILTER_DIV=8` uses the byte majority filter and writes one u32 per eight input PCLK bytes.

Frontend ring simulation:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_rpll2_2dcs_split_clock_probe_sim.ps1`
- Result: `PASS tb_hb_rpll2_2dcs_split_clock_probe changes=676 status=4f margin_changes=742 margin_status=77 frontend_changes=485 frontend_status=ff frontend_blocks=19/2/19/2`.
- DIV1 groups reached 19 blocks in the simulation window; DIV8 groups reached 2 blocks, as expected.

Frontend ring margin PnR:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_rpll2_2dcs_split_clock_probe_pr_lv4.ps1 -PclkMHz 125 -RouteMaxfan 9 -PlaceOption 0 -RouteOption 0 -MaxLicenseRetries 12 -SplitCompatiblePins -MarginProbe -FrontendRingProbe -FmaxMargin 1.30 -ConstrainLaLvds25 -Bank33Anchors`
- Result: bitstream generation completed, margin check passed after excluding the non-product synchronous BSRAM read-digest path from the PCLK signoff path.
- Required PCLK Fmax: `>=162.5MHz`.
- Reported PCLK Fmax:
  - `pclk_4ch_frontend`: `180.061MHz`.
  - `pclk_12ch_frontend`: `171.890MHz`.
- Setup/hold violated endpoints: `0/0`.
- Resource snapshot: Logic `738/4608`, Register `1006/3756`, CLS `715/2304`, IOLOGIC `32/100`, BSRAM `4/10`, GCLK_PIN `2/6`, CLKDIV `2/6`, DCS `2/4`, DHCEN `2/12`, rPLL `2/2`.

Important caveat:
- A temporary version that registered raw-ring BSRAM read data in the same PCLK domain failed the 30% margin rule: about `148.478MHz` for the 4ch branch and `144.196MHz` for the 12ch branch.
- Therefore the result above signs the capture/filter/raw-ring write frontend, not the later raw-ring read/encoder path.
- The encoder/read side must be validated separately with the real encoder clocking and buffering plan. Treat same-PCLK BSRAM readout at `162.5MHz` as unproven on LV4.

Current conclusion:
- Items 1 to 4 passed for the frontend write path under the agreed 125MHz PCLK plus 30% margin rule.
- The two-DCS split remains the viable LV4 clocking direction.
- The next product step is not more frontend clock probing; it is the raw-ring read plus encoder/frame-FIFO path, with almost-full/error handling and the same `u32` terminology in documentation and RTL comments.

## LV4 raw-ring read to 2x8ch encoder frame-FIFO probe

- Time: 2026-07-07
- Reason: user approved the next validation step after the frontend ring probe: validate `raw ring read -> per-channel encoder -> independent frame FIFO`, including FIFO almost-full stop, FIFO drain, and one error frame back to the PC side.

Validated boundary:
- Top: `hb_stat8x2_mask_frame_fifo_pr_top`.
- Clocking in this probe: `50MHz osc -> rPLL 500MHz -> CLKDIV/4 -> clk_125m`.
- Memory topology:
  - four raw-ring `SDPX9B` blocks, one 512 x 36-bit physical RAM per 4ch group;
  - two independent 8ch encoders, one for CH0..7 and one for CH8..15;
  - two independent frame-FIFO `SDPX9B` blocks.
- Physical memory use: 6 BSRAM total.
- This probe does not include the TLVDS/IDES/DCS frontend. It isolates the raw-ring read plus encoder plus frame-FIFO side that the previous frontend validation deliberately left unproven.

Frame granularity and FIFO reserve:
- The raw block size remains one channel block of 128B = 32 u32 words.
- Normal RAW channel frame: 1 header u32 word + 32 payload u32 words = 33 u32 words.
- Normal RLE channel frame: 1 header u32 word + 1 token u32 word = 2 u32 words.
- The frame FIFO `almost_full` reserve is therefore 33 u32 words for this probe, matching the largest single channel-block frame.
- The encoder checks `fifo_almost_full` only before starting a channel frame. It does not check FIFO full on every payload u32 word in the hot path.

Overflow/error behavior:
- If `fifo_almost_full` is asserted before a channel frame starts:
  - no raw-ring read is issued;
  - no partial normal frame is written;
  - `capture_stop_req` and `overflow_error` are latched;
  - the encoder waits for `fifo_empty`;
  - it writes one normal-header-format error frame with `frame_type = FRAME_ERROR`.
- The error frame payload records the needed frame size and flags, so the PC side can report a capture-stop/overflow event while still using the normal frame parser.

Functional simulation:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_stat8_mask_frame_encoder_sim.ps1`
- Result: `PASS tb_hb_stat8_mask_frame_encoder normal_writes=140 error_writes=2`.
- Coverage in this testbench:
  - mixed per-channel RAW/RLE frames across one 8ch encoder;
  - RAW frame commit size of 33 u32 words;
  - RLE frame commit size of 2 u32 words;
  - FIFO almost-full before frame start;
  - stop request without raw-ring reads or partial frame writes;
  - drain wait and 2-u32-word error frame emission.

RTL cleanup kept for this validation:
- Reduced the top-level debug/status cone in `hb_stat8x2_mask_frame_fifo_pr_top`.
- Replaced the previous wide XOR over frame-FIFO digests, payload counters, and frame counters with small sticky status bits:
  - encoder done seen,
  - encoder error seen,
  - one-bit digest activity.
- This is a valid cleanup because status pins are only a proof-of-life/debug surface in this probe; they are not part of the product data path.
- A separate trial that registered frame-FIFO write inputs was tested and reverted because it reduced Fmax instead of improving it.

PnR checks after status cleanup:
- Best/current command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_stat8x2_mask_frame_fifo_pr_lv4.ps1 -ClkMHz 125 -RouteMaxfan 4 -PlaceOption 1 -RouteOption 0 -MaxLicenseRetries 12`
- Actual Fmax: `137.906MHz`.
- Setup/hold violated endpoints: `0/0`.
- Worst setup slack at 125MHz constraint: `+0.749ns`.
- Worst setup path: `encoder0/fifo_wr_en_s0/Q -> fifo0/used_words_8_s1/D`, data delay `6.851ns`.
- Resource snapshot:
  - Logic `629/4608`, 14%.
  - LUT/ALU `584 LUT + 45 ALU`.
  - Register `519/3756`, 14%.
  - CLS `396/2304`, 18%.
  - BSRAM `6/10`, all `SDPX9B`.
  - Clock resources: GCLK_PIN `1/6`, CLKDIV `1/6`, rPLL `1/2`.

PnR option observations:
- Before status cleanup, the same architecture reached `132.480MHz` with setup/hold endpoints `0/0`.
- After status cleanup:
  - `PlaceOption=1`, `RouteOption=1`, `RouteMaxfan=4`: `137.906MHz`.
  - `PlaceOption=0`, `RouteOption=1`, `RouteMaxfan=8`: `137.470MHz`.
  - `PlaceOption=2`, `RouteOption=1`, `RouteMaxfan=4`: `137.906MHz`.
  - `PlaceOption=1`, `RouteOption=0`, `RouteMaxfan=4`: `137.906MHz`.
- A frame-FIFO write-input register experiment reached only `134.819MHz` and was not kept.

Distance to product target:
- Nominal 125MHz timing is clean.
- The agreed product-margin target is `125MHz * 1.30 = 162.5MHz`.
- Current best Fmax is `137.906MHz`, which is only about `84.9%` of the 30% margin target.
- The shortfall is `24.594MHz` versus the required 162.5MHz.
- Equivalently, the path has about `10.3%` margin over 125MHz, not the required 30%.

Current conclusion:
- The direct independent frame-FIFO direction is functionally valid and avoids the earlier stage-buffer copy problem.
- It is not product-safe yet for the 125MHz PCLK worst case because it fails the 30% Fmax margin rule.
- The remaining bottleneck is now the encoder/frame-FIFO control path, especially encoder write enable into FIFO occupancy and state-dependent encoder controls.
- This confirms that the previous frontend result and this encoder result must remain separate signoff items: frontend write passed `>=162.5MHz`, encoder/frame-FIFO has not.

Recommended next step:
- Do not spend more time on status/debug cleanup; the real data path is already exposed.
- Try one of these structural changes next:
  - one 4ch encoder per raw ring, reducing each encoder FSM fanout and FIFO-control coupling;
  - keep PCLK capture/filter/raw-ring write at 125MHz, but move raw-ring read/encoding/frame-FIFO write into a separately constrained encoder clock if throughput analysis allows;
  - insert a registered per-channel frame descriptor between raw-ring read scheduling and frame-FIFO occupancy accounting, so `fifo_wr_en` does not directly drive the hot FIFO used-count path.
- A product candidate should not be accepted until this boundary reaches `>=162.5MHz` on LV4 with the same resource budget and error-frame behavior.

## R800 + R640 dual-clock sampling profile to 10KHz

- Time: 2026-07-07
- Reason: user approved the reduced product target: two selectable raw sampling clock families, `R800 + R640`, full exact integer-rate support down to `10KHz`, total enabled effective sample bandwidth `<=1.6GS/s`, and PR verification on GW1N-LV4.

Frozen sampling profile:
- Separate design record: `docs/r800_r640_sampling_combinations.md`.
- `R800`: raw `800MS/s`, `FCLK=400MHz`, `PCLK=100MHz`.
- `R640`: raw `640MS/s`, `FCLK=320MHz`, `PCLK=80MHz`.
- Rate changes are stopped-capture operations. Firmware must stop capture, update DCS/rate/filter configuration, reset/calibrate IDES/filter/raw-ring state, then restart capture.
- `filter_N = raw_rate / target_rate`.
- `filter_N=1/2/4` uses fixed fast paths.
- `filter_N>=8` uses byte-majority filtering and must be a multiple of 8.
- The table covers all exact rates from `800M` down to `10K` generated by these two families, including the common `80M/40M/20M/10M` rates that the earlier two-family draft missed.

RTL implemented:
- Main file: `hb_ip/rtl/hb_pllo_4group_dcs_clock_probe.v`.
- Added/kept `hb_rpll_50m_to_400m` and `hb_rpll_50m_to_320m`.
- Added a direct/reference filter lane and the product-style shared 4ch group filter:
  - `hb_rate_filter_lane`,
  - `hb_rate_filter_lane_shared`,
  - `hb_rate_filter_group4`.
- Updated `hb_frontend_ring_group4` so each 4ch group takes a stopped-capture `cfg_filter_n`.
- Added PR top `hb_rpll2_r800_r640_rate_frontend_pr_top`.
- Current PR top validates the product boundary with `CH0..3` on `R800` and `CH4..15` on `R640`.
- Each 4ch group writes filtered bytes into its own raw ring using one `SDPX9B` BSRAM.

Functional simulation:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_r800_r640_rate_frontend_sim.ps1`.
- Result: `PASS tb_hb_r800_r640_rate_frontend status=cf active=80000/64000 anchors=00`.
- The testbench writes every legal `filter_N` value required by the sampling table:
  - `1,2,4,8,16,32,40,64,80,128,160,200,256,320,400,512,640,800,1000,1024,1280,1600,2000,2048,2560,3200,4000,4096,5000,5120,6400,8000,8192,10000,10240,12800,16000,20000,20480,25000,25600,32000,40000,40960,50000,51200,64000,80000`.
- The PR top itself cycles representative boundary values, not the whole table, to keep the physical probe bounded. This is acceptable because the same hardware config register accepts the full simulated list.

PnR verification:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_r800_r640_rate_frontend_pr_lv4.ps1 -MaxLicenseRetries 12`.
- Script default now uses `RouteMaxfan=10`.
- Result: bitstream generation completed and the script margin check passed.
- Setup/hold violated endpoints: `0/0`.
- 30% PCLK margin:
  - `R800`: required `130.005MHz`, actual Fmax `131.955MHz`.
  - `R640`: required `104.004MHz`, actual Fmax `112.393MHz`.
- Worst setup slack at the margin constraint: `+0.114ns` on the R800 PCLK domain.
- Timing constraints report shows the stopped-capture config false-path constraints active:
  - `set_false_path -from [get_pins {cfg_*/Q}] -setup`.
  - `set_false_path -from [get_pins {group*/rate_filter/cfg_*/Q}] -setup`.

Resource snapshot:
- Logic `3028/4608`, `66%`.
- LUT/ALU split: `2146 LUT`, `882 ALU`.
- Register `2887/3756`, `77%`; logic FF `2887/3456`, `84%`.
- CLS `2129/2304`, `93%`.
- IOLOGIC `32/100`, including `16 IDES8`.
- BSRAM `4/10`, all `SDPX9B`.
- Clock resources: `PRIMARY 3/8`, `CLKDIV 2/6`, `DCS 2/4`, `rPLL 2/2`.

Current conclusion:
- The R800 + R640 frontend profile is now functionally implemented and passes LV4 PnR with the agreed 30% PCLK timing margin for the reduced `<=1.6GS/s` product target.
- The frontend result is narrow: it signs off `PLL/DCS/IDES/filter/raw-ring write`.
- It does not sign off raw-ring read, encoder, frame FIFO, USB/SPI control, or PC protocol behavior.
- CLS usage is already high at `93%`, so the next integration step must be resource-driven. The encoder/frame-FIFO path should stay as a separate signoff boundary and should not be merged blindly into this frontend PR top.

Recommended next step:
- Build the reduced-bandwidth system top around this clock/profile table instead of adding more arbitrary-rate experiments.
- Add SPI-visible stopped-capture profile registers for:
  - clock family selection per allowed group,
  - `filter_N`,
  - channel enable mask,
  - capture start/stop state.
- Rework the encoder/frame-FIFO validation against the new product bandwidth rules. The likely path remains one encoder per 4ch raw ring or an encoder clock decoupled from capture PCLK, because the previous 2x8ch encoder/frame-FIFO probe did not meet the 30% timing margin.

## Capture-only clock predivide with fast read-side proof

- Time: 2026-07-07
- Reason: user questioned whether deriving `raw_rate = target_rate * 8` with real PLL/CLKDIV predivide would pull the whole system clock down. This probe validates the intended boundary: only the selected capture groups run slower, while raw-ring read/release logic stays on an independent fast clock.

Architecture under test:
- Top: `hb_prediv8_2rate_clkcascade_pr_top` in `hb_ip/rtl/hb_prediv8_2rate_clkcascade_probe.v`.
- Clock tree:
  - `50MHz osc -> rPLL 500MHz`.
  - Fast capture groups `CH0..7`: `FCLK=500MHz`, `CLKDIV/4 -> PCLK=125MHz`.
  - Slow capture groups `CH8..15`: `500MHz -> CLKDIV/4 FCLK=125MHz -> CLKDIV/4 PCLK=31.25MHz`.
  - Raw-ring read/release side runs on the fast `125MHz` PCLK.
- Each 4ch group keeps the existing fixed majority8 filter and one `SDPX9B` raw block ring.
- The probe intentionally does not implement compression; it drains descriptors and releases slots to prove the clocking, CDC, BSRAM ring, and fixed-filter boundary.
- RTL exposes only `la_din_p[15:0]`; the paired N pins are consumed implicitly by the `LVDS25` input buffer.

Functional simulation:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_prediv8_2rate_clkcascade_probe_sim.ps1`.
- Result: `PASS tb_hb_prediv8_2rate_clkcascade_probe blocks=312/312/78/78 releases=1872 status=ac`.
- The block counts match the expected fast/slow ratio: the two slow groups produce one quarter as many committed blocks while the read side still drains through the fast clock domain.

LV4 PnR:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_prediv8_2rate_clkcascade_pr_lv4.ps1`.
- Result: bitstream generation completed.
- Setup/hold violated endpoints: `0/0`.
- Actual Fmax:
  - `pclk_fast`: constraint `125.000MHz`, actual `133.923MHz`.
  - `pclk_slow`: constraint `31.250MHz`, actual `114.334MHz`.
- Worst setup slack at the 125MHz fast read-side constraint: `+0.533ns`.
- Worst hold slack: `+0.539ns`.

Resource snapshot:
- Logic `1137/4608`, `25%`.
- Register `1735/3756`, `47%`; logic FF `1735/3456`, `51%`.
- CLS `1309/2304`, `57%`.
- IOLOGIC `32/100`, including `16 IDES8`.
- BSRAM `4/10`.
- Clock resources: `PRIMARY 4/8`, `GCLK_PIN 2/6`, `CLKDIV 3/6`, `rPLL 1/2`.

Conclusion:
- The architecture is valid: physical predivide can lower only selected capture-group clocks, while the raw-ring read/encoder side remains on a separate fast clock.
- This replaces the fixed-high-PCLK data-divider direction for low-rate modes. The fixed-high-PCLK `filter_N=40/80/...` fabric divider consumed too much timing/resource budget and is not the product path.
- This is not a final 30% product timing signoff because the fast read-side Fmax is `133.923MHz`, below the `162.5MHz` margin target for a 125MHz worst case. It is a clocking/CDC feasibility proof.
- Next integration should keep low-rate capture on physical clock predivide plus fixed majority8, then validate the real encoder/frame-FIFO read side as a separate fast-clock boundary with the product margin rule.

## Single global PLL/profile prediv8 probe

- Time: 2026-07-07
- Reason: user requested cutting the clock scheme down to one global PLL/profile, then validating the resource and timing impact.

Architecture under test:
- New top/core file: `hb_ip/rtl/hb_prediv8_global_profile_probe.v`.
- Functional testbench: `hb_ip/sim/tb_hb_prediv8_global_profile_probe.v`.
- Simulation script: `hb_ip/scripts/run_hb_prediv8_global_profile_probe_sim.ps1`.
- LV4 PR script: `hb_ip/scripts/run_gowin_hb_prediv8_global_profile_pr_lv4.ps1`.
- All `CH0..15` share one active capture profile. This deliberately removes mixed capture-profile operation.
- The probe keeps four independent 4ch raw block rings, one `SDPX9B` per group, and a fast read/release side.
- The read-side status digest depends on BSRAM read data so the IDES/filter/ring/read path is retained through synthesis.
- The probe simplifies release FIFO backpressure by assuming the bounded read/release loop does not overrun the four-slot ring. Final product integration still needs the real encoder/frame-FIFO full/error policy.

Validated static profiles:
- `fast`: `50MHz -> rPLL 500MHz`, global `FCLK=500MHz`, `CLKDIV/4 -> PCLK=125MHz`; read side also runs at `125MHz`.
- `slow`: `50MHz -> rPLL 500MHz`, read side `CLKDIV/4 -> 125MHz`; capture side `500MHz -> CLKDIV/4 FCLK=125MHz -> CLKDIV/4 PCLK=31.25MHz`.

Functional simulation:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_prediv8_global_profile_probe_sim.ps1`.
- Result: `PASS tb_hb_prediv8_global_profile_probe fast_blocks=312/312/312/312 fast_done=1246 slow_blocks=78/78/78/78 slow_done=308 status=a5/a6`.
- The slow profile produces one quarter of the fast profile block rate while both profiles drain through the read-side logic.

LV4 PnR, fast global profile:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_prediv8_global_profile_pr_lv4.ps1 -Profile fast`.
- Result: bitstream generation completed.
- Setup/hold violated endpoints: `0/0`.
- Actual Fmax: `pclk_global` constraint `125.000MHz`, actual `136.048MHz`.
- Resource snapshot:
  - Logic `874/4608`, `19%` (`754 LUT`, `120 ALU`).
  - Register `1527/3756`, `41%`; logic FF `1524/3456`, `45%`.
  - CLS `1162/2304`, `51%`.
  - IOLOGIC `32/100`, including `16 IDES8`.
  - BSRAM `4/10`, all `SDPX9B`.
  - Clock resources: `PRIMARY 1/8`, `CLKDIV 1/6`, `rPLL 1/2`.

LV4 PnR, slow global capture profile with fast read side:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_prediv8_global_profile_pr_lv4.ps1 -Profile slow`.
- Result: bitstream generation completed.
- Setup/hold violated endpoints: `0/0`.
- Actual Fmax:
  - `rd_clk_fast`: constraint `125.000MHz`, actual `153.886MHz`.
  - `cap_pclk`: constraint `31.250MHz`, actual `118.418MHz`.
- Resource snapshot:
  - Logic `874/4608`, `19%` (`754 LUT`, `120 ALU`).
  - Register `1527/3756`, `41%`; logic FF `1524/3456`, `45%`.
  - CLS `1152/2304`, `50%`.
  - IOLOGIC `32/100`, including `16 IDES8`.
  - BSRAM `4/10`, all `SDPX9B`.
  - Clock resources: `PRIMARY 3/8`, `CLKDIV 3/6`, `rPLL 1/2`.

Comparison with previous probes:
- Compared with the two-rate clock-cascade probe, the fast single-global profile cuts clock resources from `PRIMARY 4/8, CLKDIV 3/6` to `PRIMARY 1/8, CLKDIV 1/6`, and reduces logic/CLS from `1137 logic, 1309 CLS` to `874 logic, 1162 CLS`.
- Compared with the earlier fixed-high-PCLK `R800 + R640` data-divider frontend, this is much healthier for LV4 resource headroom: `874 logic, about 50% CLS` instead of `3028 logic, 93% CLS`.
- The tradeoff is functional: a single global profile cannot support combinations such as `CH1..3=400MS/s` while `CH4..15=80MS/s`. Supporting that class still requires at least a two-profile/two-group clock architecture.

Current conclusion:
- Single global profile is the lowest-resource frontend shape tested so far for `PLL/CLKDIV/IDES/fixed-majority8/raw-ring` capture.
- It closes nominal 125MHz timing, but the fast profile Fmax `136.048MHz` is still below the strict `162.5MHz` 30% margin target for a 125MHz product clock.
- It is suitable as a low-resource mode only if the product accepts one capture-rate family active across all enabled channels. It is not a replacement for mixed-rate group operation.

## R800 physical predivide retest at 100MHz PCLK

- Time: 2026-07-07
- Reason: user pointed out that the reduced product target tops out at `800MS/s`, so the frontend does not need the older `500MHz FCLK / 125MHz PCLK` stress profile. The correct R800 physical profile is `400MHz FCLK / 100MHz PCLK`, with the 30% margin target at `130MHz`.

RTL and scripts updated:
- Added standalone PLL wrapper: `src/rtl/gowin_rpll_50m_to_400m.v`.
- Added `hb_prediv8_global_r800_pr_top` in `hb_ip/rtl/hb_prediv8_global_profile_probe.v`.
- Added `hb_prediv8_2rate_clkcascade_r800_pr_top` in `hb_ip/rtl/hb_prediv8_2rate_clkcascade_probe.v`.
- Updated the global and two-rate simulation scripts to include the real 400MHz PLL wrapper.
- Updated PR scripts so the R800 profile constrains PCLK at `100MHz * 1.30 = 130.005MHz`.

R800 global profile simulation:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_prediv8_global_profile_probe_sim.ps1`.
- Result: `PASS tb_hb_prediv8_global_profile_probe r800_blocks=249/249/249/249 r800_done=996 slow_blocks=78/78/78/78 slow_done=308 status=a7/a6`.

R800 two-rate cascade simulation:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_prediv8_2rate_clkcascade_probe_sim.ps1`.
- Result: `PASS tb_hb_prediv8_2rate_clkcascade_probe_r800 blocks=249/249/62/62 releases=1491 status=8d`.
- The block ratio matches the physical clocks: fast groups use `100MHz PCLK`; slow groups use `25MHz PCLK`.

R800 single-global LV4 PnR:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_prediv8_global_profile_pr_lv4.ps1 -Profile r800 -MaxLicenseRetries 12`.
- Clocking: `50MHz -> rPLL 400MHz`, global `FCLK=400MHz`, `CLKDIV/4 -> PCLK=100MHz`.
- Margin constraint: `pclk_global=130.005MHz`.
- Actual Fmax: `130.901MHz`.
- Setup/hold violated endpoints: `0/0`.
- Resource snapshot:
  - Logic `874/4608`, `19%` (`754 LUT`, `120 ALU`).
  - Register `1527/3756`, `41%`; logic FF `1524/3456`, `45%`.
  - CLS `1163/2304`, `51%`.
  - IOLOGIC `32/100`, including `16 IDES8`.
  - BSRAM `4/10`, all `SDPX9B`.
  - Clock resources: `PRIMARY 1/8`, `CLKDIV 1/6`, `rPLL 1/2`.

R800 two-rate physical-predivide LV4 PnR:
- Command: `powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_prediv8_2rate_clkcascade_pr_lv4.ps1 -ClockProfile r800 -MaxLicenseRetries 12`.
- Clocking:
  - Fast groups: `FCLK=400MHz`, `PCLK=100MHz`.
  - Slow groups: `400MHz -> CLKDIV/4 FCLK=100MHz -> CLKDIV/4 PCLK=25MHz`.
  - Read/release side remains on fast `100MHz PCLK`.
- Margin constraints:
  - `pclk_fast=130.005MHz`.
  - `pclk_slow=32.500MHz`.
- Actual Fmax:
  - `pclk_fast=142.633MHz`.
  - `pclk_slow=102.110MHz`.
- Setup/hold violated endpoints: `0/0`.
- Resource snapshot:
  - Logic `1137/4608`, `25%` (`908 LUT`, `229 ALU`).
  - Register `1735/3756`, `47%`; logic FF `1735/3456`, `51%`.
  - CLS `1314/2304`, `58%`.
  - IOLOGIC `32/100`, including `16 IDES8`.
  - BSRAM `4/10`, all `SDPX9B`.
  - Clock resources: `PRIMARY 4/8`, `CLKDIV 3/6`, `rPLL 1/2`.

Current conclusion:
- The user's correction is confirmed: for the `800MS/s` maximum target, the relevant frontend PCLK signoff is `100MHz` plus margin, not `125MHz`.
- Single-global R800 passes the `130MHz` margin target, but only narrowly: `130.901MHz` actual versus `130.005MHz` required.
- The two-rate physical predivide R800 probe passes with more useful fast-side margin: `142.633MHz` actual versus `130.005MHz` required.
- The tradeoff remains feature/resource based:
  - single-global uses the least clock resources (`PRIMARY 1/8`, `CLKDIV 1/6`) but cannot support mixed fast/slow capture groups;
  - two-rate physical predivide supports one fast and one slow capture domain while staying far below the old fixed-high-PCLK fabric-divider resource cost.

## Global same-rate oversample capture baseline update

- Time: 2026-07-07 22:36:11
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Updated integration/r800_r640_full_pipeline_verify_20260707/2026-07-07_r800_r640_capture_pipeline_design_cn.md to replace the prior per-group-rate clock plan with a global same-rate capture model. User-facing configuration is now sample_rate_sel plus channel_mask[15:0]. The document defines target_rate versus physical_rate, decim=1/2/4/8 filter behavior, /2 tie handling, the 800M..1M supported rate table, PLL0/PLL1 selection, total effective sample-rate limit <=1.6GS/s, and revised phased validation steps.

## Split sample and system PLL, DIV2 glitch filter

- Time: 2026-07-08 06:44:58
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Updated integration/r800_r640_full_pipeline_verify_20260707/2026-07-07_r800_r640_capture_pipeline_design_cn.md so capture clocks come only from PLL_SAMPLE and sys_clk comes only from independent PLL_SYS_FIXED. The document now states capture PCLK must not be reused as sys_clk even at 100MHz and all capture profiles cross into sys_clk through descriptor/release CDC. Updated decim=2 to a glitch-filter rule: 00 updates to 0, 11 updates to 1, 01/10 hold the previous filtered bit, with up to one target-sample delay on real edges.

## Register-driven sample clock and 2/4/8 filter baseline

- Time: 2026-07-08 06:53:23
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Updated integration/r800_r640_full_pipeline_verify_20260707/2026-07-07_r800_r640_capture_pipeline_design_cn.md to clarify that the rate table is only a software configuration example, not an FPGA RTL lookup table. PLL_SAMPLE parameters, CLKDIV/DCS selection, FCLK/PCLK intent, sample-rate metadata, channel_mask, and filter_mode are now register-driven. The FPGA filter datapath baseline now only implements DIV2/DIV4/DIV8; direct/no-filter operation is excluded unless later defined as a separate bypass path. Software must validate the total effective sample rate <=1.6GS/s before applying registers.

## Rename filter mode to OSR mode and add 800M example

- Time: 2026-07-08 06:56:51
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Updated integration/r800_r640_full_pipeline_verify_20260707/2026-07-07_r800_r640_capture_pipeline_design_cn.md to add the 800M target-rate example row and rename the ambiguous DIV2/DIV4/DIV8 filter_mode terminology to osr_mode. OSR is now defined as oversampling ratio/window length, not a clock divider or CLKDIV parameter. The example table uses OSR1_BYPASS, OSR2, OSR4, and OSR8. The document clarifies OSR1_BYPASS is outside hb_oversample_filter_decim, while the filter module implements OSR2/OSR4/OSR8.

## Capture register interface table

- Time: 2026-07-08 06:59:19
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Updated integration/r800_r640_full_pipeline_verify_20260707/2026-07-07_r800_r640_capture_pipeline_design_cn.md section 5 to replace the loose shadow/active register notes with a register definition table. The table lists register name, bit width, access type, function, and reset default for capture shadow config, active readback, apply control, PLL/CLKDIV/DCS config containers, OSR mode, sample-rate metadata, channel mask, and capture_status bits.

## Simplify capture control register map

- Time: 2026-07-08 07:16:25
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Updated integration/r800_r640_full_pipeline_verify_20260707/2026-07-07_r800_r640_capture_pipeline_design_cn.md to remove sample_rate_meta and define register 0 as capture_ctrl. capture_ctrl is a 64-bit logical register containing capture_enable, channel_enable[15:0], osr_mode, and Gowin rPLL sample parameters IDIV_SEL/FBDIV_SEL/ODIV_SEL encoding. The document now states PLL_SAMPLE CLKOUT connects to capture FCLK and fixed CLKDIV/4 generates PCLK. Configuration fields are write-guarded while capture_enable=1. capture_status now has explicit bit-level meanings and reset defaults.

## STM32-style HTML register tables

- Time: 2026-07-08 07:22:04
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Updated integration/r800_r640_full_pipeline_verify_20260707/2026-07-07_r800_r640_capture_pipeline_design_cn.md section 5 to use embedded HTML register tables with colspan bit-field layouts in an STM32 reference-manual style. capture_ctrl is documented as a 64-bit logical register mapped as capture_ctrl_lo at 0x00 and capture_ctrl_hi at 0x04, with capture_status at 0x08. The section now includes register map, bit definition diagrams, reset rows, access rows, and detailed bit descriptions.

## 8-bit capture register map

- Time: 2026-07-08 07:31:10
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Updated integration/r800_r640_full_pipeline_verify_20260707/2026-07-07_r800_r640_capture_pipeline_design_cn.md to replace the previous 32/64-bit register description with an 8-bit register bank. Wide fields are split into CH_EN0/1 and PLL_CTRL0/1/2/3; register list appears first, followed by per-register bit expansion tables and Note 1/2/3 style behavior notes. Also updated Clock Selector references to use the latched active profile from PLL_CTRL0/1/2/3.

## Rename capture design as detailed design spec

- Time: 2026-07-08 07:40:31
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Renamed the active global oversample capture pipeline document to integration/r800_r640_full_pipeline_verify_20260707/2026-07-07_global_oversample_capture_pipeline_detailed_design_cn.md and updated its title/intro to mark it as the detailed design specification and execution baseline. The register map remains 8-bit, with wide fields split into CH_EN0/1 and PLL_CTRL0/1/2/3.

## SPI ILA_SYS debug baseline

- Time: 2026-07-09 07:03:10
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Added first board-verifiable SPI + internal ILA_SYS debug baseline under integration/global_oversample_capture_verify_20260708 only. Safe external debug pins are LQ144 15/11/9/7/142/141; pin4/JTAGSEL_N and MODE pins 143/144 are not driven. Simulation passed with SPI arm/force-trigger/readback checks. Gowin PnR generated integration/global_oversample_capture_verify_20260708/impl/pnr/fpga_spi_ila_sys_lq144.fs with 0 setup and 0 hold violated endpoints, 1 BSRAM used, and known low-speed spi_sck generic routing warning PR1014.

## QSPI minimal protocol and pin plan

- Time: 2026-07-09 07:17:33
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Recorded the transaction-level QSPI plan under integration/global_oversample_capture_verify_20260708/docs/qspi_min_protocol_plan_20260709.md. ESP32-P4 GP-SPI3 mapping: IO48->FPGA3 CS, IO47->FPGA6 SCK, IO46->FPGA8 DQ0, IO45->FPGA10 DQ1, IO49->FPGA142 DQ2 external LA CH15, IO50->FPGA144 DQ3 external LA CH14. Pin144 is MODE0 and must be explicitly verified for configuration/OpenOCD impact; pin4/JTAGSEL_N and pin143/MODE1 remain unused. First QSPI protocol remains transaction-level: opcode/address over 1-bit SPI, data phase width selected by opcode, no persistent QPI mode.

## QSPI DQ3 pin update

- Time: 2026-07-09 07:20:59
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Updated QSPI minimal protocol plan: ESP32-P4 IO50 / QSPI DQ3 now maps to FPGA LQ144 pin11 and external LA CH14. Pin11 is no longer available as a debug pin in the QSPI build. FPGA pin144/MODE0 is no longer used for QSPI DQ3, reducing configuration-mode risk. Existing SPI-only ILA_SYS baseline documentation now notes that its pin11 debug assignment applies only to that SPI-only build.

## QSPI ILA_SYS implementation

- Time: 2026-07-09 07:31:36
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Implemented transaction-level QSPI bridge under integration/global_oversample_capture_verify_20260708 only. Protocol keeps 0x02/0x03 legacy single-bit fallback and adds 0x32 quad write plus 0x6b quad read with one dummy byte before FPGA drives DQ[3:0]. Mapping: DQ0 pin8, DQ1 pin10, DQ2 pin142/LA CH15, DQ3 pin11/LA CH14; pin11 is no longer debug in QSPI build, pin144/MODE0 remains unused. Added qspi_reg_bridge, qspi_ila_sys_lq144_top, constraints, project, sim and Gowin scripts, and qspi_ila_sys_lq144_bringup_20260709.md. Simulation passed legacy ID/version/scratch, quad scratch burst, ILA arm/force-trigger, and quad ILA readback. Gowin PnR generated integration/global_oversample_capture_verify_20260708/impl/pnr/fpga_qspi_ila_sys_lq144.fs with 0 setup/hold violated endpoints; resource is 1285 logic, 1044 registers, 1203 CLS, 1 BSRAM; known low-speed qspi_sck generic routing warning PR1014 remains.

## QSPI pin9 and USB bridge validation

- Time: 2026-07-09 07:49:52
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Updated QSPI DQ2 to FPGA pin 9 / ESP32-P4 IO49 and DQ3 to FPGA pin 11 / IO50. Added Gowin license-server retry handling to SPI/QSPI implementation scripts. Re-ran QSPI simulation: PASS tb_qspi_ila_sys. Re-ran Gowin QSPI implementation: first license attempt failed, retry succeeded; bitstream generated at integration/global_oversample_capture_verify_20260708/impl/pnr/fpga_qspi_ila_sys_lq144.fs; setup/hold violations 0; qspi_dq[2] pin 9 LVCMOS33, qspi_dq[3] pin 11 LVCMOS33; only PR1014 remains. Modified D:\hbpn\probebridge\code\hbprobe to support USB-to-QSPI via existing FPGA SPI EP0 request flags, with qwrite/qread/qspi-smoke host commands; idf.py build passed.

## QSPI hardware bridge status

- Time: 2026-07-09 08:24:37
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Scope:
- Added integration/global_oversample_capture_verify_20260708 QSPI register/ILA design for GW1N-LV4 LQ144.
- Final QSPI pin map: CS pin3, SCK pin6, DQ0 pin8, DQ1 pin10, DQ2 pin9, DQ3 pin11. Pin9 and pin11 are removed from external debug use in this build.
- Protocol remains transaction-level: 1-bit command/address, 0x02/0x03 single-bit access, 0x32/0x6b quad write/read for scratch burst data.

Verification completed:
- QSPI RTL simulation passed with scripts/run_qspi_ila_sys_sim.ps1.
- Gowin implementation passed after license retry support in scripts/run_gowin_qspi_ila_sys_lq144.ps1.
- Generated bitstream: integration/global_oversample_capture_verify_20260708/impl/pnr/fpga_qspi_ila_sys_lq144.fs.
- Implementation summary: setup/hold violations 0; sys_clk Fmax 52.436 MHz against 20 MHz constraint; qspi_sck Fmax 36.655 MHz against 1 MHz bring-up constraint; one SDPB BSRAM used for internal capture.

HBProbe / board status:
- HBProbe firmware now uses ESP32-P4 GP-SPI3 hardware SPI/QSPI pins IO48/47/46/45/49/50 for CS/SCK/DQ0/DQ1/DQ2/DQ3; bitbang support was removed.
- USB control protocol gained hardware SPI/QSPI transfer flags and qread/qwrite/qspi-smoke host commands.
- DSLogic helper now supports CS falling-edge trigger pass-through and embeds sigrok/DSView SPI decoder setup for QSPI command-phase inspection.
- Firmware build and flash completed, and FPGA SRAM programming through HBProbe completed.
- Current board smoke test is not yet passing: qspi-smoke reads ID/version as 0x00 even though transaction count/IRQ activity indicate the FPGA is seeing CS/command activity. User confirmed SCK waveform is present after reconnecting the LA lead.

Next step:
- Capture with CS falling-edge trigger on CH8 and decode using sigrok SPI decoder, expecting MOSI 03 00 00 00 00 and MISO final read data A7 for read 0x00.
- If CH5/DQ1 shows A7 but ESP reads 0x00, debug ESP32-P4 GP-SPI3 input/line-mode setup.
- If CH5/DQ1 stays low while MOSI is correct and IRQ toggles, debug FPGA read-output timing/enable path.

## Archive QSPI and ILA debug paths

- Time: 2026-07-09 20:19:59
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Decision:
- QSPI and on-chip ILA paths are no longer considered for the near-term GW1N-LV4 implementation because they consume too much logic/BSRAM resource.

Action:
- Created repository-root archive directory abandoned_qspi_ila_20260709.
- Moved QSPI register bridge, QSPI ILA_SYS top, constraints, projects, scripts, simulations, and docs into the archive.
- Moved SPI ILA_SYS and Stage-A SPI ILA probe files plus their capture evidence into the archive.
- Moved already-ignored Gowin/simulation generated artifacts under abandoned_qspi_ila_20260709/ignored_generated and kept that subtree ignored.
- Updated integration/global_oversample_capture_verify_20260708/BASELINE.md so the active baseline no longer lists QSPI or on-chip ILA debug routes as current work.

Active direction:
- Continue with resource-aware SPI-controlled PLL/Stage-A/product integration paths.
- Do not reintroduce QSPI or on-chip ILA unless the resource budget decision changes.

## JTAG SRAM programming retest after rewiring

- Time: 2026-07-09 20:59:28
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Retested ESP32-P4 CMSIS-DAP/OpenOCD JTAG after reverting the temporary local TMS/TDI source diff. Commands used OpenOCD 0.12.0+dev with interface/cmsis-dap.cfg, transport select jtag, fpga/gowin_gw1n.cfg, and adapter speed 100 kHz for scan_chain; 1000 kHz SRAM load had the same symptom. Current local hbprobe source remains clean and defines TCK=IO32, TMS=IO27, TDI=IO26, TDO=IO23. OpenOCD initializes CMSIS-DAP JTAG but reports SWCLK/TCK=1, SWDIO/TMS=1, TDI=1, TDO=0 and scan_chain fails all zeroes with gw1n.tap IR capture saw 0x0 not 0x1. A non-DAP hbprobe GPIO read with pins reset to plain input reads IO23/26/27/32 all high, so the ordinary pad level does not match the CMSIS-DAP dedicated TDO read. Historical reports in the archived SPI ILA path show the same OpenOCD/Gowin path previously detected JTAG ID 0x1100381b and completed SRAM programming with final status 0x0001f020. Treat the physical wire order as correct per operator statement; next board checks are DSLogic capture on JTAG pins during scan_chain, FPGA pin4 JTAGSEL_N level/state, target power/VCCIO/GND, and whether the flashed HBProbe firmware pin map matches the intended wiring.

## HBProbe firmware reflashed with current JTAG pin map

- Time: 2026-07-09 21:07:31
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Updated and built HBProbe firmware in D:/hbpn/probebridge/code/hbprobe so JTAG matches current wiring: TCK=IO32, TMS=IO26, TDI=IO27, TDO=IO23. Built with D:/hbpn/esp-idf/export.ps1 and idf.py build; flashed over COM4 (ESP32-P4 USB-Serial/JTAG, MAC 30:ed:a0:e3:49:09). OpenOCD scan_chain after reflash changed from the previous all-zero failure to all-ones: initial levels SWCLK/TCK=1, SWDIO/TMS=1, TDI=1, TDO=1; scan_chain fails 'all ones' and gw1n.tap IR capture saw 0xff not 0x1 at both 100 kHz and 1000 kHz. This confirms the P4 firmware pin map mattered and is now aligned to the current wiring, but the FPGA TAP still does not respond. Next checks: DSLogic capture of TCK/TMS/TDI/TDO during scan_chain, FPGA pin4 JTAGSEL_N voltage/state, FPGA target power/VCCIO/common ground, and TDO continuity/drive at FPGA pin18 versus P4 IO23.

## DSLogic capture of P4-side JTAG scan

- Time: 2026-07-09 21:18:05
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Captured ESP32-P4-side JTAG with DSLogic U2Pro16 after reflashing HBProbe to current wiring. LA mapping: CH12=IO32/TCK, CH13=IO26/TMS, CH14=IO27/TDI, CH15=IO23/TDO. Capture command used D:/hbpn/probebridge/skill/capture_dslogic_u2pro16.py with trigger CH12=f and embedded JTAG decoder mapping tck=CH12, tms=CH13, tdi=CH14, tdo=CH15. Long capture artifacts: capture/ds_jtag_p4_io_scan_long_20260709_211708.sr, .dsl, and .jtag_sigrok.txt. OpenOCD still reports initial TDO=1 and scan_chain all ones. Edge/timing analysis of the 250 ms capture shows TCK has 1452 edges, TMS has 14 edges, TDI has 8 edges, and TDO is high during JTAG shift activity; sigrok JTAG decoder reports TAP reset/run/DR/IR states, with shifted DR/IR TDO bits all 1 and IR TDO 1111111111. This proves the P4 side is emitting JTAG sequences and the failure is not a missing P4 TCK/TMS/TDI waveform. Remaining likely causes are FPGA-side JTAG mode/target power, TDO path open or pulled high, TCK/TMS/TDI not reaching the FPGA pins, or FPGA pin18 not driving back to P4 IO23. Next board checks: probe FPGA-side pins TCK/TMS/TDI/TDO directly, measure JTAGSEL_N pin4, and verify continuity/level on FPGA TDO pin18 to P4 IO23.

## JTAG program and SPI raw register retest

- Time: 2026-07-09 21:49:06
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

After correcting IO26/IO27 wiring and reflashing HBProbe with TCK=IO32, TMS=IO26, TDI=IO27, TDO=IO23, OpenOCD SRAM programming was retested with integration/global_oversample_capture_verify_20260708/scripts/run_openocd_jtag_capture_target.ps1 -Mode program -AdapterKhz 100. Result: JTAG ID 0x1100381b detected, transferred 145848 bytes, final user code 0x00004f49, final SRAM status 0x0001f020 with done=1. Then tested the programmed fpga_spi_pll_clock_la_lq144 bitstream over HBProbe SPI. The hbprobe_fpga_spi.py read/write subcommands currently use the 32-bit-address SPI_READ/SPI_WRITE path and returned zeros against this minimal spi_reg_bridge, so they are not valid for this bitstream as-is. Raw 3-byte register transfers work: xfer 0x03 0x00 0x00 returns rx third byte 0xa9, xfer 0x03 0x01 0x00 returns 0x62, xfer 0x03 0x32 0x00 returns 0x02, and scratch write xfer 0x02 0x02 0xc3 followed by xfer 0x03 0x02 0x00 returns 0xc3. Next verification should either add a legacy/raw register helper to the host tool or use raw xfer wrappers before sweeping SPI-written PLL settings.

## DSLogic-based SPI PLL verification helper

- Time: 2026-07-09 21:55:23
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Added integration/global_oversample_capture_verify_20260708/scripts/verify_spi_pll_dslogic.py. The script uses the current FPGA spi_reg_bridge raw protocol directly: read8 is bytes 0x03,addr,0x00 and write8 is bytes 0x02,addr,data; this avoids hbprobe_fpga_spi.py's newer 32-bit-address read/write path, which is not valid for this bitstream. Smoke test passed with ID=0xa9, version=0x62, SDIV=2, scratch write/read 0xc3. SPI-only profile verification passed for the full SDIV=2 table, all tags 00..20 reporting status 0x03, including low rates 125K and 100K. DSLogic captures on CH0..CH7 / FPGA pins 23..30 passed representative points: 1M PCLK measured 999994.992 Hz (-5.01 ppm), 10M PCLK measured 9999949.918 Hz (-5.01 ppm), 50M PCLK measured 49999749.588 Hz (-5.01 ppm). Capture artifacts are under capture/spi_pll_dslogic_sdiv2_20260709_215435, _215444, and _215457. This validates the current resource-heavy SDIV=2 + K path control chain and provides the baseline before replacing it with the scheme-3 dynamic PLL operation sequence.

## SPI dynamic ODIV PLL validation

- Time: 2026-07-09 22:07:37
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Implemented a focused SPI dynamic-ODIV rPLL probe under integration/global_oversample_capture_verify_20260708. Added rtl/spi_pll_dynodiv_la_lq144_top.v, separate CST/SDC/GPRJ, Gowin build script, and DSLogic verification script. Official basis from UG286: dynamic IDSEL/FBDSEL use 64-N encoding, ODSEL table maps ODIV=2 to 0x3f and ODIV=128 to 0x00, LOCK must be monitored for at least 2ms, and rPLL/PLLO to CLKDIV must pass through DHCEN. Gowin PR passed and generated impl/pnr/fpga_spi_pll_dynodiv_la_lq144.fs. Resource summary: Logic 384/4608, Register 294/3756, CLS 320/2304, PRIMARY 6/8, GCLK_PIN 2/6, CLKDIV 2/6, DHCEN 1/12, rPLL 1/2; timing report shows 0 setup and 0 hold violated endpoints, with known CLKDIV generated-clock and SPI SCK routing warnings. Programmed SRAM through OpenOCD successfully: JTAG ID 0x1100381b, transfer 145848 bytes, final user 0x00009010, final status 0x0001f020. SPI smoke passed after warmup read: id 0xa9, version 0x64, status 0x07, scratch 0xc4. SPI-only sweep passed high20m ODIV=2 ODSEL=0x3f and low125k ODIV=128 ODSEL=0x00, both status 0x07; low->high->low return sweep also passed. DSLogic CH0..7 capture passed: high20m measured 19999899.835 Hz (-5.01 ppm), low125k measured 124999.374 Hz (-5.01 ppm). Evidence is in capture/spi_pll_dynodiv_dslogic_20260709_220521 and report integration/global_oversample_capture_verify_20260708/docs/spi_pll_dynodiv_dslogic_validation_20260709.md. Remaining issues: this probe fixes dynamic ODIV root cause but only covers ODIV=2 and ODIV=128 with fixed /5 FCLK predivider; full product clock selector, other ODSEL values, generated-clock constraints, and capture datapath startup still need integration validation.

## SDIV4 direct PLL validation

- Time: 2026-07-09 22:50:45
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Built fpga_spi_pll_sdiv4_direct_la_lq144, programmed via OpenOCD/JTAG, verified USB-SPI dynamic PLL profiles and DSLogic CH0 PCLK capture for 800MS/s..5MS/s. Updated the global oversample design baseline to CLKOUT->FCLK and CLKOUTD(SDIV=4)->PCLK, with <5MS/s deferred to PC-side downsampling.

## Register chapter SDIV4 direct revision

- Time: 2026-07-10 07:10:33
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Revised the global oversample design register section after SDIV=4 direct board validation. Product registers now explicitly exclude hardware_sample_rate/user_output_rate metadata, require fclk_div_path=0, keep SDIV as a static bitstream parameter, constrain ODIV64/128 until SDIV4 direct board validation, and document the spi_pll_sdiv4_direct_la_lq144_top 0x20..0x3b registers as validation-probe-only.

## SDIV4 direct LA5016 retest and OpenOCD path fix

- Time: 2026-07-10 13:40:00
- Repo: `G:\agent_test_project\gw1nlv4qn88_frontend`

Rebuilt `fpga_spi_pll_sdiv4_direct_la_lq144`, programmed GW1N-LV4 SRAM through `G:\daplink_hs\openocd-hb\install\bin\openocd.exe`, and confirmed final SRAM status `0x0001f020` with `done=1`. The PATH xPack OpenOCD can scan the Gowin TAP but did not complete SRAM programming, so the OpenOCD helper script now prefers the known-good `G:\daplink_hs\openocd-hb` build and falls back to PATH only if that build is absent. SPI smoke passed with `id=0xa9`, `version=0x65`, `topology=0xd4`, `sdiv=4`, and scratch readback `0xd4`. SPI-only full profile sweep passed with status `0x07` for all `800m..5m` profiles.

Added LA5016 support to the SDIV4 direct validation script while keeping the DSLogic backend. LA5016 is detected through `sigrok-cli` as `kingst-la2016:conn=1.25`. During retest, the LA5016/sigrok `250MHz` samplerate produced about `1.25x` frequency measurement error for `40M..75M PCLK`, so the LA5016 backend now avoids `250MHz` and uses `500MHz` for `PCLK>=40MHz`. Final LA5016 full sweep passed for `800m, 640m, 600m, 500m, 400m, 320m, 300m, 200m, 160m, 100m, 80m, 60m, 50m, 40m, 30m, 20m, 10m, 5m`; evidence is under `capture/spi_pll_sdiv4_direct_la5016_20260710_133859`, with details in `integration/global_oversample_capture_verify_20260708/docs/spi_pll_sdiv4_direct_la5016_retest_20260710.md`.

## Product Stage-A OSR8-only workspace and plan

- Time: 2026-07-11 07:20:29
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Created self-contained workspace integration/product_stage_a_osr8_only_20260711 with docs, rtl, sim, constraints, scripts, reports, board_validation, and capture subdirectories. Added OSR8-only module validation plan and revised detailed design baseline. The staged plan now requires board validation at every functional stage through USB-SPI register readback or DSLogic LA clock/pulse capture on FPGA pins 23..30. Verified no removed mode-name residue and no external path references inside the new workspace.

## CSI LP TX low-speed bring-up

- Time: 2026-07-11 07:49:41
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Created self-contained integration/product_stage_a_osr8_only_20260711 CSI LP TX probe. Fixed SPI bridge to match hbprobe 5-byte header (opcode + 32-bit addr) and added tb_pb_spi_reg_bridge_20260711. Simulation passed for CSI LP sender and SPI bridge. Gowin PnR passed for fpga_csi_lp_tx_lq144.fs with 0 setup/hold violated endpoints; resources Logic 384/4608, Register 242/3756, CLS 294/2304, IO 26/120. Pin report: LP 111..116 LVCMOS12 BankVccio 1.2V; HS 79..84 TLVDS_TBUF reported as LVDS25 BankVccio 3.3V; debug 23..30 LVCMOS33. SRAM programming passed via hb_gowin_program.py, usercode_read=113. USB-SPI hardware mode0 passed after repeat read: VERSION 0xc5, BUILD_ID 0x11, CTRL 0x71, SCRATCH 0x5a readback, frame count increments. DSLogic capture on CH0..7/pin23..30 is pending because libsigrok found DSLogic device count 0.

## CSI LP debug mirror DSLogic capture

- Time: 2026-07-11 07:55:08
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

DSLogic U2Pro16 is now detected. Captured CH0..7 mapped to FPGA pin23..30 using 10MHz, 199680 samples, trigger CH7 rising, overflow=0. Files: integration/product_stage_a_osr8_only_20260711/capture/ds_csi_lp_debug_pin23_30_20260711_retry.sr and .dsl. Edge check: CH4/CH5/CH6 LP P-side mirrors are identical with 0 differing samples and 150 edges each; long state slots are 50us, matching step_div=2500 at 50MHz. This validates the low-speed LP state-machine mirror on 3.3V debug pins; direct Bank0 1.2V LP P/N measurement remains optional/separate.

## CSI-2 handwritten packetizer TX build

- Time: 2026-07-11 08:35:00
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Added the packetized CSI-2 TX probe under integration/product_stage_a_osr8_only_20260711 using the existing handwritten `csi2_la_packetizer.v` as the only CSI-2 packetizer. The Gowin MIPI TX Advance TLVDS IP is used only as the D-PHY/serializer. Packetizer simulation passed with 78 CSI-2 bytes matching the expected FS + RAW8 long packet + CRC + FE sequence. Gowin PnR passed and generated `impl/pnr/fpga_csi2_packet_tx_lq144.fs`; timing has 0 setup and 0 hold violated endpoints after constraining `clk_bit_400`, `clk_bit_90_400`, and `byteclk_50` from the rPLL pins. Resources: Logic 421/4608, Register 346/3756, IOLOGIC 6/100 with OSER8=3, rPLL 1/2. Pin report confirms LP pins 111..116 as LVCMOS12 Bank0 1.2V, HS pins 79..84 as LVDS25 differential outputs on 3.3V bank, and debug pins 23..30 as LVCMOS33. Remaining work: program this bitstream, USB-SPI read `VERSION=0xc6`/`BUILD_ID=0x21`, write `CTRL=0x01`, capture CH0..7/pin23..30 with DSLogic, then run ESP32-P4 CSI RX smoke at 2 lanes, 400 Mbps/lane, RAW8 64x1.

## CSI-2 packet TX board validation and P4 CSI RX smoke

- Time: 2026-07-11 08:45:06
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Programmed `integration/product_stage_a_osr8_only_20260711/impl/pnr/fpga_csi2_packet_tx_lq144.fs` through HBProbe DAPLink; SRAM programming passed with IDCODE/fs_idcode `0x1101101b`, usercode `0xa9c4`, JTAG 4MHz, and final status `0x0001f020`. USB-SPI mode0 at 1MHz passed: repeated `VERSION=0xc6`, `BUILD_ID=0x21`, idle status `0xc0`, scratch readback, and after `CTRL=0x01` status activity `0xf1/0xf9/0xc1` with frame counter changes. DSLogic U2Pro16 capture on CH0..7 / FPGA pins 23..30 passed at 500MHz with trigger CH3 rising and overflow=0; CH0 measured byteclk `49,999,749.855 Hz`, CH1 lock stayed high, and CH2/CH3/CH4 showed packet/HS enable pulses.

The initial P4 CSI RX smoke query returned Pipe error because the running HBProbe firmware did not expose the CSI RX smoke vendor request. Rebuilt and flashed `D:\hbpn\probebridge\code\hbprobe` over COM4 with `HBPROBE_ENABLE_CSI_RX_SMOKE=ON`; the status request then returned normally and DAPLink/JTAG plus USB-SPI still worked. Fixed the CSI smoke implementation to wait for `on_trans_finished`, because ESP-IDF `esp_cam_ctlr_receive()` for CSI only queues a transaction and does not wait for a frame. With the corrected smoke, 2-lane RAW8 `64x1` tests at 400, 800, and 200 Mbps all timed out with `last_error=263`, `new_trans=1`, `trans_done=0`, and `received=0`. Current blocker is therefore CSI physical/link bring-up, not USB control plumbing or FPGA packetizer debug-pin activity.

P4 CSI RX low-rate/single-lane control sweep: local ESP-IDF 6.2 `esp_hal_cam/esp32p4/mipi_csi_periph.c` starts its CSI PHY range table at 90 Mbps and covers up to 1500 Mbps. The current FPGA TX target is limited to 1000 Mbps/lane, so product sweep range is 90..1000 Mbps/lane. P4 RX control tests for 1 lane and 2 lanes at 90, 100, 150, 200, 400, 800, and 1000 Mbps all reached the expected no-input-frame timeout state with `new_trans=1`, `trans_done=0`, `received=0`. This proves single-lane configuration is accepted by the P4 driver path; it does not prove single-lane physical link because the current FPGA bitstream is not a 1-lane TX image.

## CSI-2 P4 RX Gowin IP troubleshooting

- Time: 2026-07-11 09:46:10
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Reviewed Espressif CSI driver/HAL/test app and Gowin MIPI TX docs. Added P4 CSI smoke diagnostic register snapshots in probebridge, added FPGA Gowin-IP 1-lane 100Mbps gated stop-state variant, built P4 optional smoke firmware and Gowin bitstream successfully. Board USB device is not currently visible on this Windows session, so flashing and live validation remain pending.

## CSI-2 Gowin IP 200Mbps gated P4 smoke

- Time: 2026-07-11 10:12:26
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Added 1-lane 200Mbps gated Gowin MIPI_DSI_CSI2_TX variant under integration/product_stage_a_osr8_only_20260711. PLL is 50MHz to CLKOUT 200MHz, CLKOUTP 200MHz/90deg, CLKOUTD 25MHz with FBDIV_SEL=3, ODIV_SEL=4, SDIV=8. Gowin PnR passed for fpga_csi2_gowin_ip_1lane_200m_gated_lq144.fs with 0 setup and 0 hold violated endpoints; resources Logic 991/4608, Register 762/3756, BSRAM 1/10, IOLOGIC 4/100 OSER8=2, rPLL 1/2. Programmed SRAM through HBProbe DAPLink successfully: IDCODE 0x1100481b, USERCODE 0x651c. USB-SPI readback passed: VERSION 0xc7, BUILD_ID 0x53, byteclk 25MHz, lane rate 200Mbps, RAW8 0x2a, raw packetizer hs_clk_en=1 while gated idle status keeps actual hs enables low. P4 CSI RX smoke verified gated idle LP11 stop-state at 200Mbps/1lane with stop_clk=1 and stop_d0=1. Single-shot and continuous FPGA TX both still time out on P4 with last_error=263, trans_done=0, received=0, and host/bridge error registers all 0; continuous TX makes P4 stop-state read stop_clk=0 and stop_d0=0, proving HS activity is visible to stop-state logic. DSLogic CH0..7/pin23..30 capture at 500MHz passed: CH0 byteclk 25.000000MHz, CH1 lock high, CH2 pkt_busy 7.844us, CH3 hs_clk_en continuous high, CH4 FS/RAW8/FE data-enable pulses. Updated CSI troubleshooting docs with results and next focus on SoT/HS settle/clock lane requirements or P4 CSI host/bridge/ISP path differences.

## CSI-2 2-lane 200Mbps camera-like 0x58 validation

- Time: 2026-07-11 10:56:24
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Restored the 2-lane 200Mbps camera-like CSI-2 baseline after the 0x57 HS data P/N swap experiment did not improve P4 reception. BUILD_ID is now 0x58 with HS data P->P and N->N, tx_enable reset-gating retained, and Gowin D-PHY timing A/B values retained. Gowin PnR passed with 0 setup and 0 hold violated endpoints; resources Logic 1103/4608, Register 906/3756, BSRAM 2/10, OSER8 3, rPLL 1/2. Programmed SRAM through HBProbe DAPLink successfully: IDCODE 0x1100381b, USERCODE 0x78a1. USB-SPI readback passed after the known first-read transient: VERSION 0xc7, BUILD_ID 0x58, lanes 2, byteclk 25MHz, line rate 200Mbps, RAW8, 64 bytes x 16 lines. DSLogic CH0..7 / FPGA pin23..30 capture at 500MHz passed: byteclk 25MHz, lock high, pkt_busy 103.762us, hs_clk_en continuous after trigger, and 18 hs_data_en pulses matching FS + 16 RAW8 long packets + FE. P4 CSI RX idle sees LP11 on clock/data0/data1 with frame_cfg has_hsync=0. Single-shot still times out with no packet-level errors. Continuous TX reproduces the important blocker: P4 sees clock lane HS active but reports phy_fatal=0x3 and phy=0x1, i.e. data-lane SoT/SoT-sync failure before packet decode. Current focus should move from CSI-2 packetizer format to D-PHY electrical/settle/clock-data timing or proving the P4 side with a known-good camera.

## CSI-2 2-lane 100Mbps camera-like 0x59 validation

- Time: 2026-07-11 11:11:19
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Added an independent 2-lane 100Mbps/lane camera-like CSI-2 variant under integration/product_stage_a_osr8_only_20260711 without overwriting the 0x58 200Mbps baseline. The new BUILD_ID is 0x59 and uses the 50MHz->100MHz/90deg/12.5MHz PLL, a copied 2-lane Gowin packetizer wrapper named MIPI_DSI_CSI2_TX_2LANE_100M_Top, and timing counts LPX=2, HS_PREP=2, HS_ZERO=5, HS_TRAIL=4, HS_EXIT=4. Gowin PnR passed with 0 setup and 0 hold violated endpoints; resources Logic 1089/4608, Register 871/3756, BSRAM 2/10, OSER8 3, rPLL 1/2. Programmed SRAM through HBProbe DAPLink successfully: IDCODE 0x1100381b, USERCODE 0xf293. USB-SPI readback passed after the known first-read transient: VERSION 0xc7, BUILD_ID 0x59, lanes 2, byteclk register 0x0d for 12.5MHz, lane rate 100Mbps, RAW8, 64 bytes x 16 lines. DSLogic CH0..7 / FPGA pin23..30 capture at 500MHz passed: CH0 byteclk 12.5MHz, CH1 lock high, CH2 pkt_busy 207.524us, CH3 hs_clk_en continuous after trigger, and 18 hs_data_en pulses matching FS + 16 RAW8 long packets + FE. P4 CSI RX at 100Mbps sees idle LP11 on clock/data0/data1, but single-shot still times out after one FPGA frame with phy_fatal=0x3 and phy=0x2. Continuous TX also times out; it reports phy_fatal=0x3, pkt_fatal=0x3, phy=0x3, data_id/payload_crc/ecc_corrected nonzero, and stop_d0/stop_d1 remain high while clock HS is active. True 2-lane 100Mbps therefore does not fix the link; this strengthens the D-PHY electrical/LP-HS/SoT recognition hypothesis rather than a 200Mbps-only speed-limit hypothesis.

## P4 CSI RX D-PHY debug convergence

- Time: 2026-07-11 12:41:55
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Used ESP32-P4 CSI HOST debug registers and PHY test code 0x44 with raw Gowin MIPI TX diagnostic builds 0x68-0x6B. hsfreq sweep, P4 rate changes, sync byte, data invert, lane swap, clock invert, clock/data phase swap, and clock-first entry all kept INT_ST_PHY_FATAL=0x3. RXCLKACTIVEHS is seen for the clock lane and PHY_STOPSTATE leaves LP stop during bursts. Root is now isolated to HS data-lane physical/electrical path rather than CSI-2 packetization or P4 rate/hsfreq programming.

## P4 CSI RX lane debug convergence

- Time: 2026-07-11 12:47:35
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Used ESP32-P4 CSI RX chip debug registers with FPGA 0x6A diagnostic build. With TX disabled and P4 RX active, PHY_STOPSTATE=0x10003 confirms LP11 on clock/data lanes. With P4 configured for 1 lane, enabling FPGA TX reports INT_ST_PHY_FATAL=0x1 only on lane0. With P4 configured for 2 lanes, the same TX reports INT_ST_PHY_FATAL=0x3 on lane0/lane1. PnR report for 0x6A confirms HS pins 79/80 clock, 83/84 data0, 81/82 data1 and LP pins 111..116 match the intended map. This isolates the remaining root cause to the board-level HS data-lane physical/electrical path rather than P4 lane config, hsfreq, packetizer, sync byte, or FPGA pin constraints.

## CSI lane polarity support check

- Time: 2026-07-11 13:07:01
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Rechecked ESP32-P4 TRM and ESP-IDF CSI registers/API for D-PHY polarity or data-lane mapping support. Public CSI config exposes lane count/rate plus bridge byte/word swap only; CSI host registers expose n_lanes, D-PHY reset/test/status, stopstate, rxskewcalhs, and interrupts. TRM documents RX D-PHY test code 0x44 for hsfreqrange and marks other test codes reserved. Therefore P4 has no documented D-PHY P/N polarity invert or D0/D1 lane-map compensation. Updated CSI troubleshooting doc to clarify that prior 0x6A data invert/lane byte swap does not fully prove physical HS P/N or D0/D1 port-level crossing; next validation should use FPGA MIPI TX port-level mapping variants.

## CSI lane swap scope correction

- Time: 2026-07-11 13:09:25
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Corrected the CSI troubleshooting plan: Gowin TLVDS P/N polarity is fixed by the differential pair package pins, so FPGA bitstreams should not be used to claim HS P/N swap validation. ESP32-P4 public CSI registers still expose no lane-map compensation. The only remaining FPGA-side crossing variable is complete D0/D1 lane swap, including the corresponding HS and LP lane connections at the MIPI TX IP/top-level boundary. Updated the troubleshooting document accordingly.

## Paused CSI files moved out of OSR8-only workspace

- Time: 2026-07-11 14:05:41
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Moved CSI/MIPI bring-up RTL, constraints, scripts, projects, reports, captures, logs, and board-validation notes from integration/product_stage_a_osr8_only_20260711 to integration/paused_csi_20260711_from_product_stage_a_osr8_only. The active OSR8-only workspace now retains only the SPI bridge, its testbench, the module validation plan, detailed design baseline, README, and board validation README. No Gowin build was run for this cleanup stage.

## Product Stage-A S1 register smoke pass

- Time: 2026-07-11 14:15:58
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Implemented OSR8-only S1 USB-SPI register smoke under integration/product_stage_a_osr8_only_20260711. Added pb_capture_reg_bank_20260711, LQ144 register-smoke top, self-contained simulation, constraints, Gowin project, and Gowin run script. Simulations passed for register bank, SPI bridge, and top-level SPI integration. Gowin PR passed with Logic 246/4608, Register 190/3756, no setup/hold violated endpoints, osc_50m Fmax 96.615 MHz, spi_sck Fmax 79.970 MHz; PR1014 spi_sck generic routing warning recorded as non-blocking for this slow external SPI domain. Programmed fpga_stage_a_reg_smoke_lq144.fs to FPGA SRAM through HBProbe DAPLink and completed USB-SPI board validation: VERSION=0xa8, BUILD_ID=0x31, scratch readback, legal bypass start, legal OSR8 start, reserved mode 1/2 rejected, and active guarded write rejected. Updated detailed register documentation and moved plan next step to S2 sample PLL SDIV=4 direct.

## Product Stage-A S2 PLL SDIV4 direct pass

- Time: 2026-07-11 14:31:00
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Implemented S2 sample PLL SDIV=4 direct under integration/product_stage_a_osr8_only_20260711. Added the dynamic Gowin rPLL wrapper, PLL control FSM, S2 LQ144 top, simulations, constraints, Gowin project, and run script. Fixed the PLL FSM reset so Gowin synthesis no longer reports DI0004 on `req_seen`. Simulations passed for the PLL controller and top-level SPI integration. Gowin PR passed with Logic 340/4608, Register 238/3756, rPLL 1/2, no setup/hold violated endpoints, osc_50m Fmax 84.550 MHz, spi_sck Fmax 83.846 MHz; only the known PR1014 `spi_sck_d` generic routing warning remains.

Programmed `fpga_stage_a_pll_sdiv4_lq144.fs` to FPGA SRAM through HBProbe DAPLink successfully: uploaded size 1168358 bytes with CRC 597097724, SRAM program IDCODE 285227035, USERCODE 27262. USB-SPI validation passed after a dummy first read: VERSION=0xa8, BUILD_ID=0x32, PLL_SDIV=4, and `800M_OSR1`, `400M_OSR1`, `100M_OSR8`, `5M_OSR8` profiles all wrote/read back IDSEL/FBDSEL/ODSEL/tag and relocked to STATUS0=0x01. DSLogic CH0 / FPGA pin23 PCLK captures passed with CH0 rising-edge trigger and overflow=0: 5M profile measured 4,999,949.56 Hz at 100MHz sample rate; 100M profile measured 100,000,000.00 Hz at 1GHz sample rate. Evidence is in `board_validation/2026-07-11_stage_a_pll_sdiv4_validation.md` and `board_validation/captures/`.

## Product Stage-A S3 OSR8-only lane4 pass

- Time: 2026-07-11 14:51:44
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Implemented S3 lane4 under integration/product_stage_a_osr8_only_20260711 with OSR1_BYPASS and OSR8_FILTER only. Ran S1/S2/S3 simulations; S3 lane4 sim passed including bypass, majority8, tie hold, and top valid-rate checks. Gowin PR passed for fpga_stage_a_lane4_lq144 with rPLL 1/2 and setup/hold violated endpoints 0. Programmed SRAM through P4 DAPLink and validated via USB-SPI: VERSION=0xa8, BUILD_ID=0x33, 5 MHz PLL profile, bypass and OSR8 COUNT0/LAST_BYTE0 readback, and reserved mode reject. DSLogic CH0/CH1 validated bypass byte event rate ~= PCLK and OSR8 byte event rate ~= PCLK/8. Next stage: S4 4ch raw ring with USB-SPI pointer/count/raw readback and DSLogic write-enable/block-commit validation.

## Product Stage-A S4 4ch raw ring pass

- Time: 2026-07-11 16:33:20
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Implemented S4 4ch raw ring under integration/product_stage_a_osr8_only_20260711 with OSR1_BYPASS and OSR8_FILTER only. Added pb_block_descriptor_fifo_20260711, pb_raw_ring_4ch_20260711, S4 LQ144 top, simulations, constraints, Gowin project, and build script. S1/S2/S3 regression simulations passed, and S4 simulations passed for raw ring write pointer/channel-major raw word/block commit/drop plus top-level SPI smoke: bypass_count=9999, osr8_count=1249, partial_drop=15. Gowin PR passed for fpga_stage_a_raw_ring_lq144 with Logic 687/4608, Register 707/3756, BSRAM 1/10, rPLL 1/2, setup/hold violated endpoints 0. Programmed SRAM through P4 DAPLink successfully: expected_size=1773030, crc32=3759580874, idcode=285227035, usercode=51071. USB-SPI validation passed: VERSION=0xa8, BUILD_ID=0x34, bypass and OSR8 raw ring count/pointer/block/status/raw word readback, partial-channel drop, and reserved mode reject. DSLogic CH0..CH3 captures passed at 100MHz: bypass CH0 PCLK 4.999949MHz, CH1/CH2 toggles 2.499987MHz, CH3 block toggle 39.062kHz; OSR8 CH0 PCLK 4.999975MHz, CH1/CH2 toggles 312.498kHz, CH3 block toggle 4.883kHz. Next stage: S5 4ch Stage-A top integration and board validation.

## Correction: S4 raw-ring 5MHz smoke is not product-rate bypass validation

- Time: 2026-07-11 16:38:03
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Clarified S4 raw-ring board-validation wording after review. The 5MHz PCLK capture was a low-speed functional smoke inherited from the S3 5M profile, used to validate raw-ring write/drop/block-commit plumbing via USB-SPI and DSLogic. It is not the product OSR1_BYPASS minimum-rate validation. Per the detailed design, the lowest product bypass profile is hardware_sample_rate=160MS/s with FCLK=80MHz and PCLK=20MHz. Product-rate bypass validation remains required before bypass throughput can be considered validated.

## S4 supplemental 160MS bypass product-rate validation

- Time: 2026-07-11 16:45:50
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Updated S4 raw-ring debug mapping so DSLogic can observe both product clocks: CH0/pin23=FCLK, CH1/pin24=PCLK, CH2/pin25=lane valid toggle, CH3/pin26=raw ring write toggle, CH4/pin27=block commit toggle. Re-ran S4 simulation successfully and rebuilt fpga_stage_a_raw_ring_lq144; Gowin PR passed with Logic 699/4608, Register 706/3756, BSRAM 1/10, rPLL 1/2, setup/hold violated endpoints 0. Programmed SRAM through P4 DAPLink successfully with crc32=3467363308 and usercode=24156. Configured product minimum OSR1_BYPASS profile over USB-SPI: hardware_sample_rate=160MS/s, FCLK=80MHz, PCLK=20MHz, PLL IDSEL=0x3b, FBDSEL=0x38, ODSEL=0x3c, SDIV=4; readback and relock passed. DSLogic U2Pro16 capture at 1GHz on CH0..CH4 with CH0 rising trigger passed with triggers=1 overflow=0: FCLK=79,999,639.79Hz, PCLK=19,999,899.94Hz, lane valid toggle=9,999,949.97Hz, ring write toggle=9,999,949.97Hz, block commit toggle=156,249.22Hz. Updated S4 validation report and module plan; S4 now includes product-rate bypass validation, not only low-speed smoke.

## Product Stage-A S5 4ch Stage-A top pass

- Time: 2026-07-11 17:01:55
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Implemented S5 4ch Stage-A top under integration/product_stage_a_osr8_only_20260711 with BUILD_ID=0x35. Added pb_stage_a_4ch_top_20260711, S5 simulation, constraints, Gowin project, and Gowin run script; parameterized the S4 raw-ring top build id without changing default S4 behavior. S1-S5 simulations passed, including the new S5 top smoke for bypass, OSR8, partial drop, and reserved-mode reject. Gowin PR passed for fpga_stage_a_4ch_lq144 with Logic 702/4608, Register 706/3756, BSRAM 1/10, setup/hold violated endpoints 0, and capture_pclk_5m Fmax 87.212MHz. Programmed SRAM through P4 DAPLink successfully with expected_size=1773030, crc32=2138071203, idcode=285227035, usercode=35867. USB-SPI validation passed at hardware SPI mode 0, 1MHz: VERSION=0xa8, BUILD_ID=0x35, default profile readback, 160MS/s bypass, 20MS/s OSR8, 5MS/s OSR8, reserved mode reject, and partial-channel drop. DSLogic U2Pro16 captures at 1GHz on CH0..CH4 with CH0 rising trigger passed for all three profiles: 160MS/s bypass FCLK=79.999599MHz PCLK=19.999899MHz, 20MS/s OSR8 FCLK=79.999599MHz PCLK=19.999899MHz, and 5MS/s OSR8 FCLK=19.999899MHz PCLK=4.999974MHz; lane/write/block toggle ratios match the design. Updated S5 board validation report, README, module validation plan, and detailed design. Next stage is S6 16ch capture group top.

## Product Stage-A S6 16ch capture group pass

- Time: 2026-07-11 17:17:56
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Implemented S6 16ch capture group top under integration/product_stage_a_osr8_only_20260711 with BUILD_ID=0x36. Added pb_capture_reg_bank_16ch_20260711, pb_stage_a_4ch_group_20260711, pb_stage_a_16ch_capture_top_20260711, S6 simulation, constraints, Gowin project, and Gowin run script. S1-S6 simulations passed; S6 top simulation covered all-groups bypass, all-groups OSR8, group2-only mask, partial group0 drop, and reserved-mode reject. Gowin PR passed for fpga_stage_a_16ch_capture_lq144 with Logic 1674/4608, Register 2032/3756, BSRAM 4/10, setup/hold violated endpoints 0, and capture_pclk_5m Fmax 62.001MHz. Programmed SRAM through P4 DAPLink successfully with expected_size=1773030, crc32=733537136, idcode=285227035, usercode=1071. USB-SPI validation passed at hardware SPI mode 0, 1MHz: VERSION=0xa8, BUILD_ID=0x36, 20MS/s OSR8 all 16 channels across groups 0..3, 160MS/s bypass group2-only, partial group0 drop, and reserved mode reject. DSLogic U2Pro16 captures at 1GHz on CH0..CH4 with CH0 rising trigger passed for 20MS/s OSR8 all16 selected group0 and 160MS/s bypass selected group2; FCLK/PCLK and valid/write/block toggle ratios match the design. Updated S6 board validation report, README, board README, module validation plan, and detailed design. Next stage is S7 replay encoder and frame FIFO.

## Product Stage-A S7 replay frame FIFO pass

- Time: 2026-07-11 17:58:39
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Implemented S7 replay encoder and 2048-word frame FIFO under integration/product_stage_a_osr8_only_20260711 with BUILD_ID=0x37. Frame FIFO full/overflow now drives force_stop into the capture register bank so sampling stops in hardware; restart requires FRAME_CTRL.clear. S7 simulation passed including descriptor pop, 3-word frame write, slot release, FIFO clear, and overflow-stop; S6 regression simulation also passed after adding the force_stop port. Gowin PR passed for fpga_stage_a_frame_lq144 with Logic 2293/4608, Register 2792/3756, BSRAM 8/10, rPLL 1/2, and setup/hold violated endpoints 0. Programmed SRAM through P4 DAPLink with bitstream size 1773030 bytes, CRC32 0x1c13e33f, IDCODE 0x1100481b, USERCODE 0x68e5. USB-SPI validation passed for 20MS/s OSR8 all16, 160MS/s bypass group2, frame pop/readback, FIFO clear, reserved mode reject, and overflow-stop with STATUS0=0x11, FRAME_STATUS=0x76, FRAME_LEVEL=2048. DSLogic 1GS captures verified FCLK/PCLK, descriptor pop, frame write, slot release, and overflow/full seen to capture-active falling in 79 ns. Updated board validation report, README, module plan, and detailed design register section. Next risk is BSRAM budget because S7 uses 8 of 10 blocks.

## Product Stage-A S8 frame FIFO RAW/RLE mix SPI readback pass

- Time: 2026-07-11 18:35:04
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Implemented the minimum SPI-verifiable RAW/RLE mix frame format in integration/product_stage_a_osr8_only_20260711. RAW frames remain f7/e1/raw; MIX frames are f7/e2/mix01/mix23 with u16 slots {value,len_minus1} and rle_mask selecting RLE slots. Added self-contained validate_stage_a_frame_mix_spi.py to pop frame FIFO over hardware USB-SPI and decode/check RAW and MIX payloads. Simulation passed: bypass RAW frame checked over SPI pop, OSR8 MIX frame checked with rle_mask=0xe and tokens 0x003f/0xff3f/0x003f, overflow-stop coverage retained. Gowin PR passed with Logic 2472/4608, Register 2796/3756, BSRAM 8/10, rPLL 1/2, setup/hold violated endpoints 0, osc_50m Fmax 65.928 MHz, spi_sck Fmax 78.736 MHz, capture_pclk_20m Fmax 69.206 MHz. Programmed SRAM with CRC32 0x28899608 and USERCODE 0x49be. USB-SPI FIFO readback validation passed in a non-full FIFO run: bypass raw_word=0x7261503f, osr8 mix_meta=0xe20e0001, mix_word01=0x003f5500, mix_word23=0x003fff3f. After an extra clean rerun attempt, the ESP32-P4 USB vendor request handler stopped responding while the device still enumerated; record this as a P4 USB/firmware recovery issue before the next board session, not as an S8 format failure. Next implementation step is replacing the S8 summary-byte RLE source with real raw-ring block scan and multi-run RLE descriptors.

## Product Stage-A S9 dual encoder FIFO and P4 USB-SPI recovery pass

- Time: 2026-07-11 19:24:42
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Scope: corrected Stage-A frame architecture from S8 one global 2048x32 frame FIFO to S9 product target with 2 replay encoders and 2 independent 512x32 frame FIFOs. encoder0 handles group0/group1; encoder1 handles group2/group3; GROUP_SEL[1] selects FRAME_* readback. Any frame FIFO full or overflow now asserts hardware force_stop.\n\nP4 root cause and fix: HBPROBE_REQ_FPGA_SPI_XFER previously executed hardware SPI synchronously inside the TinyUSB control-transfer callback, so an ESP-IDF SPI polling stall blocked the USB control endpoint and caused later vendor requests to time out. Moved USB-SPI transfer execution to an fpga_spi worker task pinned to core1 priority 14, below TinyUSB priority 15, with bounded control callback wait and host-visible worker status. Reflashed ESP32-P4 via COM4 USB JTAG/serial. Post-validation status showed xfer=4047, timeouts=0, busy_rejects=0.\n\nRTL/docs/scripts: pb_stage_a_frame_top_20260711 BUILD_ID=0x38, two replay encoders, two DEPTH_LOG2=9 frame FIFOs, frame status/readback mux by GROUP_SEL[1]. pb_capture_reg_bank_16ch_20260711 force_stop now clears capture_active without blocking non-start register writes. validate_stage_a_frame_mix_spi.py now checks encoder0 group0 and encoder1 group2 in bypass and OSR8 MIX modes.\n\nSimulation: run_stage_a_frame_sim.ps1 PASS tb_pb_stage_a_frame_top_20260711 bypass_g0=00 g1=40 g2=80 g3=c0 frame_words=512 releases=19. run_stage_a_16ch_capture_sim.ps1 PASS tb_pb_stage_a_16ch_capture_top_20260711 bypass_g0=00 g1=40 g2=80 g3=c0.\n\nGowin: run_gowin_stage_a_frame_lq144.ps1 generated fpga_stage_a_frame_lq144.fs. Logic 2832/4608 62%, Register 3020/3756 81%, BSRAM 6/10 60%, I/O 14/120, rPLL 1/2, setup/hold violated endpoints 0, osc_50m Fmax 63.678 MHz. Resource hierarchy confirms four raw-ring BSRAM plus one BSRAM per encoder FIFO.\n\nBoard validation: programmed SRAM bitstream CRC32 0x00dedb70, IDCODE 0x1100481b, USERCODE 0x2b43. validate_stage_a_frame_mix_spi.py --bypass-ms 0 --osr8-ms 0 --max-words 512 --json passed: VERSION=0xa8, BUILD_ID=0x38, bypass encoder0 group0, bypass encoder1 group2, OSR8 MIX encoder0 group0, OSR8 MIX encoder1 group2 all returned valid frame headers and payload words.\n\nCurrent conclusion: S9 matches the product frame FIFO requirement better than S7/S8: two encoder-owned frame FIFOs, frame FIFO overflow stops sampling in hardware, and BSRAM is reduced from 8/10 to 6/10.

## Product Stage-A S9 resource risk audit

- Time: 2026-07-11 20:51:55
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Current S9 dual-encoder frame bitstream is functionally useful but not a safe product resource baseline. PNR resource ladder: S1 reg smoke 246 logic / 190 register; S2 PLL 340 / 238; S3 lane4 390 / 304; S4 raw ring 699 / 706 / 1 BSRAM; S6 16ch capture 1674 / 2032 / 4 BSRAM; S9 frame 2832 / 3020 / 6 BSRAM. Register usage is 81%, which is over the proposed product hard-stop threshold.\n\nRoot cause: synthesis hierarchy shows about 1188 direct top-level registers, mostly from verification-only full-width group status CDC: group count/ptr/block/status/drop/overflow/last_word/raw_word/desc_level/desc_ovf are all double-synchronized into sys_clk for USB-SPI observability. This costs roughly 700-1000 registers and is not a robust final multi-bit CDC structure. Other hotspots are two generic 4-group replay encoders, about 539 registers total, and raw-ring debug/status counters.\n\nDecision: do not continue adding product features on top of S9. Add S10 resource_lean_frame stage first. Target <=70% register hard stop, <=60% register preferred, BSRAM <=6/10. S10 should remove full verification CDC, keep only product-min status/frame readback/overflow-stop, specialize replay encoder for 2 groups per instance, and parameterize or remove raw-ring debug counters/readback. Audit written to integration/product_stage_a_osr8_only_20260711/docs/2026-07-11_stage_a_resource_risk_audit_cn.md.

## Product Stage-A S10 lean single encoder 125MHz attempt

- Time: 2026-07-11 21:27:58
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Implemented S10 BUILD_ID=0x39 as a resource-lean single-encoder frame architecture. Added pb_fast_clock_125_20260711 using the second rPLL, pb_frame_async_fifo_20260711 for fast-clock write and USB-SPI sys-clock read, pb_stage_a_frame_lean_top_20260711, ModelSim runner script, S10 gprj/constraints/Gowin script, and S10 testbench.\n\nModelSim/Questa was not found on this machine via PATH/common directories; added scripts/run_stage_a_frame_lean_modelsim.ps1 with -ModelSimBin support. Long S10 system simulation should run in ModelSim, not vvp. I only used iverilog -tnull for quick syntax/elaboration, which passed.\n\nGowin PR completed for fpga_stage_a_frame_lean_lq144. Final S10 resource after preserving raw-ring BSRAM via selected raw readback: Logic 2360/4608 52%, Register 2433/3756 65%, BSRAM 5/10 50%, I/O 14/120, rPLL 2/2. Compared with S9 2832/4608 62%, 3020/3756 81%, 6/10 BSRAM, S10 proves lean CDC + single encoder materially improves resource viability.\n\nTiming: capture_pclk_20m passes with Actual Fmax 59.020 MHz. fast_125m does not pass: Actual Fmax 75.458 MHz, 387 setup-violated endpoints, TNS -1104.874. Worst paths are inside the old generic pb_replay_encoder_20260711 FSM/pending/RLE logic. Current generic encoder cannot be used at 125 MHz without pipelining/specialization. Next step should be either a pipelined 2/3-stage encoder for 125 MHz, or a 75/80 MHz fast-clock variant if 2.4-2.56 Gbit/s frame FIFO write bandwidth is sufficient.

## S10 lean frame 80MHz ModelSim and PR pass

- Time: 2026-07-11 21:52:52
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Implemented S10 BUILD_ID=0x3a resource-lean single replay encoder frame path under integration/product_stage_a_osr8_only_20260711. Added pb_fast_clock_80_20260711 with rPLL IDIV=5 FBDIV=8 ODIV=8, pipelined pb_replay_encoder_pipe_20260711 commit polling, and registered-full pb_frame_async_fifo_20260711. ModelSim run using C:\intelFPGA\20.1\modelsim_ase\win32aloem passed RAW group0/group2, OSR8 MIX group0/group2, FIFO full force-stop, and reserved mode reject. Gowin PR passed: Logic 2213/4608 49%, Register 2452/3756 66%, BSRAM 5/10, rPLL 2/2, capture_pclk_20m Actual Fmax 65.247 MHz, fast_80m Actual Fmax 89.219 MHz, setup/hold violated endpoints 0. 125MHz remains rejected for now after previous fast_125m timing failures; 80MHz gives 2.56Gbps frame write bandwidth and is the current board-validation candidate.

## S10 resource-lean frame board validation

- Time: 2026-07-11 22:31:21
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Completed S10 BUILD_ID=0x3a validation. ModelSim passed with frame_words=514 and releases=22. Gowin PR passed with Logic 2214/4608, Register 2458/3756, BSRAM 5/10, rPLL 2/2, no setup/hold violations, capture_pclk_20m Fmax 77.051 MHz, fast_80m Fmax 85.232 MHz. Reflashed existing P4 hbprobe firmware through COM4 to recover a stuck USB control endpoint, then reprogrammed FPGA SRAM with CRC32 0x5e70aa9f, idcode 0x1100481b, usercode 0x7d03. USB-SPI validation passed bypass RAW group0/group2, OSR8 MIX group0/group2, FIFO full stop, clear, and post-overflow restart. DSLogic final capture measured CH0 FCLK 79.999687 MHz, CH1 PCLK 20.000000 MHz, CH2 fast clock 79.999687 MHz, frame full to capture inactive 85 ns, no underflow. Recorded future parallel sim/PR strategy guidance with independent impl/pnr_* directories.

## S10 resource feasibility risk update

- Time: 2026-07-11 22:37:17
- Repo: `D:\hbpn\gw1nlv4qn88_frontend`

Corrected S10 resource interpretation after checking fpga_stage_a_frame_lean_lq144.rpt.txt. Although Logic is 2214/4608 49% and Register is 2458/3756 66%, PnR reports CLS 1882/2304 82%, LW clock 8/8, and rPLL 2/2. This means S10 is a functionally validated baseline, not a safe resource baseline for adding MIPI CSI TX packetizer/DPHY and SPI-to-SWD/JTAG. Updated the resource audit, module validation plan, and S10 board report to require an S11 product resource feasibility gate with MIPI TX IP shell, packetizer stub, minimal SPI-to-SWD/JTAG shift engine, debug removal, and independent impl/pnr_s11_* directories.
