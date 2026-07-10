# Stage-A Filter-Only 4ch Probe 2026-07-10

目的：验证更新后的 `hb_oversample_filter_decim_20260708` 在真实 PLL/SDIV4、TLVDS/IDES8 前端后的资源和时序。

本 probe 包含：
- SPI 8-bit register bridge。
- 产品寄存器子集与停止态配置保护。
- 50MHz 外部晶振输入。
- 系统 PLL：50MHz -> 100MHz。
- 采样 PLL：`CLKOUT=FCLK`，`CLKOUTD=PCLK`，SDIV 固定为 4。
- 4 路 `TLVDS_IBUF -> IDES8`。
- 4 路旧 oversample filter：`DIV1` bypass、`DIV2`、`DIV4`、`DIV8`。

本 probe 明确不包含：
- raw block ring BSRAM。
- descriptor/stat 统计。
- frame FIFO。
- encoder。
- CSI/MIPI TX。

OSR8 规则更新：
- 1 的数量 `>=5` 输出 1。
- 1 的数量 `<=3` 输出 0。
- 1 的数量 `==4` 时输出上一次 filtered bit。

调试输出不直接输出 `FCLK/PCLK`，避免调试脚占用额外 clock resource 或扰动 filter-only PR 结果。

## 2026-07-10 PR 结果

命令：

```powershell
powershell -ExecutionPolicy Bypass -File integration/global_oversample_capture_verify_20260708/stage_a_filter_only_4ch_20260710/scripts/run_gowin_stage_a_filter_only_4ch_lq144.ps1
```

功能验证：
- `stage_a_product_4ch_20260710` 仿真通过。
- OSR8 tie 测试向量从旧规则 `0xA5` 更新为新规则 `0xE1`。
- filter-only 顶层通过 `iverilog -DSIM` 语法编译。

资源：
- Logic：`745/4608`，17%。
- Register：`410/3756`，11%。
- CLS：`519/2304`，23%。
- IOLOGIC：`8/100`，IDES8 = 4。
- BSRAM：0。
- rPLL：2/2。
- PRIMARY clock：4/8。

时序：
- `spi_sck` 约束 1MHz，实际 Fmax 72.042MHz。
- `sys_clk_100` 约束 100MHz，实际 Fmax 95.764MHz。
- `capture_pclk_100` 约束 100MHz，实际 Fmax 92.035MHz。
- Setup violated endpoints：56。
- Hold violated endpoints：0。

结论：
- 去掉 raw block ring 与统计后，资源明显下降，且没有 BSRAM 消耗。
- 100MHz 仍未闭合；当前最差路径在旧 oversample filter 内部，从 `ides_ch*_pclk` 到 filter `pack_q/byte_out/last_filtered`。
- 后续若要达到 100MHz 或 130MHz，应做“等价流水化”的 filter timing 优化，不能改变 OSR2/OSR4/OSR8 的判定规则。
