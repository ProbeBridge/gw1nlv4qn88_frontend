# LV9 8 通道 BSRAM/CLS 优化记录

日期：2026-07-31 至 2026-08-01

## 目标

在不降低 8 通道采集、单 encoder 和双 lane CSI 峰值吞吐的前提下，优先用
GW1N-9 的 BSRAM 替换宽寄存器阵列与宽 mux，为协议触发和 SPI-JTAG/SWD
保留 CLS。所有实现均使用外部 50 MHz 晶振，未使用片内振荡器。

## 最终结构

1. 8 通道分成两个 4 通道组。每组 raw ring 使用 4 块 phase BSRAM，A 口以
   `512x32` 写入 sample-major 数据，B 口以 `2048x8` 读取指定通道 byte。
   capture 依据 sample index 低 2 bit 写 phase0..3；encoder 同拍读取四个
   phase byte，直接组成一个 32-bit channel-major word。
2. 每个 4 通道组另用 1 块 stats BSRAM，以 24 bit 保存四个 6-bit
   run-minus-one 统计值。raw 和 stats 端口完全独立，不再复用 phase1 端口。
   encoder 每个 128-byte block 只读一次统计信息和 128 次 raw 数据。
3. direct-stats encoder 与旧 metadata 路径完成逐 word A/B 对比：80,942 个
   输出 word 完全一致，SHA256 为
   `7E4ACABE8A9029C5F5187061E6A29B2E511E74A86785760E83D8D139806367CA`。
4. descriptor CDC 使用 2 块 BSRAM，payload entry FIFO 使用 3 块，
   4096x32 frame FIFO 使用 8 块。frame FIFO 的 empty 判定采用
   current/ahead/two-ahead Gray 指针分段比较，连续读追赶不会多读一个 word。
5. 触发掩码和值在采样域静态锁存，避免顶层配置总线进入逐通道比较长路径。
   CSI 适配器将 upper-half pop 直接由当前 word 有效位判定，删除了无意义的
   source-valid 反馈锥。

BSRAM 分配如下：

| 用途 | BSRAM |
|---|---:|
| 两组 phase raw ring | 8 |
| 两组 packed statistics | 2 |
| descriptor CDC | 2 |
| payload entry FIFO | 3 |
| 4096x32 frame FIFO | 8 |
| 合计 | 23/26 |

剩余 3 块 BSRAM 应优先留给协议触发状态或 SPI-JTAG/SWD 的 command/result
缓冲。继续把 encoder 的逐拍流水寄存器机械地换成 BSRAM 会增加端口调度和
延迟，不再是低风险优化。

## 资源结果

器件：`GW1N-LV9LQ144C6/I5`，Gowin `V1.9.12.03`。

| 项目 | 原始完整 8ch | 最终 validated | 净变化 |
|---|---:|---:|---:|
| Logic | 4357/8640 (51%) | 3311/8640 (39%) | -1046 |
| Register | 3996/6843 (59%) | 2579/6843 (38%) | -1417 |
| CLS | 3447/4320 (80%) | 2461/4320 (57%) | -986 |
| BSRAM | 15/26 (58%) | 23/26 (89%) | +8 |

原始报告：
`reports/pipeline/8ch/baseline/20260731_125232_304_t7p915`

最终报告和 bitstream：
`reports/pipeline/8ch/validated/20260801_003429_956_t7p700`

最终实现把 CLS 占用从 80% 降到 57%，释放 986 个 CLS；FF 比原始版本减少
1417 个。代价是 BSRAM 只剩 3 块，布局对 BSRAM 与其第一级寄存器的物理
距离较敏感。

## 时序结果

最终 PnR 使用 `validated` 策略，并用 7.7 ns byteclk 约束引导 CSI 域布局。
报告仍对 sample 和 encoder 使用 30% 左右的目标约束，因此相对这些目标有
负裕量；下表按真实工作频率判断是否可运行。

| 时钟域 | 实际频率 | PnR Fmax | 相对实际频率余量 |
|---|---:|---:|---:|
| osc | 50 MHz | 73.924 MHz | 47.8% |
| sample PCLK | 100 MHz | 107.338 MHz | 7.3% |
| CSI byteclk | 125 MHz | 125.094 MHz | 0.075% |
| encoder | 62.5 MHz | 76.963 MHz | 23.1% |

所有 hold endpoint 均通过。实际四个工作时钟均低于慢角 Fmax，但 sample 和
CSI 明显没有达到 30% 产品余量，尤其 CSI 只能判定为功能验证可用，不能直接
作为量产时序签核。23/26 BSRAM 也使不同 PnR 策略的结果波动明显。

若量产版本要求更高裕量，可选方向为：

- 将常规稳定模式降到 800 Mbps/lane 左右，把 1 Gbps/lane 保留为实验模式；
- 缩小 8-BSRAM frame FIFO，以缓存深度换 BSRAM 布局自由度；
- 对 frame FIFO bank 和第一级读取寄存器做明确 floorplan；
- 转向 GW2A/GW3A 等具有更宽松逻辑、RAM 和布线资源的器件。

## 验证

- phase raw ring：连续 block、随机 gap、10-block/8-slot wrap、capture/read
  并发、clear 落在 stats pending，以及 raw/stats oracle 均通过。
- frame FIFO catch-up：192 次写读、6 次 burst、166-cycle 读暂停、3 次追赶，
  覆盖指针 63 到 64 和完整 drain。
- C4 encoder：RAW、RLE 1..63 runs、多种 run 布局、128 组随机 oracle、
  tail sideband 和 4^4 混合均通过；direct-stats 最坏布局仍高于 2.8 Gbps
  raw-equivalent。
- capture/encoder/FIFO：8/12/16 参数形态、长背压、容量停止和恢复均通过；
  8 通道每 block 为 128 次 raw 读取和 1 次 stats 读取。
- 完整 capture-to-CSI：1920 samples、15 blocks、30 frames、3930 encoded
  words、3840 CSI words、8 lines，计数和内容 oracle 均通过。
- CSI：随机 ready stall、完整 1920-byte 行、ECC/CRC、underflow 边界、
  stop/clear/restart 均通过。
- descriptor、payload FIFO、采样时钟控制、触发比较和状态 CDC 回归均通过。

上述完整链路使用内部 counter16 数据源验证。真实 TLVDS 输入引脚当前未接
外部发生器，因此本轮不能宣称已完成真实 `TLVDS -> IDES8` 板级数据验证；
该部分只完成了 RTL、综合和可布通 PnR 实现；其中 CSI byteclk 在真实
125 MHz 工作点仅有 0.075% 裕量，尚不能视为产品级时序闭合。
