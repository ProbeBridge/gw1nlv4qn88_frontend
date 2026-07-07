# LV4 Capture Encoder Snapshot 2026-07-07

本目录是当前 GW1N-LV4LQ144 16ch capture/encoder 路线的冻结快照，用来防止后续多轮迭代后丢失关键约束或回到已证明不合适的方向。

源仓库提交：
- `0df0450 Add direct frame FIFO encoder probe`
- 分支状态：该提交已推送到 `origin/main`

## 已确认的产品方向

目标器件：
- `GW1N-4B / GW1N-LV4LQ144C6/I5`
- 目标内部处理时钟：125MHz
- bank 规则：bank0 用 `LVCMOS18` 给 MIPI LP/debug/control；其他 bank 用 `LVCMOS33`，兼容 TLVDS 方向。

前端低速模式：
- 不采用 per-channel 运行时全分频、全阈值、全模式 decimator。
- 可行方向是先用 PLL/CLKDIV/IDES 把采样率降到目标频率的 8 倍，再做固定 majority-8。
- 这意味着低速模式是真正的低采样率模式，不是先按 1GS/s 全量采样再做长窗口统计。
- 若所有 16ch 使用同一低速率，时钟结构最简单；若每 4ch group 独立低速率，则必须经 group-local block ring 做 CDC。

Collector 到 encoder 边界：
- 每 4ch group 独立一个 raw block ring BSRAM。
- block ring 是 CDC/弹性边界，不应把 filtered collector 数据直接送到共享 encoder 后等待。
- 这样可以避免后级 encoder 等低速数据时占用大量寄存器统计结果。
- 当前验证的 ring 形态：每 group 1 块 32-bit/36-bit SDPB BSRAM，逻辑上 4 个 slot，每 slot 128B。

Encoder/frame 方向：
- 当前最强方向是 2 个 8ch encoder，每个 encoder 独立 frame FIFO。
- 不再把 RLE/RAW encoded frame 先写 stage buffer 再复制到共享 frame FIFO。
- direct frame FIFO 去掉了 stage-buffer-to-frame-FIFO copy 和共享 FIFO 写仲裁。
- encoder 可以逐通道处理，每个通道一个 block 独立决定 RAW 或 RLE。

Frame 粒度：
- `u32 word` 表示一个 32-bit 数据单元。新文档中避免裸写 `word`，因为 Windows Calculator 把 `Word` 定义为 16-bit。
- raw block 没有改大：一个通道 raw block = 128B = 32 个 u32 word。
- RAW channel frame = 1 header + 32 个 raw u32 word = 33 个 u32 word。
- RLE channel frame = 1 header + 1 个 RLE token = 2 个 u32 word。
- frame FIFO 的 `almost_full` reserve 采用 33 个 u32 word，对应最大单通道 block frame。

Overflow 策略：
- encoder 只在开始写一个 channel frame 前检查 `fifo_almost_full`。
- 若 `almost_full` 未置位，整个 channel frame 写完，中途不在热路径检查 `full`。
- 若 `almost_full` 已置位：
  - 不读 raw ring；
  - 不写 partial normal frame；
  - latch `capture_stop_req` 和 `overflow_error`；
  - 等 frame FIFO drain 到 empty；
  - 用正常 header 格式写 `FRAME_ERROR`。

BSRAM 预算：
- 4 块 raw block ring BSRAM。
- 2 块独立 frame FIFO BSRAM。
- 当前前半链路合计 6/10 BSRAM。
- 剩余 4 块 BSRAM 必须留给最终输出 FIFO、CDC、SPI/SWD 或不可避免的 packet buffering。

## 已验证结果

固定 majority-8 16ch 低速滤波：
- 脚本：`hb_ip/scripts/run_gowin_hb_16ch_prediv8_majority_pr_lv4.ps1`
- 结果：125MHz 通过，Actual Fmax 129.511MHz。
- 资源：Logic 448/4608，Register 694/3756，CLS 554/2304，BSRAM 0/10。

4x4ch real PLL/CLKDIV/IDES + CDC block ring：
- 脚本：`hb_ip/scripts/run_gowin_hb_prediv8_4x4_cdc_ring_pr_lv4.ps1`
- 结果：125MHz 通过，`enc_clk` Actual Fmax 131.996MHz。
- 资源：Logic 1102/4608，Register 1720/3756，CLS 1300/2304，BSRAM 4/10。
- 意义：每 group 独立 PCLK 到共享 encoder clock 的 block-ring CDC 边界成立。

2x8ch direct frame FIFO encoder：
- 脚本：`hb_ip/scripts/run_gowin_hb_stat8x2_mask_frame_fifo_pr_lv4.ps1`
- 最终命令参数：`-ClkMHz 125 -RouteMaxfan 4 -PlaceOption 1 -RouteOption 1`
- 结果：Actual Fmax 132.480MHz，setup/hold violated endpoints 0/0，worst setup slack +0.452ns。
- 资源：Logic 704/4608，Register 548/3756，CLS 439/2304，BSRAM 6/10。
- 关键优化：增加 `S_CH_PREP`，提前 latch 当前通道 RAW/RLE 模式和 u32 frame count，避免 `rle_mask_q[ch_idx]` 直接进入 RAW counter enable 热路径。

对照结果：4ch shared-DIV all-rate filter
- 脚本：`hb_ip/scripts/run_gowin_hb_group4_shared_div_majority_pr_lv4.ps1`
- 结果：单个 4ch group 可过 125MHz，Actual Fmax 126.673MHz。
- 资源：Logic 1340/4608，Register 893/3756，CLS 916/2304。
- 结论：可作为 reduced-channel/runtime-flexible mode 候选，但 4 组简单复制会超过 LV4 资源预算，不能作为 16ch 主路径。

对照结果：stage-buffer baseline
- 独立 stage-buffer 版本曾通过 125MHz，但 worst setup slack 约 +0.004ns。
- direct frame FIFO split 后为 +0.452ns，且不增加 BSRAM。
- 结论：当前主线应使用 direct frame FIFO，而不是回到 stage-buffer-copy 架构。

## 快照内容

关键文档：
- `docs/task_report.md`

核心 RTL：
- `hb_ip/rtl/hb_stat16_stage_encoder.v`
- `hb_ip/rtl/hb_group4_prediv8_majority_filter.v`
- `hb_ip/rtl/hb_prediv8_ides16_frontend_probe.v`
- `hb_ip/rtl/hb_prediv8_4x4_cdc_ring_probe.v`

必要依赖：
- `src/rtl/gowin_rpll_50m_to_500m.v`
- `src/rtl/gowin_clkdiv4_local.v`
- `src/gowin_ddr_input1bit/gowin_ddr.v`
- `src/rtl/la_board_sdp36_dc.v`
- `src/rtl/la_async_fifo_small.v`

验证入口：
- `hb_ip/scripts/run_hb_stat8_mask_frame_encoder_sim.ps1`
- `hb_ip/scripts/run_hb_stat8_mask_stage_encoder_sim.ps1`
- `hb_ip/scripts/run_hb_stat16_stage_encoder_sim.ps1`
- `hb_ip/scripts/run_hb_group4_prediv8_majority_filter_sim.ps1`
- `hb_ip/scripts/run_hb_prediv8_4x4_cdc_ring_probe_sim.ps1`
- `hb_ip/scripts/run_gowin_hb_stat8x2_mask_frame_fifo_pr_lv4.ps1`
- `hb_ip/scripts/run_gowin_hb_prediv8_4x4_cdc_ring_pr_lv4.ps1`
- `hb_ip/scripts/run_gowin_hb_16ch_prediv8_majority_pr_lv4.ps1`

PnR 报告：
- `hb_ip/reports/gowin_hb_stat8x2_mask_frame_fifo_pr_lv4/clk125mhz/impl/pnr/probe.tr`
- `hb_ip/reports/gowin_hb_stat8x2_mask_frame_fifo_pr_lv4/clk125mhz/impl/pnr/probe.rpt.txt`
- `hb_ip/reports/gowin_hb_prediv8_4x4_cdc_ring_pr_lv4/pclk125mhz/impl/pnr/probe.tr`
- `hb_ip/reports/gowin_hb_prediv8_4x4_cdc_ring_pr_lv4/pclk125mhz/impl/pnr/probe.rpt.txt`
- 其他对照报告也已按原相对路径复制。

## 后续计划

1. 做最小 16ch capture-to-frame-fifo 集成 top  
   组合 4x 4ch prediv8 frontend、4x raw block ring、2x 8ch encoder、2x frame FIFO。先接 checksum/sink，不接复杂输出。

2. 验证完整前半链路 125MHz  
   目标不是刚好过线，而是保持接近当前 132.480MHz 的余量。若集成后低于 130MHz，应先拆控制路径。

3. 接 output drain boundary  
   两个独立 frame FIFO 后面必须接注册化聚合器。不要把 encoder state、FIFO flag、packetizer 控制放进同一拍组合路径。

4. 冻结 frame header  
   明确 normal RAW/RLE frame、`FRAME_ERROR`、overflow flags、channel id、block id、payload u32 count。

5. 做压力仿真  
   覆盖 all-RAW、all-RLE、混合、almost_full、capture stop、drain 后 error frame、重新开启 capture。

## 不应回退的方向

- 不要恢复 per-channel 运行时全分频、custom threshold、ANY/ALL/PICK_LAST 等多模式 decimator 作为 16ch 主路径。
- 不要让 filtered collector 数据直接等待共享 encoder。
- 不要在 encoder 热路径中逐拍检查 FIFO `full`。
- 不要把 8ch all-RAW 合并成一个 257-u32-word reserve 假设；当前 frame 粒度是单通道 block frame。
- 不要在当前 LV4 预算里新增大 stage buffer 后再复制到 frame FIFO，除非新的 PnR 明确优于 direct frame FIFO。
