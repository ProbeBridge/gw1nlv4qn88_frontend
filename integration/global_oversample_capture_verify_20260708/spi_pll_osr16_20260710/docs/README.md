# SPI PLL + 16 路 OSR/统计集成验证记录

更新时间：2026-07-10 18:18

本目录用于验证当前产品路线中的前端最小闭环：

1. USB-SPI 透明寄存器桥写入 `PLL_SAMPLE` 动态参数。
2. GW1N-LV4 `rPLL CLKOUT` 输出 IDES8 `FCLK`，`CLKOUTD(SDIV=4)` 输出 capture `PCLK`。
3. 16 路内部确定性 byte pattern，不接真实 TLVDS/IDES，避免开发板接线冲突。
4. 16 路仅保留 `OSR1_BYPASS` 和 `OSR8_FILTER` 两种产品模式。
5. 新增 16 路 128B/channel block 统计，并通过 SPI 读取统计结果验证。

本 probe 仍不包含 raw block ring、encoder、frame FIFO、CSI TX。

## 关键文件

- `rtl/spi_pll_osr16_lq144_top.v`
  - 顶层集成 SPI reg bridge、动态 rPLL、16 路 OSR1/OSR8 datapath、16 路统计。
  - 统计已改为 4 个 `hb_stat4ch_bank_20260710`，每个 bank 管 4 路统计、本地配置寄存器和 bank 内 SPI 读回 mux。
  - bank 本地 `mode/pattern/clear` 寄存器必须保留 `syn_keep/syn_preserve`，否则 Gowin 会把等价寄存器跨 bank 合并，导致 Fmax 明显下降。
  - `0x20..0x3b` 保持 SPI 设置 PLL 协议，`0x3c=0x16` 标识本 probe。
  - `FW_VERSION=0x67`。
- `constraints/spi_pll_osr16_lq144.cst`
  - 外置 50MHz 晶振 `pin98`。
  - SPI: `pin3 CS`、`pin6 SCK`、`pin8 MOSI`、`pin10 MISO`、`pin12 IRQ`。
  - LA debug: `pin23..30` 与 `pin38..45`。
- `constraints/spi_pll_osr16_lq144.sdc`
  - `capture_pclk_130_margin` 约束为 7.692ns，即 130.005MHz。
- `sim/tb_spi_pll_osr16.v`
  - SPI 级仿真，覆盖 PLL、OSR1、OSR8、16 路统计寄存器。
- `scripts/verify_spi_pll_osr16_stats_spi.py`
  - 板级 SPI 统计读回验证脚本，不依赖外部 LA。
- `scripts/verify_spi_pll_osr16_la5016.py`
  - 早期 LA5016 抓波验证 OSR/PCLK 的脚本。

## 统计寄存器

`0x46[1:0]` 为统计测试 pattern 选择，只允许停止捕获时写入：

- `0`: 统计实际 OSR 输出 byte。
- `1`: 统计内部测试 pattern，用于 SPI 读回验证多种 RLE/RAW 决策。

`0x80..0xff` 为 16 路统计读回，每通道 8 个 8-bit 寄存器：

```text
base = 0x80 + channel * 8
base+0: block_seq
base+1: run_count
base+2: rle_payload_bytes[7:0]
base+3: {7'b0, rle_payload_bytes[8]}
base+4: selected_payload_bytes[7:0]
base+5: {5'b0, mode_rle, selected_payload_bytes[8], block_valid}
base+6: last_byte
base+7: {1'b0, live_byte_count[6:0]}
```

统计单位固定为每通道 128B block。当前 RLE token 按 2 byte 估算：`len[7:0] + value[7:0]`，所以：

```text
rle_payload_bytes = run_count * 2
mode_rle = (rle_payload_bytes < 128)
selected_payload_bytes = mode_rle ? rle_payload_bytes : 128
```

`stat_pattern=1` 时，各通道按 `channel % 4` 生成：

- `0`: 全 `0xff`，期望 `run_count=1`、RLE、payload 2B。
- `1`: 前 64B 为 `0x00`，后 64B 为 `0xff`，期望 `run_count=2`、RLE、payload 4B。
- `2`: `0xaa/0x55` 交替，期望 `run_count=128`、RAW、payload 128B。
- `3`: `0x0f/0x0f/0xf0/0xf0` 成对交替，期望 `run_count=64`、RAW、payload 128B。

## 验证结果

仿真通过：

```text
PASS case mode=0 pclk=102 ch0=102 total=1632
PASS case mode=3 pclk=102 ch0=13 total=208
PASS stat case mode=0
PASS stat case mode=3
PASS tb_spi_pll_osr16
```

Gowin PR 结果，4ch bank 化且保留本地配置寄存器：

```text
Device: GW1N-LV4LQ144C6/I5, device version B
Gowin:  V1.9.12.03

Logic      2682/4608 = 59%  (2586 LUT, 96 ALU)
Register   1512/3756 = 41%
CLS        1698/2304 = 74%
I/O Port     22/120  = 19%
SSRAM         0
BSRAM         0
PRIMARY       3/8    = 38%
LW            1/8    = 13%
rPLL          1/2    = 50%
```

相对 16 路平铺统计版本：

```text
Flat 16ch stats:
  Logic      2744/4608 = 60%
  Register   1584/3756 = 43%
  CLS        1737/2304 = 76%
  Fmax       120.987MHz
  Setup violated endpoints: 19

4x4ch bank stats:
  Logic      2682/4608 = 59%
  Register   1512/3756 = 41%
  CLS        1698/2304 = 74%
  Fmax       134.078MHz
  Setup violated endpoints: 0
```

`capture_pclk_130_margin` 严格 130MHz 余量约束通过：

```text
Constraint: 130.005MHz
Actual Fmax: 134.078MHz
Setup violated endpoints: 0
TNS: 0.000ns
Hold violated endpoints: 0
```

按当前产品最高实际 `PCLK=100MHz` 计算，当前 probe 约有 1.34x 余量，达到此前希望的 1.3x 余量。当前 Fmax 瓶颈已经从全局 `lane_stat_clear/lane_stat_pattern` 控制扇出转移到统计核内部 run 计数路径，例如 `stage_new_run -> run_count`、`run_count -> run_count_out/run_count`。

单纯把代码封装成 4ch 子模块并不一定改善 PR。第一次未保留本地配置寄存器时，Gowin 将等价 bank 寄存器跨 bank 合并，Fmax 降到 96.438MHz。有效改善来自 4ch bank 化加本地寄存器保留。

## 上板 SPI 验证

OpenOCD SRAM 烧录通过：

```text
JTAG tap: 0x1100381b
final user code: 0x0000ea5a
final SRAM status: done=1 valid=1 ready=1
```

SPI 统计读回脚本通过：

```text
python integration/global_oversample_capture_verify_20260708/spi_pll_osr16_20260710/scripts/verify_spi_pll_osr16_stats_spi.py

osr1_bypass_stats: profile=160m mode=0 pclk=20000000 stats_pass=True
osr8_filter_stats: profile=20m mode=3 pclk=20000000 stats_pass=True
```

输出文件：

- `capture/spi_pll_osr16_stats_spi_20260710_181557/results.csv`
- `capture/spi_pll_osr16_stats_spi_20260710_181557/results.json`

## 当前结论

本次已完成“先不接真实 TLVDS/IDES，加入 16 路统计功能，PR 验证，并通过 SPI 读取统计结果验证”的功能目标，并确认 4ch bank 化后的统计结构可以通过 130MHz PCLK 余量约束。

但资源仍偏高：在尚未接 raw ring、encoder、frame FIFO、CSI TX 前，CLS 已达 74%。下一步接产品链路时应优先保留 4ch bank 边界，继续避免全局控制信号跨 16 路直连，同时评估统计是否应随 raw block ring/encoder 节奏做进一步分时化。
