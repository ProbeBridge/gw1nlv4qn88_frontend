# GW1N-9C CSI TX → ESP32-P4 CSI RX 重测记录（2026-07-30）

## 结论

GW1N-LV9LQ144C6/I5 C（GW1N-9C）到 ESP32-P4 的 2-lane、
1.0 Gbps/lane CSI-2 链路已跑通。

高吞吐配置（200 us 帧间隔、8 个 RX buffer）连续运行 120 秒：

- 25156 帧
- 26371537920 payload bytes
- 平均 payload 1757.825010 Mbps
- RX error 0
- CSI sticky error 0
- drop 0
- starvation 0
- RX ring high-water mark 2/8

## 代码基线

- ProbeBridge 基线：`dbd78027741b60fef5d43e5bbc90b083112b9aa0`
- ProbeBridge IDF 兼容提交：`560ac17`
- FPGA frontend：`a6cf4292b652977a9d8d3be92a2372a7fd4b8723`
- CSI RTL 复用既有 LV4 F7 验证代码，没有重写或重构 CSI 数据通路。
- FPGA 侧只做了 GW1N-9C 器件/PLL 目标修正、LQ144 引脚约束和 PnR
  参数固化。
- ProbeBridge 对 `spi_bus_config_t.dma_burst_size` 使用
  `ESP_IDF_VERSION >= 6.1.0` 条件编译，使本机 IDF 6.0.1 和更新 SDK
  都能保留正确行为。

## 引脚与电气核对

| 信号 | P/N 引脚 | Bank | PnR 电气类型 |
|---|---:|---:|---|
| HS CLK | 102/101 | 1 | LVDS25, 2.5 V |
| HS D0 | 92/90 | 1 | LVDS25, 2.5 V |
| HS D1 | 100/99 | 1 | LVDS25, 2.5 V |
| LP CLK | 129/130 | 0 | LVCMOS12, 1.2 V |
| LP D0 | 119/118 | 0 | LVCMOS12, 1.2 V |
| LP D1 | 128/124 | 0 | LVCMOS12, 1.2 V |

未读取或依赖开发板原理图、PCB 文件。

## PnR

正确器件目标是 `GW1N-9C`，JTAG IDCODE 为 `0x1100481B`。早期
`GW1N-9` 目标生成的镜像包含错误 ID `0x1100581B`，已弃用。

并行扫描使用 12～16 个相互隔离的 Gowin 工程。最终参数：

- `place_option=2`
- `route_option=1`
- `route_maxfan=5`
- `replicate_resources=0`
- `correct_hold_violation=0`
- byteclk PnR 约束 7.915 ns（实际功能周期 8.000 ns）

最终标准构建结果：

- setup violated endpoints: 0
- hold violated endpoints: 0
- worst setup slack: +0.024 ns
- byteclk Fmax: 126.721 MHz
- logic: 731
- registers: 554
- OSER8: 3

LV4 能直接通过而 LV9C 初始失败的主因不是容量，而是固定 LQ144 HS
引脚改变后的物理放置。相同 SoT 诊断锥在 LV4 上更集中；LV9C 初始放置
的跨列路由显著更长。通过约束驱动的 placement 搜索后关闭时序，没有改
CSI 状态机。

## 实际下载与链路验证

实际烧录镜像：

- `validated_20260730/gw1n9c_csi_f7_2lane_1g_tested.fs`
- SHA-256:
  `0000b529204078593bc4eb6d4b74fe70852728128d4952ef4ab2b4755b2bd29b`

HBProbe JTAG 以 100 kHz 下载；下载后：

- IDCODE `0x1100481B`
- FPGA SPI version/build 连续读取稳定为 `0xC7/0xF7`
- FPGA SPI 初始 status/control 为 `0xC0/0x00`

硬件测试记录：

1. 200 us gap、4-buffer：前 422 帧无 RX 数据错误，第 3 秒出现一次
   CSI bridge `discard` sticky (`int_raw bit 2`)。
2. 1 ms gap、8-buffer：30 秒通过，5389 帧，平均 1505.183249 Mbps，
   全部错误计数为 0。
3. 200 us gap、8-buffer：30 秒通过，6293 帧，平均 1757.860059 Mbps，
   全部错误计数为 0。
4. 200 us gap、8-buffer：120 秒通过，25156 帧，平均
   1757.825010 Mbps，全部错误计数为 0。

因此当前推荐 ESP32-P4 CSI RX 使用 8-buffer。4-buffer 的单次 discard
与 buffer 深度相关，但尚不能仅凭一次事件断言根因；若要作为量产配置，
下一步应继续做 30 分钟以上 soak 和上电循环测试。
