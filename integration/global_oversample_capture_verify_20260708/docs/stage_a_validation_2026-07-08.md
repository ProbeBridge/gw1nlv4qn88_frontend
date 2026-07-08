# Stage A 全局过采样采集链路功能验证报告

日期：2026-07-08

依据文档：

- `docs/2026-07-07_global_oversample_capture_pipeline_detailed_design_cn.md`
- `BASELINE.md`

## 本次验证范围

本次完成 Stage A 的 RTL 功能仿真，范围限定为一个 4ch storage group：

- 8-bit capture register bank。
- 停止状态配置、启动锁存 active profile、运行中 guarded write 阻止。
- `OSR1_BYPASS`、`OSR2_FILTER`、`OSR4_FILTER`、`OSR8_FILTER`。
- 4ch raw ring，地址布局为 `{local_ch[1:0], slot[1:0], u32_idx[4:0]}`。
- 每通道 128B block 统计 `run_count`，输出 RAW/RLE 决策描述符。
- descriptor 从 capture PCLK 域进入 sys_clk 域。
- sys_clk 域 slot release 返回 capture PCLK 域。

本次没有实例化真实 Gowin `PLL_SYS_FIXED`、`PLL_SAMPLE`、`CLKDIV/4`、`IDES8` primitive；这些属于下一步 PR/Fmax 验证。

## 新增文件

- `rtl/hb_global_oversample_stage_a_20260708.v`
- `sim/tb_hb_global_oversample_stage_a_20260708.v`
- `scripts/run_stage_a_sim.ps1`
- `reports/sim/tb_hb_global_oversample_stage_a_20260708.log`

## RTL 修正要点

- `CAPTURE_CTRL0` 同拍写入 `osr_mode` 与 `capture_enable=1` 时，启动锁存使用本次写入的 `osr_mode`，不再使用旧 shadow 值。
- 运行中写 guarded 配置会置位 `STATUS1[0]`；停止写 `CAPTURE_CTRL0.bit0=0` 允许通过。
- `GROUP_ID` 转成固定 4-bit localparam，避免综合/仿真工具对 integer parameter bit select 的兼容性差异。
- `slot_busy_mask` 改为 16-bit per-channel/per-slot 布局：`{busy3,busy2,busy1,busy0}`。
- 修正 4 个通道同拍完成 128B block 时 descriptor 计数被覆盖的问题，改为按完成顺序填入 pending descriptor，再逐拍写入 descriptor FIFO。

## 仿真命令

```powershell
powershell -ExecutionPolicy Bypass -File integration\global_oversample_capture_verify_20260708\scripts\run_stage_a_sim.ps1 -Clean
```

结果：

```text
TEST: oversample filter unit rules
TEST: register start/guard behavior
TEST: Stage A top OSR1 bypass, 4ch raw ring and descriptors
TEST: Stage A top OSR2 one-channel path
TEST: Stage A top OSR4 one-channel path
TEST: Stage A top OSR8 one-channel path
PASS: Stage A global oversample capture simulation
```

## 覆盖项

已覆盖：

- 无通道启用时启动失败，置位 `STATUS1[1]`。
- capture active 时写 guarded register 被阻止，置位 `STATUS1[0]`。
- `OSR1_BYPASS`：4 个通道同时写满 128B block。
- `OSR2`：覆盖 `00/11` 更新和 `01/10` 保持上一输出。
- `OSR4`：覆盖 majority 与平票取窗口最后一位。
- `OSR8`：覆盖 majority 与平票取窗口最后一位。
- disabled channel 不产生 descriptor。
- raw ring 首个 u32 payload 读回正确。
- descriptor 字段 `group/local_ch/slot/seq/mode/run_count/first/last` 正确。
- 4ch 同拍 block 完成时 descriptor 顺序为 ch0、ch1、ch2、ch3。
- release 后 `SLOT_BUSY` 清零。

未覆盖：

- 真实 Gowin rPLL 参数装载、lock、warmup。
- 真实 `CLKDIV/4` 产生 capture PCLK。
- 真实 IDES8 DDR 输入。
- LV4 PnR 的 PCLK/FCLK timing。
- Gowin clock resource 报告，包括 `PLL_SYS_FIXED`、`PLL_SAMPLE`、`CLKDIV`、`DHCEN`、`PRIMARY/GCLK`，以及可选 DCS。

## 当前结论

Stage A 的纯 RTL 功能链路已经按当前基线跑通：寄存器配置、OSR 规则、raw ring、统计描述符、CDC FIFO、release 握手可以作为下一步真实 Gowin 前端 PR 验证的输入。

下一步应在不改变本文路线的前提下，加入真实 Gowin `PLL_SYS_FIXED + PLL_SAMPLE + CLKDIV/4 + IDES8` wrapper，先做单 4ch group PR/Fmax，再扩展到 4 个 group。
