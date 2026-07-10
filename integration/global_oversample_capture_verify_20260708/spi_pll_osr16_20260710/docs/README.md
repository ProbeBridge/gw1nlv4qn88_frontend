# SPI PLL + OSR16 + Raw Ring + Encoder/FIFO 集成验证记录

更新时间：2026-07-10 19:40 +08:00

本目录是 `docs/r800_r640_pipeline_design_2026-07-07_185517.md` 路线下的产品化集成 probe。当前目标不是重写旧方案，而是在已验证的 SPI 动态 PLL、OSR1/OSR8、统计、raw block ring 基础上继续接入 encoder 与 frame FIFO，并通过 SPI 读回验证。

## 当前链路

1. USB-SPI 透明寄存器桥写入 `PLL_SAMPLE` 动态参数。
2. GW1N-LV4 `rPLL CLKOUT` 产生 IDES8 `FCLK`，`CLKOUTD(SDIV=4)` 产生 capture `PCLK`。
3. 当前 probe 仍使用内部 byte pattern，不接真实 TLVDS/IDES，避免开发板接线冲突。
4. 产品路线仅保留 `OSR1_BYPASS` 与 `OSR8_FILTER` 两种采样模式。
5. `hb_stage_a_raw_ring4_pipe_20260710` 每 4ch 一个 raw block ring，128B/channel block，每通道 4 slot。
6. 两个 `hb_replay16_frame_encoder_20260710` 分别处理 ch0..7 与 ch8..15。
7. 两个独立 `hb_spi_frame_fifo_20260710` 作为 encoder frame FIFO，通过 SPI 选择 FIFO0/FIFO1 后读出。

禁止退回“整块全同值才 RLE”的 encoder。当前 replay encoder 会重新扫描 raw block，按连续 run 生成多个 RLE token；一个通道 block 可以包含多个 run。

## 关键文件

- `rtl/spi_pll_osr16_lq144_top.v`
  - 顶层集成 SPI reg bridge、动态 rPLL、16 路 OSR1/OSR8、4 组 raw block ring、2 个 replay encoder、2 个 frame FIFO。
  - `FW_VERSION=0x68`。
  - 默认 `ENABLE_SPI_STATS=0`，避免重复综合 SPI-readable stats。raw ring 内部仍生成 encoder 所需的统计/描述符。
- `../stage_a_product_4ch_20260710/rtl/hb_stage_a_product_4ch_20260710.v`
  - 当前 raw block ring 与 descriptor 来源。
- `sim/tb_spi_frame_fifo_2enc.v`
  - 快速 SPI 级仿真，只验证 2 encoder + 2 frame FIFO 与 SPI 读出。
  - 覆盖多 run RLE：ch1 的 128B block 产生两个 64B run，RLE payload u32 为 `0x40ff4000`。
- `scripts/run_spi_frame_fifo_2enc_sim.ps1`
  - 快速仿真入口。
- `sim/tb_spi_pll_osr16.v`
  - 完整顶层 SPI 仿真入口，已加入 frame FIFO 路径；由于全顶层仿真很慢，当前主要用快速仿真验证 encoder/FIFO 协议。
- `scripts/verify_spi_pll_osr16_stats_spi.py`
  - 板级 SPI 脚本。默认验证 PLL 配置后 FIFO0/FIFO1 frame 读出；只有显式加 `--check-stats` 时才验证旧的 SPI stats 窗口。
- `fpga_spi_pll_osr16_lq144.gprj`
  - Gowin 工程，已加入 `la_async_fifo_small.v`、`la_board_sdp36_dc.v`、raw ring RTL。

## SPI Frame FIFO 寄存器

`0x60` 写入：

```text
bit0: pop 当前选择的 frame FIFO
bit1: clear 两个 frame FIFO 和两个 encoder，并停止采集
bit2: 选择 frame FIFO，0=FIFO0(ch0..7)，1=FIFO1(ch8..15)
```

读回窗口：

```text
0x60: {pop_valid, almost_full, full, empty, encoder_busy, encoder_overflow_error, ring_slot_overrun, ring_desc_overflow}
0x61: selected_fifo_used_u32[7:0]
0x62: selected_fifo_used_u32[9:8]
0x63: {3'd0, pop_valid, pop_tag[3:0]}
0x64..0x67: popped u32 little-endian
0x68..0x69: selected_fifo_words_written
0x6a..0x6b: selected_fifo_words_popped
0x6c..0x6d: selected_encoder_frames_encoded
0x6e: {fifo_sel, encoder_capture_stop_req, fifo_write_blocked, fifo1_almost_full, fifo0_almost_full, ring_release_overflow, fifo1_empty, fifo0_empty}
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

快速 SPI 仿真通过：

```powershell
powershell -ExecutionPolicy Bypass -File integration/global_oversample_capture_verify_20260708/spi_pll_osr16_20260710/scripts/run_spi_frame_fifo_2enc_sim.ps1
```

关键输出：

```text
PASS fifo0 drained 39 u32 words
PASS fifo1 drained 39 u32 words
PASS tb_spi_frame_fifo_2enc
```

仿真验证点：

- 两个 encoder 分别写两个独立 frame FIFO。
- SPI `0x60[2]` 能选择 FIFO0/FIFO1，`0x60[0]` 能逐 u32 pop。
- FIFO almost-full 后 encoder 置 `capture_stop_req/overflow_error`，上层可据此停止采集并等待 PC 读空 FIFO。
- ch0 全 `0xff` 被编码为 1 个 RLE token：`0x000080ff`。
- ch1 前 64B `0x00`、后 64B `0xff` 被编码为两个 RLE token：`0x40ff4000`。
- ch2 RAW block 的首个 raw u32 为 `0x55aa55aa`。
- FIFO1 的 header channel 映射为 ch8..ch15，验证 descriptor 中的 group id 被用于全局通道号。

## Gowin PR 结果

当前完整集成无法放入 GW1N-LV4：

```text
Device: GW1N-LV4LQ144C6/I5, device version B
Gowin:  V1.9.12.03

ERROR (RP0006): logic 6760 / 4608
detail: 6422 LUTs, 338 ALUs, 0 ROM16s, 0 SSRAMs
```

在关闭重复 SPI stats 前，资源为：

```text
logic 8542 / 4608
```

关闭 `ENABLE_SPI_STATS` 后下降到 6760，但仍然超过 LV4。由于综合在资源检查阶段失败，当前没有有效 Fmax 报告。

## 当前结论

功能方向上，2 encoder + 2 frame FIFO、SPI 读出、FIFO almost-full 自动停止采集的行为已经在快速仿真中闭环。实现方式没有使用“整块全同值才 RLE”的错误简化，而是保留 block 内多 run RLE。

工程可行性上，当前完整 RTL 资源仍明显超出 LV4，不能作为可上板产品版本。下一步应优先做资源收敛，而不是继续增加 CSI TX：

1. 重构 replay encoder，压缩 RLE byte 扫描状态机和 descriptor/raw mux。
2. 评估 raw ring descriptor FIFO 与 release FIFO 的资源占用，必要时做产品专用精简版。
3. 保持两个独立 frame FIFO，但减少每个 encoder 的并行选择逻辑。
4. 资源收敛后再恢复完整 PR/Fmax 目标：encoder 写 FIFO 时钟最低 81.25MHz，满足 2Gbps 设计带宽的 30% 余量。
