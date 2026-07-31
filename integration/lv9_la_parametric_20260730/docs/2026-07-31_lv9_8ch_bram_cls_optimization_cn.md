# LV9 8 通道 BSRAM/CLS 优化记录

日期：2026-07-31

## 目标

在不降低 8 通道采集、单 encoder 和双 lane CSI 吞吐的前提下，优先用
GW1N-9 的 BSRAM 替换宽寄存器阵列与宽 mux，为协议触发和 SPI-JTAG/SWD
保留 CLS。所有结果均使用外部 50 MHz 晶振；未使用片内振荡器。

## 已实施修改

1. descriptor CDC 从 8/16 深度的 41-bit FF 阵列改为物理 512x41 的双时钟
   BSRAM 推断，并按同步读延迟发布 head descriptor。综合结果由
   `565R / 250LUT / 0BSRAM` 降为 `111R / 37LUT / 2BSRAM`。
2. payload entry FIFO 保留 3 块 BSRAM，但删除第二层 96-bit fabric entry
   stage。BSRAM 的寄存输出直接作为唯一 prefetch，模块由
   `223R / 375LUT` 降为 `123R / 175LUT`。
3. payload FIFO 的容量按 `RAM entry + prefetch + active entry` 统一限制为
   32 个 entry。满载时只有 active entry 的最后一个 word 被消费才允许 push，
   从结构上避免 BSRAM 同地址读写。全 count=3 时最大为 96 words。
4. encoder 的 8x36-bit metadata 保留阵列改为 word30/word31 配对、解码、
   分发的两级流水，维持一拍一个 raw word 的读取能力。

## 资源结果

器件：`GW1N-LV9LQ144C6/I5`，Gowin `V1.9.12.03`。

| 项目 | 原始完整 8ch | 当前 validated | 变化 |
|---|---:|---:|---:|
| Logic | 4357/8640 (51%) | 3741/8640 (44%) | -616 |
| Register | 3996/6843 (59%) | 3313/6843 (49%) | -683 |
| CLS | 3447/4320 (80%) | 2927/4320 (68%) | -520 |
| BSRAM | 15/26 (58%) | 17/26 (66%) | +2 |

原始报告：
`reports/pipeline/8ch/baseline/20260731_125232_304_t7p915`

当前报告：
`reports/pipeline/8ch/validated/20260731_224626_035_t7p915`

当前实现已生成 bitstream。最大频率如下：

| 时钟域 | 实际频率 | PnR Fmax | 相对实际频率余量 |
|---|---:|---:|---:|
| osc | 50 MHz | 68.567 MHz | 37.1% |
| sample PCLK | 100 MHz | 114.951 MHz | 15.0% |
| CSI byteclk | 125 MHz | 133.863 MHz | 7.1% |
| encoder | 62.5 MHz | 74.729 MHz | 19.6% |

因此当前版本满足实际工作频率，但不能宣称满足全部 30% 产品时序目标。

## 验证

- descriptor CDC：DEPTH 8/16，各 320 个 descriptor，覆盖满载、背压、wrap、
  partial group done 和分阶段 release。
- payload FIFO 随机 scoreboard：4312 entries、9524 words、134 次写/读
  pointer wrap，覆盖 count 1/2/3、96-word 满载、64-cycle 输出停顿、满载
  partial-entry 拒绝、最后一 word 同拍 pop/push、clear/reset 和随机背压。
- C4 encoder：RAW、RLE 1..63 runs、多种 run 布局、128 组随机 oracle、
  tail sideband、4^4 混合和 admission/backpressure 均通过；最慢编码仍高于
  2 Gbps raw-equivalent。
- single encoder backend：8/12/16 通道参数均通过。
- 8 通道长流：256 blocks、512 frames、67072 words、69632 raw reads。
- 完整 capture-to-CSI：1920 samples、15 blocks、30 frames、3840 CSI words。
- capture error restart 和 CSI stop/clear/restart 均通过。

## 下一阶段 raw ring

当前两个 4 通道 raw ring 合计仍使用 `851R / 617LUT / 4BSRAM`，是剩余
最大的 CLS 热点。8 通道优先方案是每个 4 通道组使用 4 个 512x32 phase
BSRAM：capture 按 sample index 低 2 bit 直接写 phase0..3，encoder 同时读取
四个 phase 并选择目标 channel 的 byte，仍然每拍输出一个 32-bit
channel-major word。

run 统计可在 block 最后一拍之后写入 phase1 的未使用高地址区；下一 block
的 beat0 同时只写 phase0，因此连续无 gap 时也不冲突。该方案预计令完整
8ch 使用 `21/26` BSRAM，并把 CLS 降到约 55% 至 60%。12ch 会到 `25/26`，
16ch 会超过容量，所以先只切换 8ch 产品 top；12/16ch 保留旧 transpose ring
或后续实现跨组 striped bank。

raw ring 版本的接受条件：完整 frame bit-for-bit 一致、连续无 gap、随机 gap、
8-slot wrap、capture/read 并发、clear 落在 stats pending、无同址跨时钟访问，
并重新通过最多三组并行 PnR。目标是 CLS 不高于约 62%，且继续提高 sample
和 encoder 时序余量。
