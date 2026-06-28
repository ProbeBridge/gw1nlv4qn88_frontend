# 2026-06-28 CSI TX 资源占用与 1.5G/lane 可达性评估

## 当前实现范围

当前资源与时序数据来自 `reports/gowin_csi2_la_dphy_sweep/tlvds_125mhz`，覆盖：

- `csi2_la_packetizer`
- Gowin `MIPI_TX_Advance_TLVDS_Top`
- 2 条 HS data lane + 1 条 HS clock lane
- LP/control/debug probe

这还不是完整 LA 前端，尚未包含 IDES、raw pingpong buffer、RLE、frame FIFO。

## 当前资源占用

TLVDS 125 MHz PnR 资源：

| 资源 | 使用量 | 利用率 |
|---|---:|---:|
| Logic | 253 / 4608 | 6% |
| LUT/ALU/ROM16 | 237 LUT + 16 ALU | - |
| Register | 163 / 3624 | 5% |
| CLS | 177 / 2304 | 8% |
| I/O Port | 18 / 71 | 26% |
| IOLOGIC | 6 / 56 | 11% |
| OSER8 | 3 | clock + 2 data lanes |
| BSRAM | 0 | 当前 probe 未用 RAM |
| Primary clock | 3 / 8 | 38% |
| GCLK pin | 3 / 3 | 100% |

结论：当前不是容量瓶颈。逻辑和 FF 余量很大，BSRAM 当前未使用；真正紧张的是高速串行输出时序、GCLK pin 占用、以及 QN88 true-LVDS pin 分配。

## 当前时序与带宽

当前 TLVDS sweep：

| byteclk | lane rate | 2-lane raw | PnR 结果 |
|---:|---:|---:|---|
| 125 MHz | 1.000 Gbps/lane | 250 MB/s | 通过，Fmax 130.389 MHz，worst slack +0.331 ns |
| 130 MHz | 1.040 Gbps/lane | 260 MB/s | 通过但很薄，worst slack +0.085 ns |
| 150 MHz | 1.200 Gbps/lane | 300 MB/s | 失败，41 setup endpoints，worst slack -1.486 ns |

当前可推荐工作点仍是 TLVDS 125 MHz。130 MHz 虽然 PnR 过，但余量太薄，不适合做默认频点。

CSI-2 协议有效载荷带宽取决于 frame 粒度。当前 64B payload probe 包为 78B 总传输，效率约 82.1%；实际 frame FIFO 若使用更大的 payload，FS/FE/header/CRC 开销会显著下降，接近 raw 带宽。

## ESP32-P4 接收能力

本地 Espressif 资料确认：

- ESP32-P4 MIPI CSI 为 2 data lanes，每 lane 最高 1.5 Gbps。
- IDF `esp_cam_ctlr_csi_config_t` 暴露 `data_lane_num` 与 `lane_bit_rate_mbps`。
- IDF ESP32-P4 CSI PHY PLL range 表覆盖到 `{1450, 1500, 0x2C}`。

因此，P4 接收端理论上支持 1.5G x 2 lane，即 3.0 Gbps raw = 375 MB/s raw。

## GW1N-LV4 QN88 发送端限制

要达到 1.5 Gbps/lane：

- 当前 8:1 OSER 路径需要 `byteclk = 1500 / 8 = 187.5 MHz`。
- 当前设计在 150 MHz byteclk 已经不收敛，187.5 MHz 没有现实余量。
- Gowin GW1N data sheet 对 GW1N-1/4/9 C6/I5 的 `FMAXOSERx 8:1/10:1 Gearbox maximum serial output rate` 标为 1000 Mbps；125 MHz x8 已正好是 1.0 Gbps/lane。
- soft MIPI D-PHY 总体特性写的是最高 4.8 Gbps、最多 4 data lanes，等效约 1.2 Gbps/lane；这仍低于 P4 的 1.5 Gbps/lane。
- 即使改成 16:1，所需 byteclk 可降到 93.75 MHz，但 serial output rate 仍是 1.5 Gbps/lane，仍超过 LV4 C6/I5 OSER/TLVDS 能力；并且当前 QN88/IP flow 没有可用 16:1 TX 证据。

结论：ESP32-P4 支持 1.5G x2 lane，但当前 GW1N-LV4QN88 + TLVDS soft D-PHY 发送端达不到。不能把 P4 RX 上限当作本 FPGA TX 可达目标。

## 提升空间

有提升空间，但主要不是把 CSI lane rate 提到 1.5G：

1. 资源容量方面还有空间
   后续加入 raw buffer、RLE、frame FIFO 后，逻辑仍大概率够用；BSRAM 会开始变成需要规划的资源。当前 probe 没用 BSRAM，raw channel-major 2KB 缓冲至少会消耗 1 个 16/18 Kbit BSRAM，frame FIFO 还会继续消耗 BSRAM。

2. 125 MHz 可以继续加固
   125 MHz 已过但仍应保守处理：减少 packetizer 状态译码 fanout、将 TX 输入改成更窄 micro-op/stream sequencer、对顶层 payload/RLE/frame FIFO 输出做寄存切分。

3. 130 MHz 只适合实验
   +0.085 ns 太薄，后续加入真实 RLE/frame FIFO 后很可能被吃掉。

4. 1.5G x2 需要换发送方案
   若必须利用 P4 的 1.5G/lane 上限，需要换成带真实高速 MIPI D-PHY TX 能力的器件/IP，或使用外部 MIPI D-PHY/CSI bridge/serializer。继续在 GW1N-LV4 QN88 TLVDS soft-DPHY 上挤 1.5G/lane 不现实。

## 建议

当前工程目标保持：

- 默认：TLVDS byteclk 125 MHz，1.0 Gbps/lane，2-lane raw 250 MB/s。
- 不默认启用：TLVDS 130 MHz。
- 不继续投入：TLVDS 150/187.5 MHz 作为 LV4 QN88 目标。

接下来应把工程精力放在 RLE/frame FIFO/CSI packetizer 的连续流稳定性、overflow 标记、P4 CSI RX + DMA2D/PSRAM 实测上，而不是把 LV4 的 soft-DPHY 推到 P4 的 1.5G/lane 上限。
