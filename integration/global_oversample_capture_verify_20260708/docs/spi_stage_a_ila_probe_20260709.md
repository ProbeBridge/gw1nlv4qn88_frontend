# SPI Stage A ILA Probe 使用说明

日期：2026-07-09

本文件记录 `spi_stage_a_ila_lq144_top` 调试固件。它用于把已经验证过的 P4 USB-to-SPI 通道、FPGA SPI 寄存器桥、Stage A raw block ring、descriptor 输出和片上 ILA 串起来做上板验证。

注意：这个 probe 使用 FPGA 内部 `OSC` 同时作为 `sys_clk` 与临时 `capture_pclk`，并用合成 IDES 字节流喂入 Stage A。它只验证 Stage A 控制、raw ring、descriptor 与 ILA 抓取链路，不代表最终产品的 PLL/DCS/IDES 高速时钟树。

## 文件清单

| 文件 | 说明 |
| --- | --- |
| `rtl/spi_stage_a_ila_lq144_top.v` | 独立顶层，SPI 寄存器桥 + Stage A + ILA |
| `rtl/hb_global_oversample_stage_a_20260708.v` | Stage A，新增 debug 观察端口 |
| `sim/tb_spi_stage_a_ila.v` | SPI 端到端仿真 |
| `scripts/run_spi_stage_a_ila_sim.ps1` | iverilog 仿真脚本 |
| `fpga_spi_stage_a_ila_lq144.gprj` | Gowin 工程 |
| `constraints/spi_stage_a_ila_lq144.cst` | LQ144 引脚约束 |
| `constraints/spi_stage_a_ila_lq144.sdc` | `sys_clk`/`spi_sck` 时序约束 |
| `scripts/run_gowin_spi_stage_a_ila_lq144.ps1` | Gowin PR 脚本 |

P4 host 工具：

```text
G:\agent_test_project\daplinkv2_hw\code\hbprobe\tools\hbprobe_fpga_spi.py
```

本轮新增：
- `ila-capture --profile stage-a`：导出的 VCD/SR/DSL 使用 Stage A 信号名。
- `ila-capture --after-arm-write ADDR=VALUE`：ILA arm 后立即写寄存器，便于抓启动后的首个 Stage A 事件。

## 仿真

在 frontend 仓库执行：

```powershell
cd G:\agent_test_project\gw1nlv4qn88_frontend
powershell -ExecutionPolicy Bypass -File integration\global_oversample_capture_verify_20260708\scripts\run_stage_a_sim.ps1
powershell -ExecutionPolicy Bypass -File integration\global_oversample_capture_verify_20260708\scripts\run_spi_stage_a_ila_sim.ps1
```

已验证结果：

```text
PASS: Stage A global oversample capture simulation
PASS tb_spi_stage_a_ila
```

`tb_spi_stage_a_ila` 覆盖内容：
- SPI 读 ID/version：`0xa9/0x31`
- 配置 ILA 对 `desc_wr_en` 触发
- 通过 SPI 写 Stage A 寄存器启动捕获
- ILA 捕获 descriptor 写入事件
- 读取 latched descriptor
- 读取 raw ring 地址 0 的 u32 数据

## Gowin PR

```powershell
cd G:\agent_test_project\gw1nlv4qn88_frontend
powershell -ExecutionPolicy Bypass -File integration\global_oversample_capture_verify_20260708\scripts\run_gowin_spi_stage_a_ila_lq144.ps1
```

输出 bitstream：

```text
integration\global_oversample_capture_verify_20260708\impl\pnr\fpga_spi_stage_a_ila_lq144.fs
```

本机已通过 PR，结果：

| 项目 | 结果 |
| --- | ---: |
| setup violated endpoints | 0 |
| hold violated endpoints | 0 |
| `sys_clk` constraint | 21.000 MHz |
| `sys_clk` actual Fmax | 35.573 MHz |
| `spi_sck` constraint | 1.000 MHz |
| `spi_sck` actual Fmax | 79.893 MHz |
| Logic | 3263/4608, 71% |
| Register | 1646/3756, 44% |
| BSRAM | 4/10, 40% |

这个资源占用包含 512x36 ILA、Stage A raw ring、descriptor FIFO 和 SPI 桥，是调试固件资源，不作为最终产品资源估算。

## OpenOCD 烧录 FPGA SRAM

```powershell
cd G:\agent_test_project\gw1nlv4qn88_frontend

$openocd = 'G:\daplink_hs\openocd-hb\install\bin\openocd.exe'
$scripts = 'G:\daplink_hs\openocd-hb\install\share\openocd\scripts'
$fs = (Resolve-Path 'integration\global_oversample_capture_verify_20260708\impl\pnr\fpga_spi_stage_a_ila_lq144.fs').Path.Replace('\','/')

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
gowin: final SRAM status 0x0001f020
```

## SPI 寄存器 smoke test

在 P4 工具目录执行：

```powershell
cd G:\agent_test_project\daplinkv2_hw\code\hbprobe
python tools\hbprobe_fpga_spi.py config --clock 1000000 --mode 0
python tools\hbprobe_fpga_spi.py read 0x00
python tools\hbprobe_fpga_spi.py read 0x01
python tools\hbprobe_fpga_spi.py read 0x02
python tools\hbprobe_fpga_spi.py write 0x02 0x3c
python tools\hbprobe_fpga_spi.py read 0x02
```

期望：

```text
0x00 -> 0xa9
0x01 -> 0x31
0x02 初始为 0x5a，写入 0x3c 后读回 0x3c
```

## 寄存器地址

通用寄存器：

| 地址 | 名称 | 说明 |
| ---: | --- | --- |
| `0x00` | ID | `0xa9` |
| `0x01` | version | `0x31` |
| `0x02` | scratch | 可读写测试寄存器 |
| `0x20` | ILA_CTRL | bit0 arm, bit1 disarm, bit2 clear done, bit3 force trigger |
| `0x21` | ILA_STATUS | bit3 armed, bit4 triggered, bit5 done |
| `0x24..0x27` | TRIG_MASK | 低 32-bit trigger mask，小端写入 |
| `0x28..0x2b` | TRIG_VALUE | 低 32-bit trigger value，小端写入 |
| `0x2c..0x2d` | POST_DEPTH | 9-bit 触发后采样深度 |
| `0x30..0x31` | ILA_RD_ADDR | 9-bit ILA 读地址 |
| `0x32..0x35` | ILA_RD_DATA | ILA 当前读地址的低 32-bit 数据 |
| `0x36..0x37` | TRIGGER_ADDR | 9-bit 触发样本地址 |
| `0x38..0x39` | FINAL_WR_ADDR | 9-bit 最终写地址 |
| `0x3a..0x3b` | WR_ADDR | 9-bit 当前写地址 |
| `0x3c..0x3d` | SAMPLE_COUNT | 9-bit 采样计数 |

Stage A 窗口：

| 地址 | 映射 | 说明 |
| ---: | --- | --- |
| `0x40` | Stage A `0x00` | capture ctrl，bit0 enable，bits2:1 `osr_mode` |
| `0x41` | Stage A `0x01` | channel enable low，当前 4ch 用 `0x0f` |
| `0x42` | Stage A `0x02` | channel enable high，当前 probe 固定为 `0x00` |
| `0x43..0x46` | Stage A `0x03..0x06` | PLL config shadow，probe 中只做寄存器验证 |
| `0x50` | Stage A `0x10` | status0 |
| `0x51` | Stage A `0x11` | status1，写 1 清对应错误位 |
| `0x52..0x53` | Stage A `0x12..0x13` | slot busy mask |

Stage A probe 观察寄存器：

| 地址 | 名称 | 说明 |
| ---: | --- | --- |
| `0x60` | DESC_STATUS | bit0 latched valid, bit1 read pending, bit2 desc_rd_valid, bit3 desc_empty, bit4 desc_full, bit5 rel_full |
| `0x61` | DESC_CTRL | 写 bit0 清 latched desc，写 bit1 release latched slot |
| `0x62..0x63` | DBG_SLOT_BUSY | 16-bit slot busy mask |
| `0x64` | DBG_ERROR | bit0 desc overflow, bit1 release overflow, bit2 slot overrun |
| `0x65` | DBG_WRQ_LEVEL | raw write queue level |
| `0x66` | DBG_DESC_EMIT_COUNT | descriptor pending emit count |
| `0x68..0x6f` | DESC_LATCH | latched descriptor，小端 64-bit |
| `0x70..0x71` | RAW_RD_ADDR | raw ring 读地址 |
| `0x72..0x76` | RAW_RD_DATA | raw ring 读数据，低 36-bit，其中低 32-bit 是 u32 raw payload |

Stage A 启动示例：

```powershell
python tools\hbprobe_fpga_spi.py write 0x41 0x0f
python tools\hbprobe_fpga_spi.py write 0x42 0x00
python tools\hbprobe_fpga_spi.py write 0x43 0x00
python tools\hbprobe_fpga_spi.py write 0x44 0x00
python tools\hbprobe_fpga_spi.py write 0x45 0x00
python tools\hbprobe_fpga_spi.py write 0x46 0x00
python tools\hbprobe_fpga_spi.py write 0x40 0x01
python tools\hbprobe_fpga_spi.py read 0x50
```

停止：

```powershell
python tools\hbprobe_fpga_spi.py write 0x40 0x00
```

## ILA bit 定义

`ila-capture --profile stage-a` 导出的低 32-bit 信号：

| bit | 信号 |
| ---: | --- |
| `0` | `raw_wr_en` |
| `1` | `desc_wr_en` |
| `2` | `desc_latched_valid` |
| `3` | `desc_rd_valid` |
| `4` | `capture_active_pclk` |
| `5` | `desc_empty` |
| `6` | `desc_full` |
| `7` | `rel_full` |
| `8..11` | `byte_valid_to_ring[3:0]` |
| `12..15` | `wrq_level[3:0]` |
| `16..24` | `raw_wr_addr[8:0]` |
| `25..26` | `osr_mode[1:0]` |
| `27..29` | `desc_emit_count[2:0]` |
| `30` | `stage_error` |
| `31` | `synth_counter_lsb` |

常用 trigger：

| 目标 | mask | value |
| --- | ---: | ---: |
| raw ring 写入 | `0x00000001` | `0x00000001` |
| descriptor 写入 | `0x00000002` | `0x00000002` |
| descriptor 已 latch | `0x00000004` | `0x00000004` |

## 一条命令抓 descriptor 写入

先配置 Stage A，但不要启动：

```powershell
cd G:\agent_test_project\daplinkv2_hw\code\hbprobe
python tools\hbprobe_fpga_spi.py config --clock 1000000 --mode 0
python tools\hbprobe_fpga_spi.py write 0x40 0x00
python tools\hbprobe_fpga_spi.py write 0x41 0x0f
python tools\hbprobe_fpga_spi.py write 0x42 0x00
python tools\hbprobe_fpga_spi.py write 0x43 0x00
python tools\hbprobe_fpga_spi.py write 0x44 0x00
python tools\hbprobe_fpga_spi.py write 0x45 0x00
python tools\hbprobe_fpga_spi.py write 0x46 0x00
```

然后用 `after-arm-write` 在 ILA arm 后启动 Stage A：

```powershell
python tools\hbprobe_fpga_spi.py ila-capture `
  --clock 1000000 `
  --mode 0 `
  --profile stage-a `
  --post-depth 16 `
  --trigger-mask 0x00000002 `
  --trigger-value 0x00000002 `
  --no-force-trigger `
  --after-arm-write 0x40=0x01 `
  --out-prefix capture\spi_stage_a_desc_wr
```

输出：

```text
capture\spi_stage_a_desc_wr.vcd
capture\spi_stage_a_desc_wr.sr
capture\spi_stage_a_desc_wr.dsl
```

读取 descriptor 与 raw ring：

```powershell
python tools\hbprobe_fpga_spi.py read 0x60
python tools\hbprobe_fpga_spi.py read 0x68
python tools\hbprobe_fpga_spi.py read 0x69
python tools\hbprobe_fpga_spi.py read 0x6a
python tools\hbprobe_fpga_spi.py read 0x6b
python tools\hbprobe_fpga_spi.py read 0x6c
python tools\hbprobe_fpga_spi.py read 0x6d
python tools\hbprobe_fpga_spi.py read 0x6e
python tools\hbprobe_fpga_spi.py read 0x6f

python tools\hbprobe_fpga_spi.py write 0x70 0x00
python tools\hbprobe_fpga_spi.py write 0x71 0x00
python tools\hbprobe_fpga_spi.py read 0x72
python tools\hbprobe_fpga_spi.py read 0x73
python tools\hbprobe_fpga_spi.py read 0x74
python tools\hbprobe_fpga_spi.py read 0x75
```

## 外部 LA debug pin

| FPGA pin | probe 信号 | 说明 |
| ---: | --- | --- |
| 15 | `dbg_pin15` | ILA armed |
| 11 | `dbg_pin11` | ILA triggered |
| 9 | `dbg_pin9` | ILA done |
| 7 | `dbg_pin7` | Stage A `raw_wr_en` |
| 142 | `dbg_pin142` | Stage A `desc_wr_en` |
| 141 | `dbg_pin141` | descriptor latched valid |

## 当前结论

这个 probe 已完成从 SPI 配置到 Stage A descriptor/raw ring 事件的闭环仿真和 Gowin PR。下一步上板应按本文命令烧录 `fpga_spi_stage_a_ila_lq144.fs`，先确认 `0x00=0xa9`，再抓 `desc_wr_en` 的 Stage A ILA 波形并保存 `.vcd/.sr/.dsl` 作为证据。
