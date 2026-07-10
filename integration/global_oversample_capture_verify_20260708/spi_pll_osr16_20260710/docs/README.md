# SPI PLL + 16 路 OSR1/OSR8 集成验证记录

更新时间：2026-07-10 16:50

本目录用于验证当前产品路线中的前端最小闭环：

1. USB-SPI 透明寄存器桥写入 `PLL_SAMPLE` 动态参数。
2. GW1N-LV4 `rPLL CLKOUT` 输出 IDES8 `FCLK`，`CLKOUTD(SDIV=4)` 输出 capture `PCLK`。
3. 16 路并行 datapath 只保留 `OSR1_BYPASS` 与 `OSR8_FILTER`。
4. 通过外部 LA5016 抓取 `PCLK` 和 ch0 输出节拍，证明 OSR1/OSR8 工作。

本 probe 仍使用内部确定性 IDES byte pattern，不包含真实 TLVDS/IDES 输入、raw block ring、统计、encoder、frame FIFO、CSI TX。

## 关键文件

- `rtl/spi_pll_osr16_lq144_top.v`
  - 顶层集成 SPI reg bridge、动态 rPLL、16 路 OSR1/OSR8 datapath。
  - `0x20..0x3b` 保持此前 SPI 设置 PLL 协议，`0x3c=0x16` 标识本 probe。
  - `0x40..0x7f` 为 OSR 控制、状态、诊断和 16 路 last-byte 读回。
- `constraints/spi_pll_osr16_lq144.cst`
  - 使用外置 50MHz 晶振 `pin98`。
  - SPI: `pin3 CS`、`pin6 SCK`、`pin8 MOSI`、`pin10 MISO`、`pin12 IRQ`。
  - LA debug: `pin23..30` 与 `pin38..45`。
- `constraints/spi_pll_osr16_lq144.sdc`
  - `capture_pclk_130_margin` 约束为 7.692ns，即 130.005MHz。
- `sim/tb_spi_pll_osr16.v`
  - SPI 级仿真，写 PLL、启动 OSR1/OSR8、读回 last-byte。
- `scripts/verify_spi_pll_osr16_la5016.py`
  - 板级验证脚本，支持 LA5016 抓波并生成 `.sr/.dsl/results.csv/results.json`。

## OSR 规则

产品只允许：

- `osr_mode=0`: `OSR1_BYPASS`，IDES8 byte 直通。
- `osr_mode=3`: `OSR8_FILTER`，每 8 个 sample 做 majority8 后输出 1 bit，累积 8 bit 后输出 1 byte。

`OSR8_FILTER` 平票规则固定为：

```text
ones >= 5 -> 1
ones <= 3 -> 0
ones == 4 -> 保持上一 filtered bit
```

`osr_mode=1/2` 不进入产品 datapath；需要原 OSR2/OSR4 的采样率时，软件降低 PLL `FCLK/PCLK` 并选择 `OSR1_BYPASS`。

## LA5016 映射

- CH0 / FPGA pin23: `PCLK`
- CH1 / FPGA pin24: ch0 byte_valid toggle
  - OSR1 下应为 `PCLK/2`
  - OSR8 下应为 `PCLK/16`
- CH2 / FPGA pin25: OSR active
- CH3 / FPGA pin26: `osr_mode[1]`
- CH4 / FPGA pin27: ch0 last-byte bit0
- CH5 / FPGA pin28: ch2 last-byte bit0，覆盖 tie-hold high
- CH6 / FPGA pin29: OSR status error
- CH7 / FPGA pin30: clock_ready

## 验证结果

仿真：

```text
PASS case mode=0 pclk=103 ch0=103 total=1648
PASS case mode=3 pclk=103 ch0=13 total=208
PASS tb_spi_pll_osr16
```

PR / timing：

- 器件：`GW1N-LV4LQ144C6/I5`，device version `B`
- Gowin：`V1.9.12.03`
- `capture_pclk_130_margin`: 约束 `130.005MHz`，Actual Fmax `147.565MHz`
- Setup violated endpoints: `0`
- Hold violated endpoints: `0`
- TNS: `0.000`

资源占用：

```text
Logic      707/4608  = 16%   (691 LUT, 16 ALU)
Register   470/3756  = 13%
CLS        549/2304  = 24%
I/O Port    22/120   = 19%
SSRAM        0
BSRAM        0
PRIMARY      3/8     = 38%
LW           1/8     = 13%
GCLK_PIN     2/6     = 34%
rPLL         1/2     = 50%
CLKDIV       0
DCS/DHCEN    0
```

板级 LA5016 验证：

1. 易观察 20MHz PCLK 组：`capture/spi_pll_osr16_la5016_20260710_164919`
   - OSR1: profile `160m`，PCLK 实测 `19.995055MHz`，CH1 实测 `9.997548MHz`，last-byte 为 `ff 00 0f f0` 重复。
   - OSR8: profile `20m`，PCLK 实测 `19.995055MHz`，CH1 实测 `1.249691MHz`，last-byte 为 `ff 00 ff 00` 重复。
2. 最高 PCLK 100MHz 组：`capture/spi_pll_osr16_la5016_20260710_165004`
   - OSR1: profile `800m`，PCLK 实测 `99.975439MHz`，CH1 实测 `49.987669MHz`，last-byte 为 `ff 00 0f f0` 重复。
   - OSR8: profile `100m`，PCLK 实测 `99.975439MHz`，CH1 实测 `6.248459MHz`，last-byte 为 `ff 00 ff 00` 重复。

LA 实测 PCLK 的约 `-246ppm` 偏差来自 LA 采样量化/测量误差；SPI 配置表中的 PLL 分频关系仍为整数 0% 频率误差。

## 当前结论

`SPI 设置 PLL + 16 路 OSR1_BYPASS/OSR8_FILTER` 的最小集成已通过仿真、PR 和上板 LA5016 验证。PCLK 100MHz 产品最高配置有 1.475x PR Fmax 余量，满足此前提出的 1.3x 余量要求。

下一步应在不改变本路线的前提下接入真实 TLVDS/IDES 输入，然后接 raw block ring、统计、encoder/frame FIFO。不得重新引入 OSR2/OSR4 或历史多级 CLKDIV/DCS 方案，除非有更新设计文档明确覆盖本文件。
