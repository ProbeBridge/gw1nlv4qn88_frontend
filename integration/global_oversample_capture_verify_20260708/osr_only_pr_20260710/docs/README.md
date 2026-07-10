# OSR1/2/4/8 filter 独立 PR 验证

记录时间：2026-07-10 16:20

## 范围

本目录只验证 IDES8 后 OSR filter 本体成本，不包含已调好的 SPI register bridge、SPI 设置 PLL、动态 PLL 参数、IDES primitive、raw block ring、统计、encoder、frame FIFO、CSI TX 或 ILA。已有 SPI/PLL 相关模块不得在本验证中修改。

路径：

- `rtl/hb_osr8_only_probe_20260710.v`
- `sim/tb_hb_osr8_only_probe_20260710.v`
- `scripts/run_osr_only_sim_20260710.ps1`
- `scripts/run_gowin_osr_only_pr_20260710.ps1`

`reports/` 为本地生成目录，已由本目录 `.gitignore` 忽略。

## OSR 语义

编码与产品 Stage-A 保持一致：

- `OSR1`：不滤波，IDES8 byte 直通，每 PCLK 输出 1 个 byte。
- `OSR2`：每 2bit 得到 1 个滤波 bit；`00 -> 0`，`11 -> 1`，`01/10 -> 保持上一滤波值`。每 2 个 PCLK 打包 1 个 byte。
- `OSR4`：每 4bit 得到 1 个滤波 bit；大于 2 个 1 输出 1，小于 2 个 1 输出 0，等于 2 个 1 时取窗口最后一位 `w[3]`。每 4 个 PCLK 打包 1 个 byte。
- `OSR8`：每 8bit 得到 1 个滤波 bit；大于等于 5 个 1 输出 1，小于等于 3 个 1 输出 0，等于 4 个 1 时保持上一滤波值。每 8 个 PCLK 打包 1 个 byte。

## RTL 结构

`hb_osr_filter_pipe_20260710` 支持两类综合 profile：

- 固定 profile：`osr1/osr2/osr4/osr8`，只综合选定 OSR 路径。
- `dyn` profile：单 bitstream 同时包含 OSR1/2/4/8 四条固定路径，输出端按全局 `osr_mode` 选择，并额外打一拍隔离 `osr_mode -> sink` 关键路径。这个 profile 用来估算“停止采集时全局切换 OSR 模式”的代价。

OSR8 固定路径采用两段流水：

1. `ides_byte -> popcount/classify`，寄存 `gt4_q/lt4_q`。
2. 下一拍根据 `gt4_q/lt4_q/last_filtered` 决策，并打包输出 byte。

该流水不降低吞吐率，仍然是每 PCLK 消费一个 IDES8 byte，只增加固定内部延迟。

## 运行命令

```powershell
powershell -ExecutionPolicy Bypass -File integration/global_oversample_capture_verify_20260708/osr_only_pr_20260710/scripts/run_osr_only_sim_20260710.ps1

foreach ($p in @("osr1","osr2","osr4","osr8","dyn")) {
  foreach ($ch in @(4,16)) {
    powershell -ExecutionPolicy Bypass -File integration/global_oversample_capture_verify_20260708/osr_only_pr_20260710/scripts/run_gowin_osr_only_pr_20260710.ps1 -Profile $p -Channels $ch -ClkMHz 130
  }
}
```

## 验证结果

仿真：

- `PASS: OSR1/2/4/8 probe simulation`
- 覆盖 OSR1/2/4/8、OSR2 平票保持、OSR4 平票取窗口最后位、OSR8 平票保持、byte packing 与连续随机输入序列。

Gowin PR：器件 `GW1N-LV4LQ144C6/I5`，PCLK 约束 `130.005MHz`。

| profile | ch | Logic | Register | CLS | Actual Fmax | setup/hold |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| `osr1` | 4 | 56/4608 = 2% | 106/3756 = 3% | 52/2304 = 3% | 286.014MHz | 0/0 violated |
| `osr1` | 16 | 224/4608 = 5% | 391/3756 = 11% | 230/2304 = 10% | 165.911MHz | 0/0 violated |
| `osr2` | 4 | 81/4608 = 2% | 134/3756 = 4% | 97/2304 = 5% | 137.262MHz | 0/0 violated |
| `osr2` | 16 | 321/4608 = 7% | 506/3756 = 14% | 374/2304 = 17% | 131.539MHz | 0/0 violated |
| `osr4` | 4 | 70/4608 = 2% | 139/3756 = 4% | 83/2304 = 4% | 218.229MHz | 0/0 violated |
| `osr4` | 16 | 262/4608 = 6% | 523/3756 = 14% | 333/2304 = 15% | 174.632MHz | 0/0 violated |
| `osr8` | 4 | 123/4608 = 3% | 157/3756 = 5% | 128/2304 = 6% | 140.325MHz | 0/0 violated |
| `osr8` | 16 | 459/4608 = 10% | 589/3756 = 16% | 504/2304 = 22% | 133.595MHz | 0/0 violated |
| `dyn` | 4 | 236/4608 = 6% | 336/3756 = 9% | 281/2304 = 13% | 136.513MHz | 0/0 violated |
| `dyn` | 16 | 860/4608 = 19% | 1257/3756 = 34% | 1064/2304 = 47% | 125.828MHz | setup fail: TNS -1.302ns / 9 endpoints |

## 结论

固定 profile 结论：

- `OSR1/OSR2/OSR4/OSR8` 固定 profile 的 4ch 与 16ch 均能通过 130MHz PR。
- 16ch 固定 profile 中 `OSR2` 和 `OSR8` 余量很小：`OSR2 131.539MHz`，`OSR8 133.595MHz`。如果产品目标是 100MHz PCLK 加 30% 余量，它们刚好达标，但完整产品集成 SPI/PLL/IDES/raw ring/统计后仍可能掉时序，不能视为充足余量。
- `OSR4` 明显更轻，16ch Fmax `174.632MHz`。

单 bitstream 动态全模式结论：

- `dyn` 4ch 可以过 130MHz，但资源已到 `CLS 281/2304 = 13%`。
- `dyn` 16ch 不可用：`CLS 1064/2304 = 47%`，Fmax `125.828MHz`，130MHz setup 失败。
- 因此在 GW1N-LV4 上不建议把 16ch 的 OSR1/2/4/8 全部做进同一个可动态选择的 datapath。若必须支持停止态切换，下一步应考虑按采样 profile 生成固定 OSR bitstream，或限制动态全模式只用于较少通道。

## 后续约束

- 已调好的 SPI 设置 PLL 模块不应为本 OSR 验证改动。
- 下一步集成时应先只替换 Stage-A 的 OSR datapath，再单独 PR；不要同时改 SPI/PLL、raw ring、统计或 encoder，否则无法判断资源变化来源。
- 若产品最高 PCLK 确认为 100MHz，则固定 `osr2/osr8` 可以作为下一步集成候选；若仍按 130MHz 作为真实工作频率而不是 30% margin 目标，则当前固定 `osr2/osr8` 余量不足。
