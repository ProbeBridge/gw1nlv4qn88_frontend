# SPI 动态配置 rPLL/FCLK/PCLK 上板验证

日期：2026-07-09

## 结论

本次验证改为由 PC 通过 SPI 动态写入 rPLL 配置字段，FPGA RTL 不再内置采样率到 rPLL 参数的组合表。

已通过 LA5016 外部逻辑分析仪验证：SPI 写入 `IDSEL/FBDSEL` 后，rPLL 重新锁定，`CLKOUTD -> CLKDIV/4` 输出的 `PCLK` 稳定。覆盖的 PCLK 档位为 `100M/80M/75M/62.5M/20M/10M/5M/2M`。

LA 测量误差约 `-250 ppm`，三个 bitstream 和所有频点基本一致，应按 LA 时基误差/量化误差处理；PLL 参数本身均为整数关系，软件配置表中期望误差为 0%。

## 当前硬件路径

```text
50MHz external osc
  -> Gowin rPLL
     IDSEL/FBDSEL: SPI 动态写入
     ODIV_SEL: 固定 2
     CLKOUTD_SDIV: bitstream 固定参数
  -> CLKOUTD = IDES8 FCLK
  -> Gowin CLKDIV /4 = PCLK
  -> FPGA pin23 / LA5016 CH0
```

注意：`CLKOUTD_SDIV` 在当前 Gowin rPLL primitive 中是 `DYN_SDIV_SEL` defparam，不是运行时端口。因此本次使用 `SDIV=2/10/20` 三个固定-SDIV bitstream 验证；`IDSEL/FBDSEL` 组合不在 FPGA 中写死，而是在 PC 端脚本中通过 SPI 写入。

## SPI 寄存器

| 地址 | 名称 | 方向 | 说明 |
| ---: | --- | --- | --- |
| `0x00` | ID | R | `0xa9` |
| `0x01` | VERSION | R | `0x60`，动态 PLL 配置版本 |
| `0x02` | SCRATCH | RW | 8-bit 读写测试 |
| `0x20` | CLK_CTRL | RW | bit0=`clk_enable`；写入会触发 PLL reset/relock |
| `0x21` | CLK_STATUS | R | `{pll_reset, pll_lock, clk_enable}` |
| `0x22` | CONFIG_TAG | RW | PC 端配置编号，仅用于回读和 LA debug |
| `0x24..0x27` | TARGET_RATE_SHADOW | RW | PC 写入的目标采样率，FPGA 不解释 |
| `0x28..0x2b` | IDES_FCLK_SHADOW | RW | PC 写入的期望 IDES8 FCLK，FPGA 不解释 |
| `0x2c..0x2f` | PCLK_SHADOW | RW | PC 写入的期望 PCLK，FPGA 不解释 |
| `0x30` | PLL_IDSEL | RW | 直接接 rPLL `IDSEL[5:0]` |
| `0x31` | PLL_FBDSEL | RW | 直接接 rPLL `FBDSEL[5:0]` |
| `0x32` | CLKOUTD_SDIV | R | 当前 bitstream 固定 SDIV |
| `0x33` | ODIV_SEL | R | 当前固定为 `2` |
| `0x34` | PLL_RESET_PULSE | W | bit0 写 1 触发 PLL reset/relock |

## 文件

RTL/约束/脚本：

- `integration/global_oversample_capture_verify_20260708/rtl/spi_pll_clock_la_lq144_top.v`
- `integration/global_oversample_capture_verify_20260708/rtl/spi_pll_clock_la_sdiv_wrappers.v`
- `integration/global_oversample_capture_verify_20260708/rtl/gowin_rpll_50m_dyn_id_fbd_sdiv2.v`
- `integration/global_oversample_capture_verify_20260708/fpga_spi_pll_clock_la_lq144.gprj`
- `integration/global_oversample_capture_verify_20260708/scripts/run_gowin_spi_pll_clock_la_lq144.ps1`
- `integration/global_oversample_capture_verify_20260708/scripts/sweep_spi_pll_clock_la.py`
- `integration/global_oversample_capture_verify_20260708/constraints/spi_pll_clock_la_lq144.cst`
- `integration/global_oversample_capture_verify_20260708/constraints/spi_pll_clock_la_lq144.sdc`

生成的 bitstream：

- `integration/global_oversample_capture_verify_20260708/impl/pnr/fpga_spi_pll_clock_la_lq144.fs`
- `integration/global_oversample_capture_verify_20260708/impl/pnr/fpga_spi_pll_clock_la_lq144_sdiv10.fs`
- `integration/global_oversample_capture_verify_20260708/impl/pnr/fpga_spi_pll_clock_la_lq144_sdiv20.fs`

OpenOCD 烧录日志：

- `reports/openocd_spi_pll_clock_la/program_sdiv2_dyn_20260709_165905.log`
- `reports/openocd_spi_pll_clock_la/program_sdiv10_dyn_20260709_165940.log`
- `reports/openocd_spi_pll_clock_la/program_sdiv20_dyn_20260709_170006.log`

LA 抓波证据：

- `capture/spi_pll_clock_la_sdiv2_dyn_20260709_165905/`
- `capture/spi_pll_clock_la_sdiv10_dyn_20260709_165940/`
- `capture/spi_pll_clock_la_sdiv20_dyn_20260709_170006/`

上述目录均包含 `results.csv`、`results.json`、`.sr` 和 `.dsl` 文件。

## 验证结果

| bitstream SDIV | target | SPI 写入 IDSEL/FBDSEL | expected PCLK | LA measured PCLK | error ppm | result |
| ---: | ---: | ---: | ---: | ---: | ---: | --- |
| 2 | 800M | 63 / 48 | 100M | 99.975691M | -243.08 | PASS |
| 2 | 600M | 63 / 52 | 75M | 74.981645M | -244.74 | PASS |
| 2 | 500M | 63 / 54 | 62.5M | 62.484497M | -248.04 | PASS |
| 2 | 100M | 63 / 48 | 100M | 99.975196M | -248.04 | PASS |
| 2 | 80M | 59 / 0 | 80M | 79.979959M | -250.51 | PASS |
| 10 | 20M | 63 / 48 | 20M | 19.995038M | -248.08 | PASS |
| 10 | 10M | 63 / 56 | 10M | 9.997519M | -248.09 | PASS |
| 10 | 5M | 63 / 60 | 5M | 4.998759M | -248.13 | PASS |
| 20 | 10M | 63 / 48 | 10M | 9.997519M | -248.09 | PASS |
| 20 | 5M | 63 / 56 | 5M | 4.998759M | -248.13 | PASS |
| 20 | 2M | 59 / 48 | 2M | 1.999514M | -243.13 | PASS |

## 资源

| bitstream | Logic | Register | CLS | CLKDIV | rPLL |
| --- | ---: | ---: | ---: | ---: | ---: |
| SDIV=2 | 295/4608 | 269/3756 | 277/2304 | 1/6 | 1/2 |
| SDIV=10 | 289/4608 | 269/3756 | 273/2304 | 1/6 | 1/2 |
| SDIV=20 | 294/4608 | 269/3756 | 267/2304 | 1/6 | 1/2 |

## 已知问题

- `CLKOUTD_SDIV` 仍是 bitstream 固定参数。要做到全档位单 bitstream 动态切换，需要确认 Gowin 是否存在可运行时重配 SDIV 的官方 IP/DRP 机制；当前 primitive 端口未暴露该能力。
- PnR 报告仍有 `CLKDIV generated clock not created` 的 SDC 警告。当前板测只验证外部 PCLK 稳定性，后续产品工程需要补正式 generated-clock 约束。
- SPI SCK 仍按普通布线处理。当前 SPI 配置速率 1MHz，可用；产品约束应继续收敛。
- 首次 SPI read 仍偶发返回上一事务/桥接残留，脚本已用 warmup read 规避；后续需要在 P4 USB-to-SPI bridge 层进一步确认首包响应流水。
