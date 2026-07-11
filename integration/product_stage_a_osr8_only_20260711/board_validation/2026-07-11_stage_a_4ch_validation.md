# 2026-07-11 Stage-A S5 4ch Top Validation

## Scope

S5 formalizes the verified S4 minimal chain as the 4-channel Stage-A top:

```text
USB-SPI register bridge
  -> capture register bank
  -> sample rPLL, CLKOUT=FCLK, CLKOUTD(SDIV=4)=PCLK
  -> OSR1_BYPASS / OSR8_FILTER lane4 processor
  -> 4ch raw block ring
  -> USB-SPI status/raw readback
```

Product constraints remain unchanged:

- only `OSR1_BYPASS` and `OSR8_FILTER` are valid start modes;
- reserved mode `1` and mode `2` must be rejected before capture starts;
- no QSPI, no internal ILA, no extra low-frequency divider path;
- every PLL profile is written by software over USB-SPI.

S5 uses an internal 4ch deterministic source for board validation. External
16ch input binding starts in S6.

## Bitstream

| Item | Value |
| --- | --- |
| top | `pb_stage_a_4ch_top_20260711` |
| project | `fpga_stage_a_4ch_lq144.gprj` |
| bitstream | `impl/pnr/fpga_stage_a_4ch_lq144.fs` |
| `VERSION` | `0xa8` |
| `BUILD_ID` | `0x35` |
| default PLL profile | `IDSEL=0x3b`, `FBDSEL=0x3e`, `ODSEL=0x30`, `SDIV=4`, tag `0x11` |

SRAM programming through HBProbe DAPLink:

| Field | Value |
| --- | ---: |
| expected size | 1,773,030 bytes |
| CRC32 | 2,138,071,203 |
| IDCODE | 285,227,035 |
| USERCODE | 35,867 |
| result | pass |

## Debug Pin Map

DSLogic fixed wiring is CH0..CH7 to FPGA pin23..pin30.

| DSLogic | FPGA pin | S5 signal |
| ---: | ---: | --- |
| CH0 | 23 | `FCLK`, gated by PLL ready |
| CH1 | 24 | `PCLK`, gated by PLL ready |
| CH2 | 25 | lane0 byte-valid toggle |
| CH3 | 26 | raw ring write toggle |
| CH4 | 27 | raw ring block-commit toggle |
| CH5 | 28 | capture active in PCLK domain |
| CH6 | 29 | raw ring overflow seen |
| CH7 | 30 | raw ring drop seen |

## Simulation

S1-S5 simulations passed:

| Script | Result |
| --- | --- |
| `run_stage_a_reg_smoke_sim.ps1` | pass |
| `run_stage_a_pll_sdiv4_sim.ps1` | pass |
| `run_stage_a_lane4_sim.ps1` | pass |
| `run_stage_a_raw_ring_sim.ps1` | pass |
| `run_stage_a_4ch_sim.ps1` | pass |

S5 top smoke:

```text
PASS tb_pb_stage_a_4ch_top_20260711 bypass_count=9999 osr8_count=1249 partial_drop=15
```

The S5 top test covers:

- `VERSION=0xa8`, `BUILD_ID=0x35`;
- bypass start/stop and channel-order raw word relation;
- OSR8 start/stop and expected synthetic raw word;
- partial channel mask drop path;
- reserved mode reject.

## Gowin PR

Gowin PR completed on the first attempt.

| Resource | Usage |
| --- | ---: |
| Logic | 702 / 4608, 16% |
| LUT / ALU | 598 LUT, 104 ALU |
| Register | 706 / 3756, 19% |
| BSRAM | 1 / 10 |
| I/O Port | 14 / 120 |

Fmax and timing:

| Clock | Constraint | Actual Fmax |
| --- | ---: | ---: |
| `osc_50m` | 50.000 MHz | 70.046 MHz |
| `spi_sck` | 1.000 MHz | 65.986 MHz |
| `capture_pclk_5m` | 5.000 MHz | 87.212 MHz |

Setup and hold violated endpoints are 0 for all reported clocks.

Known non-blocking warnings:

- `NL0002` swept OSR8 filter instances are expected with fixed synthetic S5 patterns.
- `TA1123` is expected because runtime PLL profiles differ from the static timing name.
- `PR1014` on `spi_sck_d` is the known slow external SPI-domain routing warning.

## USB-SPI Validation

USB-SPI mode 0, 1 MHz, hardware SPI through ESP32-P4:

```text
CS=IO48, SCK=IO47, DQ0=IO46, DQ1=IO36, IRQ=IO33
```

One first transaction after host re-claim returned stale data. The validation
script drains the first transaction and reads each register twice when switching
addresses.

Initial readback:

| Register | Value |
| --- | ---: |
| `VERSION` | `0xa8` |
| `BUILD_ID` | `0x35` |
| `STATUS0` | `0x01` |
| `PLL_IDSEL` | `0x3b` |
| `PLL_FBDSEL` | `0x3e` |
| `PLL_ODSEL` | `0x30` |
| `PLL_PROFILE_TAG` | `0x11` |
| `PLL_SDIV` | `0x04` |

Profile and capture readback:

| Profile | Mode | PLL params | `COUNT0` | `PTR` | `BLOCK_COUNT` | `STAGE_STATUS` | `DROP` | `OVF` | raw word bytes | Result |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | --- | --- |
| 160MS/s | bypass | `3b/38/3c`, tag `04` | 31,784 | 40 | 1,520 | `0x17` | 0 | 124 | `ff 10 21 32` | pass |
| 20MS/s | OSR8 | `3b/38/3c`, tag `21` | 15,184 | 80 | 237 | `0x17` | 0 | 59 | `aa 00 ff 00` | pass |
| 5MS/s | OSR8 | `3b/3e/30`, tag `11` | 5,275 | 155 | 82 | `0x17` | 0 | 20 | `aa 00 ff 00` | pass |

The overflow counts are expected in this smoke bitstream because the raw ring is
only 256 words deep and these product-rate captures intentionally run long
enough to observe multiple block commits.

Additional checks:

| Check | Readback | Result |
| --- | --- | --- |
| reserved mode 1 reject | `STATUS0=0x19`, `CAPTURE_CTRL0=0x02`, `INVALID_CFG=0x02` | pass |
| partial channel drop | `COUNT0=0`, `DROP=126`, `STAGE_STATUS=0x08`, `STATUS0=0x01` | pass |

## DSLogic Validation

Capture command shape:

```text
python D:\hbpn\probebridge\skill\capture_dslogic_u2pro16.py ^
  --samplerate 1GHz --channels 0-4 --trigger CH0=r --trigger-pos 10 ^
  --threshold 1.8 --no-default-decoders --verbose
```

All captures reported `triggers=1` and `overflow=0`.

| Profile | Samples | Capture files |
| --- | ---: | --- |
| 160MS/s bypass | 999,424 | `captures/ds_stage_a_4ch_160m_bypass_ch0_ch4.sr`, `.dsl` |
| 20MS/s OSR8 | 999,424 | `captures/ds_stage_a_4ch_20m_osr8_ch0_ch4.sr`, `.dsl` |
| 5MS/s OSR8 | 1,999,872 | `captures/ds_stage_a_4ch_5m_osr8_ch0_ch4.sr`, `.dsl` |

Measured rising-edge frequencies:

| Profile | CH0 FCLK | CH1 PCLK | CH2 lane toggle | CH3 write toggle | CH4 block toggle |
| --- | ---: | ---: | ---: | ---: | ---: |
| 160MS/s bypass | 79,999,599.71 Hz | 19,999,899.89 Hz | 9,999,949.92 Hz | 9,999,949.92 Hz | 156,249.16 Hz |
| 20MS/s OSR8 | 79,999,599.71 Hz | 19,999,899.89 Hz | 1,249,993.69 Hz | 1,249,993.69 Hz | 19,531.15 Hz |
| 5MS/s OSR8 | 19,999,899.97 Hz | 4,999,974.97 Hz | 312,498.25 Hz | 312,498.25 Hz | 4,882.79 Hz |

The measured error is about `-0.0005%` across all channels, matching DSLogic
sample-window quantization. Ratio checks pass:

- bypass: CH2/CH3 toggle rising rate is `PCLK/2`, CH4 is `PCLK/128`;
- OSR8: CH2/CH3 toggle rising rate is `PCLK/16`, CH4 is `PCLK/1024`.

## Conclusion

S5 passes simulation, Gowin implementation, SRAM programming, USB-SPI register
validation, and DSLogic product-rate timing validation. The next stage is S6:
extend the single verified 4ch storage group into a 16ch capture top with four
4ch raw rings and per-group USB-SPI readback.
