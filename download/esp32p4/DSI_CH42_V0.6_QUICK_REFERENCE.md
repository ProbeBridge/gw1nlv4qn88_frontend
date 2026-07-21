# ESP32-P4 TRM v0.6 MIPI DSI Quick Reference

Source: ESP32-P4 Technical Reference Manual, Pre-release v0.6. Page
references below are document page numbers.

## Applicability

- Chapter 42 is on pages 2165-2247.
- Page 2165 explicitly says the chapter applies only to ESP32-P4 chip
  revision v1.3. Register-level use on revision v3.x requires revision-aware
  ESP-IDF code or later documentation.
- The official ESP-IDF v6.0.2 DSI LL selects different PLL-reference clock
  controls when `HAL_CONFIG(CHIP_SUPPORT_MIN_REV) >= 300`.

## Data paths and modes

- DSI Bridge: system memory -> VDMA -> DPI -> DSI Host.
- Internal pattern generator: DSI Host -> packet handler -> D-PHY. This path
  does not need frame-buffer traffic after configuration.
- One or two data lanes; 80 Mbps to 1.5 Gbps per lane in HS TX.
- Video mode: burst, non-burst with sync pulses, or non-burst with sync events.
- Command mode: APB Generic Interface, with generic short/long packets and DCS.
- Commands can use HS or LPDT. The PHY also supports continuous/non-continuous
  clock, Escape mode, ULPS, and turnaround on lane 0.

## Recommended first FPGA-receiver test

Use ESP-IDF's public DSI API before direct register programming:

1. Confirm the P4 chip revision from the boot log or eFuse.
2. Supply the P4 DSI D-PHY at 2.5 V.
3. Create `esp_lcd_dsi_bus_config_t` with `num_data_lanes = 2`,
   `lane_bit_rate_mbps = 80`, and `flags.clock_lane_force_hs = 1`.
4. Create a small RGB565 DPI panel with conservative timing.
5. Before `esp_lcd_panel_init()`, disable frame ACK, command ACK, TE ACK, and
   BTA through the DSI Host LL when the FPGA is receive-only. The current
   ESP-IDF DPI constructor enables frame BTA acknowledgement by default.
6. Initialize the panel, then call
   `esp_lcd_dpi_panel_set_pattern(..., MIPI_DSI_PATTERN_BER_VERTICAL)`.
7. Read the PHY, FIFO, and interrupt registers listed below.

Official ESP-IDF v6.0.2 accepts 80-1500 Mbps and exposes vertical/horizontal
color bars plus a vertical BER pattern. The BER stream contains repeated
0xAA, 0x33, 0xF0, 0x7F, 0x55, 0xCC, 0x0F, and 0x80 regions (TRM pages
2172-2174). This isolates D-PHY and packet reception from VDMA/PSRAM.

The pattern API is not a zero-allocation mode: the DPI constructor still
allocates one frame buffer and `esp_lcd_panel_init()` starts the normal video
path. Calling `esp_lcd_dpi_panel_set_pattern()` after panel initialization
disconnects the bridge output and switches the Host to its internal VPG, so no
ongoing frame-buffer or VDMA traffic is needed for the test pattern.

Official API documentation:
https://docs.espressif.com/projects/esp-idf/en/stable/esp32p4/api-reference/peripherals/lcd/dsi_lcd.html

Official v6.0.2 header:
https://github.com/espressif/esp-idf/blob/v6.0.2/components/esp_lcd/dsi/include/esp_lcd_mipi_dsi.h

## 80 Mbps D-PHY configuration

The register sequence on pages 2175-2185 and 2191 is:

1. Enter shutdown/reset: `PHY_SHUTDOWNZ=0`, `PHY_RSTZ=0`, `PHY_TESTCLR=1`.
2. Enable stable `DSI_DPHY_CFG_CLK` and `DSI_DPHY_PLL_REFCLK`.
3. Program test code 0x44 with `hsfreqrange=000000` for 80-89 Mbps.
4. Program PLL dividers. `fVCO=(M/N)*fREF`, M must be even, and
   `5 MHz <= fREF/N <= 40 MHz`. With a 20 MHz reference, M=4 and N=1
   produces 80 MHz. Test codes 0x17 and 0x18 hold N-1 and M-1; write 0x30
   to test code 0x19 to enable both overrides.
5. Set the escape-clock divider so TX_ESC_CLK is no more than 20 MHz.
6. Power up/release reset, then require `PHY_LOCK=1` and stop-state bits for
   the clock and active data lanes before transmitting.

The ESP-IDF HAL calculates and programs these values; direct programming is
mainly useful for register audit.

## Clock, reset, and lane controls

- DSI Host base: `0x500A0000`; DSI Bridge/MIPI LCD memory base:
  `0x50105000`; VDMA base: `0x50081000` (pages 488-489).
- Enable the DSI SYS bus clock in
  `HP_SYS_CLKRST_SOC_CLK_CTRL1_REG[13]` (page 685).
- Revision v1.3 selects D-PHY config/PLL reference from PLL_F20M,
  RC_FAST, or PLL_F25M and enables both clocks in
  `HP_SYS_CLKRST_PERI_CLK_CTRL02/03_REG` (pages 703-705).
- DSI DPI clock selects XTAL, PLL_F240M, or PLL_F160M and has a divider
  (pages 704-705).
- DSI Bridge reset is `HP_SYS_CLKRST_HP_RST_EN0_REG[26]`, active high
  (pages 743-745).
- `DSI_HOST_PHY_RSTZ_REG` at host offset `0x00A0` controls shutdown, reset,
  clock-lane enable, and force-PLL (page 2230).
- `DSI_HOST_PHY_IF_CFG_REG` at `0x00A4`: `N_LANES=0` selects lane 0 only;
  `N_LANES=1` selects lanes 0 and 1 (page 2231).

## DPI timing and pattern controls

- Bridge timing uses HTOTAL/HDISP/HBANK/HSYNC in DSI_DPICLK cycles and
  VTOTAL/VDISP/VBANK/VSYNC in lines. Apply with
  `DSI_BRG_DPI_CONFIG_UPDATE` (page 2187).
- Host HSA/HBP/HLINE are in TX_BYTE_CLK cycles; VSA/VBP/VFP/VACTIVE are in
  lines. Bridge and Host line duration must match to prevent overflow.
- `DSI_HOST_MODE_CFG_REG` (`0x0034`): bit 0 selects video (0) or command (1).
- `DSI_HOST_VID_MODE_CFG_REG` (`0x0038`): video type, LP-period enables,
  `VPG_EN`, `VPG_MODE`, and `VPG_ORIENTATION` (pages 2217-2219).
- VPG mode 0 is color bars; mode 1 is BER. Orientation 0/1 is
  vertical/horizontal for color bars.

## Status and errors to log

- Bridge `FIFO_FLOW_STATUS` (`0x0014`): raw-buffer depth.
- Bridge `INT_RAW/ST` (`0x0058/0x005C`): DPI underrun.
- Host `CMD_PKT_STATUS` (`0x0074`): Generic command/payload FIFO full,
  empty, and read-busy flags.
- Host `PHY_STATUS` (`0x00B0`): PLL lock, direction, clock/lane stop state,
  and ULPS state.
- Host `INT_ST0` (`0x00BC`): ACK protocol/ECC/checksum errors and lane-0
  Escape/Sync/Control/Contention errors. Reading clears the status.
- Host `INT_ST1` (`0x00C0`): HS-TX/LP-RX timeout, ECC, CRC, packet size,
  EoTp, Generic FIFO corruption, DPI FIFO overflow, and video payload
  underflow. Reading clears the status.
- Host mask registers are at `0x00C4/0x00C8`; a cleared mask bit enables the
  corresponding error interrupt (pages 2174 and 2243-2247).
