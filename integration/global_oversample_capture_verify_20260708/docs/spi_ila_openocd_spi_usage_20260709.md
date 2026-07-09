# SPI ILA / OpenOCD / P4 SPI 使用手册

日期：2026-07-09

适用目标：

- FPGA：`GW1N-LV4LQ144C6/I5`，device version B。
- FPGA 工程：`integration/global_oversample_capture_verify_20260708`。
- P4 工具：`G:\agent_test_project\daplinkv2_hw\code\hbprobe`。
- 当前 SPI ILA bitstream：`impl/pnr/fpga_spi_ila_sys_lq144.fs`。

本手册记录当前已验证通过的板级流程：构建 FPGA SPI ILA 固件、通过
ESP32-P4 CMSIS-DAP + OpenOCD 烧录 FPGA SRAM、用 P4 USB-to-SPI 透明通道测试
寄存器、触发 FPGA 内部 ILA 并导出 `vcd/sr/dsl` 文件。

## 1. 引脚约定

### ESP32-P4 JTAG 到 FPGA

| 功能 | ESP32-P4 IO |
| --- | ---: |
| TCK | IO32 |
| TMS | IO27 |
| TDI | IO26 |
| TDO | IO23 |

### ESP32-P4 SPI 到 FPGA

| 功能 | ESP32-P4 IO | FPGA LQ144 pin |
| --- | ---: | ---: |
| CS | IO48 | 3 |
| SCK | IO47 | 6 |
| MOSI / DQ0 | IO46 | 8 |
| MISO / DQ1 | IO36 | 10 |
| IRQ | IO33 | 12 |

当前 SPI ILA baseline 使用 FPGA 内部 `OSC` 作为 debug/sys clock，不再依赖
外部 `osc_20m` pin56。

## 2. 构建 FPGA SPI ILA bitstream

在 frontend 仓库执行：

```powershell
cd G:\agent_test_project\gw1nlv4qn88_frontend
powershell -ExecutionPolicy Bypass -File integration\global_oversample_capture_verify_20260708\scripts\run_gowin_spi_ila_sys_lq144.ps1
```

输出文件：

```text
G:\agent_test_project\gw1nlv4qn88_frontend\integration\global_oversample_capture_verify_20260708\impl\pnr\fpga_spi_ila_sys_lq144.fs
```

已验证结果：

- setup violated endpoints: `0`
- hold violated endpoints: `0`
- `sys_clk` constraint `21.000MHz`，actual Fmax `66.026MHz`
- `spi_sck` constraint `1.000MHz`，actual Fmax `68.914MHz`
- BSRAM `1/10`
- OSC `1/1`

## 3. OpenOCD 烧录 FPGA SRAM

在 frontend 仓库执行：

```powershell
cd G:\agent_test_project\gw1nlv4qn88_frontend

$openocd = 'G:\daplink_hs\openocd-hb\install\bin\openocd.exe'
$scripts = 'G:\daplink_hs\openocd-hb\install\share\openocd\scripts'
$fs = (Resolve-Path 'integration\global_oversample_capture_verify_20260708\impl\pnr\fpga_spi_ila_sys_lq144.fs').Path.Replace('\','/')

& $openocd `
  -s $scripts `
  -f interface/cmsis-dap.cfg `
  -c 'transport select jtag' `
  -c 'adapter speed 1000' `
  -f fpga/gowin_gw1n.cfg `
  -c "init; scan_chain; pld load 0 $fs; shutdown"
```

期望关键输出：

```text
JTAG tap: gw1n.tap tap/device found: 0x1100381b
gowin: transfer configuration data, 221368 bytes, 1770944 bits
gowin: final SRAM status 0x0001f020
```

`0x0001f020` 表示 DONE/READY/POR 正常。当前已验证的 user code 是
`0x00002e1d`。

## 4. P4 SPI 寄存器 smoke test

在 hbprobe 工具目录执行：

```powershell
cd G:\agent_test_project\daplinkv2_hw\code\hbprobe
python tools\hbprobe_fpga_spi.py status
python tools\hbprobe_fpga_spi.py config --clock 1000000 --mode 0
python tools\hbprobe_fpga_spi.py read 0x00
python tools\hbprobe_fpga_spi.py read 0x01
python tools\hbprobe_fpga_spi.py read 0x02
python tools\hbprobe_fpga_spi.py write 0x02 0x3c
python tools\hbprobe_fpga_spi.py read 0x02
```

期望结果：

```text
read 0x00 -> 0xa6
read 0x01 -> 0x10
read 0x02 -> 0x5a
write 0x02 = 0x3c
read 0x02 -> 0x3c
```

注意：不要并行运行多个 `hbprobe_fpga_spi.py` 进程访问同一个 USB 设备，否则
Windows/libusb 可能返回 `Access denied`。

## 5. SPI ILA 寄存器映射

| 地址 | 名称 | 说明 |
| ---: | --- | --- |
| `0x00` | ID | 固定读 `0xa6` |
| `0x01` | version | 固定读 `0x10` |
| `0x02` | scratch | 8-bit 可读写测试寄存器 |
| `0x20` | ILA_CTRL | bit0 arm, bit1 disarm, bit2 clear done, bit3 force trigger |
| `0x21` | ILA_STATUS | bit3 armed, bit4 triggered, bit5 done |
| `0x24..0x27` | TRIG_MASK | 低 32 bit 触发 mask，小端写入 |
| `0x28..0x2b` | TRIG_VALUE | 低 32 bit 触发 value，小端写入 |
| `0x2c..0x2d` | POST_DEPTH | 9-bit 触发后采样深度 |
| `0x30..0x31` | ILA_RD_ADDR | 9-bit 读回地址 |
| `0x32..0x35` | ILA_RD_DATA | 当前读地址的低 32 bit 数据 |
| `0x36..0x37` | TRIGGER_ADDR | 9-bit 触发样本地址 |
| `0x38..0x39` | FINAL_WR_ADDR | 9-bit 最终写地址 |
| `0x3a..0x3b` | WR_ADDR | 9-bit 当前写地址 |
| `0x3c..0x3d` | SAMPLE_COUNT | 9-bit 采样计数 |

## 6. ILA probe bit 定义

当前导出的 `.vcd/.sr/.dsl` 使用低 32 bit：

| bit | 信号 |
| ---: | --- |
| `0..7` | `last_addr[7:0]` |
| `8..15` | `last_wdata[7:0]` |
| `16` | `bus_wr_en` |
| `17` | `bus_rd_en` |
| `18` | `ila_arm_pulse` |
| `19` | `ila_force_trigger_pulse` |
| `20` | `ila_armed` |
| `21` | `ila_triggered` |
| `22` | `ila_done` |
| `23..30` | `sys_sample_counter[7:0]` |
| `31` | tag bit |

当前硬件 ILA RAM 是 `512 x 36-bit`，host 导出工具暂只导出低 32 bit。

## 7. 一键 ILA 抓波并导出

### 强制触发

```powershell
cd G:\agent_test_project\daplinkv2_hw\code\hbprobe

python tools\hbprobe_fpga_spi.py ila-capture `
  --clock 1000000 `
  --mode 0 `
  --post-depth 8 `
  --force-trigger `
  --out-prefix capture\fpga_spi_ila_force
```

输出：

```text
capture\fpga_spi_ila_force.vcd
capture\fpga_spi_ila_force.sr
capture\fpga_spi_ila_force.dsl
```

### 内部 `bus_rd_en` 触发

```powershell
cd G:\agent_test_project\daplinkv2_hw\code\hbprobe

python tools\hbprobe_fpga_spi.py ila-capture `
  --clock 1000000 `
  --mode 0 `
  --post-depth 8 `
  --trigger-mask 0x00020000 `
  --trigger-value 0x00020000 `
  --no-force-trigger `
  --out-prefix capture\fpga_spi_ila_bus_rd
```

这里 `0x00020000` 对应 bit17，即 `bus_rd_en=1`。已验证的真实抓波结果：

```text
samples=512 status=0x30 trigger_addr=0x032 trigger_index=502
final_wr_addr=0x03b wr_addr=0x03c sample_count=511
trigger sample word=0xc3120120, bus_rd_en=1, force=0
```

## 8. 导出文件格式

- `.vcd`：标准 VCD，可用 GTKWave 或其他波形工具打开。
- `.sr`：sigrok srzip，已验证 `sigrok-cli -I srzip --show` 可识别。
- `.dsl`：DSView native 格式，由 `G:\agent_test_project\daplinkv2_hw\skill\sr_to_dsview_fast.py` 转换得到，可直接用 DSView 打开。

检查 `.sr`：

```powershell
sigrok-cli -i capture\fpga_spi_ila_bus_rd.sr -I srzip --show
```

期望：

```text
Samplerate: 21000000
Channels: 32
Logic unitsize: 4
Logic sample count: 512
```

如果转换脚本不在默认位置，可以显式指定：

```powershell
python tools\hbprobe_fpga_spi.py ila-capture `
  --dsl-converter G:\agent_test_project\daplinkv2_hw\skill\sr_to_dsview_fast.py `
  --out-prefix capture\fpga_spi_ila_force
```

## 9. 已归档的抓波证据

当前上板抓波证据已在 ProbeBridge 仓库归档：

```text
G:\agent_test_project\daplinkv2_hw\report\artifacts\20260709_spi_ila\
```

包含：

- force-trigger 的 `.vcd/.sr/.dsl`
- `bus_rd_en` 内部触发的 `.vcd/.sr/.dsl`

## 10. 常见问题

### OpenOCD 读到 `0xffffffff`

通常是 JTAG 线或 FPGA 上电问题。检查：

- P4 IO32/27/26/23 到 FPGA TCK/TMS/TDI/TDO 是否接对。
- FPGA 是否已上电。
- `JTAGSEL_N` strap 是否允许 JTAG。
- OpenOCD 是否选择 `transport select jtag`。

### SPI 读寄存器返回 `0xee`

旧版外部 `osc_20m` build 中，这通常表示 SPI slave 已收到请求，但 sys clock
域没有 ack。当前内部 OSC build 正常情况下应返回 `0xa6/0x10`。如果仍然返回
`0xee`，优先确认已经烧录最新 `fpga_spi_ila_sys_lq144.fs`。

### Python 报 `Access denied`

不要同时开多个脚本进程访问同一个 USB 设备。按顺序执行单个
`hbprobe_fpga_spi.py` 命令。

### `.dsl` 没有生成

确认转换脚本存在：

```text
G:\agent_test_project\daplinkv2_hw\skill\sr_to_dsview_fast.py
```

或者用 `--dsl-converter` 指定绝对路径。

## 11. 后续接入产品 pipeline 的规则

保持 host 端 `ila-capture` 命令不变，只修改 FPGA 侧 `ila_probe_data`：

1. 先把待验证模块的关键状态、valid/ready、地址、计数器接入低 32 bit。
2. 给每类关键事件分配一个独立 bit，便于 `--trigger-mask/--trigger-value` 触发。
3. 每次新增 probe 映射后更新本文件的 bit 定义表。
4. 先用 force-trigger 确认读回链路，再用真实内部条件触发。
