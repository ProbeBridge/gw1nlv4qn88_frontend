# ESP32-P4 CSI RX and Gowin FPGA CSI TX Assessment

Date: 2026-06-28
Repo: `D:\hbpn\gw1nlv4qn88_frontend`

## Scope

This note evaluates using MIPI CSI-2 instead of PARLIO to stream compressed LA frames from the GW1N-LV4 QN88 FPGA to ESP32-P4.

Current proposed direction:

- FPGA transmits CSI-2 frames.
- ESP32-P4 receives those frames through its MIPI CSI RX interface.
- LA payload is treated as byte data inside CSI-2 long packets, not as real camera pixels.
- The existing LA capture/RLE/frame generation pipeline remains conceptually the producer.

The current FPGA-to-P4 path should use Gowin MIPI DSI/CSI-2 Transmitter IP plus MIPI D-PHY TX Advance IP. The Gowin DSI/CSI-2 Receiver IP and MIPI RX Advance IP were also archived for future loopback or reverse-direction tests, but they are not in the main FPGA-to-P4 datapath.

## Sources Added

ESP32-P4 documents:

- `download/esp32p4/esp32-p4_datasheet_en.pdf`
- `download/esp32p4/esp32-p4_technical_reference_manual_en.pdf`
- `download/esp32p4/esp32p4_hardware_design_guidelines.pdf`
- `download/esp32p4/idf_stable_esp32p4_camera_driver.html`
- Extracted text under `download/text/`

ESP-IDF:

- Full shallow ESP-IDF clone: `download/esp-idf`
- Clone branch: `master`
- Clone commit: `fa8039b5`
- This full clone is intentionally ignored by git because it is a large external repo cache.
- Committable CSI/DMA source snapshot: `download/esp32p4/idf_csi_snapshot/`

Gowin MIPI documents:

- `download/gowin_mipi/IPUG948E_Gowin_MIPI_DPHY_RX_TX_Advance_User_Guide.pdf`
- `download/gowin_mipi/IPUG1037E_Gowin_MIPI_DSI_CSI2_Transmitter_User_Guide.pdf`
- `download/gowin_mipi/IPUG1036E_Gowin_MIPI_DSI_CSI2_Receiver_User_Guide.pdf`
- Extracted text under `download/text/`

Installed Gowin IP metadata snapshot:

- `download/gowin_mipi/installed_ip_snapshot/mipi_tx.ipspec`
- `download/gowin_mipi/installed_ip_snapshot/mipi_rx.ipspec`
- `download/gowin_mipi/installed_ip_snapshot/dsicsi2tx.ipspec`
- `download/gowin_mipi/installed_ip_snapshot/dsicsi2rx.ipspec`
- Small installed help HTML files for the same IPs

Official online references checked:

- Espressif ESP32-P4 datasheet: `https://documentation.espressif.com/esp32-p4_datasheet_en.pdf`
- Espressif ESP32-P4 TRM: `https://documentation.espressif.com/esp32-p4_technical_reference_manual_en.pdf`
- ESP-IDF camera controller docs: `https://docs.espressif.com/projects/esp-idf/en/stable/esp32p4/api-reference/peripherals/camera_driver.html`
- ESP-IDF CSI driver source: `https://github.com/espressif/esp-idf/blob/master/components/esp_driver_cam/csi/src/esp_cam_ctlr_csi.c`
- Gowin MIPI D-PHY RX/TX Advance IP: `https://www.gowinsemi.com/en/support/ip_detail/59/`
- Gowin MIPI DSI/CSI-2 Transmitter IP: `https://www.gowinsemi.com/en/support/ip_detail/144/`
- Gowin MIPI document database: `https://www.gowinsemi.com/en/document/main/database/?support_search=MIPI`

## ESP32-P4 CSI RX Capability

Document-backed facts:

- ESP32-P4 has one MIPI CSI interface.
- The CSI RX side is CSI-2 compliant and D-PHY v1.1 compliant.
- It has one clock lane and two data lanes.
- Each data lane supports 80 Mbps to 1.5 Gbps.
- Datasheet summary lists `2-lane x 1.5 Gbps`.
- Supported standard input formats include RGB888, RGB666, RGB565, YUV422, YUV420, RAW8, RAW10, and RAW12.
- Dedicated CSI pins are 42 through 48.
- `VDD_MIPI_DPHY` recommended operating voltage is 2.25 V to 2.75 V, typical 2.5 V.
- Hardware design guidelines require a 4.02 kOhm pulldown resistor on `CSI_REXT` and recommend reserving 0 Ohm series resistors on MIPI communication lines.

Raw physical bandwidth:

- 2 lanes * 1.5 Gbps = 3.0 Gbps raw lane rate.
- 3.0 Gbps / 8 = 375 MB/s raw byte rate before CSI-2 packet overhead.
- For long packets with large payloads, FS/FE short packets, packet header, ECC, and CRC overhead are small.

Practical bandwidth conclusion:

- The P4 CSI physical limit is about 375 MB/s raw.
- A first reliable engineering target should be 2 lanes at 800 Mbps/lane to 1.0 Gbps/lane, i.e. about 200 to 250 MB/s raw.
- After link stability and software buffering are proven, test 1.2 Gbps/lane and then 1.5 Gbps/lane, i.e. about 300 to 375 MB/s raw.
- The user-provided P4 benchmark of internal SRAM DMA2D to 32 MB PSRAM at 600 to 700 MB/s is above the CSI physical limit. Based on that benchmark, the PSRAM copy path should not be the first bottleneck if the CSI RX frame buffers and DMA2D staging are designed correctly.

## ESP-IDF Driver Findings

Relevant files in the committed source snapshot:

- `download/esp32p4/idf_csi_snapshot/components/esp_driver_cam/csi/include/esp_cam_ctlr_csi.h`
- `download/esp32p4/idf_csi_snapshot/components/esp_driver_cam/csi/src/esp_cam_ctlr_csi.c`
- `download/esp32p4/idf_csi_snapshot/components/esp_hal_cam/esp32p4/mipi_csi_periph.c`
- `download/esp32p4/idf_csi_snapshot/components/esp_hal_cam/include/hal/mipi_csi_types.h`
- `download/esp32p4/idf_csi_snapshot/components/esp_hal_dma/esp32p4/include/hal/dw_gdma_ll.h`

Key implementation details:

- `MIPI_CSI_HOST_LL_LANE_NUM_MAX` is 2.
- `soc_mipi_csi_phy_pll_ranges[]` includes a final 1450 to 1500 Mbps entry.
- `esp_cam_ctlr_csi_config_t` exposes:
  - `h_res`
  - `v_res`
  - `data_lane_num`
  - `lane_bit_rate_mbps`
  - `input_data_color_type`
  - `output_data_color_type`
  - custom `data_type.bits_per_pixel`
  - custom `data_type.data_type_min`
  - custom `data_type.data_type_max`
  - `queue_items`
  - buffer/swap flags
- Custom CSI-2 data types are defined as `0x30..0x37`.
- If `data_type.bits_per_pixel` is non-zero, the driver uses the custom bpp and configured data type range instead of the standard color type path.
- If custom bpp is used, the bridge color conversion path is bypassed.
- The CSI bridge data source for DW-GDMA is `MIPI_CSI_BRG_MEM_BASE`.
- DW-GDMA transfers use fixed source, incrementing destination, and 64-bit transfer width.
- The driver computes the frame buffer size from `h_res * v_res * out_bpp / 8`.
- The driver computes `csi_transfer_size` from `h_res * v_res * in_bpp / 64`, so our frame shape should be 64-bit aligned.

Recommended P4 receive mode for LA frames:

- Use custom data type `0x30` with `bits_per_pixel = 8`, or RAW8 if custom DT causes any compatibility issue.
- Set `input_data_color_type` / `output_data_color_type` only for the RAW8 fallback path.
- Make each CSI frame a fixed-size byte container:
  - `h_res * v_res = fixed_frame_container_bytes`
  - `bits_per_pixel = 8`
  - payload padded to 64-bit alignment
- Put the real LA frame length, sequence number, overflow flags, dropped-frame counter, sample clock metadata, and CRC in the first bytes of the payload.
- Treat CSI frame padding as invalid payload after `payload_len`.

Recommended P4 memory path:

- First bring-up: CSI RX DW-GDMA into a small ring of DMA-capable internal SRAM frame containers, then DMA2D/copy into the 32 MB PSRAM capture ring.
- Later optimization: test direct `MALLOC_CAP_SPIRAM | MALLOC_CAP_DMA` destination buffers, because `esp_cam_ctlr_alloc_buffer()` documents SPIRAM DMA-capable allocation. Direct PSRAM RX should be accepted only after sustained max-rate tests with CRC and dropped-frame accounting.
- `queue_items` should be greater than 1 for sustained capture, and callbacks should recycle frame containers without blocking.

## Gowin FPGA CSI IP Findings

MIPI D-PHY RX/TX Advance IP:

- Supports D-PHY TX 8:1 and 16:1 modes.
- Supports IO types ELVDS, TLVDS, and MIPI IO.
- D-PHY TX single-lane line rate is documented as 80 Mbps to 2000 Mbps, subject to device datasheet and the Gowin MIPI capability white paper.
- D-PHY RX single-lane line rate is documented as 80 Mbps to 1600 Mbps, subject to device.
- TX 8:1 mode is listed for the GW1N series.
- TX MIPI IO support table includes GW1N family variants such as GW1N-2, GW1N-9, and related variants. The installed `mipi_tx.ipspec` declares `GW1N-*` supported.
- TLVDS TX is listed for all Gowin devices except GW1N-1S, GW1NZ-1, and GW1NZ-1C.
- ELVDS TX is listed for all Gowin devices.

MIPI DSI/CSI-2 Transmitter IP:

- Receives byte-aligned data and sync/control signals, generates DSI/CSI-2 packets, and drives MIPI D-PHY TX Advance.
- Supports CSI-2 v1.1.
- Supports 1, 2, 3, or 4 D-PHY TX data lanes.
- Supports 8:1 and 16:1 D-PHY modes.
- Supports different DT and VC values.
- Generates packet header ECC.
- Can generate long-packet CRC.
- Supports continuous clock mode; non-continuous clock mode is not currently supported.
- In CSI-2 mode, `I_FV_START` triggers an FS short packet and `I_FV_END` triggers an FE short packet.
- `I_WC[15:0]` supplies the long-packet byte count and `I_DT[5:0]` supplies data type.
- In 2-lane 8:1 mode, `I_DATA` is 16 bits wide and `I_BYTE_CLK` is lane bit rate / 8.
- Public resource example on GW2A-18 for DSI 8:1 2-lane is 883 LUT, 406 REG, 4 SSRAM, and 2 BSRAM. CSI-2 mode on LV4 must be measured by actual generation and PnR.
- The installed `dsicsi2tx.ipspec` declares `GW1N-*` supported.

MIPI DSI/CSI-2 Receiver IP:

- Archived for future loopback/reverse testing.
- Extracts CSI-2/DSI packet header and payload from D-PHY RX byte data.
- Supports 1, 2, 3, or 4 D-PHY RX lanes and 1:8 or 1:16 mode.
- Public resource example on GW2A-18 for 1:8 2-lane is 199 LUT and 175 REG, not including D-PHY RX Advance.
- Not required for the primary FPGA-to-P4 TX datapath.

## Main Risk: QN88 MIPI Electrical / Package Feasibility

The documents and installed IP metadata are enough to say the Gowin IP family supports GW1N and CSI-2 TX is plausible.

They are not enough to say the current GW1N-LV4 QN88 board can electrically close a 2-lane 1.5 Gbps MIPI link.

Items that require exact-device validation:

- Whether the selected QN88 pins and banks can use true MIPI IO mode for the needed clock lane and two data lanes.
- If true MIPI IO is not available or hard to route, whether TLVDS/ELVDS soft MIPI implementation can interoperate with ESP32-P4 CSI RX at the required rate and signal levels.
- Whether the board can meet MIPI D-PHY routing constraints: 100 Ohm differential impedance, short/length-matched pairs, low discontinuity, correct common-mode behavior, and proper P4 `VDD_MIPI_DPHY`/`CSI_REXT`.
- Whether GW1N-LV4 speed grade and selected IO pins can close the D-PHY TX byte-clock/serializer timing at target lane rate.

Conservative position:

- CSI is attractive because its P4-side physical bandwidth is about 4.7x the current 80 MB/s PARLIO assumption.
- CSI should be treated as a high-risk/high-reward interface until a QN88 IP generation and board-level MIPI TX probe pass.
- If QN88 true MIPI IO is not feasible, the alternatives are:
  - keep PARLIO as the guaranteed path,
  - move to a MIPI-capable package/device,
  - add an external bridge/serializer,
  - or run a lower-rate TLVDS/ELVDS soft-MIPI experiment and accept that it may not reach the 1.5 Gbps/lane target.

## Proposed FPGA Architecture

Keep the existing compression side conceptually unchanged:

```text
IDES-equivalent parallel samples
  -> channel/sample transpose
  -> raw ping-pong or streaming RLE input stage
  -> per-channel RLE encoder
  -> frame builder with headers
  -> frame FIFO
```

Replace or augment the current output side:

```text
frame FIFO
  -> CSI frame containerizer
  -> byte/word packer
  -> Gowin MIPI DSI/CSI-2 TX IP, CSI-2 mode
  -> Gowin MIPI D-PHY TX Advance, 2-lane 8:1 mode
  -> ESP32-P4 MIPI CSI RX pins
```

Recommended FPGA choices:

- Start with 2-lane, 8:1 D-PHY mode.
- Start lane rate at 800 Mbps/lane.
- Use `I_DATA[15:0]` at `I_BYTE_CLK = lane_rate / 8`.
  - 800 Mbps/lane -> 100 MHz byte clock, 200 MB/s aggregate byte payload before overhead.
  - 1000 Mbps/lane -> 125 MHz byte clock, 250 MB/s aggregate.
  - 1200 Mbps/lane -> 150 MHz byte clock, 300 MB/s aggregate.
  - 1500 Mbps/lane -> 187.5 MHz byte clock, 375 MB/s aggregate.
- Use data type `0x30` for custom byte payload if P4 custom DT path is accepted; otherwise use RAW8.
- Keep VC at 0. ESP32-P4 ignores CSI virtual channel numbers.
- Enable packet CRC in the Gowin TX IP for link error detection.
- Use fixed-size CSI frame containers and pad unused bytes.
- Keep overflow and truncation information in the LA frame header. CSI itself has no backpressure to the FPGA.

Suggested LA frame header inside CSI payload:

```text
magic
version
header_len
seq
sample_clock_hz
active_channel_mask
trigger_sample_index
payload_len
container_len
flags: overflow, truncated, rle_error, fifo_drop, rate_limited
lost_frame_count
fpga_timestamp
payload_crc32
reserved
```

Frame FIFO policy:

- CSI TX is still a one-way streaming interface.
- The FPGA must never rely on P4 backpressure.
- If the frame FIFO cannot accept a completed compressed frame, emit the next available frame with overflow/drop counters set.
- If one CSI container is too small for a compressed frame, either split across multiple CSI frames with continuation flags or truncate with a header flag. For initial bring-up, fixed-size truncation is simpler and easier to validate.

Clocking / CDC:

- Keep capture/RLE in the capture/parallel-output clock domain.
- Keep CSI TX packetizer in `I_BYTE_CLK` domain.
- Cross domains through an async frame FIFO or a packetized async FIFO.
- Do not run RLE at MIPI lane bit rate.
- Do not expose raw fclk control paths directly into the CSI byte-clock domain.

## P4 Software Plan

Initial receive configuration:

```c
esp_cam_ctlr_csi_config_t csi_config = {
    .ctlr_id = 0,
    .h_res = FRAME_CONTAINER_WIDTH_BYTES,
    .v_res = FRAME_CONTAINER_LINES,
    .data_lane_num = 2,
    .lane_bit_rate_mbps = 800,
    .data_type = {
        .bits_per_pixel = 8,
        .data_type_min = 0x30,
        .data_type_max = 0x30,
    },
    .queue_items = 3,
    .bk_buffer_dis = 1,
};
```

Notes:

- Make `FRAME_CONTAINER_WIDTH_BYTES * FRAME_CONTAINER_LINES` equal the fixed CSI payload container size.
- Make the container size 64-bit aligned.
- Use callback-based receive/recycle.
- Parse the LA header after each completed transaction.
- CRC check every frame during bring-up.
- Record CSI RX error interrupts, DMA underrun/overrun, sequence gaps, and payload CRC failures.

## Recommended Validation Steps

1. Generate Gowin MIPI DSI/CSI-2 TX and MIPI TX Advance IP for exact target `GW1N-LV4QN88C6/I5`.
2. First generate 2-lane 8:1 at 800 Mbps/lane with MIPI IO if available.
3. If MIPI IO generation fails or pin placement is impossible, repeat with TLVDS/ELVDS only as an experiment and do not assume P4 interoperability.
4. Build a minimal FPGA TX probe that sends a fixed CSI-2 custom-DT byte pattern with sequence number and CRC.
5. Build an ESP32-P4 IDF test app using `esp_cam_ctlr_csi` custom 8bpp data type and a 3+ buffer receive ring.
6. Validate at 800 Mbps/lane for at least several minutes with zero sequence gaps and zero CRC failures.
7. Repeat at 1000, 1200, and 1500 Mbps/lane.
8. Only after fixed-pattern link stability, reconnect the real `frame FIFO -> CSI containerizer` path.
9. Run sustained LA capture tests with overflow flags intentionally induced and verified on the PC side.
10. Keep PARLIO as the known fallback until CSI link stability and board SI are proven.

## Bottom Line

CSI is a strong candidate for the high-bandwidth FPGA-to-P4 frame link:

- ESP32-P4 CSI RX physical limit is 2 lanes at 1.5 Gbps/lane, about 375 MB/s raw.
- The user-provided 600 to 700 MB/s P4 DMA2D-to-PSRAM result is comfortably above that physical limit.
- ESP-IDF exposes enough CSI configuration to receive fixed byte containers as custom 8bpp CSI frames.
- Gowin provides CSI-2 TX and D-PHY TX IP with GW1N-family support in installed metadata and public docs.

The decision blocker is not P4 bandwidth. The decision blocker is whether the current GW1N-LV4 QN88 package, selected pins, and PCB can implement a reliable MIPI D-PHY TX link to ESP32-P4 at the desired lane rate.

The next engineering task should be an exact-QN88 Gowin IP generation plus minimal PnR/link probe before redesigning the full LA output path around CSI.
