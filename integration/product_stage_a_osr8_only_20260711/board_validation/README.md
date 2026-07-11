# Board Validation Log

本目录记录 `product_stage_a_osr8_only_20260711` 每个功能阶段的板级验证方法和结果。

## 固定硬件接线

外置 LA：DSLogic。

| DSLogic channel | FPGA pin | current S10 purpose |
| ---: | ---: | --- |
| CH0 | 23 | FCLK, gated by PLL ready |
| CH1 | 24 | PCLK, gated by PLL ready |
| CH2 | 25 | descriptor pop toggle |
| CH3 | 26 | frame FIFO write toggle |
| CH4 | 27 | raw slot release toggle |
| CH5 | 28 | capture active in PCLK domain |
| CH6 | 29 | frame FIFO overflow/full seen |
| CH7 | 30 | frame FIFO underflow seen |

SPI 时序抓波必须设置 CS 下降沿触发，避免错过 transaction 起点。

## 每阶段必须记录

- bitstream 名称和 git revision。
- USB-SPI 命令或脚本。
- 关键寄存器读回值。
- DSLogic sample rate、触发条件、通道映射。
- 通过或失败结论。
- 如果失败，记录下一步假设和最小复现步骤。

## 已完成阶段

- S1 register smoke: `2026-07-11_stage_a_reg_smoke_validation.md`
- S2 PLL SDIV4 direct: `2026-07-11_stage_a_pll_sdiv4_validation.md`
- S3 OSR8-only lane4: `2026-07-11_stage_a_lane4_validation.md`
- S4 4ch raw ring: `2026-07-11_stage_a_raw_ring_validation.md`
- S5 4ch Stage-A top: `2026-07-11_stage_a_4ch_validation.md`
- S6 16ch capture group top: `2026-07-11_stage_a_16ch_capture_validation.md`
- S7 replay encoder and frame FIFO: `2026-07-11_stage_a_frame_validation.md`
- S8 frame FIFO RAW/RLE mix SPI readback: `2026-07-11_stage_a_frame_mix_spi_validation.md`
- S9 dual encoder FIFO and P4 USB-SPI recovery: `2026-07-11_stage_a_dual_encoder_fifo_p4_recovery_validation.md`
- S10 resource-lean single encoder frame: `2026-07-11_stage_a_frame_lean_160m_validation.md`

## 阶段验收模板

```text
stage:
date:
bitstream:
usb_spi:
register_readback:
dslogic_capture:
result:
notes:
```
