# OSR8 majority filter 独立 PR 验证

记录时间：2026-07-10 15:55

## 范围

本目录只验证 OSR8 majority filter 本体成本，不包含已调好的 SPI register bridge、SPI 设置 PLL、动态 PLL 参数、IDES primitive、raw block ring、统计、encoder、frame FIFO、CSI TX 或 ILA。已有 SPI/PLL 相关模块不得在本验证中修改。

路径：

- `rtl/hb_osr8_only_probe_20260710.v`
- `sim/tb_hb_osr8_only_probe_20260710.v`
- `scripts/run_osr_only_sim_20260710.ps1`
- `scripts/run_gowin_osr_only_pr_20260710.ps1`

`reports/` 为本地生成目录，已由本目录 `.gitignore` 忽略。

## RTL 结构

`hb_osr8_majority_filter_pipe_20260710` 每个 PCLK 接收一个 IDES8 byte，输出 OSR8 滤波后的 bit，并每 8 个滤波 bit 打包为 1 byte。

OSR8 规则：

- 8bit 窗口中 `1` 的数量大于等于 5：输出 1。
- 8bit 窗口中 `1` 的数量小于等于 3：输出 0。
- 8bit 窗口中 `1` 的数量等于 4：保持上一次滤波输出。

为了提高 Fmax，majority8 拆为两段流水：

1. `ides_byte -> popcount/classify`，寄存 `gt4_q/lt4_q`。
2. 下一拍根据 `gt4_q/lt4_q/last_filtered` 决策，并打包输出 byte。

该流水不降低吞吐率，仍然是每 PCLK 消费一个 IDES8 byte，只增加固定内部延迟。probe 内部为每通道生成注册后的伪 IDES 输入，并用每通道本地 sink 接收输出 byte；最终 `status` 只做两级 xor 折叠，避免调试输出成为主要关键路径。

## 运行命令

```powershell
powershell -ExecutionPolicy Bypass -File integration/global_oversample_capture_verify_20260708/osr_only_pr_20260710/scripts/run_osr_only_sim_20260710.ps1

powershell -ExecutionPolicy Bypass -File integration/global_oversample_capture_verify_20260708/osr_only_pr_20260710/scripts/run_gowin_osr_only_pr_20260710.ps1 -Channels 4 -ClkMHz 130

powershell -ExecutionPolicy Bypass -File integration/global_oversample_capture_verify_20260708/osr_only_pr_20260710/scripts/run_gowin_osr_only_pr_20260710.ps1 -Channels 16 -ClkMHz 130
```

## 验证结果

仿真：

- `PASS: OSR8-only probe simulation`
- 覆盖 majority8、平票保持、byte packing 与连续随机输入序列。

Gowin PR：器件 `GW1N-LV4LQ144C6/I5`，PCLK 约束 `130.005MHz`。

| 配置 | Logic | Register | CLS | BSRAM | rPLL | Actual Fmax | setup/hold |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| OSR-only 4ch | 123/4608 = 3% | 157/3756 = 5% | 128/2304 = 6% | 0/10 | 0/2 | 140.325MHz | 0/0 violated |
| OSR-only 16ch | 459/4608 = 10% | 589/3756 = 16% | 504/2304 = 22% | 0/10 | 0/2 | 133.595MHz | 0/0 violated |

16ch 最差 setup 路径已经回到 OSR8 的 `ides_q -> gt4_q/lt4_q` popcount/classify，最差 slack 约 `0.207ns`。这说明两级 status 折叠不再是主瓶颈。

对比之前 `stage_a_filter_only_4ch_20260710` 的 `osr8` profile：

| 配置 | Logic | Register | CLS | IOLOGIC | rPLL | Actual Fmax | TNS |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Stage-A filter-only 4ch `osr8` | 513/4608 = 12% | 447/3756 = 12% | 416/2304 = 19% | 8/100 = 8% | 1/2 = 50% | 117.490MHz | -2.772ns |
| OSR-only 4ch | 123/4608 = 3% | 157/3756 = 5% | 128/2304 = 6% | 0/100 | 0/2 | 140.325MHz | 0 |

结论：之前 4ch `CLS 416/2304 = 19%` 不是单纯 OSR8 majority filter 导致的，主要混入了 SPI/reg/debug/PLL/IDES/Stage-A wrapper 等固定成本和额外路径。但 OSR8 本体扩展到 16ch 后仍达到 `CLS 504/2304 = 22%`，并且 130MHz 下只剩约 2.76% Fmax 余量，不能直接等同于完整产品已有足够余量。

## 后续约束

- 已调好的 SPI 设置 PLL 模块不应为 OSR-only 验证改动。
- 产品 Stage-A 若使用 OSR8，应采用本次两段 pipeline 的 majority8 结构，而不是单拍 `sum -> tie hold` 结构。
- 下一步集成时应先只替换 Stage-A 的 OSR8 datapath，再单独 PR；不要同时改 SPI/PLL、raw ring、统计或 encoder，否则无法判断资源变化来源。
- 如果完整 16ch 产品还要求 130MHz PCLK 加 30% 余量，仅靠当前 OSR8 pipeline 不够；需要继续降低最高 PCLK 目标、限制启用通道数，或进一步拆分 popcount/classify。
