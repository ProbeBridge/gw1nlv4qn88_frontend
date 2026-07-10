# 2026-07-10 SDIV=4 direct PLL LA 验证脚本用法

## 目的

`verify_spi_pll_sdiv4_direct_la.py` 是 `spi_pll_sdiv4_direct_la_lq144_top` 的外置逻辑分析仪验证入口。它保留原 DSLogic U2Pro16 流程，同时新增 Kingst LA5016/sigrok 后端。

当前 FPGA debug pin 映射：

```text
LA CH0 -> FPGA pin23: PCLK = rPLL CLKOUTD(SDIV=4)
LA CH1 -> FPGA pin24: FCLK = rPLL CLKOUT
LA CH2 -> FPGA pin25: PLL LOCK
LA CH3 -> FPGA pin26: LOCK stable >= 2ms
LA CH4 -> FPGA pin27: PLL reset
LA CH5 -> FPGA pin28: profile tag[0]
LA CH6 -> FPGA pin29: profile tag[1]
LA CH7 -> FPGA pin30: profile tag[2]
```

正式验收以 CH0/PCLK 为准。CH1/FCLK 在 320MHz/400MHz profile 下超过普通外置 LA 的可靠直接计数范围，只作为辅助观察。

## 构建和烧录

```powershell
powershell -ExecutionPolicy Bypass -File integration\global_oversample_capture_verify_20260708\scripts\run_gowin_spi_pll_sdiv4_direct_la_lq144.ps1
```

```powershell
powershell -ExecutionPolicy Bypass -File integration\global_oversample_capture_verify_20260708\scripts\run_openocd_jtag_capture_target.ps1 `
  -Mode program `
  -AdapterKhz 100 `
  -DelaySeconds 1 `
  -Bitstream integration\global_oversample_capture_verify_20260708\impl\pnr\fpga_spi_pll_sdiv4_direct_la_lq144.fs
```

## SPI smoke 和无 LA sweep

```powershell
python integration\global_oversample_capture_verify_20260708\scripts\verify_spi_pll_sdiv4_direct_la.py smoke `
  --hbprobe-tools G:\agent_test_project\daplinkv2_hw\code\hbprobe\tools
```

```powershell
python integration\global_oversample_capture_verify_20260708\scripts\verify_spi_pll_sdiv4_direct_la.py sweep `
  --hbprobe-tools G:\agent_test_project\daplinkv2_hw\code\hbprobe\tools `
  --lock-timeout-s 2 `
  --settle-ms 30
```

## LA5016 抓波验证

先确认 LA5016 可见：

```powershell
sigrok-cli --scan
```

应看到类似：

```text
kingst-la2016:conn=1.25 - Kingst LA5016
```

建议先跑代表 profile：

```powershell
python integration\global_oversample_capture_verify_20260708\scripts\verify_spi_pll_sdiv4_direct_la.py sweep `
  --capture `
  --analyzer la5016 `
  --hbprobe-tools G:\agent_test_project\daplinkv2_hw\code\hbprobe\tools `
  --channels CH0,CH1,CH2,CH3,CH4,CH5,CH6,CH7 `
  --threshold 1.4-1.4 `
  --lock-timeout-s 2 `
  --settle-ms 30 `
  --tolerance-ppm 3000 `
  --profiles 800m 100m 20m 5m
```

代表 profile 通过后再跑全量：

```powershell
python integration\global_oversample_capture_verify_20260708\scripts\verify_spi_pll_sdiv4_direct_la.py sweep `
  --capture `
  --analyzer la5016 `
  --hbprobe-tools G:\agent_test_project\daplinkv2_hw\code\hbprobe\tools `
  --channels CH0,CH1,CH2,CH3,CH4,CH5,CH6,CH7 `
  --threshold 1.4-1.4 `
  --lock-timeout-s 2 `
  --settle-ms 30 `
  --tolerance-ppm 3000
```

默认会生成 `.sr`，如果 `G:\agent_test_project\daplinkv2_hw\skill\sr_to_dsview_fast.py` 存在，还会自动生成 `.dsl`。

LA5016 后端会避开 `250MHz` sigrok 采样档位。2026-07-10 本机复现时，`250MHz` 档对 `40M..75M PCLK` 会产生约 `1.25x` 的测量偏差；脚本因此改为 `PCLK>=40MHz` 时统一使用 `500MHz` 采样。DSLogic 后端不受此限制。

## DSLogic 兼容

DSLogic helper 仍可使用：

```powershell
python integration\global_oversample_capture_verify_20260708\scripts\verify_spi_pll_sdiv4_direct_la.py sweep `
  --capture `
  --analyzer dslogic `
  --dslogic-capture D:\hbpn\probebridge\skill\capture_dslogic_u2pro16.py `
  --hbprobe-tools D:\hbpn\probebridge\code\hbprobe\tools `
  --channels 0-7 `
  --threshold 1.8 `
  --lock-timeout-s 2 `
  --settle-ms 30
```

旧入口 `verify_spi_pll_sdiv4_direct_dslogic.py` 仍保留，内部实现相同。新工作优先使用 `verify_spi_pll_sdiv4_direct_la.py`。
