# SPI PLL + OSR16 + Raw Ring + Encoder/FIFO 集成验证记录

更新时间：2026-07-10 20:45 +08:00

本目录是 `docs/r800_r640_pipeline_design_2026-07-07_185517.md` 路线下的 LV4 产品化集成 probe。当前版本的重点是压低资源，验证 SPI 动态 PLL、OSR1_BYPASS/OSR8_FILTER、16 路统计决策、4 组 raw block ring、encoder 直写 frame FIFO 的最小闭环。

## 当前链路

1. USB-SPI 透明寄存器桥写入动态 rPLL 参数。
2. GW1N-LV4 `rPLL CLKOUT` 产生 IDES8 `FCLK`，`CLKOUTD(SDIV=4)` 产生 capture `PCLK`。
3. 当前 probe 使用内部 byte pattern，不接真实 TLVDS/IDES，避免开发板接线冲突。
4. 产品路线仅保留 `OSR1_BYPASS` 与 `OSR8_FILTER` 两种采样模式。
5. 每 4ch 一个 raw block ring，128B/channel block，每通道 4 slot，每组 1 个 BSRAM。
6. 统计阶段只输出每个 channel block 的 RAW/RLE 决策和 payload_u32，不生成 RLE token。
7. LV4 baseline 使用 1 个 16ch time-mux replay encoder + 1 个 frame FIFO，降低资源压力。
8. replay encoder 读取 raw ring 后重新扫描 block，生成 block 内多 run RLE token，禁止退回“整块全同值才 RLE”。

## 关键文件

- `rtl/spi_pll_osr16_lq144_top.v`
  - 顶层集成 SPI reg bridge、动态 rPLL、16 路 OSR1/OSR8、4 组 raw block ring、1 个 replay encoder、1 个 frame FIFO。
  - `FW_VERSION=0x68`。
  - 默认 `ENABLE_SPI_STATS=0`，避免重复综合 SPI-readable stats。raw ring 内部仍生成 encoder 所需描述符。
- `../stage_a_product_4ch_20260710/rtl/hb_stage_a_product_4ch_20260710.v`
  - 当前 raw block ring 与 compact descriptor 来源。
  - 产品 top 使用 `hb_stage_a_raw_ring4_lean_20260710`。
- `sim/tb_spi_frame_fifo_2enc.v`
  - 快速 encoder/FIFO 协议仿真，保留两个 standalone encoder/FIFO 以覆盖双路扩展能力。
  - 覆盖多 run RLE：ch1 的 128B block 产生两个 64B run，RLE payload u32 为 `0x40ff4000`。
- `scripts/verify_spi_pll_osr16_stats_spi.py`
  - 板级 SPI 脚本。当前硬件默认只验证 FIFO0；如需验证旧双 FIFO standalone 结构，可传 `--fifo-count 2`。
  - 默认不验证 `0x80+` SPI stats 窗口；只有显式加 `--check-stats` 且硬件以 `ENABLE_SPI_STATS=1` 构建时才检查。

## Compact Descriptor

raw ring 内部 descriptor 为 13 bit：

```text
[12:11] group_id
[10:9]  local_ch
[8:7]   slot
[6]     mode_rle
[5:0]   payload_u32
```

`seq` 当前固定为 0。旧 4ch core 对外仍可重组为 32bit descriptor，兼容已有 Stage A testbench。

## SPI Frame FIFO 寄存器

`0x60` 写入：

```text
bit0: pop FIFO0 的 1 个 u32
bit1: clear frame FIFO 和 encoder，并停止采集
bit2: 兼容保留；当前 LV4 baseline 固定为 FIFO0
```

读回窗口：

```text
0x60: {pop_valid, almost_full, full, empty, encoder_busy, encoder_overflow_error, ring_slot_overrun, ring_desc_overflow}
0x61: fifo_used_u32[7:0]
0x62: fifo_used_u32[9:8]
0x63: {3'd0, pop_valid, pop_tag[3:0]}
0x64..0x67: popped u32 little-endian
0x68..0x6d: 资源优化后读 0，累计调试计数器已移除
0x6e: {1'b0, encoder_capture_stop_req, fifo_write_blocked, 1'b0, fifo_almost_full, ring_release_overflow, 1'b1, fifo_empty}
0x6f: {ring_desc_full[3:0], ring_desc_empty[3:0]}
```

## Frame 格式

每个 channel block 先写 1 个 header u32：

```text
tag  = 0xf
data = {8'hfb, ch[3:0], seq[7:0], mode_rle, payload_u32[8:0], slot[1:0]}
```

RAW payload：

```text
tag  = 0x1
data = raw u32
```

RLE payload：

```text
tag       = 0x2
u16 token = {len[7:0], value[7:0]}
data      = {token1, token0}
```

如果 RLE token 数为奇数，最后一个 payload u32 的高 16bit 填 0。

## 已通过验证

Stage A 4ch 回归仿真：

```powershell
powershell -ExecutionPolicy Bypass -File integration/global_oversample_capture_verify_20260708/stage_a_product_4ch_20260710/scripts/run_stage_a_product_4ch_sim.ps1
```

encoder/FIFO 快速仿真：

```powershell
powershell -ExecutionPolicy Bypass -File integration/global_oversample_capture_verify_20260708/spi_pll_osr16_20260710/scripts/run_spi_frame_fifo_2enc_sim.ps1
```

关键输出：

```text
PASS fifo0 drained 39 u32 words
PASS fifo1 drained 39 u32 words
PASS tb_spi_frame_fifo_2enc
```

Gowin PR：

```powershell
powershell -ExecutionPolicy Bypass -File integration/global_oversample_capture_verify_20260708/spi_pll_osr16_20260710/scripts/run_gowin_spi_pll_osr16_lq144.ps1
```

当前可完成 placement/routing/bitstream，但 PCLK 时序未达产品目标：

```text
Device: GW1N-LV4LQ144C6/I5, device version B
Logic:    3666/4608  80%
Register: 2889/3756  77%
CLS:      2213/2304  97%
BSRAM:    5/10       50%

capture_pclk_130_margin constraint: 130.005 MHz
reported actual Fmax:              59.772 MHz
```

注意：当前 probe 使用内部常量/模式数据，综合会 sweep 掉多数 OSR8 filter instance；接入真实 TLVDS/IDES 后资源和时序需要重新评估。

## 当前结论

资源方面，关闭重复 SPI stats、压缩 descriptor、移除频率影子寄存器和调试计数器后，当前最小 baseline 能放入 LV4 并生成 bitstream。

时序方面，PCLK 域仍不满足 100MHz/130MHz 目标。最差路径在 raw ring 的最后 byte 同拍 run_count/payload/descriptor 组合决策链；尝试增加一拍 descriptor finalize 会通过仿真，但因 CLS 过紧导致 placement 失败。下一步应优先做不增加大量寄存器的 raw ring 时序重构，或改成 encoder/raw ring 同域、减少 CDC FIFO 和 descriptor 组合深度后再恢复 2 encoder/2 FIFO 或 CSI TX。
