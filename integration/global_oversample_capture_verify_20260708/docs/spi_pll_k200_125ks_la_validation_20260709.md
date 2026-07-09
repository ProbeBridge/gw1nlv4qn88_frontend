# SPI PLL K200 低速采样时钟上板验证

日期：2026-07-09

## 结论

`rPLL CLKOUT` 低到 3.125MHz 这个方向不能直接写入当前产品基线。板测发现：在当前 `rPLL` primitive/custom wrapper 下，运行时动态 `ODSEL != 0x3f` 时 PLL 不 lock；直接用低 `IDIV/FBDIV` 产生 `40M/16M/10M/8M` 等低 `CLKOUT` 也不 lock。

可工作的低速方案是保持 `ODSEL=0x3f`，不依赖运行时 ODIV，增加固定 `K=200` CLKDIV path：

```text
PLL CLKOUT
  -> CLKOUTD(SDIV=2)
  -> K=1 / K=10 / K=100 / K=200 path selector
  -> selected IDES8 FCLK
  -> CLKDIV /4
  -> PCLK
```

`125KS/s` 已通过 LA5016 实测：

```text
PLL CLKOUT = 200MHz
CLKOUTD    = 100MHz
K          = 200
FCLK       = 500KHz
PCLK       = 125KHz
measured   = 124968.981Hz
error      = -248.15ppm
```

当前验证覆盖的最低硬件采样率为 `100KS/s`。`50KS/s` 及以下仍交给 PC 端从更高硬件采样率继续滤波降采样，除非后续新增更大的固定 K path 并重新验证。

## 资源

Gowin PR 通过，关键资源：

| Resource | Usage |
| --- | ---: |
| Logic | 312/4608, 7% |
| Register | 275/3756, 8% |
| PRIMARY | 7/8, 88% |
| CLKDIV | 6/6, 100% |
| DCS | 1/4, 25% |
| rPLL | 1/2, 50% |

注意：`CLKDIV 6/6` 已用满。这个 probe 证明 `K=200` 路线可行，但产品集成必须重新评估 clock resource 余量。

## 烧录

Bitstream：

```text
integration/global_oversample_capture_verify_20260708/impl/pnr/fpga_spi_pll_clock_la_lq144.fs
```

OpenOCD SRAM load 成功：

```text
reports/openocd_spi_pll_clock_la/program_sdiv2_kpath_k200_20260709_181205.log
```

关键输出：

```text
JTAG ID      = 0x1100381b
transfer     = 145848 bytes, 1166784 bits
final user   = 0x00004f49
final status = 0x0001f020
```

## LA Sweep

抓波目录：

```text
capture/spi_pll_clock_la_sdiv2_kpath_k200_20260709_1812/
```

该目录包含 `.sr`、`.dsl`、`results.csv`、`results.json`。`.dsl` 使用 `G:\agent_test_project\daplinkv2_hw\skill\sr_to_dsview_fast.py` 由 `.sr` 转换生成，无协议 decoder，仅用于时钟波形查看。

| target | K | expected PCLK | measured PCLK | error ppm |
| ---: | ---: | ---: | ---: | ---: |
| 800M | 1 | 100M | 99975195.952 | -248.04 |
| 600M | 1 | 75M | 74981768.030 | -243.09 |
| 500M | 1 | 62.5M | 62484497.316 | -248.04 |
| 400M | 1 | 100M | 99975691.912 | -243.08 |
| 300M | 1 | 75M | 74981769.839 | -243.07 |
| 200M | 1 | 100M | 99975691.912 | -243.08 |
| 100M | 1 | 100M | 99975195.952 | -248.04 |
| 80M | 1 | 80M | 79980355.876 | -245.55 |
| 60M | 1 | 60M | 59985217.007 | -246.38 |
| 50M | 1 | 50M | 49987598.591 | -248.03 |
| 40M | 1 | 40M | 39990076.658 | -248.08 |
| 30M | 1 | 30M | 29992507.951 | -249.73 |
| 20M | 1 | 20M | 19995137.418 | -243.13 |
| 10M | 10 | 10M | 9997568.709 | -243.13 |
| 5M | 10 | 5M | 4998759.367 | -248.13 |
| 2M | 10 | 2M | 1999513.718 | -243.14 |
| 1M | 100 | 1M | 999751.898 | -248.10 |
| 500K | 100 | 500K | 499875.924 | -248.15 |
| 200K | 100 | 200K | 199951.365 | -243.18 |
| 125K | 200 | 125K | 124968.981 | -248.15 |
| 100K | 200 | 100K | 99975.186 | -248.14 |

全部 profile 在 `2000ppm` 阈值内通过。约 `-248ppm` 的共同误差来自 LA/时基测量偏差，不是某个 profile 独有误差。

## 失败尝试记录

为了验证“低 rPLL CLKOUT + 动态 ODIV”方向，曾在同一 bitstream 中测试动态 `ODSEL`：

| Test | Result |
| --- | --- |
| `ODSEL=0x3f` | lock |
| `ODSEL=0x3e/0x3c/0x38/0x30/0x28/0x20/0x18/0x10/0x08/0x00` | no lock |
| 直接低 `CLKOUT=40M/16M/10M/8M`，`ODSEL=0x3f` | no lock |

因此当前设计不得把动态 ODIV 或低 CLKOUT 当作已验证产品能力。
