# Product Stage-A No-Filter Workspace

本目录是当前 Stage-A 产品化推进的自包含工作区。目录名保留历史阶段名称；当前 active baseline 不再包含 FPGA 内部滤波或过采样 datapath。

## Active Entry Points

- `fpga_stage_a_ides_stats_frame_8ch_lq144.gprj`: 当前可上板验证的 LV4 8ch Gowin 工程。
- `scripts/run_gowin_stage_a_ides_stats_frame_8ch_lq144.ps1`: 单进程构建当前 LV4 8ch 工程。
- `scripts/run_stage_a_ides_stats_frame_8ch_modelsim.ps1`: 当前 LV4 8ch ModelSim 回归入口。
- `scripts/validate_stage_a_ides_stats_frame_spi.py`: 当前 USB-SPI frame readback 校验脚本。
- `scripts/stress_stage_a_spi_clock.py`: P4 SPI 单次读回、无重试的寄存器长测脚本。
- `board_validation/2026-07-12_stage_a_8ch_build40_burst_trigger_validation.md`: 当前 `BUILD_ID=0x40` 的仿真、P&R、OpenOCD SRAM、USB-SPI burst、trigger 和稳定性板测报告。

## Current Baseline

- sample PLL 使用 `SDIV=20`。
- DCS 选择 `CLKOUT` 或 `CLKOUTD` 作为 `FCLK`。
- 一个 `CLKDIV /4` 从选中 `FCLK` 产生 `PCLK`。
- 第二个 rPLL 固定产生 `75MHz fast_clk`；SPI、encoder 和 frame FIFO 都在该时钟域，不需要额外 CDC。32-bit encoder 端口带宽为 `2.4Gbps`。
- 当前共享 CM raw ring 固定实现 4 个物理 `512x36` SDPB bank，共占 4 个 BSRAM。bank N 保存全局通道 `N*4..N*4+3`；LV4 build 只使能 ch0..ch7，后两个 bank 保留给后续 16ch 扩展。每个 bank 的地址保持 `{slot[1:0], local_ch[1:0], word_idx[4:0]}`，即 4 个 slot x 4 个通道 x 每块 32 个 32-bit word。
- 一个 384-bit 旋转 FF stage 保存前三个 16-byte plane，并在第四拍形成 per-channel 32-bit CM word；不使用额外 BSRAM 做 SM/CM staging。
- statistics 在 capture 期间逐通道累计 6-bit 饱和 `run_m1`。word30 sideband 保存低 4 位，word31 sideband 保存高 2 位和 64-run 饱和标志；encoder 每通道多读两个统计 word，不需要重新扫描 raw block。
- 1 个 `pb_stats_replay_encoder_word_pipeline_20260712`，RAW 路径保持 32-bit/clk。
- 1 个专用单时钟 `2048x32` frame FIFO 推导为 2 个 SDPX9B BSRAM；write/read、SPI overlay 和 encoder 全部使用固定 75MHz `fast_clk`。当前 8ch build 的 raw ring 4 个 BSRAM + frame FIFO 2 个 BSRAM，共占 6/10。
- 当前 product register bank 只提供 E3 `FRAME_*` 读出，不实现历史 16ch 原型中的 `RAW_WORD0_* / STAGE_RD_ADDR / GROUP_SEL` debug ABI。
- `CAPTURE_CTRL0[2:1]` 仅作为 reserved shadow，非零 start 必须拒绝。
- frame FIFO full/overflow 后 FPGA 必须自动停止采样。
- 当前接口保持 `VERSION=0xa8`、`BUILD_ID=0x40`。ModelSim 已通过 CM byte order、slot wrap、30/33/63/64-run、RAW/RLE frame、32/64-byte burst、burst abort fail-stop、level/rise/fall trigger、65536-block ID wrap、clear/restart、容量停止和吞吐断言。LV4 P&R setup/hold TNS 均为 0，资源为 Logic 3555/4608、Register 2290/3756、CLS 2059/2304、BSRAM 6/10；已完成 10MHz OpenOCD SRAM 下载和 8ch post-IDES counter16 USB-SPI readback。
- 当前产品验证器默认将 P4 SPI master 配置为 `15MHz`。该频率通过 100,784 次无重试寄存器事务和连续 10 轮双帧校验；`15.001MHz` 已出现数据错误，不得继续上调。
- P4 SPI worker 的锁等待和单笔传输超时为 100ms，低于整笔 USB 命令共享的 500ms deadline。超时路径会释放 CS、复位 GPSPI3、清理 worker 状态并保留原 clock/mode 重建总线；跨核 recovery request/done 使用临界区保护的单调 generation。status v2 的 stage 7/8/9 分别表示 recovering/recovered/recovery failed，`reserved2[15:8]` 返回 recovery 计数；主机仍兼容 status v1。

## Host Capture And Decode

`scripts/validate_stage_a_ides_stats_frame_spi.py` completes the host-side
capture path: it reads E3 frames, validates every declared length and channel
mask, decodes RAW/RLE payloads, checks group/block/slot continuity, and rejects
FIFO overflow, underflow, encoder errors, and any observed frame gap. A normal
capacity stop is reported separately because it truncates the requested time
window without dropping an already committed frame.

`BUILD_ID=0x3d` adds opcode `0x0b` frame burst reads. Explicit burst mode keeps
that protocol floor, while auto mode selects burst only for the verified
terminal-edge fix in `VERSION=0xa8 BUILD_ID>=0x3f`; older builds retain the
legacy register-pop path. Each burst header encodes
the exact requested byte count in address bits `[7:0]`, and the host never pops
beyond the current frame boundary. `BUILD_ID=0x3f` additionally bounds
`burst_take` by the exact number of payload bytes already started, preventing
the final physical SCK falling edge from issuing one extra FIFO pop.
`BUILD_ID=0x40` marks zero-length, header-aborted, or payload-aborted bursts as
sticky underflow. Prefetch remains destructive to meet the 15MHz first-byte
deadline, so an aborted transaction must be followed by frame clear/restart;
the integrity checker will not silently accept the shifted stream.

Capture four complete 8-channel counter16 blocks and export JSON plus VCD:

```powershell
python scripts/validate_stage_a_ides_stats_frame_spi.py `
  --source synthetic --channel-mask 0x00ff --frames 8 `
  --profile direct_160m --frame-read auto --frame-burst-bytes 64 `
  --output-json board_validation/captures/stage_a_counter16_4blocks.json `
  --output-vcd board_validation/captures/stage_a_counter16_4blocks.vcd
```

With `--profile keep`, pass the actual acquisition rate explicitly using
`--sample-rate-hz`. VCD reconstruction requires complete group sets; each
decoded channel byte is expanded in chronological `bit0..bit7` order.

## Sample Trigger

The host defaults to `--trigger-mode off`. `VERSION=0xa8 BUILD_ID>=0x3e`
supports `level`, `rise`, and `fall` comparison modes through registers
`0x18..0x21`. The masked comparison is:

```text
(sample & trigger_mask) == (trigger_value & trigger_mask)
```

`level` fires on the first matching sample, while `rise` and `fall` detect the
corresponding transition of that comparison result. The active 8-channel build
requires a nonzero mask within `0x00ff`. It retains 0..2 complete pre-trigger
blocks, the trigger block, and 0..3 complete post-trigger blocks. Each block is
1024 samples.

Capture two pre-trigger blocks, the trigger block, and one post-trigger block
from synthetic counter16. The low eight counter bits equal zero at block 2,
sample 0, so this command deterministically exercises the trigger path:

```powershell
python scripts/validate_stage_a_ides_stats_frame_spi.py `
  --source synthetic --channel-mask 0x00ff --profile direct_160m `
  --trigger-mode level --trigger-mask 0x00ff --trigger-value 0x0000 `
  --trigger-pre-blocks 2 --trigger-post-blocks 1 `
  --output-json board_validation/captures/stage_a_trigger_counter16.json `
  --output-vcd board_validation/captures/stage_a_trigger_counter16.vcd
```

Without an explicit `--frames`, the validator reads every retained block for
every enabled 4-channel group. It waits up to `--timeout-ms` for trigger
completion and always stops capture on success or timeout. JSON status reports
the programmed mode/mask/value, `armed/fired/complete`, trigger block ID, and
10-bit sample offset. Builds before `0x3e` are not probed for these registers.

Read trigger state without changing capture or popping the frame FIFO:

```powershell
python scripts/validate_stage_a_ides_stats_frame_spi.py --action status
```

## Deprecated Code

除上述 active entry points 外，本目录中旧阶段文件都视为 deprecated，不应被新工程引用。需要恢复旧基线时使用：

```text
git show 3b33559:integration/product_stage_a_osr8_only_20260711/<path>
```

本机可能保留未跟踪的 `integration/deprecated_product_stage_a_filter_removed_20260712`，其中包含大量生成报告，不属于主仓库。16ch/LV9 工程和并行脚本也只属于后续扩展工作，必须在有对应硬件后重新验证。

## Directory Rules

- 本目录内的 `.gprj`、脚本、仿真和文档不得引用本目录外的 RTL、约束或脚本。
- 可复用旧代码时，必须先复制到本目录再修订，不能用相对路径直接引用外部文件。
- 每次资源压缩或寄存器变更后，必须同步更新详细设计文档和板级验证报告。
- 每次 active bitstream 变更后，至少重复 USB-SPI smoke、PLL direct/divided path、mode guard、frame readback 和 DSLogic clock smoke。
- `board_validation/2026-07-12_stage_a_nofilter_sdiv20_board_validation.md` 只属于历史 `BUILD_ID=0x3a`，不得作为当前 shared-ring/statistics build 的硬件证据。
