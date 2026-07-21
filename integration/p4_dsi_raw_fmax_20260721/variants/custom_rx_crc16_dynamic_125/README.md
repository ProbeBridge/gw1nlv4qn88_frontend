# DSI CRC16 Dynamic 125 MHz Profile

This variant is the high-throughput HBProbe DSI receive test profile. It uses
the current two-lane B8 TLVDS receiver, the dynamic per-lane IODELAY
controller, and a byte-domain checker that validates each target long packet
with the CSI-2 line CRC16.

## Identity and semantics

- Register `0x00`: `0xd5`
- Register `0x01`: `0x25`
- Register `0x02`, bit 0: `1` (CRC16-only integrity profile marker)
- Target data type: RAW8, `DT=0x0e`
- `target_packets`: target packets that reach a countable packet end
- `dsi_payload_bytes`: target packet word counts, including failed lines
- `good_user_bytes`: target packet word counts whose line CRC16 passes
- `crc16_fail`: number of target packets whose line CRC16 fails
- `bits_checked`: payload bits covered by line CRC16, `WC * 8`
- `bit_errors`: always zero because this profile does not measure exact bit
  errors

`bits_checked` is a CRC coverage count, not the denominator of an exact BER
measurement. A zero `bit_errors` value means "not measured", not "zero BER".
Use the existing `d5/24` full checker when exact sequential-pattern bit-error
counts are required.

The configured expected word count must be even and at least four bytes. The
HBProbe RAW block profiles use word counts that are multiples of 128 bytes.

## Dynamic delay ABI

- `0x38`: lane 0 target delay, bits `[6:0]`
- `0x39`: lane 1 target delay, bits `[6:0]`
- `0x3a`: apply command
- `0x3b`: delay capability, busy, apply/ack, reject, and lane flags
- `0x3c`: lane 0 applied delay, bits `[6:0]`
- `0x3d`: lane 1 applied delay, bits `[6:0]`

Unsafe arm, clear, and force commands are rejected while a delay update is in
progress. The delay controller test covers every tap from 0 through 127.

## Verification

All three ModelSim regressions pass with zero errors and zero warnings:

```powershell
./run_crc16_only_modelsim.ps1
./run_iodelay_dynamic_ctrl_modelsim.ps1
./run_delay_reg_bank_modelsim.ps1
```

The checker regression covers a clean packet, payload corruption with a stale
CRC, bad header ECC, counter clear, runtime word-count update, and 256
back-to-back long packets.

The final Gowin PNR run used the slow `1.14 V, 85 C, C6/I5` setup model and the
fast `1.26 V, 0 C, C6/I5` hold model:

| Clock | Constraint | Actual Fmax | WNS | Setup TNS | Hold TNS |
| --- | ---: | ---: | ---: | ---: | ---: |
| `osc_50m` | 50.000 MHz | 59.530 MHz | positive | 0 | 0 |
| `dsi_byte_clk` | 125.000 MHz | 131.280 MHz | +0.383 ns | 0 | 0 |

Resource use on GW1N-LV4LQ144C6/I5 is:

| Resource | Used | Available | Utilization |
| --- | ---: | ---: | ---: |
| Logic | 2169 | 4608 | 48% |
| Registers | 1969 | 3756 | 53% |
| CLS | 1753 | 2304 | 77% |
| IOLOGIC | 4 | 100 | 4% |

Run PNR with:

```powershell
./run_gowin_crc16_dynamic_125_lq144.ps1
```

Final SRAM bitstream:

`impl/pnr/fpga_p4_dsi_raw_fmax_crc16_dynamic_125_lq144.fs`

SHA-256:

`4310818B6700461CEBD2509C5D090A2AC5541F1C2E062D8D57CA53F026A3E0DE`

The `.fs` file is 1168358 bytes and carries checksum/user code `0x0000B107`.

This build uses only the board's external oscillator. The +0.383 ns result is
suitable for the requested maximum-rate experiment; it is not a 30%
production timing margin.

## Hardware validation

This bitstream was programmed to volatile SRAM through HBProbe/OpenOCD at the
validated 10 MHz adapter rate. Both data-lane IODELAY taps were set to 34.

- 720 Mbps/lane, 1920x64: 30/30 runs passed after the P4 PLL recovery fix,
  followed by 10/10 passes with the DSI module integrated into the main
  HBProbe firmware.
- 720 Mbps/lane, 1920x4092: the final 3/3 one-second runs passed with explicit
  HBProbe FPGA-SPI release enabled, with zero CRC16 and protocol errors and
  1277.393 to 1277.424 Mbps of CRC-valid payload.
- 740 Mbps/lane and above were not a stable error-free operating point. A
  complete symmetric 800 Mbps/lane data-tap scan found no passing window.

Primary saved results:

```text
../../reports/hardware_crc25_dynamic_t34_720_pllfix_repeat30_h64_20260722.csv
../../reports/hardware_crc25_t34_720_hbprobe_integration_repeat10_20260722.csv
../../reports/hardware_crc25_custom_rx_t34_720_1920x4092_postofficial_repeat3_20260722.csv
../../reports/hardware_crc25_custom_rx_t34_720_1920x4092_spi_release_repeat3_20260722.csv
../../reports/hardware_crc25_dynamic_800_symmetric_coarse_step4_h64_20260722.csv
```

This is the image currently resident in FPGA SRAM. It was reprogrammed through
OpenOCD at 10 MHz with final status `0x0001f020`, then revalidated at 720
Mbps/lane. The DSI transmitter is off, the dynamic delay target and applied
values are 34/34, FPGA termination is in release-hold (`term=0x04`), SPI3 is
free, and SWD dedicated mode is enabled. This validates the current 720
Mbps/lane experimental point; it does not establish production margin or a
1 Gbps/lane physical eye.
