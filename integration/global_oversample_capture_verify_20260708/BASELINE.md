# 全局过采样采集链路验证基线

创建时间：2026-07-08

本目录用于验证当前产品方向的最小闭环链路。后续验证、集成、报告都必须以本目录内的详细设计文档为准：

- `docs/2026-07-07_global_oversample_capture_pipeline_detailed_design_cn.md`

除非用户明确给出更新版本，否则不得偏离该文档路线。

## 不得偏离的约束

- 不再按每个 4ch group 独立混合采样率的旧路线集成。
- 不把 R800/R640 two-rate DCS 方案当作当前产品必选路径；该方案仅作为历史实验参考。
- 不直接复用旧 PR probe top 作为产品 top。
- 不回到“编码长度未知，所以必须先写 stage buffer”的旧 encoder 路线。
- 不使用“整个 128B block 全同值才 RLE”的简化统计模型。
- RTL 不内置采样率查找表；采样率合法性由上位机或固件在停止采集状态下计算并写入寄存器。
- `capture PCLK` 不能复用为 `sys_clk`；系统控制、统计交接、encoder、frame FIFO 必须使用独立 `sys_clk`。
- 配置寄存器只允许在停止采集状态下更新；运行中写配置必须被阻止并产生状态位。

## 当前 Stage A 验证范围

Stage A 只验证一个 4ch 采集组，目标是把采样前端、OSR 滤波、raw ring、统计描述符、释放握手连成可复用模块。

包含内容：

- 8-bit register bank。
- `capture_enable`、`channel_enable[3:0]`、`osr_mode`、PLL control shadow register。
- IDES8 输入后的 OSR1/OSR2/OSR4/OSR8 处理。
- OSR1 bypass，不进入滤波器。
- OSR2/4/8 使用 majority/tie 规则。
- 每通道 512B raw ring，分 4 个 128B slot。
- 一个 4ch group 使用 1 个 32-bit BSRAM 逻辑 payload 区。
- 每个通道 block 统计 `run_count`，输出 RAW/RLE 决策和 payload 长度相关描述符。
- 描述符从 `capture PCLK` 域进入 `sys_clk` 域。
- `sys_clk` 域释放 slot，返回 `capture PCLK` 域。

## Stage A 验收项

- 至少覆盖 4 个代表性 PLL/CLKDIV/OSR 配置。
- 确认 RTL 不包含固定采样率表。
- 验证 OSR1 bypass。
- 验证 OSR2 的 `00->0`、`11->1`、`01/10->保持上一输出`。
- 验证 OSR4 的 `ones > 2 -> 1`、`ones < 2 -> 0`、`ones == 2 -> 取窗口最后一位`。
- 验证 OSR8 的 `ones >= 5 -> 1`、`ones <= 3 -> 0`、`ones == 4 -> 取窗口最后一位`。
- 验证停止/启动配置保护。
- 验证 disabled channel 不产生 raw block descriptor。
- 验证 block sequence、slot 轮转、descriptor 顺序、slot release 正确。
- 输出 Stage A 仿真报告，注明仍未覆盖的 PR/Fmax/真实 Gowin IP 项。

## 相关源码记录

本目录启动时复制或引用的基础文件：

- `src_rtl/la_board_sdp36_dc.v`
- `src_rtl/la_async_fifo_small.v`

本目录新增验证模块：

- `rtl/hb_global_oversample_stage_a_20260708.v`

本目录新增 Stage A + SPI ILA 调试 probe：

- `rtl/spi_stage_a_ila_lq144_top.v`
- `sim/tb_spi_stage_a_ila.v`
- `scripts/run_spi_stage_a_ila_sim.ps1`
- `scripts/run_gowin_spi_stage_a_ila_lq144.ps1`
- `fpga_spi_stage_a_ila_lq144.gprj`
- `constraints/spi_stage_a_ila_lq144.cst`
- `constraints/spi_stage_a_ila_lq144.sdc`
- `docs/spi_stage_a_ila_probe_20260709.md`

说明：`spi_stage_a_ila_lq144_top` 是上板调试固件，内部临时使用 `sys_clk` 作为 `capture_pclk` 并生成合成 IDES 字节流，只用于验证 SPI 配置、raw ring、descriptor 和 ILA 观测链路。它不修改产品约束，最终产品仍必须使用独立的采样时钟树。

后续新增 testbench、脚本、报告必须继续放在本目录下，避免与历史实验目录混淆。
