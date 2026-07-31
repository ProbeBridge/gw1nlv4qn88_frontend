# GW1N-LV9 8 通道完整逻辑分析仪流水线验证

## 实现范围

- 器件：GW1N-LV9LQ144C6/I5。
- 时钟源：仅使用板上外部 50 MHz 时钟，未使用片内 OSC/OSCH。
- 采样入口：8 路 TLVDS，经 8 个 IDES8 输出 8-bit sample-major 数据。
- 测试入口：可切换为现有 post-IDES counter16，不占用外部回环引脚。
- 前端重排：sample-major 转为每通道连续 4-byte 的 channel-major 数据。
- raw block ring：每 4 通道一组使用 2 个 512x36 BSRAM；8 通道共 4 个
  BSRAM，每组 8 个 128-byte block slot，并保存 RAW/RLE 统计 sideband。
- 触发：保留当前采样触发、触发 block 标记和清空/重启路径；协议触发留待后续扩展。
- 编码：两组 raw ring 共享一个 62.5 MHz RAW/RLE encoder，RLE run 上限 63，
  frame 准入为原子操作。
- frame FIFO：4096x32，使用 8 个 BSRAM。
- CSI：frame FIFO 经 32-to-16 adapter 直接驱动精简 CSI-2 packetizer；
  两 lane、1 Gbps/lane、RAW8、每传输帧 8 行，每行 1920 byte。
- 控制与诊断：SPI 寄存器、sticky error、FIFO 水位、counter16 自检路径均已接入。

当前 FPGA 数据路径为：

`TLVDS -> IDES8 -> SM/CM -> raw ring -> single encoder -> frame FIFO -> CSI-2 TX`

P4 的 CSI RX -> PSRAM ring -> USB 2EP，以及 PC 2EP 接收/PRLB decode 位于相邻
仓库；本目录在 CSI 输出边界完成逐字节、ECC、CRC 和重启验证。

## 功能回归

最终 RTL 通过以下回归：

| 项目 | 结果 |
| --- | --- |
| Trigger | 29 个用例通过 |
| Source stage | 8/12/16 通道通过 |
| Raw ring | 8/12/16 通道、暂停时钟、release、tail 通过 |
| Encoder | run 1..63、RAW64/128、随机、tail、4^4 mix、原子准入通过 |
| Encoder 周期 | all-RAW 159 cycles；最坏 RLE63 back-to-back 186 cycles |
| Backlog | 256 blocks、512 frames、67072 words；最大 FIFO 519、最大占用 3 slots |
| Frame FIFO | 12000 次随机写读通过 |
| Descriptor CDC | 320 次事务通过 |
| CSI 协议 | 1920x546 两帧、2x548 bursts、ECC/CRC、D-PHY 周期通过 |
| Adapter stall | 64 行、1024 words、2048 beats 随机背压通过 |
| CSI E2E | 8 行、3840 words、7680 beats，无 underflow |
| Session restart | 丢弃旧会话 1203 beats，新会话完整 8 行 |
| 完整 8ch 链路 | 1920 samples、15 blocks、30 encoder frames、3930 encoded words、3840 CSI words |

packetizer 使用本地异步清零、同步释放的 run 级，消除了高扇出异步复位
recovery 关键路径。FIFO refill 使用独立事件寄存器，切断 packetizer 状态到
FIFO read enable 的跨模块组合路径，同时保持每行严格 480 次 32-bit 读取和
960 个 16-bit payload beat。

## 最终 PnR

最终候选使用 `baseline` 策略：

`reports/pipeline/8ch/baseline/20260731_125232_304_t7p915`

| 资源 | 使用量 |
| --- | ---: |
| Logic | 4357 / 8640 (51%) |
| Register | 3996 / 6843 (59%) |
| CLS | 3447 / 4320 (80%) |
| BSRAM | 15 / 26 (58%) |
| IOLOGIC | 22 / 121 (8 IDES8 + 3 OSER8) |

| 时钟域 | 实际频率 | PnR Fmax | 结论 |
| --- | ---: | ---: | --- |
| 外部系统时钟 | 50 MHz | 77.758 MHz | 通过 |
| Sample PCLK | 默认 20 MHz | 98.762 MHz | 默认 160 MS/s 通过 |
| Encoder | 62.5 MHz | 74.340 MHz | 通过，频率余量约 18.9% |
| CSI byteclk | 125 MHz | 128.695 MHz | 126.342 MHz 约束下 setup/hold 零违例 |

资源容量已经解决，但 100 MHz PCLK 的 800 MS/s 最高采样模式仍未闭合：
sample Fmax 为 98.762 MHz。当前建议把最高已实现模式限制到 PCLK 96 MHz，
即约 768 MS/s；默认 PCLK 20 MHz/160 MS/s 有充分余量。若按 Fmax/实际频率
至少 1.3 的产品目标计算，sample PCLK 应不高于约 76 MHz，encoder 应不高于
约 57 MHz，CSI byteclk 应不高于约 99 MHz。1 Gbps/lane CSI 和 62.5 MHz
encoder 因此属于性能验证点，不属于 30% 裕量的量产签核点。

## 镜像

固定本地镜像：

`artifacts/lv9_8ch_full_pipeline_baseline_20260731.fs`

- Size: 3558474 bytes
- SHA-256: `3FB1A1C3C9EEEFE9729CBA791A099B7A74ED0DB40A33311B03DD9A774459071D`

该 `.fs` 由当前最终 RTL 完整综合、布局布线并生成，已通过 OpenOCD 写入
GW1N-LV9 SRAM。器件 ID 为 `0x1100481b`，下载后状态为 `0x0003f020`。
counter16 模式的 FPGA -> P4 -> PC 板测结果见
`2026-07-31_lv9_8ch_full_chain_board_validation_cn.md`。该下载是易失 SRAM 配置，
不是外部 Flash 固化。

## 后续

1. 使用另一块 FPGA 产生 8 路已知 TLVDS 码型，验证真实 IDES 位序、采样相位、
   跨通道一致性和长时间误码率。
2. 加入协议触发后重新评估 8/12/16 通道的资源、时序和产品形态。
3. 产品模式优先使用有余量的采样/CSI 时钟；若必须保留 800 MS/s 和
   1 Gbps/lane 量产裕量，应继续做采样控制分级、encoder 并行化，或转向
   GW2A-18/GW3A。
