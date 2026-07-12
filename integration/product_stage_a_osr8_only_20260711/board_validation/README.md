# Board Validation Log

本目录记录 Stage-A active bitstream 的板级验证方法和结果。当前 build 是 LV4 8ch CM ring/statistics/burst/trigger `BUILD_ID=0x40`；历史 `0x3a..0x3f` 结果不能替代当前板测。

## Fixed Hardware Wiring

外置 LA：DSLogic。下面是当前一键脚本的默认计划接线；运行前必须按实物复核并在报告中记录，不能沿用旧 build 的 CH0..CH7 连续 pins23..30 假设。

| DSLogic channel | FPGA pin | current active signal |
| ---: | ---: | --- |
| CH0 | 23 | `sample_pclk` |
| CH1 | 24 | capture enable in PCLK domain |
| CH2 | 29 | encoder frame-valid/write activity |
| CH3 | 30 | hardware `force_stop` |
| CH4 | 6 | `spi_sck` |
| CH5 | 3 | `spi_cs_n` |
| CH6 | 8 | `spi_mosi` |
| CH7 | 10 | `spi_miso` |

SPI 时序抓波必须设置 CS 下降沿触发，避免错过 transaction 起点。时钟验证可直接抓 free-running debug clock。

## Required Records

- bitstream 名称和 git revision。
- USB-SPI 命令或脚本。
- 关键寄存器读回值。
- DSLogic sample rate、触发条件、通道映射。
- 通过或失败结论。
- 如果失败，记录下一步假设和最小复现步骤。

## Active Validation

- `2026-07-12_stage_a_8ch_build40_burst_trigger_validation.md`: `BUILD_ID=0x40` LV4 8ch shared-ring/statistics/E3 frame build，已通过 OpenOCD SRAM、post-IDES counter16、32/64-byte burst、trigger、abort fail-stop 和稳定性板测。P4 SPI 的当前验证上限和产品默认值为 `15MHz`。

## Historical Validation

- `2026-07-12_stage_a_8ch_lv4_validation.md`: 历史 `BUILD_ID=0x3c` LV4 8ch baseline。
- `2026-07-12_stage_a_nofilter_sdiv20_board_validation.md`: 历史 `BUILD_ID=0x3a` 的 SDIV20/no-filter 结果，仅用于回溯旧 bitstream。

## Stage Template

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
