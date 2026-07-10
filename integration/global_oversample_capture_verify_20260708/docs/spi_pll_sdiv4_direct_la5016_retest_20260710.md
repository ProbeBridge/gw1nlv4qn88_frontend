# 2026-07-10 SDIV=4 direct PLL LA5016 本机复现报告

## 范围

复现 `spi_pll_sdiv4_direct_la_lq144_top`：

```text
osc_50m -> rPLL CLKOUT        = capture FCLK
        -> rPLL CLKOUTD(SDIV=4) = capture PCLK
```

本次使用本机外置 LA5016，通过 CH0/FPGA pin23 验证 PCLK。CH1/FCLK 仅作为辅助观察，不作为 320MHz/400MHz 档位的验收依据。

## OpenOCD 选择

PATH 中原先优先命中的 xPack OpenOCD 能 scan 到 Gowin TAP，但不能完成本次 SRAM `pld load`。改用：

```text
G:\daplink_hs\openocd-hb\install\bin\openocd.exe
G:\daplink_hs\openocd-hb\install\share\openocd\scripts
```

烧录通过后，已将 `G:\daplink_hs\openocd-hb\install\bin` 前置到用户 PATH。由于当前 Codex 进程继承的是旧环境，脚本也同步改为：未显式传 `-OpenOcd` 时优先选择上述已验证 OpenOCD，再 fallback 到 PATH。

## 构建与烧录

构建命令：

```powershell
powershell -ExecutionPolicy Bypass -File integration\global_oversample_capture_verify_20260708\scripts\run_gowin_spi_pll_sdiv4_direct_la_lq144.ps1
```

结果：Gowin PR/bitstream 生成通过，仅保留已知 `spi_sck_d` generic routing warning。

默认烧录命令：

```powershell
powershell -ExecutionPolicy Bypass -File integration\global_oversample_capture_verify_20260708\scripts\run_openocd_jtag_capture_target.ps1 `
  -Mode program `
  -AdapterKhz 100 `
  -DelaySeconds 1 `
  -Bitstream integration\global_oversample_capture_verify_20260708\impl\pnr\fpga_spi_pll_sdiv4_direct_la_lq144.fs
```

关键结果：

- OpenOCD：`0.12.0+dev-02493-g9cdb6b03b-dirty`
- JTAG ID：`0x1100381b`
- transfer：`145848 bytes`
- final user code：`0x000032c4`
- final SRAM status：`0x0001f020`，`done=1`

## SPI 验证

SPI smoke：

```text
id=0xa9 version=0x65 topology=0xd4 sdiv=4 status=0x08 scratch=0xd4
```

无 LA 的全 profile sweep 全部回读和 lock stable 通过，所有 profile status 均为 `0x07`。

输出目录：

```text
capture/spi_pll_sdiv4_direct_spi_20260710_133718
```

## LA5016 采样档修正

第一次全量 LA5016 sweep 中，`250MHz` sigrok 采样档对 `40M..75M PCLK` 产生约 `1.25x` 测量偏差；`500MHz` 和 `100MHz` 档位正常。判断为 LA5016/sigrok 的 `250MHz` 采样档不适合本次频率测量。

脚本已修改：

```text
LA5016 backend:
  PCLK >= 40MHz -> 500MHz samplerate
  5MHz <= PCLK < 40MHz -> 100MHz samplerate
```

DSLogic 后端保持原采样率选择逻辑。

## LA5016 全量复现结果

最终通过目录：

```text
capture/spi_pll_sdiv4_direct_la5016_20260710_133859
```

结果文件：

```text
capture/spi_pll_sdiv4_direct_la5016_20260710_133859/results.csv
capture/spi_pll_sdiv4_direct_la5016_20260710_133859/results.json
```

| Profile | Expected PCLK | Measured PCLK | Error ppm | Result |
| --- | ---: | ---: | ---: | --- |
| `800m` | 100000000 | 99975195.952 | -248.04 | pass |
| `640m` | 80000000 | 79980355.876 | -245.55 | pass |
| `600m` | 75000000 | 74981396.041 | -248.05 | pass |
| `500m` | 62500000 | 62484497.931 | -248.03 | pass |
| `400m` | 100000000 | 99975195.952 | -248.04 | pass |
| `320m` | 80000000 | 79980355.876 | -245.55 | pass |
| `300m` | 75000000 | 74981768.030 | -243.09 | pass |
| `200m` | 100000000 | 99975195.952 | -248.04 | pass |
| `160m` | 80000000 | 79980355.876 | -245.55 | pass |
| `100m` | 100000000 | 99975195.952 | -248.04 | pass |
| `80m` | 80000000 | 79980453.247 | -244.33 | pass |
| `60m` | 60000000 | 59985217.007 | -246.38 | pass |
| `50m` | 50000000 | 50019300.051 | 386.00 | pass |
| `40m` | 40000000 | 40007935.458 | 198.39 | pass |
| `30m` | 30000000 | 29992607.037 | -246.43 | pass |
| `20m` | 20000000 | 19995137.418 | -243.13 | pass |
| `10m` | 10000000 | 9997518.980 | -248.10 | pass |
| `5m` | 5000000 | 4998784.294 | -243.14 | pass |

## 结论

本机已复现 SDIV=4 direct PLL 主线：

- Gowin 构建通过。
- `G:\daplink_hs\openocd-hb` OpenOCD SRAM 烧录通过。
- SPI smoke 与全 profile lock/readback 通过。
- LA5016 CH0/PCLK 全量 `800MS/s..5MS/s` profile 复现通过。
- LA5016 验证脚本必须避开 `250MHz` sigrok 采样档。
