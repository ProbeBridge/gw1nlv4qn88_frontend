# SPI dynamic PLL + fixed SDIV2/K-path LA 验证报告

日期：2026-07-09

## 结论

单一 bitstream、固定 `CLKOUTD_SDIV=2`、SPI 动态写入 `IDSEL/FBDSEL`，并通过 SPI 选择固定 `FCLK` 路径 `K=1/10/100` 的方案已完成上板验证。

硬件采样档位 `800M..1M` 全部通过 LA5016 外部逻辑分析仪测量。低于 `1MS/s` 的用户档位不再由 FPGA 产生低频采样时钟，应由 PC 端从 `1MS/s` 数据继续滤波降采样。

## 验证固件

- 工程：`integration/global_oversample_capture_verify_20260708/fpga_spi_pll_clock_la_lq144.gprj`
- 顶层：`spi_pll_clock_la_lq144_top`
- Bitstream：`integration/global_oversample_capture_verify_20260708/impl/pnr/fpga_spi_pll_clock_la_lq144.fs`
- 固件 ID：`0xA9`
- 固件版本：`0x61`
- `CLKOUTD_SDIV`：固定 `2`

时钟路径：

```text
50MHz osc
  -> rPLL, SPI dynamic IDSEL/FBDSEL
  -> CLKOUTD(SDIV=2)
  -> DCS selects one fixed FCLK path:
       K=1   direct
       K=10  CLKDIV /2 -> CLKDIV /5
       K=100 CLKDIV /2 -> CLKDIV /5 -> CLKDIV /2 -> CLKDIV /5
  -> selected FCLK
  -> CLKDIV /4
  -> PCLK on FPGA pin23 / LA CH0
```

## SPI 寄存器

当前 probe 地址空间：

| Address | Name | Result |
| ---: | --- | --- |
| `0x00` | ID | `0xA9` |
| `0x01` | VERSION | `0x61` |
| `0x30` | PLL_IDSEL | SPI dynamic |
| `0x31` | PLL_FBDSEL | SPI dynamic |
| `0x32` | CLKOUTD_SDIV | read-only `2` |
| `0x35` | FCLK_PATH | `0=K1`, `1=K10`, `2=K100` |
| `0x36` | FCLK_PATH_K | read-only `1/10/100` |

SPI smoke 已验证：

```text
read 0x00 -> 0xa9
read 0x01 -> 0x61
read 0x32 -> 0x02
write 0x35 = 0x02
read 0x35 -> 0x02
read 0x36 -> 0x64
```

## Gowin PR 结果

PR 完成并生成 bitstream。

资源：

| Resource | Usage |
| --- | ---: |
| Logic | 303/4608, 7% |
| Register | 271/3756, 8% |
| PRIMARY | 7/8, 88% |
| GCLK_PIN | 2/6, 34% |
| CLKDIV | 5/6, 84% |
| DCS | 1/4, 25% |
| rPLL | 1/2, 50% |

注意：该验证形状占用 `5/6` 个 CLKDIV 和 `7/8` 个 PRIMARY，说明三路径 clock probe 能通过 PR，但产品集成时 clock resource 已很紧。后续若加入更多独立 clock path，必须重新评估。

Gowin 报告仍有 generated-clock 警告：

```text
TA1132: CLKDIV generated clocks were determined but not created.
TA1121: capture PCLK CLKDIV input has more than one clock, master inferred from CLKOUTD.
```

本次板测以外部 LA 频率实测为准；产品工程仍需要补正式 generated-clock 约束。

## OpenOCD 烧录

烧录方式：ESP32-P4 CMSIS-DAP JTAG，OpenOCD SRAM load。

日志：

```text
reports/openocd_spi_pll_clock_la/program_sdiv2_kpath_20260709_174113.log
```

关键结果：

```text
JTAG tap/device found: 0x1100381b
transfer configuration data, 145848 bytes, 1166784 bits
final user code 0x0000354e
final SRAM status 0x0001f020
```

## LA5016 验证

LA 连接：

```text
CH0 / FPGA pin23 = measured PCLK
CH1 / FPGA pin24 = clock enable
CH2 / FPGA pin25 = PLL lock
CH3 / FPGA pin26 = FCLK path bit0
CH4 / FPGA pin27 = FCLK path bit1
CH5..CH7 / FPGA pin28..30 = config tag low bits
```

捕获目录：

```text
capture/spi_pll_clock_la_sdiv2_kpath_20260709_1742/
```

每个档位均保存 `.sr` 和 `.dsl` 抓波文件。`.dsl` 为 DSView 可打开格式；本次为时钟频率验证，未嵌入协议解码器。

测量结果：

| hardware_sample_rate | K | expected PCLK | measured PCLK | error ppm | Result |
| ---: | ---: | ---: | ---: | ---: | --- |
| 800M | 1 | 100M | 99.975196M | -248.04 | PASS |
| 600M | 1 | 75M | 74.981770M | -243.07 | PASS |
| 500M | 1 | 62.5M | 62.484497M | -248.04 | PASS |
| 400M | 1 | 100M | 99.975196M | -248.04 | PASS |
| 300M | 1 | 75M | 74.981398M | -248.03 | PASS |
| 200M | 1 | 100M | 99.975196M | -248.04 | PASS |
| 100M | 1 | 100M | 99.975196M | -248.04 | PASS |
| 80M | 1 | 80M | 79.980356M | -245.55 | PASS |
| 60M | 1 | 60M | 59.985415M | -243.09 | PASS |
| 50M | 1 | 50M | 49.987598M | -248.04 | PASS |
| 40M | 1 | 40M | 39.990176M | -245.60 | PASS |
| 30M | 1 | 30M | 29.992657M | -244.77 | PASS |
| 20M | 1 | 20M | 19.995038M | -248.09 | PASS |
| 10M | 10 | 10M | 9.997519M | -248.09 | PASS |
| 5M | 10 | 5M | 4.998759M | -248.10 | PASS |
| 2M | 10 | 2M | 1.999504M | -248.09 | PASS |
| 1M | 100 | 1M | 0.999752M | -248.10 | PASS |

误差约 `-248ppm`，各档一致，符合板载 50MHz 时钟源偏差特征；未观察到路径切换后错误分频。

## 后续约束

- 产品采样时钟基线改为固定 `SDIV=2` + `K=1/10/100` 三路径。
- FPGA 硬件有效采样率最低 `1MS/s`。
- 更低用户档位由 PC 端继续滤波降采样。
- 产品集成必须保留 stopped-capture 切换约束：写 `IDSEL/FBDSEL/FCLK_PATH` 后 reset/re-lock/warmup，再开始采样。
- 后续完整 capture/IDES/raw-ring 集成时必须重新跑 PR，并重点检查 `CLKDIV`、`DCS`、`PRIMARY` 资源余量。
