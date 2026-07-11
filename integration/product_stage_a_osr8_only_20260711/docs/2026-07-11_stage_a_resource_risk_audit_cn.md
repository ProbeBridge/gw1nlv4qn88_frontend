# 2026-07-11 Stage-A 资源风险审计

## 结论

当前 S9 `BUILD_ID=0x38` 已经可以上板验证双 encoder、双 frame FIFO 和 overflow-stop，但资源状态不能作为可继续叠加功能的基线：

| stage | Logic | Register | BSRAM |
| --- | ---: | ---: | ---: |
| S1 reg smoke | 246 / 4608, 6% | 190 / 3756, 6% | 0 |
| S2 PLL SDIV4 | 340 / 4608, 8% | 238 / 3756, 7% | 0 |
| S3 lane4 | 390 / 4608, 9% | 304 / 3756, 9% | 0 |
| S4 raw ring 4ch | 699 / 4608, 16% | 706 / 3756, 19% | 1 / 10 |
| S5 4ch top | 702 / 4608, 16% | 706 / 3756, 19% | 1 / 10 |
| S6 16ch capture | 1674 / 4608, 37% | 2032 / 3756, 55% | 4 / 10 |
| S9 dual encoder frame | 2832 / 4608, 62% | 3020 / 3756, 81% | 6 / 10 |

寄存器 81% 已经越过产品风险线。后续不能在 S9 上直接继续加 trigger、真实输入、协议输出或更复杂 RLE。

## 根因拆分

Gowin synthesis hierarchy 显示，S9 顶层直接寄存器约 1188 个，主要来自验证用全量观测 CDC：

- `sys_group_count_meta/sys_group_count`: 128 FF
- `sys_group_ptr_meta/sys_group_ptr`: 128 FF
- `sys_group_block_count_meta/sys_group_block_count`: 128 FF
- `sys_group_status_meta/sys_group_status`: 64 FF
- `sys_group_drop_count_meta/sys_group_drop_count`: 64 FF
- `sys_group_overflow_count_meta/sys_group_overflow_count`: 64 FF
- `sys_group_last_word_meta/sys_group_last_word`: 256 FF
- `sys_group_raw_word_meta/sys_group_raw_word`: 256 FF
- `sys_group_desc_level_meta/sys_group_desc_level`: 64 FF
- `sys_group_desc_ovf_meta/sys_group_desc_ovf`: 64 FF

这类全量双级同步对板级 USB-SPI 调试很方便，但不是最终产品结构。它既消耗大量 FF，也不是严格的多 bit CDC 方案。

其它热点：

- 2 个通用 `pb_replay_encoder_20260711` 合计约 539 FF、626 LUT。当前 encoder 模块按 4 group 通用结构写成，但每个实例实际只服务 2 个 group。
- 4 个 raw ring group 合计约 733 FF、514 LUT、4 BSRAM，其中每组包含验证计数器、last word、debug raw readback、descriptor FIFO 统计。
- `u_spi_bridge` 在 S9 中为 88 FF、661 LUT，是调试/寄存器可观测通道成本；产品保留 USB-SPI 配置时仍需承担一部分，但不应继续扩大寄存器窗口。

## 产品资源预算

在 GW1N-LV4QN88 上，建议把继续开发门槛设为：

| resource | hard stop | target |
| --- | ---: | ---: |
| Logic | 70% | <= 55% |
| Register | 70% | <= 60% |
| CLS | 75% | <= 65% |
| BSRAM | 7 / 10 | <= 6 / 10 |
| rPLL | 1 / 2 sample + 1 / 2 optional sys | 当前只用 1 / 2 |
| LW clock | 7 / 8 | <= 6 / 8 |

S9 当前 BSRAM 已回到可接受边界，主要 blocker 是 register 和部分 LUT。S10 后续证明仅看 Logic/Register 会低估风险：PnR 的 CLS、LW clock、rPLL 才是继续集成 MIPI CSI TX 和 SPI-to-SWD/JTAG 时的实际门槛。

## 降资源优先级

### R1: 删除全量验证 CDC，只保留产品必要状态

目标：移除 `sys_group_*` 全量同步窗口，改成 selected-group 窄读回或 sticky/status-only。

预期收益：

- Register 降低约 700 到 1000。
- Logic 降低约 200 到 400。

保留：

- `GROUP_SEL` 选择的最小 status。
- frame FIFO level/full/overflow/readback。
- overflow-stop 必需状态。
- 关键 LA debug pin。

移除或改为编译开关：

- 所有 group 的 `count/ptr/drop/overflow/raw_word/desc_level/desc_ovf` 同时同步。
- `RAW_WORD0_B0..B3` 任意地址 debug 读。
- 宽 last-word 全量读回。encoder 需要的数据应通过专用 descriptor/event 通路传递，不能通过调试寄存器 CDC 兼任。

### R2: 把 replay encoder 改为 2-group 专用模块

目标：每个 encoder 只处理 2 个 4ch group，接口只包含：

- 2 路 block/event 信息。
- 2 路 32-bit word 或后续真实 raw descriptor。
- 8-bit channel mask。
- 1-bit group base。

预期收益：

- 每个 encoder 减少约 80 到 130 FF。
- 两个 encoder 合计减少约 160 到 260 FF，并减少一部分 LUT。

### R3: raw ring 产品化裁剪

目标：raw ring 只保留产品需要的 ring pointer、block commit、overflow/drop sticky 和 descriptor/event 输出。

需要移除或参数化：

- `write_count` 16-bit debug counter。
- `drop_count/overflow_count` 8-bit counter，可改 sticky。
- `last_word` 和 `debug_read_word`，除非作为当前阶段验证开关。
- 当前 `pb_block_descriptor_fifo_20260711` 的 unused memory/last fields。最终要么实现真实 descriptor FIFO，要么彻底改为 event counter/sticky，不保留半成品。

### R4: 分离验证 bitstream 与产品 bitstream

S9 证明功能连通，但后续不能继续把验证寄存器视为产品接口。目录内应新增资源收敛阶段：

```text
S10 resource_lean_frame
```

S10 退出条件：

- 保持 `VERSION=0xa8`，更新 `BUILD_ID`。
- 仍能通过 USB-SPI 验证 start/stop、frame FIFO readback、overflow-stop。
- DSLogic 仍能看到 FCLK/PCLK、frame write、overflow-stop。
- `rg -n -i "[o]sr[24]" integration/product_stage_a_osr8_only_20260711` 无命中。
- PR 后 Register <= 70%，目标 <= 60%。
- BSRAM <= 6 / 10。

## 当前判断

产品可行性还没有被 S9 判死刑，因为最大寄存器热点来自验证观测结构，不是不可避免的 datapath。但它已经证明一个约束：GW1N-LV4QN88 不能承受“全量调试寄存器 + 双 encoder + 4 raw ring + 后续产品功能”同时存在。

下一步必须先做 S10 resource-lean frame，资源降下来并重新上板验证后，才能继续加真实输入、trigger 或更完整的输出协议。

## S10 80MHz lean frame 结果

已新增 S10 `BUILD_ID=0x3a`，用于验证单 encoder、单 frame FIFO、80 MHz fast clock 和 lean 观测窗口。`BUILD_ID=0x39` 曾用于 125 MHz 探索，资源方向正确但 timing 未收敛，不作为可上板基线。

S10 结构：

- `PLL_SAMPLE` 仍产生 capture `FCLK/PCLK`。
- 新增第二个 rPLL 产生 fast clock，目标为 80 MHz。
- fast rPLL 参数为 `IDIV=5/FBDIV=8/ODIV=8`，动态编码 `IDSEL=59/FBDSEL=56/ODSEL=0x3c`，`FVCO=640MHz`。
- 4 个 raw ring 保留，共 4 BSRAM。
- frame FIFO 改为单个 async FIFO，写侧在 fast clock，读侧在 USB-SPI `sys_clk`。
- replay encoder 改为单实例。
- 移除 S9 的全量 `count/ptr/drop/overflow/desc/raw` CDC，只保留最小 `block_count/status/selected_raw_word/frame` 读回。
- encoder 使用轮询式 commit detector 和 pipelined RAW/RLE emit，避免同一周期比较/装载 4 个 group 的大扇出。
- frame FIFO 写端 `wr_full` 寄存化，容量为 512 个 32-bit word；写域 full/overflow 同步到 sys 域后参与 `force_stop` 和 `FRAME_STATUS`。

S10 PR 资源：

| stage | Logic | Register | CLS | BSRAM | rPLL | LW clock |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| S9 dual encoder frame | 2832 / 4608, 62% | 3020 / 3756, 81% | not recorded | 6 / 10 | 1 / 2 | not recorded |
| S10 lean single encoder 125 MHz attempt | 2268 / 4608, 50% | 2499 / 3756, 67% | not recorded | 5 / 10 | 2 / 2 | not recorded |
| S10 lean single encoder 80 MHz pass | 2214 / 4608, 49% | 2458 / 3756, 66% | 1882 / 2304, 82% | 5 / 10 | 2 / 2 | 8 / 8 |

S10 资源结论：

- Register 从 S9 的 81% 降到 66%，已低于 70% hard stop，但仍高于 60% preferred target。
- Logic 从 S9 的 62% 降到 49%，重新回到可继续推进的范围。
- CLS 为 82%，已经超过 75% hard stop。它比 Logic 49% 更接近真实可放置/可布线风险，不能作为继续叠加 CSI 和 SWD/JTAG 的安全基线。
- BSRAM 为 5 / 10，符合产品边界。
- rPLL 用满 2 / 2；这意味着后续不能再占用额外 PLL。若 Gowin MIPI D-PHY TX IP 需要独占 PLL，则当前架构在 GW1N-LV4 上不可行，必须释放第二个 rPLL 或降低功能边界。
- LW clock 为 8 / 8，已经没有低扇出/局部时钟余量。后续任何 reset、CDC debug、分频观测或 IP wrapper 不能再随意引入 clock-like enable/reset 网络。

S10 timing 结论：

- 125 MHz attempt 未通过。流水化前 `fast_125m` Actual Fmax 约 75.458 MHz；加入 pipelined encoder 后仍只有约 72.445 MHz，setup violated endpoints 433。
- 80 MHz pass 已通过。最终 FIFO clear CDC 修复后的 `capture_pclk_20m` Actual Fmax 77.051 MHz，`fast_80m` Actual Fmax 85.232 MHz，setup/hold violated endpoints 均为 0。
- 80 MHz 对应 32-bit frame FIFO 写带宽约 `80MHz * 32 = 2.56Gbps`，低于 125 MHz 的 4Gbps，但当前阶段可接受。

ModelSim 验证：

- 已使用 `C:\intelFPGA\20.1\modelsim_ase\win32aloem` 跑通 S10 lean top。
- 覆盖 group active、bypass RAW group0/group2、OSR8 MIX group0/group2、frame FIFO full 后硬件 stop、reserved mode reject。
- ModelSim 暴露并修复三个问题：`can_write` 声明顺序不兼容 ModelSim；FIFO overflow toggle 读域同步链 clear 不完整，会导致 stale overflow 阻止后续 start；单域 clear 不能可靠清 fast-domain encoder 状态，已改为 sys-to-fast clear toggle CDC。
- `scripts/run_stage_a_frame_lean_modelsim.ps1` 已改为扫描 transcript 中的 `Fatal/FAIL/Errors`，避免 `$fatal` 后 `vsim.exe` 返回 0 时误判通过。

S10 上板结论：

- SRAM 下载成功：`idcode=0x1100481b`，`usercode=0x7d03`，bitstream CRC32 `0x5e70aa9f`。
- USB-SPI 验证通过：bypass RAW group0/group2、OSR8 MIX group0/group2、FIFO full 后硬件 stop、`FRAME_CTRL.clear` 后恢复 start。
- overflow-stop 关键读回：`STATUS0=0x11`，`FRAME_STATUS=0x76`，`FRAME_LEVEL=512`，`CAPTURE_CTRL0=0x00`。
- clear 后关键读回：`FRAME_STATUS=0x01`，`STATUS0=0x01`，post-overflow OSR8 group0 可重新采样并读出 80 个 frame word。
- DSLogic 1GS/s CH0..CH7 验证：CH0 FCLK 79.999687 MHz，CH1 PCLK 20.000000 MHz，CH2 fast clock 79.999687 MHz；CH6 full 到 CH5 active falling 为 85 ns；CH7 underflow edges 为 0。

S10 当前结论：80 MHz lean frame 已完成仿真、PR 和上板验证，但只能作为功能正确性基线，不能作为完整产品集成的资源安全基线。`CLS=82%`、`LW=8/8`、`rPLL=2/2` 说明继续直接加入 MIPI CSI TX packetizer/DPHY 和 SPI-to-SWD/JTAG 会威胁可行性。125 MHz 暂不继续消耗时间，除非后续输出链路重新证明必须高于 2.56Gbps frame write bandwidth。

后续时序/资源优化可以并行跑 2 到 4 个仿真和 PR 策略，但每个 PR 必须写入独立目录，例如 `impl/pnr_fast80_seed1`、`impl/pnr_fast80_seed2`、`impl/pnr_fast80_retime`，避免覆盖当前已验证基线。

## 下一步：S11 产品资源可行性门控

在继续实现真实功能前，先做 S11 resource feasibility gate。S11 目标不是上板验证完整数据流，而是确认完整产品的资源地板：

- 以 S10 为输入，但关闭所有非产品 debug 输出、DSLogic event toggle、历史验证计数器和宽 CDC 观测窗口。
- 加入 Gowin MIPI D-PHY TX IP 的最小可综合/可 PR 壳，确认是否需要额外 PLL、全局时钟或大量 CLS。
- CSI packetizer 先只接最小 header/payload valid-ready stub，不接真实压缩数据，测 packetizer 控制平面资源。
- SPI-to-SWD/JTAG 先只允许最小 shift engine 或 pin sequencer；DAP/SWD/JTAG 高层协议优先保留在 ESP32-P4 侧，FPGA 不实现完整 DAPLink 协议栈。
- 每个尝试写入独立 `impl/pnr_s11_*` 目录，保留 S10 已验证 bitstream。

S11 退出门槛：

| resource | required before real feature integration |
| --- | ---: |
| CLS | <= 70%，目标 <= 65% |
| Register | <= 60% |
| Logic | <= 55% |
| BSRAM | <= 6 / 10 |
| rPLL | 若 MIPI 需要 PLL，则必须释放或共享一个 PLL；不能超过 2 / 2 |
| LW clock | 不得继续保持 8 / 8 满占用，目标 <= 6 / 8 |

如果 S11 空壳加入 MIPI TX IP 后 CLS 超过 90% 或 PLL 需求无法满足，则 GW1N-LV4LQ144 对“capture + CSI TX + SPI-to-SWD/JTAG”完整产品不可行，需要砍 FPGA 内功能、把协议移到 P4，或换更大器件。
