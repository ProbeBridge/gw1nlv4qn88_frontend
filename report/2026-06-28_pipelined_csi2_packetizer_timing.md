# 2026-06-28 流水化 CSI-2 Packetizer 与 TLVDS 时序复测

## 目标

将 `ides/raw pingpong/rle/frame buffer -> parlio/csi tx` 方案中的 CSI-2 packetizer 先做成可时序收敛的流水化实现，并用仿真、Gowin synthesis/PnR 复测确认 TLVDS soft D-PHY 的可用 byteclk。

本次只覆盖现有 probe 路径中的 `csi2_la_packetizer -> MIPI_TX_Advance_*`，不仿真 IDES。

## RTL 变更

文件：`src/rtl/csi2_la_packetizer.v`

- 将 `payload_ready` 改成寄存输出，减少 `payload_count -> 顶层 payload_counter CE` 的组合路径。
- 增加 payload prefetch/skid 缓存：在输出当前 `payload_word_q` 的同时预取下一字，`payload_valid=1` 时仍保持每 byteclk 输出 16 bit payload，不把 CRC 处理拆成 2 拍。
- 将 bit-loop CRC 改成 16 bit 并行 XOR 方程，CRC 仍按 CSI-2 payload 低字节后高字节更新。
- 在帧启动时预计算 FS/FE/long packet ECC，避免 ECC 组合逻辑进入发包状态输出路径。
- 增加 `hs_data*_i/hs_data_en_i` emit 流水寄存，使状态译码先进入内部 emit 寄存器，再驱动输出到 D-PHY IP。
- 将 `frame_number` 更新移动到帧启动阶段，帧内使用 `frame_number_tx` 锁存值，移除 `ST_DONE -> frame_number CE` 路径。
- 将 payload 计数器位宽按 `PAYLOAD_WORDS` 自动裁剪；64B payload 下由 16 bit 缩到 6 bit，消除 `payload_count_12` 等无意义高位路径。

## 仿真

命令：

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_csi2_la_packetizer_sim.ps1
```

结果：

- `PASS tb_csi2_la_packetizer`
- `PASS ... 78 CSI-2 bytes match expected packet`
- 已更新关键波形：
  - `caputure/csi2_la_packetizer/tb_csi2_la_packetizer.vcd`
  - `caputure/csi2_la_packetizer/csi2_la_packetizer_words.csv`
  - `caputure/csi2_la_packetizer/csi2_la_packetizer_lane0.sr`
  - `caputure/csi2_la_packetizer/csi2_la_packetizer_lane1.sr`
  - `caputure/csi2_la_packetizer/csi2_la_packetizer_lane0.dsl`
  - `caputure/csi2_la_packetizer/csi2_la_packetizer_lane1.dsl`

`.dsl` 文件继续包含 parallel/parallel8 decoder 配置，可直接用 hbview/DSView 类工具打开检查。

## Gowin PnR 结果

命令示例：

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_gowin_csi2_la_dphy_sweep.ps1 -Variant tlvds -ByteClkMHz 125
```

本轮复测结果：

| 变体 | byteclk | Setup 违例 | Hold 违例 | TNS | Fmax | 最差 slack | 结论 |
|---|---:|---:|---:|---:|---:|---:|---|
| TLVDS | 125 MHz | 0 | 0 | 0.000 ns | 130.389 MHz | +0.331 ns | 通过 |
| TLVDS | 130 MHz | 0 | 0 | 0.000 ns | 131.464 MHz | +0.085 ns | 通过但余量很薄 |
| TLVDS | 150 MHz | 41 | 0 | -20.787 ns | 122.649 MHz | -1.486 ns | 失败 |
| ELVDS | 125 MHz | 54 | 0 | -59.197 ns | 99.684 MHz | -2.032 ns | 失败 |
| ELVDS | 150 MHz | 74 | 0 | -70.311 ns | 112.313 MHz | -2.237 ns | 失败 |

TLVDS 125 MHz 的当前最差路径为 `u_packetizer/state_0_s1/Q -> u_packetizer/hs_data1_i_4_s1/D`，已不再是原来的 CRC 长组合链；CRC 相关路径在 TLVDS 125 下已有正 slack。

TLVDS 150 MHz 仍由 packetizer 状态译码/emit 控制路径限制，不建议作为当前架构目标。

## 结论

当前可落地工作点建议为 TLVDS byteclk 125 MHz。对应 2 lane、8 bit/lane 的 CSI TX 输入侧毛带宽约 250 MB/s，单 lane 约 1 Gbps。TLVDS 130 MHz 可作为实验上限观察点，但 +0.085 ns 余量不足以作为默认设计目标。

ELVDS 本轮不作为推荐方向：QN88 已按 TLVDS pin 资源做固定 CST，ELVDS 结果没有同等硬件意义，且当前 PnR 不收敛。

后续集成 `raw pingpong buffer -> RLE -> frame FIFO -> packetizer` 时，应以 TLVDS 125 MHz 作为 CSI TX byteclk 目标；如果后续必须超过 125 MHz，需要继续降低 packetizer 状态译码 fanout，或把发包控制改成更窄的 micro-op/stream sequencer。
