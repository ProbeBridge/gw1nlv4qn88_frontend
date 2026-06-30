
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
