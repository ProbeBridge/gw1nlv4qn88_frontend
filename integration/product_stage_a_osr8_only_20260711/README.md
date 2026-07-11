# Product Stage-A OSR8-only Workspace

本目录是后续 Stage-A 产品化推进的自包含工作区。目标是在不复用旧失败验证目录的前提下，逐模块实现并验证只保留 `OSR1_BYPASS` 与 `OSR8_FILTER` 的全局同频采集链路。

入口文件：

- `docs/2026-07-11_product_stage_a_osr8_only_module_validation_plan_cn.md`: 模块划分、阶段计划、每阶段板级验收要求。
- `docs/2026-07-07_global_oversample_capture_pipeline_detailed_design_cn.md`: 从原详细设计复制并修订后的本目录执行基线。
- `board_validation/README.md`: 本机 DSLogic 接线、USB-SPI 读回和外部 LA 验证记录规则。
- `board_validation/2026-07-11_stage_a_reg_smoke_validation.md`: S1 SPI register bank 仿真、PR、SRAM 下载和 USB-SPI 板级验证结果。
- `board_validation/2026-07-11_stage_a_pll_sdiv4_validation.md`: S2 sample PLL SDIV=4 仿真、PR、SRAM 下载、USB-SPI profile 读回和 DSLogic CH0/PCLK 验证结果。
- `board_validation/2026-07-11_stage_a_lane4_validation.md`: S3 OSR8-only lane4 仿真、PR、SRAM 下载、USB-SPI 状态读回和 DSLogic CH0/CH1 valid 速率验证结果。
- `board_validation/2026-07-11_stage_a_raw_ring_validation.md`: S4 4ch raw ring 仿真、PR、SRAM 下载、USB-SPI raw word/status 读回和 DSLogic ring write/block commit 验证结果。
- `board_validation/2026-07-11_stage_a_4ch_validation.md`: S5 4ch Stage-A top 仿真、PR、SRAM 下载、USB-SPI product profile 读回和 DSLogic FCLK/PCLK/valid/write/commit 验证结果。
- `board_validation/2026-07-11_stage_a_16ch_capture_validation.md`: S6 16ch capture group top 仿真、PR、SRAM 下载、USB-SPI per-group 读回和 DSLogic selected-group 验证结果。
- `board_validation/2026-07-11_stage_a_frame_validation.md`: S7 replay encoder + frame FIFO 仿真、PR、SRAM 下载、USB-SPI frame readback 和 DSLogic overflow-stop 验证结果。
- `board_validation/2026-07-11_stage_a_frame_mix_spi_validation.md`: S8 通过 USB-SPI pop frame FIFO 并解码校验 RAW/RLE mix payload 的验证结果。
- `board_validation/2026-07-11_stage_a_dual_encoder_fifo_p4_recovery_validation.md`: S9 将 frame 架构修正为 2 encoder + 2 frame FIFO、BSRAM 降为 6/10，并修复 P4 USB-SPI 卡死问题后的上板验证结果。

目录规则：

- 本目录内的 `.gprj`、脚本、仿真和文档不得引用本目录外的 RTL、约束或脚本。
- 可复用旧代码时，必须先复制到本目录再修订，不能用相对路径直接引用外部文件。
- 产品 RTL 中只允许 `OSR1_BYPASS` 和 `OSR8_FILTER` 两种模式；mode `1` 和 mode `2` 是 reserved invalid，必须在 start 前拒绝。
- 后续每个功能阶段都必须完成板级验证，不能只在最终集成阶段上板。
