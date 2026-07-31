# GW1N-LV9 8 通道完整链路板级验证

## 结论

本次已在 GW1N-LV9LQ144 开发板、ESP32-P4 和 PC 之间跑通以下产品路径：

`8x TLVDS -> IDES8 -> SM/CM -> raw block ring -> RAW/RLE encoder`

`-> frame FIFO -> 2-lane CSI-2 TX -> P4 CSI VDMA -> PSRAM ring`

`-> USB EP 0x85/0x86 -> PRLB 重排/CRC -> E3 decode -> 8ch packed samples`

板上 synthetic counter16 模式通过 8 帧、28 帧、连续重启和 510/512
满环验证。最大一次导出恢复了每通道 `19,854,336` 个采样点，8 通道
counter16 oracle 全部通过；FPGA pipeline、P4 CSI、VDMA、SPI 和 USB 错误计数均为
零。需要注意，synthetic counter16 的注入点在 IDES/CM 之后，因此这项强校验覆盖
raw ring 到 PC decode，不覆盖物理 TLVDS、IDES8 和 SM/CM 转换。external 模式仅在
未接线的输入 pin 上完成了冒烟，不能解释为 IDES 位序或采样相位验证通过。

这证明当前 LV9 可以承载 8 通道产品架构和完整数据面。它尚不是 800 MS/s 或全链路
30% 时序裕量的量产签核结果；是否转向 GW2A-18/GW3A，应在协议触发规模、目标采样率
和外部已知码型验证完成后再决定。

## 数据架构

### FPGA

- 时钟仅来自板上外部 `50 MHz`，未使用片内 OSC/OSCH。
- 8 个 TLVDS 输入各进入一个 IDES8；默认 `FCLK=80 MHz`、`PCLK=20 MHz`，即
  每通道 `160 MS/s`。
- SM/CM 每 4 个 PCLK 周期形成每通道连续的 32-bit word。每通道 block 为
  `128 byte`，供 encoder 保持 32-bit 读取，不退化为逐 byte 读取。
- raw ring 每 4 通道一组，使用两个 `512x36` BSRAM；每个 slot 保存
  `4 ch x 128 byte` 及统计 sideband。8 通道共两组、4 个 BSRAM、每组 8 个 slot。
- 两组 raw ring 共用一个 `62.5 MHz` encoder。encoder 每周期处理 4 byte，支持
  每通道独立 RAW/RLE 选择和 `1..63` 个 run；每个 8ch block 产生两个 4ch E3 frame。
- encoder 的 98-bit entry queue 使用 3 个 BSRAM；`4096x32` frame FIFO 使用
  8 个 BSRAM。总计 15 个 BSRAM。
- frame FIFO 经 32-to-16 adapter 送入精简 CSI-2 packetizer。输出为 RAW8、
  `1920x8`、每 CSI frame `15,360 byte`，两 lane 各 `1 Gbps`。
- FPGA SPI `0x20` 暴露 capture、encoder、frame FIFO 和 CSI sticky fault；触发位置写入
  E3 header，GPIO IRQ 只给 P4 提供近似冻结锚点。

### P4 与 PC

- P4 CSI VDMA 直接把每个 `15,360-byte` frame 写入对齐的 PSRAM slot，不在实时路径上
  由 CPU 复制或逐帧解析 E3。
- PSRAM ring 最大 512 slot，共 `7,864,320 byte`。触发后按 pre/post/guard 配置冻结
  近似历史窗口；精确触发 block 和 sample offset 由 PC 解码 E3 header 得到。
- 冻结区封装为带 sequence、generation、wrap、CRC32 的 PRLB block，由 USB bulk
  `0x85/0x86` 并行发送。PC 按 sequence 重排，不依赖两个 endpoint 的到达顺序。
- `hbprobe_csi_e3_run.py` 完成 `A8` 配置、`A9` 启动、`AB` 状态、`AC` manifest、
  `AD` 双 endpoint 导出，随后校验 PRLB、恢复 E3，并逐通道 decode。
- synthetic 模式的 PC oracle 校验 raw ring、RAW/RLE、CSI、PSRAM ring、USB 和
  decoder 的联合结果，不只是检查包计数；它不经过物理 IDES 和 SM/CM 转换。

## PnR 与时序

最终选择 baseline 结果：

`integration/lv9_la_parametric_20260730/reports/pipeline/8ch/baseline/20260731_125232_304_t7p915`

器件为 `GW1N-LV9LQ144C6/I5`，Gowin EDA `V1.9.12.03`。布局布线完成，CSI
`7.915 ns` 约束下 setup/hold 均为零违例。

| 资源 | 使用量 | 占比 |
| --- | ---: | ---: |
| Logic | 4357 / 8640 | 51% |
| Register | 3996 / 6843 | 59% |
| CLS | 3447 / 4320 | 80% |
| BSRAM | 15 / 26 | 58% |
| IOLOGIC | 22 / 121 | 19% |
| rPLL | 2 / 2 | 100% |

| 时钟域 | 实际工作点 | PnR Fmax | 判断 |
| --- | ---: | ---: | --- |
| 外部系统时钟 | 50 MHz | 77.758 MHz | 通过 |
| Sample PCLK | 默认 20 MHz | 98.762 MHz | 160 MS/s 默认模式通过 |
| Encoder | 62.5 MHz | 74.340 MHz | 通过，Fmax 裕量约 18.9% |
| CSI byteclk | 125 MHz | 128.695 MHz | 1 Gbps/lane 通过，但裕量很小 |

`PCLK=100 MHz` 对应 800 MS/s，而 sample Fmax 只有 `98.762 MHz`，所以 800 MS/s
尚未收敛。Encoder 62.5 MHz 和 CSI byteclk 125 MHz 也都没有达到 30% 的产品裕量。
默认 160 MS/s 有充分的 sample-domain 裕量，但不能据此声称整条 1 Gbps/lane 链路
已经满足 30% 量产签核要求。

## 烧录与 SPI

- FPGA 镜像通过 HBProbe CMSIS-DAP/OpenOCD 以 `10 MHz` JTAG 下载到 SRAM。
- 板上读取 LV9 IDCODE `0x1100481b`，镜像/读回 USERCODE `0x00009656`，最终 SRAM
  status `0x0003f020`，DONE 有效。
- FPGA SPI mode 0 扫频中，`10 MHz` 连续读写无误，`11 MHz` 已出现读错误。
  P4 capture 固件因此选择 `8 MHz`，给 oversampling SPI bridge 留出实际板级余量。
- 所有成功 summary 的 `spi_error_count=0`、`fpga_pipeline_status=0x00`。

## 板级结果

以下路径均为实际生成的 `summary.json`，不是手工整理的预期值。

### 8/28 帧与连续会话

8 帧结果：

`D:\hbpn\probebridge\code\hbprobe\reports\csi_e3_8ch_usb8_zlp_20260731\summary.json`

- retained 8/16，解析 607 个 E3 frame、303 个完整 block。
- 每通道恢复 `310,272` samples；8 通道 synthetic pattern 全部通过。
- `E3 SHA-256 f717af4cf92edd2f3f812d86d64f5aa8b0753a9419c3a93c35119ad5a1aa8a87`。

28 帧结果：

`D:\hbpn\probebridge\code\hbprobe\reports\csi_e3_8ch_usb28_zlp_retry_20260731\summary.json`

- retained 28/64，解析 2128 个 E3 frame、1063 个完整 block。
- 每通道恢复 `1,088,512` samples；8 通道 synthetic pattern 全部通过。
- `E3 SHA-256 c21925b8aca718da5ce7b42fb3ca45cb49918b242c3c48bc015733c9be6c5a22`。

随后不重新烧录 FPGA/P4，连续执行短、长两次 start/freeze/export：

- `D:\hbpn\probebridge\code\hbprobe\reports\csi_e3_8ch_restart_a_20260731\summary.json`
- `D:\hbpn\probebridge\code\hbprobe\reports\csi_e3_8ch_restart_b_20260731\summary.json`

两次分别为 P4 session 1/2，均 `status=ok`，分别再次通过 8/28 帧和完整 synthetic
oracle，证明 capture clear、CSI restart、PSRAM ring reset 和 USB exporter 可重复启动。

### 510/512 满环

`D:\hbpn\probebridge\code\hbprobe\reports\csi_e3_8ch_fullring_510f_20260731\summary.json`

- ring capacity 512，按配置保留 2 个 safety slot，实际 retained `510`。
- 导出跨 PSRAM ring 尾部：first span 508 frame，second span 2 frame。
- 解析 38,779 个 E3 frame、19,389 个完整 block；每通道恢复
  `19,854,336` samples，8 通道 synthetic oracle 全部通过。
- 128 个 PRLB block 的 sequence、CRC 和双 endpoint 重排全部通过；endpoint resync
  均为零，`dropped_frame_count=0`。
- `E3 SHA-256 2c2918d72389cb1f2ca8f381a51021c803d37cd2075d4febe495d67b63d9a634`。
- `PRLB SHA-256 7d1ff4d11802a0725eb94e562685d6d65f57b4e63e7f1821d97625d4886113ae`。

### 未驱动 external 输入冒烟

`D:\hbpn\probebridge\code\hbprobe\reports\csi_e3_8ch_external_idle_20260731\summary.json`

- manifest 和 E3 source flag 均确认选择 external，而非 synthetic counter16。
- retained 8 frame，解析 4251 个 E3 frame、2125 个完整 block；每通道恢复
  `2,176,000` samples。
- FPGA pipeline、SPI、CSI、VDMA、USB 和 dropped-frame 状态均无错误。
- `E3 SHA-256 e6e83c4bb04da3bb274b8b7ae06df77d553976e25815d9361a6e8dc92e21931f`。

测试时 8 组 TLVDS pin 均未接线，也不存在内部 loopback。解码结果中 ch0 的 one density
约为 `10.279%`，其余 7 路为全零，属于悬空输入状态/噪声。该结果只证明选择 external
source 后后端仍能启动、触发并完成导出；它不能证明 TLVDS 接收、IDES8 或 SM/CM 正确。

## USB ZLP 根因与修复

修复前的证据：

`D:\hbpn\probebridge\code\hbprobe\reports\csi_e3_8ch_usb8_20260731\capture.log`

该次 8-frame export 预期 `123,136 byte`，超时前仍缺 `122,880 byte`。已返回的
`256 byte` 正好是两个 64-byte PRLB header 加一个 128-byte manifest；缺失量正好是
`8 x 15,360-byte` frame payload。

根因是每个 CSI frame 和 endpoint frame chunk 都是 USB HS `512-byte` max-packet 的
整数倍。DWC2/TinyUSB 完成 aligned IN transfer 后不会自动追加 short packet；libusb
bulk read 因此继续等待传输终止，应用层表现为末尾 payload 未完成。

修复位于：

`D:\hbpn\probebridge\code\hbprobe\main\hbprobe_csi_capture_usb.c`

exporter 在每个 PRLB frame-data phase 后显式提交一个 ZLP，再将该 block 标记完成。修复后
8 帧、28 帧、连续重启和 128 个 PRLB block 的满环导出全部通过。

## 固定产物

FPGA SRAM 镜像：

`integration/lv9_la_parametric_20260730/artifacts/lv9_8ch_full_pipeline_baseline_20260731.fs`

- Size: `3,558,474 byte`
- USERCODE: `0x00009656`
- SHA-256: `3FB1A1C3C9EEEFE9729CBA791A099B7A74ED0DB40A33311B03DD9A774459071D`

P4 capture 固件：

`D:\hbpn\probebridge\code\hbprobe\build_csi_capture_8ch\hbprobe.bin`

- Size: `485,856 byte`
- SHA-256: `375F7FB6D80343522162251005DD41D5D4C3C6DCA8C0C80033DDD27CBCA4FF1A`

PC 完整控制/双 endpoint 接收/解码入口：

`D:\hbpn\probebridge\code\hbprobe\tools\hbprobe_csi_e3_run.py`

E3 streaming decoder：

`D:\hbpn\gw1nlv4qn88_frontend\integration\product_csi_8ch_1g_20260719\scripts\e3_stream_capture.py`

## 已知限制

1. 当前板级完整链路默认并实际验证的是 `160 MS/s/ch`；800 MS/s 的 100 MHz PCLK
   尚未时序收敛，encoder 与 CSI 性能点也没有 30% 裕量。
2. external source 只在完全未接线的输入 pin 上完成冒烟，不算 TLVDS/IDES 验收。仍需
   另一块 FPGA 输出 8 路已知 TLVDS 码型，验证
   每通道位序、相位窗口、跨通道一致性和长时间误码率。
3. 当前只有基础边沿/电平触发和 E3 trigger marker；协议触发数量与复杂度尚未加入。
4. Python CLI 已完整实现 A8-AD 控制、USB 2EP 接收和 decode；HBView 已有 E3 decoder
   集成与 fixture 回归，但 GUI 尚未实现 A8-AD capture 控制流程。
5. 本次最大测试覆盖一个 510-frame PSRAM 满环和连续重启，不等同于数小时温度、电压和
   随机输入压力测试。
6. LV9 当前 CLS 80%、rPLL 2/2、局部时钟资源较紧。加入复杂协议触发前应先做资源和
   时序预算；若目标仍要求 800 MS/s、1 Gbps/lane 且有 30% 余量，再比较
   GW2A-18/GW3A 更合理。
