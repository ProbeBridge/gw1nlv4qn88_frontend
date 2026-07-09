# 2026-07-09 SPI-programmed SDIV=4 direct PLL DSLogic validation

## Scope

验证 `spi_pll_sdiv4_direct_la_lq144_top` 作为当前 GW1N-LV4 采样时钟主线：

```text
osc_50m -> rPLL CLKOUT  = capture FCLK
        -> rPLL CLKOUTD = capture PCLK, SDIV=4
```

当前验证范围为 `800MS/s..5MS/s`。`5MS/s` 以下暂不做 FPGA 硬件 profile，由 PC 端从 `5MS/s` 或更高硬件采样率继续处理。

## Build

Project:

- `integration/global_oversample_capture_verify_20260708/fpga_spi_pll_sdiv4_direct_la_lq144.gprj`
- top: `spi_pll_sdiv4_direct_la_lq144_top`
- build script: `integration/global_oversample_capture_verify_20260708/scripts/run_gowin_spi_pll_sdiv4_direct_la_lq144.ps1`
- bitstream: `integration/global_oversample_capture_verify_20260708/impl/pnr/fpga_spi_pll_sdiv4_direct_la_lq144.fs`

Build command:

```powershell
powershell -ExecutionPolicy Bypass -File integration\global_oversample_capture_verify_20260708\scripts\run_gowin_spi_pll_sdiv4_direct_la_lq144.ps1
```

Resource summary from `fpga_spi_pll_sdiv4_direct_la_lq144.rpt.txt`:

| Resource | Usage | Utilization |
| --- | ---: | ---: |
| Logic | 411/4608 | 9% |
| Register | 326/3756 | 9% |
| CLS | 357/2304 | 16% |
| I/O Port | 22/120 | 19% |
| PRIMARY | 4/8 | 50% |
| GCLK_PIN | 2/6 | 34% |
| rPLL | 1/2 | 50% |

Clock resources used by this probe are `osc_50m_d`, `spi_sck_d`, `pll_clkout`, and `pll_clkoutd`. The implementation does not consume `CLKDIV`, `DCS`, or `DHCEN`.

## Programming And SPI Smoke

Programming command:

```powershell
powershell -ExecutionPolicy Bypass -File integration\global_oversample_capture_verify_20260708\scripts\run_openocd_jtag_capture_target.ps1 -Mode program -AdapterKhz 100 -DelaySeconds 1 -Bitstream integration\global_oversample_capture_verify_20260708\impl\pnr\fpga_spi_pll_sdiv4_direct_la_lq144.fs
```

Observed programming result:

- JTAG ID: `0x1100381b`
- SRAM bitstream transfer completed, `DONE=1`
- final SRAM status: `0x0001f020`

SPI smoke command:

```powershell
python integration\global_oversample_capture_verify_20260708\scripts\verify_spi_pll_sdiv4_direct_dslogic.py smoke
```

Observed smoke result:

```text
id=0xa9 version=0x65 topology=0xd4 sdiv=4 status=0x08 scratch=0xd4
```

## USB-SPI And DSLogic Sweep

USB-SPI lock/readback sweep:

```powershell
python integration\global_oversample_capture_verify_20260708\scripts\verify_spi_pll_sdiv4_direct_dslogic.py sweep --lock-timeout-s 2 --settle-ms 20
```

All `800m..5m` profiles reached status `0x07`, meaning `enable + lock + 2ms stable`.

DSLogic capture sweep:

```powershell
python integration\global_oversample_capture_verify_20260708\scripts\verify_spi_pll_sdiv4_direct_dslogic.py sweep --capture --lock-timeout-s 2 --settle-ms 30 --tolerance-ppm 3000
```

Capture result directory:

```text
capture/spi_pll_sdiv4_direct_dslogic_20260709_224401
```

The sweep used DSLogic CH0 on FPGA pin 23 to verify `PCLK`. CH1 exposes raw `FCLK`, but `320MHz/400MHz` raw clocks are above the practical direct-counting range for this external LA setup, so the pass/fail criterion is CH0 `PCLK`, PLL parameter readback, `SDIV=4`, topology marker `0xd4`, and lock-stable status.

| Profile | Target | OSR | FCLK | Expected PCLK | Measured PCLK | Error ppm | Result |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| `800m` | 800M | 1 | 400M | 100M | 99.999499M | -5.01 | pass |
| `640m` | 640M | 1 | 320M | 80M | 79.999599M | -5.01 | pass |
| `600m` | 600M | 1 | 300M | 75M | 74.999750M | -3.34 | pass |
| `500m` | 500M | 1 | 250M | 62.5M | 62.499687M | -5.01 | pass |
| `400m` | 400M | 2 | 400M | 100M | 99.999499M | -5.01 | pass |
| `320m` | 320M | 2 | 320M | 80M | 79.999599M | -5.01 | pass |
| `300m` | 300M | 2 | 300M | 75M | 74.999499M | -6.68 | pass |
| `200m` | 200M | 4 | 400M | 100M | 99.999499M | -5.01 | pass |
| `160m` | 160M | 4 | 320M | 80M | 79.999599M | -5.01 | pass |
| `100m` | 100M | 8 | 400M | 100M | 99.999499M | -5.01 | pass |
| `80m` | 80M | 8 | 320M | 80M | 79.999900M | -1.25 | pass |
| `60m` | 60M | 8 | 240M | 60M | 59.999700M | -5.01 | pass |
| `50m` | 50M | 8 | 200M | 50M | 49.999750M | -5.01 | pass |
| `40m` | 40M | 8 | 160M | 40M | 39.999950M | -1.25 | pass |
| `30m` | 30M | 8 | 120M | 30M | 29.999800M | -6.68 | pass |
| `20m` | 20M | 8 | 80M | 20M | 19.999900M | -5.01 | pass |
| `10m` | 10M | 8 | 40M | 10M | 9.999950M | -5.01 | pass |
| `5m` | 5M | 8 | 20M | 5M | 4.999975M | -5.01 | pass |

## Conclusion

`SDIV=4 direct` is validated as the current sample-clock baseline for `800MS/s..5MS/s`:

- `CLKOUT` directly provides capture `FCLK`.
- `CLKOUTD(SDIV=4)` directly provides capture `PCLK`.
- No extra `CLKDIV/DCS/DHCEN` is required for this frequency range.
- USB-SPI dynamic programming of `IDSEL/FBDSEL/ODSEL` works across `ODIV=2/4/8/16/32`.
- Lower hardware rates below `5MS/s` are intentionally deferred to PC-side processing unless a future low-frequency hardware profile is separately implemented and validated.
