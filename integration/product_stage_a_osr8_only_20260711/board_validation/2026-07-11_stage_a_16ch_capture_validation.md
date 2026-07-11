# 2026-07-11 Stage-A S6 16ch Capture Validation

## Scope

S6 extends the verified 4ch Stage-A path to four parallel 4ch storage groups:

```text
global USB-SPI control
  -> shared sample rPLL, CLKOUT=FCLK, CLKOUTD(SDIV=4)=PCLK
  -> 4x OSR1_BYPASS / OSR8_FILTER lane4 processor
  -> 4x 4ch raw block ring
  -> selected-group USB-SPI status/raw readback
```

Current S6 group semantics:

- `CH_EN[3:0]`, `CH_EN[7:4]`, `CH_EN[11:8]`, `CH_EN[15:12]` select group0..group3.
- A group writes raw data when all four bits in that 4ch group are enabled.
- A group with all four bits disabled does not write and does not emit descriptors.
- A group with a partial 4-bit mask records drop events and does not write raw data.
- `RAW_WORD0_B0..B3` is meaningful only when the selected group has `COUNT0>0` and `STAGE_STATUS.write_seen=1`; disabled groups can show stale RAM contents.

## Bitstream

| Item | Value |
| --- | --- |
| top | `pb_stage_a_16ch_capture_top_20260711` |
| project | `fpga_stage_a_16ch_capture_lq144.gprj` |
| bitstream | `impl/pnr/fpga_stage_a_16ch_capture_lq144.fs` |
| `VERSION` | `0xa8` |
| `BUILD_ID` | `0x36` |
| default channel mask | `CH_EN0=0xff`, `CH_EN1=0xff` |
| selected-group register | `GROUP_SEL=0x33`, values `0..3` |

SRAM programming through HBProbe DAPLink:

| Field | Value |
| --- | ---: |
| expected size | 1,773,030 bytes |
| CRC32 | 733,537,136 |
| IDCODE | 285,227,035 |
| USERCODE | 1,071 |
| result | pass |

## Debug Pin Map

DSLogic CH0..CH7 are wired to FPGA pin23..pin30.

| DSLogic | FPGA pin | S6 signal |
| ---: | ---: | --- |
| CH0 | 23 | `FCLK`, gated by PLL ready |
| CH1 | 24 | `PCLK`, gated by PLL ready |
| CH2 | 25 | selected group lane0 byte-valid toggle |
| CH3 | 26 | selected group raw ring write toggle |
| CH4 | 27 | selected group raw ring block-commit toggle |
| CH5 | 28 | capture active in PCLK domain |
| CH6 | 29 | any group overflow seen |
| CH7 | 30 | any group drop seen |

`GROUP_SEL` is written before capture when the selected-group debug pins are
used for DSLogic validation.

## Simulation

S1-S6 simulations passed. S6 top result:

```text
PASS tb_pb_stage_a_16ch_capture_top_20260711 bypass_g0=00 g1=40 g2=80 g3=c0
```

S6 simulation covers:

- identity readback: `VERSION=0xa8`, `BUILD_ID=0x36`;
- all four groups writing in bypass mode with distinct group seeds;
- all four groups writing in OSR8 mode;
- group2-only mask: group2 writes, group0/group1/group3 stay idle;
- partial group0 mask: group0 drop path, no raw write;
- reserved mode reject.

## Gowin PR

Gowin PR completed on the first attempt.

| Resource | Usage |
| --- | ---: |
| Logic | 1,674 / 4,608, 37% |
| LUT / ALU | 1,330 LUT, 344 ALU |
| Register | 2,032 / 3,756, 55% |
| BSRAM | 4 / 10 |
| I/O Port | 14 / 120 |

Fmax and timing:

| Clock | Constraint | Actual Fmax |
| --- | ---: | ---: |
| `osc_50m` | 50.000 MHz | 68.459 MHz |
| `spi_sck` | 1.000 MHz | 68.905 MHz |
| `capture_pclk_5m` | 5.000 MHz | 62.001 MHz |

Setup and hold violated endpoints are 0 for all reported clocks. The S6 capture
PCLK path therefore covers the validated 20 MHz PCLK product profiles with
margin.

Known non-blocking warnings:

- `NL0002` swept OSR8 filter instances are expected with fixed synthetic S6 patterns.
- `TA1123` is expected because runtime PLL profiles differ from the static timing name.
- `PR1014` on `spi_sck_d` is the known slow external SPI-domain routing warning.

## USB-SPI Validation

USB-SPI mode 0, 1 MHz, hardware SPI through ESP32-P4:

```text
CS=IO48, SCK=IO47, DQ0=IO46, DQ1=IO36, IRQ=IO33
```

Initial readback:

| Register | Value |
| --- | ---: |
| `VERSION` | `0xa8` |
| `BUILD_ID` | `0x36` |
| `STATUS0` | `0x01` |
| `PLL_IDSEL` | `0x3b` |
| `PLL_FBDSEL` | `0x3e` |
| `PLL_ODSEL` | `0x30` |
| `PLL_PROFILE_TAG` | `0x11` |
| `PLL_SDIV` | `0x04` |
| `CH_EN0` | `0xff` |
| `CH_EN1` | `0xff` |

### 20MS/s OSR8, all 16 channels enabled

PLL profile: `IDSEL=0x3b`, `FBDSEL=0x38`, `ODSEL=0x3c`, tag `0x21`.

| Group | `COUNT0` | `PTR` | `BLOCK_COUNT` | `STAGE_STATUS` | `DROP` | `OVF` | raw word bytes | Result |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- | --- |
| 0 | 12,595 | 51 | 196 | `0x17` | 0 | 49 | `55 00 ff 00` | pass |
| 1 | 12,595 | 51 | 196 | `0x17` | 0 | 49 | `55 00 ff 00` | pass |
| 2 | 12,595 | 51 | 196 | `0x17` | 0 | 49 | `55 00 ff 00` | pass |
| 3 | 12,595 | 51 | 196 | `0x17` | 0 | 49 | `55 00 ff 00` | pass |

### 160MS/s bypass, group2 only

PLL profile: `IDSEL=0x3b`, `FBDSEL=0x38`, `ODSEL=0x3c`, tag `0x04`.

Mask: `CH_EN0=0x00`, `CH_EN1=0x0f`.

| Group | `COUNT0` | `PTR` | `BLOCK_COUNT` | `STAGE_STATUS` | `DROP` | `OVF` | raw word bytes | Result |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- | --- |
| 0 | 0 | 0 | 0 | `0x00` | 0 | 0 | stale | pass |
| 1 | 0 | 0 | 0 | `0x00` | 0 | 0 | stale | pass |
| 2 | 30,803 | 83 | 1,505 | `0x17` | 0 | 120 | `80 91 a2 b3` | pass |
| 3 | 0 | 0 | 0 | `0x00` | 0 | 0 | stale | pass |

Group2 bypass raw word validates channel order:

```text
CH1 = CH0 + 0x11
CH2 = CH0 + 0x22
CH3 = CH0 + 0x33
```

### Partial group0

Mask: `CH_EN0=0x01`, `CH_EN1=0x00`.

| Group | `COUNT0` | `BLOCK_COUNT` | `STAGE_STATUS` | `DROP` | Result |
| ---: | ---: | ---: | ---: | ---: | --- |
| 0 | 0 | 0 | `0x08` | 194 | pass |
| 1 | 0 | 0 | `0x00` | 0 | pass |
| 2 | 0 | 0 | `0x00` | 0 | pass |
| 3 | 0 | 0 | `0x00` | 0 | pass |

Reserved mode still rejects:

```text
write CAPTURE_CTRL0=0x03
STATUS0=0x09
CAPTURE_CTRL0=0x02
INVALID_CFG=0x02
```

## DSLogic Validation

Capture command shape:

```text
python D:\hbpn\probebridge\skill\capture_dslogic_u2pro16.py ^
  --samplerate 1GHz --channels 0-4 --trigger CH0=r --trigger-pos 10 ^
  --threshold 1.8 --no-default-decoders --verbose
```

Both captures reported `triggers=1` and `overflow=0`.

| Profile | Selected group | Samples | Capture files |
| --- | ---: | ---: | --- |
| 20MS/s OSR8, all 16 enabled | 0 | 999,424 | `captures/ds_stage_a_16ch_20m_osr8_all16_g0_ch0_ch4.sr`, `.dsl` |
| 160MS/s bypass, group2 only | 2 | 999,424 | `captures/ds_stage_a_16ch_160m_bypass_group2_ch0_ch4.sr`, `.dsl` |

Measured rising-edge frequencies:

| Profile | CH0 FCLK | CH1 PCLK | CH2 lane toggle | CH3 write toggle | CH4 block toggle |
| --- | ---: | ---: | ---: | ---: | ---: |
| 20MS/s OSR8 all16 g0 | 79,999,599.71 Hz | 19,999,899.89 Hz | 1,249,993.69 Hz | 1,249,992.43 Hz | 19,531.14 Hz |
| 160MS/s bypass group2 | 79,999,599.71 Hz | 19,999,919.91 Hz | 9,999,949.92 Hz | 9,999,949.92 Hz | 156,249.16 Hz |

Ratio checks pass:

- OSR8: selected group lane/write toggle rising rate is `PCLK/16`, block toggle is `PCLK/1024`.
- Bypass: selected group lane/write toggle rising rate is `PCLK/2`, block toggle is `PCLK/128`.

## Conclusion

S6 passes simulation, Gowin implementation, SRAM programming, USB-SPI per-group
readback validation, and DSLogic selected-group timing validation. The next
stage is S7: replay encoder and frame FIFO, with USB-SPI frame header/payload
readback and DSLogic encoder pop/frame write/release debug pulses.
