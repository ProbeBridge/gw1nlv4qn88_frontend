# Product Stage-A No-Filter Workspace

本目录是当前 Stage-A 产品化推进的自包含工作区。目录名保留历史阶段名称；当前 active baseline 不再包含 FPGA 内部滤波或过采样 datapath。

## Active Entry Points

- `fpga_stage_a_ides_stats_frame_8ch_lq144.gprj`: 当前可上板验证的 LV4 8ch Gowin 工程。
- `scripts/run_gowin_stage_a_ides_stats_frame_8ch_lq144.ps1`: 单进程构建当前 LV4 8ch 工程。
- `scripts/run_stage_a_ides_stats_frame_8ch_modelsim.ps1`: 当前 LV4 8ch ModelSim 回归入口。
- `scripts/validate_stage_a_ides_stats_frame_spi.py`: 当前 USB-SPI frame readback 校验脚本。
- `scripts/stress_stage_a_spi_clock.py`: P4 SPI 单次读回、无重试的寄存器长测脚本。
- `board_validation/2026-07-12_stage_a_8ch_lv4_validation.md`: 当前 `BUILD_ID=0x3c` 的仿真、P&R、OpenOCD SRAM 和 USB-SPI 板测报告。

## Current Baseline

- sample PLL 使用 `SDIV=20`。
- DCS 选择 `CLKOUT` 或 `CLKOUTD` 作为 `FCLK`。
- 一个 `CLKDIV /4` 从选中 `FCLK` 产生 `PCLK`。
- 第二个 rPLL 固定产生 `75MHz fast_clk`；SPI、encoder 和 frame FIFO 都在该时钟域，不需要额外 CDC。32-bit encoder 端口带宽为 `2.4Gbps`。
- 当前 LV4 build 使用 8 个 IDES8 byte 和 2 个物理 `512x36` CM raw-ring bank，共占 2 个 BSRAM。16ch 扩展目标恢复为 4 个 bank；地址保持 `{slot[1:0], local_ch[1:0], word_idx[4:0]}`。
- 一个 384-bit 旋转 FF stage 保存前三个 16-byte plane，并在第四拍形成 per-channel 32-bit CM word；不使用额外 BSRAM 做 SM/CM staging。
- statistics 在 capture 期间逐通道累计 6-bit 饱和 `run_m1`。word30 sideband 保存低 4 位，word31 sideband 保存高 2 位和 64-run 饱和标志；encoder 每通道多读两个统计 word，不需要重新扫描 raw block。
- 1 个 `pb_stats_replay_encoder_word_pipeline_20260712`，RAW 路径保持 32-bit/clk。
- 1 个专用单时钟 `2048x32` frame FIFO，占 4 个 BSRAM；write/read、SPI overlay 和 encoder 全部使用固定 75MHz `fast_clk`。当前 8ch build 的 raw ring + frame FIFO 共占 6 个 BSRAM。
- `RAW_WORD0_*` 通过 `GROUP_SEL` + `STAGE_RD_ADDR` 读回 selected physical bank 的 CM word；有效 E3 frame 从 `FRAME_*` 读出。
- `CAPTURE_CTRL0[2:1]` 仅作为 reserved shadow，非零 start 必须拒绝。
- frame FIFO full/overflow 后 FPGA 必须自动停止采样。
- 当前接口保持 `VERSION=0xa8`、`BUILD_ID=0x3c`。ModelSim 已通过 CM byte order、slot wrap、63/64-run、RAW/RLE frame、clear/restart、容量停止和吞吐断言。LV4 P&R setup/hold TNS 均为 0，并已完成 10MHz OpenOCD SRAM 下载、8ch synthetic counter16 和真实 IDES USB-SPI frame readback。
- 当前产品验证器默认将 P4 SPI master 配置为 `15MHz`。该频率通过 100,784 次无重试寄存器事务和连续 10 轮双帧校验；`15.001MHz` 已出现数据错误，不得继续上调。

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
