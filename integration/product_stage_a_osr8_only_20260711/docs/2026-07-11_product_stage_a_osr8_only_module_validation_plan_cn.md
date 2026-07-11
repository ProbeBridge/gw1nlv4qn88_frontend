# 2026-07-11 Product Stage-A OSR8-only 模块划分与验证计划

## 1. 边界

本计划用于新的自包含目录：

```text
integration/product_stage_a_osr8_only_20260711/
```

本目录用于重新推进 Stage-A 产品链路，不直接引用旧验证目录、旧失败 probe 或 `src` 目录。可以复用已有代码思想，但必须先复制到本目录，再按本计划裁剪和验证。

强制边界：

- 产品 datapath 只保留 `OSR1_BYPASS` 和 `OSR8_FILTER`。
- mode `1` 和 mode `2` 只能作为 reserved invalid 编码存在，start 前必须被拒绝。
- 不引入 QSPI，不引入内部 ILA，不引入额外 `CLKDIV/DCS/DHCEN` 低频路径。
- 采样时钟主线固定为 `PLL_SAMPLE CLKOUT -> FCLK`，`PLL_SAMPLE CLKOUTD(SDIV=4) -> PCLK`。
- RTL 不内置采样率表；软件通过 USB-SPI 写入 PLL 动态参数和 capture 配置。
- 每个功能阶段都必须上板验证。板级验证是阶段退出条件，不是最终阶段才做的补充。

## 2. 目录结构

```text
product_stage_a_osr8_only_20260711/
  board_validation/   板级验证方法、命令、结果记录
  capture/            DSLogic 或 USB-SPI 采集结果
  constraints/        本目录 bitstream 使用的 CST/SDC
  docs/               设计文档与计划
  reports/            PR、仿真、板测报告
  rtl/                本目录自包含 RTL
  scripts/            本目录自包含脚本
  sim/                本目录自包含 testbench
```

后续 `.gprj`、脚本和仿真命令只允许使用这些子目录中的文件。

## 3. 模块划分

### 3.1 SPI 与寄存器

拟建模块：

- `pb_spi_reg_bridge_20260711.v`
- `pb_capture_reg_bank_20260711.v`

职责：

- 保持当前 raw 8-bit USB-SPI read/write 最小协议。
- 暴露 scratch/version/status 寄存器，作为每个 bitstream 的板级 smoke test。
- 对 guarded 配置执行 stopped-state 写入约束。
- start 前检查 `channel_enable != 0`、`osr_mode` 只等于 bypass 或 majority8、PLL 参数 shadow 合法、`fclk_div_path == 0`。
- mode `1` 和 mode `2` 写入后允许读回 shadow，但 start 必须失败并置位 `invalid_start_cfg`。

阶段上板验收：

- USB-SPI 读 version/build_id。
- USB-SPI 写 scratch 后读回一致。
- 写合法 mode 后 start 成功，读 `capture_active` 或 `start_accepted`。
- 写 reserved invalid mode 后 start 失败，读 `invalid_start_cfg=1`，且 capture 不启动。

### 3.2 采样 PLL 与时钟观测

拟建模块：

- `pb_rpll_sdiv4_dyn_20260711.v`
- `pb_sample_clock_ctrl_20260711.v`

职责：

- 固定 `SDIV=4`。
- USB-SPI 写 `IDSEL/FBDSEL/ODSEL` shadow。
- stopped-state 执行 PLL reset/relock。
- 暴露 lock、busy、last profile tag 和参数回读。
- 将 `PCLK` 或分频后的观测脉冲接到 debug pin，供 DSLogic 验证。

阶段上板验收：

- USB-SPI 写至少 `800M/400M/100M/5M` 代表 profile 后读回参数和 lock stable。
- DSLogic CH0 对 FPGA pin23 抓 `PCLK` 或安全分频观测脉冲。
- 对 SPI 时序抓波时使用 CS 下降沿触发。

### 3.3 OSR8-only 采样处理

拟建模块：

- `pb_osr8_filter_20260711.v`
- `pb_osr8_lane4_20260711.v`

职责：

- bypass 模式每个 PCLK 输出一个 channel byte。
- majority8 模式跨 8 个 PCLK 累计，`ones >= 5` 输出 1，`ones <= 3` 输出 0，`ones == 4` 保持上一 filtered bit。
- 不实现其它 oversample window。
- 输出 valid 脉冲与 byte 数据供 raw ring 写入。

阶段上板验收：

- USB-SPI 配置 bypass 与 majority8 两种模式，读取 last-byte、valid_count、mode_active。
- DSLogic 对 pin23..pin30 抓 debug valid、sample tick 或测试图案节拍。
- majority8 模式的 valid 速率相对 PCLK 为 1/8，bypass 模式为 1/1。

### 3.4 4ch raw ring

拟建模块：

- `pb_raw_ring_4ch_20260711.v`
- `pb_block_descriptor_fifo_20260711.v`

职责：

- 4 路输入组成一个 storage group。
- 每组使用 1 块 32-bit raw block ring。
- 写入 channel-major byte/word。
- 产生 block descriptor、write pointer、drop/overflow/status 计数。

阶段上板验收：

- USB-SPI 读取 write pointer、block count、overflow/drop/status。
- 使用内部测试图案或外部输入，读回少量 raw word 验证递增和通道顺序。
- DSLogic 抓 block commit、ring write enable、valid pulse。

### 3.5 4ch Stage-A top

拟建模块：

- `pb_stage_a_4ch_top_20260711.v`

职责：

- 集成 SPI、寄存器、PLL、OSR8-only lane4、4ch raw ring。
- 只启用一个 4ch group，先闭合最小可验证产品路径。
- debug pin 使用本机 DSLogic pin23..pin30 连接。

阶段上板验收：

- USB-SPI 完成 version、PLL lock、capture start、status/counter/raw readback。
- DSLogic 验证 PCLK 或分频观测、valid pulse、block commit。
- 在 bypass 和 majority8 两种模式下分别完成 capture start/stop/readback。

### 3.6 16ch capture group top

拟建模块：

- `pb_stage_a_16ch_capture_top_20260711.v`

职责：

- 扩展到 4 个 4ch storage group。
- 4 组共享同一个 active capture profile。
- 每组各 1 块 raw ring。
- 支持 `channel_enable[15:0]` mask。

阶段上板验收：

- USB-SPI 对不同 channel mask 读取每组 block count 和 active mask。
- 验证关闭通道不产生写入或 descriptor。
- DSLogic 抓全局 PCLK、每组 commit 或 selected group debug pulse。

### 3.7 Replay encoder 与 frame FIFO

拟建模块：

- `pb_replay_encoder_20260711.v`
- `pb_frame_fifo_20260711.v`
- `pb_stage_a_frame_top_20260711.v`

职责：

- fast clock 域读取 descriptor。
- 共 2 个 replay encoder：encoder0 处理 group0/group1，encoder1 处理 group2/group3。
- 生成 RAW/RLE frame payload。
- 每个 encoder 一个 512x32 frame FIFO；`GROUP_SEL[1]` 选择 USB-SPI `FRAME_*` readback 的 FIFO。
- slot release 回写 raw ring。
- 任一 frame FIFO full 或 overflow 后必须在 FPGA 硬件内强制停止采样；软件清 FIFO/error 前不得重新开始采样。

阶段上板验收：

- USB-SPI 读取 frame FIFO level、frame header、payload 摘要和 slot release count。
- DSLogic 抓 encoder pop、frame write、release pulse。
- bypass 与 majority8 两种模式均需完成 frame readback。
- 故意不 drain frame FIFO，验证 full/overflow 后 `capture_active=0`，`STATUS0.overflow=1`，并用 DSLogic 测到 overflow/full seen 后 capture active 拉低。

## 4. 阶段退出条件

每个功能阶段都必须满足以下退出条件：

- `rg -n -i "[o]sr[24]" integration/product_stage_a_osr8_only_20260711` 无命中。
- `.gprj`、脚本和仿真文件不包含本目录外路径。
- 关键 RTL 仿真通过。
- Gowin PR 完成并记录资源、Fmax、timing violation。
- 板级验证完成，且结果写入 `board_validation/` 或 `reports/`。
- USB-SPI 或 DSLogic 至少一种板级证据覆盖该阶段的核心功能；时钟相关阶段必须包含 DSLogic 频率或脉冲抓波。

## 5. 外部 LA 固定接线

本机当前外置 LA 是 DSLogic：

| DSLogic channel | FPGA pin |
| ---: | ---: |
| CH0 | 23 |
| CH1 | 24 |
| CH2 | 25 |
| CH3 | 26 |
| CH4 | 27 |
| CH5 | 28 |
| CH6 | 29 |
| CH7 | 30 |

当前 S9 debug 信号：

- CH0: FCLK，PLL ready 后输出。
- CH1: PCLK，PLL ready 后输出。
- CH2: encoder0/encoder1 descriptor pop toggle XOR。
- CH3: encoder0/encoder1 frame FIFO write toggle XOR。
- CH4: encoder0/encoder1 raw slot release toggle XOR。
- CH5: capture active in PCLK domain。
- CH6: any frame FIFO overflow/full seen。
- CH7: any frame FIFO underflow seen。

## 6. 当前下一步

S1 SPI register bank 已完成：

- `pb_capture_reg_bank_20260711` 仿真通过。
- `fpga_stage_a_reg_smoke_lq144` Gowin PR 通过。
- SRAM 下载成功。
- USB-SPI 板级 smoke 通过：version/build、scratch、合法 bypass start、合法 OSR8 start、reserved mode 1/2 reject、active guarded write reject。
- 记录见 `board_validation/2026-07-11_stage_a_reg_smoke_validation.md`。

S2 sample PLL SDIV=4 direct 已完成：

- 新增 `pb_rpll_sdiv4_dyn_20260711.v` 与 `pb_sample_clock_ctrl_20260711.v`。
- 通过 USB-SPI 写 `IDSEL/FBDSEL/ODSEL` shadow，并在 stopped-state 执行 PLL reset/relock。
- Gowin PR 通过，使用 1 个 rPLL，setup/hold violated endpoints 均为 0。
- 上板验证 `800M/400M/100M/5M` profile 的参数读回、lock/ready status。
- DSLogic CH0 / FPGA pin23 已验证 5 MHz 与 100 MHz PCLK。
- 记录见 `board_validation/2026-07-11_stage_a_pll_sdiv4_validation.md`。

S3 OSR8-only lane4 已完成：

- 新增 `pb_osr8_filter_20260711.v`、`pb_osr8_lane4_20260711.v` 与 `pb_stage_a_lane4_lq144_top_20260711.v`。
- 仿真覆盖 bypass、majority8、`ones==4` hold 和 lane4 top valid 速率。
- Gowin PR 通过，使用 1 个 rPLL，setup/hold violated endpoints 均为 0。
- SRAM 下载成功，USB-SPI 读回 `VERSION=0xa8`、`BUILD_ID=0x33`、5 MHz PLL profile、bypass/OSR8 `COUNT0/LAST_BYTE0`。
- reserved mode 1 start 仍被拒绝，`INVALID_CFG=0x02`。
- DSLogic CH0/CH1 已验证 bypass byte event rate ~= PCLK，OSR8 byte event rate ~= PCLK/8。
- 记录见 `board_validation/2026-07-11_stage_a_lane4_validation.md`。

S4 4ch raw ring 已完成：

- 新增 `pb_block_descriptor_fifo_20260711.v`、`pb_raw_ring_4ch_20260711.v` 与 `pb_stage_a_raw_ring_lq144_top_20260711.v`。
- raw ring 只写入 full 4ch valid group；partial valid group 计入 drop。
- 仿真覆盖 raw write pointer、channel-major word 顺序、block commit、overflow/drop 和 S4 top SPI smoke。
- Gowin PR 通过，使用 1 个 rPLL 和 1 个 BSRAM，setup/hold violated endpoints 均为 0。
- SRAM 下载成功，USB-SPI 读回 `VERSION=0xa8`、`BUILD_ID=0x34`、raw write count、write pointer、block count、drop/overflow/status、raw word。
- reserved mode 1 start 仍被拒绝，`INVALID_CFG=0x02`。
- DSLogic CH0..CH3 已验证 bypass/OSR8 下 lane valid toggle、ring write toggle 和 block commit toggle 的速率比例。
- 已补测产品最低 bypass profile：`hardware_sample_rate=160MS/s`，`FCLK=80MHz`，`PCLK=20MHz`；DSLogic 1GS CH0..CH4 验证 FCLK/PCLK、lane valid toggle、ring write toggle、block commit toggle。
- 记录见 `board_validation/2026-07-11_stage_a_raw_ring_validation.md`。

S5 4ch Stage-A top 已完成：

- 新增 `pb_stage_a_4ch_top_20260711.v`，作为正式 4ch Stage-A top，`BUILD_ID=0x35`。
- S5 顶层闭合 SPI、寄存器、PLL、OSR8-only lane4、4ch raw ring、USB-SPI readback 和 DSLogic debug pin。
- 仿真覆盖 bypass、OSR8、partial drop 和 reserved mode reject。
- Gowin PR 通过，使用 1 个 rPLL 和 1 个 BSRAM，setup/hold violated endpoints 均为 0。
- SRAM 下载成功，USB-SPI 读回 `VERSION=0xa8`、`BUILD_ID=0x35`，并验证 160MS/s bypass、20MS/s OSR8、5MS/s OSR8 三个 profile。
- DSLogic 1GS CH0..CH4 已验证 FCLK/PCLK、lane valid toggle、ring write toggle、block commit toggle。
- 记录见 `board_validation/2026-07-11_stage_a_4ch_validation.md`。

S6 16ch capture group top 已完成：

- 新增 `pb_capture_reg_bank_16ch_20260711.v`、`pb_stage_a_4ch_group_20260711.v`、`pb_stage_a_16ch_capture_top_20260711.v`。
- 4 个 4ch storage group 共享同一个 capture profile、mode 和 `channel_enable[15:0]`。
- 新增 `GROUP_SEL=0x33`，USB-SPI 通过 selected group 共用 `COUNT/PTR/BLOCK/STATUS/DROP/OVF/RAW_WORD/DESC` 读回窗口。
- 当前 S6 规则：4-bit group mask 全开才写 raw ring，全关不写，partial mask 计入 drop。
- 仿真覆盖 all-groups bypass、all-groups OSR8、group2-only、partial group0 和 reserved mode reject。
- Gowin PR 通过，使用 1 个 rPLL 和 4 个 BSRAM，setup/hold violated endpoints 均为 0，capture PCLK Fmax 62.001 MHz。
- SRAM 下载成功，USB-SPI 读回 `VERSION=0xa8`、`BUILD_ID=0x36`。
- USB-SPI 板测通过 20MS/s OSR8 全 16ch、160MS/s bypass group2-only、partial group0 和 reserved mode reject。
- DSLogic 1GS CH0..CH4 已验证 20MS/s OSR8 all16 selected group0 与 160MS/s bypass selected group2 的 FCLK/PCLK、valid/write/block toggle。
- 记录见 `board_validation/2026-07-11_stage_a_16ch_capture_validation.md`。

S7 Replay encoder 与 frame FIFO 已完成：

- 新增 `pb_replay_encoder_20260711.v`、`pb_frame_fifo_20260711.v`、`pb_frame_reg_overlay_20260711.v`、`pb_stage_a_frame_top_20260711.v`。
- `BUILD_ID=0x37`，frame FIFO 深度为 2048 个 32-bit word，USB-SPI frame debug 寄存器位于 `0x34..0x3f`。
- frame FIFO full 或 overflow 后通过 `force_stop` 拉低 `capture_active`，并把 `STATUS0.overflow` 置 1；软件必须写 `FRAME_CTRL.clear` 清 FIFO/error 后再重启。
- 仿真覆盖 descriptor pop、3-word frame write、slot release、FIFO clear 和 overflow-stop。
- S6 回归仿真通过，确认新增 `force_stop` port 不改变 S6 行为。
- Gowin PR 通过：Logic 2293/4608，Register 2792/3756，BSRAM 8/10，rPLL 1/2，setup/hold violated endpoints 均为 0。
- SRAM 下载成功，USB-SPI 读回 `VERSION=0xa8`、`BUILD_ID=0x37`。
- USB-SPI 板测通过 20MS/s OSR8 全 16ch、160MS/s bypass group2、frame pop/readback、FIFO clear、reserved mode reject。
- overflow-stop 板测通过：FIFO 满后 `STATUS0=0x11`、`FRAME_STATUS=0x76`、`FRAME_LEVEL=2048`，capture inactive。
- DSLogic 1GS CH0..CH6 验证 FCLK/PCLK、descriptor pop、frame write、slot release，以及 overflow/full seen 到 capture active falling 的 79 ns 停采响应。
- 记录见 `board_validation/2026-07-11_stage_a_frame_validation.md`。
- S7/S8 的单 2048x32 frame FIFO 后来被判定不符合最终产品结构，只作为历史验证阶段保留。

S8 Frame FIFO RAW/RLE mix SPI readback 已完成：

- 在 `pb_replay_encoder_20260711.v` 中加入最小可验证 RAW/RLE mix payload。
- RAW frame 维持 `0xf7/e1/raw` 三 word 格式。
- MIX frame 使用 `0xf7/e2/mix01/mix23` 四 word 格式，其中 u16 slot 为 `{value[7:0], len_minus1[7:0]}`，`rle_mask` 指示哪些 slot 是 RLE token。
- 仿真通过 SPI pop FIFO，校验 bypass RAW frame 与 OSR8 MIX frame。
- Gowin PR 通过：Logic 2472/4608，Register 2796/3756，BSRAM 8/10，setup/hold violated endpoints 均为 0。
- SRAM 下载成功，USB-SPI 板测通过 FIFO 内容解码：RAW word `0x7261503f`，MIX metadata `0xe20e0001`，MIX payload `0x003f5500`、`0x003fff3f`。
- 当前 S8 RLE source 是 selected group summary byte，用于证明 SPI/FIFO/format/mix 解码闭环；下一阶段必须接入 raw ring block scan 和 multi-run RLE descriptor。
- 记录见 `board_validation/2026-07-11_stage_a_frame_mix_spi_validation.md`。

S9 Dual encoder + dual frame FIFO 修正已完成：

- `BUILD_ID=0x38`。
- `pb_stage_a_frame_top_20260711.v` 改为 2 个 `pb_replay_encoder_20260711` 实例和 2 个 `pb_frame_fifo_20260711` 实例。
- encoder0 处理 group0/group1，encoder1 处理 group2/group3。
- 每个 frame FIFO 为 512x32；`GROUP_SEL[1]` 选择 `FRAME_*` USB-SPI readback 的 FIFO。
- 任一 frame FIFO full/overflow 触发硬件 stop；`force_stop` 不再阻断 `GROUP_SEL`、`FRAME_CTRL.clear`、通道配置和错误清除等非启动写。
- 仿真通过：frame top 验证 encoder0/encoder1 RAW 和 MIX 读回，overflow-stop 阈值为 512；S6 16ch capture 回归通过。
- Gowin PR 通过：Logic 2832/4608，Register 3020/3756，BSRAM 6/10，rPLL 1/2，setup/hold violated endpoints 均为 0。
- P4 USB-SPI 固件修复：硬件 SPI 事务移至 core1 worker，TinyUSB control callback 只有限等待，避免 SPI polling 卡住时拖死 USB vendor request handler。
- SRAM 下载成功，USB-SPI 板测通过 `VERSION=0xa8`、`BUILD_ID=0x38`，encoder0 RAW group0、encoder1 RAW group2、encoder0 MIX group0、encoder1 MIX group2 均解码正确。
- P4 stress status：4047 次 SPI 事务后 `timeouts=0`、`busy_rejects=0`、`last_error=0`。
- 记录见 `board_validation/2026-07-11_stage_a_dual_encoder_fifo_p4_recovery_validation.md`。

S10 Resource-lean single encoder frame 已完成仿真、PR 与上板：

- `BUILD_ID=0x3a`。
- S10 是资源收敛基线，不继续沿用 S9 的双 encoder/双 FIFO 调试结构。
- 新增 `pb_fast_clock_80_20260711.v`，第二个 rPLL 产生 80 MHz fast clock：`IDIV=5/FBDIV=8/ODIV=8`，`IDSEL=59/FBDSEL=56/ODSEL=0x3c`，`FVCO=640MHz`。
- 新增 `pb_frame_async_fifo_20260711.v`，单个 512x32 async frame FIFO，写侧 80 MHz fast clock，读侧 USB-SPI sys clock。
- `pb_replay_encoder_pipe_20260711.v` 使用轮询式 4-group commit detector 和 pipelined RAW/RLE emit，避免 125 MHz 尝试中暴露的大扇出路径。
- `FRAME_*` readback 固定读单个 frame FIFO；`GROUP_SEL` 仍用于 selected raw group 读回。
- frame FIFO full 或 overflow 从写域/读域同步到 sys 域后触发 `force_stop`，满足“溢出后停止采样”的最终产品要求。S10 中 raw ring pointer wrap 仍通过 selected-group `STAGE_STATUS[2]` 观测，但不再污染 `STATUS0[4]`。
- ModelSim 通过：group active、bypass RAW group0/group2、OSR8 MIX group0/group2、frame FIFO full 后硬件 stop、reserved mode reject。
- Gowin PR 通过：Logic 2214/4608 49%，Register 2458/3756 66%，CLS 1882/2304 82%，BSRAM 5/10，rPLL 2/2，LW clock 8/8，`capture_pclk_20m` Actual Fmax 77.051 MHz，`fast_80m` Actual Fmax 85.232 MHz，setup/hold violated endpoints 均为 0。
- SRAM 下载成功：`idcode=0x1100481b`，`usercode=0x7d03`。
- USB-SPI 板测通过：version/build、PLL profile readback、bypass RAW group0/group2、OSR8 MIX group0/group2、FIFO full stop、clear 后重新 start。
- overflow-stop 读回：`STATUS0=0x11`，`FRAME_STATUS=0x76`，`FRAME_LEVEL=512`，`CAPTURE_CTRL0=0x00`；clear 后 `STATUS0=0x01`、`FRAME_STATUS=0x01`。
- DSLogic 1GS/s CH0..CH7 验证：FCLK 79.999687 MHz，PCLK 20.000000 MHz，fast clock 79.999687 MHz，full 到 active falling 为 85 ns，underflow edges 为 0。
- 记录见 `board_validation/2026-07-11_stage_a_frame_lean_160m_validation.md`。

S10 的 `CLS=82%`、`rPLL=2/2`、`LW=8/8` 说明完整产品仍有可行性威胁。下一阶段必须先做 S11 产品资源可行性门控：在关闭非产品 debug 后，分别加入 MIPI CSI TX IP 空壳、packetizer stub、SPI-to-SWD/JTAG 最小 shift engine，测完整产品资源地板。后续 timing 优化可并行跑 2 到 4 个仿真和 PR 策略；每个 PnR 必须使用独立 `impl/pnr_*` 目录，不能覆盖当前 S10 已验证 bitstream 与报告。
