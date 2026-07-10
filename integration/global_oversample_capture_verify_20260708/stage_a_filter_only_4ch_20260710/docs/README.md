# Stage-A Filter-Only 4ch Probe 2026-07-10

## 目的

验证 Stage-A 前端在保留 SPI 寄存器、调试输出、动态采样 PLL 控制、TLVDS/IDES8 的前提下，单独集成 oversample filter 的资源和时序。

本 probe 明确不包含 raw block ring、统计、encoder、frame FIFO、CSI/MIPI TX。

## 当前结构

- 外部 50MHz 晶振直接作为 `sys_clk`，不再占用系统 PLL。
- 动态采样 PLL 仍由 SPI 寄存器控制。
- 保留 4 路 `TLVDS_IBUF -> IDES8`。
- 保留 SPI 8-bit register bridge。
- 保留产品寄存器组和停止态配置保护。
- 保留 16 个 debug pin 输出。
- PCLK 约束按 130MHz 设置，用来验证 100MHz 目标的 30% 余量。

## Filter Profile

脚本支持两个 profile：

```powershell
powershell -ExecutionPolicy Bypass -File integration/global_oversample_capture_verify_20260708/stage_a_filter_only_4ch_20260710/scripts/run_gowin_stage_a_filter_only_4ch_lq144.ps1 -Profile osr8
powershell -ExecutionPolicy Bypass -File integration/global_oversample_capture_verify_20260708/stage_a_filter_only_4ch_20260710/scripts/run_gowin_stage_a_filter_only_4ch_lq144.ps1 -Profile generic
```

- `osr8`：只综合 OSR8 majority filter；OSR1 仍旁路。该 profile 下 SPI OSR mode 只应使用 `0` 或 `3`，OSR2/OSR4 编码不是有效产品功能。
- `generic`：保留 OSR2/OSR4/OSR8 停止态可选逻辑。该 profile 证明单 bitstream 里保留多种 OSR 选择仍然太贵。

## OSR8 规则

- 1 的数量 `>= 5` 输出 1。
- 1 的数量 `<= 3` 输出 0。
- 1 的数量 `== 4` 时输出上一次 filtered bit。

`osr8` profile 对 majority bit 到 byte pack 加了 1 拍流水，输出序列不变，但 valid/byte 延迟增加 1 个 PCLK。

## 仿真

已通过：

```powershell
C:\iverilog\bin\iverilog.exe -g2012 -DSIM -s tb_hb_filter_stopcfg_equiv_20260710 ...
C:\iverilog\bin\vvp.exe integration/global_oversample_capture_verify_20260708/stage_a_filter_only_4ch_20260710/sim/tb_hb_filter_stopcfg_equiv_20260710.vvp
```

结果：

```text
PASS: stopcfg filter equivalent to old filter
```

覆盖内容：

- `generic` stopcfg filter 与旧 `hb_oversample_filter_decim_20260708` 在 OSR2/OSR4/OSR8 下等价。
- OSR8 tie-hold 输出保持 `0xE1`。
- `osr8` profile 在连续 IDES byte 输入场景下与旧 OSR8 输出序列等价，延迟 1 个 PCLK。

## PR 结果

器件：`GW1N-LV4LQ144C6/I5`，版本 B。  
约束：`capture_pclk_130_margin = 130.005MHz`。

| profile | Logic | Register | CLS | IOLOGIC | rPLL | PCLK Fmax | PCLK TNS |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `osr8` | 513/4608 = 12% | 447/3756 = 12% | 416/2304 = 19% | 8/100 = 8% | 1/2 = 50% | 117.490MHz | -2.772ns / 9 endpoints |
| `generic` | 753/4608 = 17% | 455/3756 = 13% | 530/2304 = 23% | 8/100 = 8% | 1/2 = 50% | 94.061MHz | -85.844ns / 49 endpoints |

`osr8` profile 主要模块综合拆分：

| module | LUT | FF |
| --- | ---: | ---: |
| `spi_reg_bridge` | 92 | 88 |
| `hb_capture_reg_bank_product_4ch_20260710` | 89 | 83 |
| `hb_global_sample_clock_select_sdiv4_20260710` | 66 | 53 |
| 4x `hb_oversample_filter_decim_osr8_20260710` | 85 | 69 |
| top/debug glue | 156 | 154 |

## 结论

1. 仅仅把 `osr_mode` 限定为停止态切换，不能让综合器删除 OSR2/OSR4/OSR8 中未运行的路径；单 bitstream 的 `generic` profile 仍然不可用于 16ch 产品方向。
2. `osr8` profile 把 4ch filter 资源从 generic 的约 347 LUT 降到约 85 LUT，资源方向正确。
3. 当前 `osr8` profile 保留 SPI/reg/debug/PLL 控制后，4ch 仍未达到 130MHz PCLK 余量目标；当前 PCLK Fmax 为 117.490MHz。
4. 后续若坚持 100MHz PCLK + 30% 余量，需要继续拆 OSR8 majority 的当前 bit 计算路径，或者降低最高 PCLK 目标。

## 后续建议

- 先不要把 `generic` filter 接入 16ch。
- 后续集成 raw/stat/encoder 时应以 `osr8` profile 为基础。
- 若产品必须支持 OSR2/OSR4，需要做独立固定 profile 或重新定义采样时钟方案，不能在同一个 per-channel filter 内保留全部动态路径。
