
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
