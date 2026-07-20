# 50 MHz SPI 过采样审计

日期：2026-07-20

## 当前结构

- `pb_spi_reg_bridge_20260711` 不使用 `spi_sck` 驱动内部寄存器，而是在
  `sys_clk` 域分别对 `CS/SCK/MOSI` 做两级同步，再检测同步后的 SCK 边沿。
- 当前产品顶层把外部 `osc_50m` 直接作为 `sys_clk`。没有使用片内振荡器；
  未经明确人工授权也不允许引入片内振荡器。
- Mode 0 的 MISO 只在检测到同步后的 SCK 下降沿后更新。读寄存器和 burst
  的第一个返回 bit 还需要等待地址或长度字节完成以及返回数据准备。

因此 SPI 输入解析与 MISO 返回具有不同的上限。较高 SCK 下，写事务仍可
正确解析，但不能据此证明读事务可靠。

## 相位扫描

`tb_pb_spi_bridge_50m_phase_sweep_20260720` 使用真实的 Mode 0 周期，即每 bit
只有一个低半周期和一个高半周期。每个速率扫描外部事务相对 50 MHz
`sys_clk` 的 200 个 0.1 ns 间隔相位，并逐例检查：

- 写寄存器的数据和唯一写脉冲；
- 读寄存器的第一个返回字节；
- 4-byte burst 的首字节、连续字节、take 次数和 abort 状态。

测试同时覆盖两种 MISO 采样点：

- `leading`：通用 Mode 0 主机在 SCK 上升沿采样；
- `p4_delayed`：当前 P4 ESP-IDF 6.2 半双工 device 的延后半周期采样。

P4 行为可从本机官方 IDF 源码复核。`hbprobe_fpga_spi.c` 的读 device 设置
`SPI_DEVICE_HALFDUPLEX`，但没有填写 `sample_point`，所以取枚举零值
`SPI_SAMPLING_POINT_PHASE_0`。IDF 将 PHASE_0 明确定义为默认的半周期延后
采样，P4 LL 也把非 PHASE_1 描述为 half-cycle delay sampling。因此旧板测
的 15 MHz 结果不能直接外推到普通 Mode 0 主机。

ModelSim 结果：

| MISO 采样 | SCK | 写 | 读 | burst | 整例通过 |
| --- | --- | ---: | ---: | ---: | ---: |
| 通用上升沿 | 10 MHz | 200/200 | 100/200 | 100/200 | 100/200 |
| 通用上升沿 | 约 12 MHz | 200/200 | 0/200 | 0/200 | 0/200 |
| 通用上升沿 | 约 15 MHz | 200/200 | 0/200 | 0/200 | 0/200 |
| P4 延后采样 | 10 MHz | 200/200 | 200/200 | 200/200 | 200/200 |
| P4 延后采样 | 约 12 MHz | 200/200 | 200/200 | 200/200 | 200/200 |
| P4 延后采样 | 约 15 MHz | 200/200 | 133/200 | 200/200 | 133/200 |

通用上升沿采样的失败值表现为整体右移一位：物理首个采样上升沿到达时，
MISO 首位仍未装载。P4 延后采样在 15 MHz 的失败值为 bridge 的未就绪
占位字节，说明寄存器读响应没有在数据相位前准备好。burst 数据已提前
有效，所以 15 MHz burst 仍全相位通过；这不能替代寄存器读签核。旧
testbench 每 bit 实际包含三个半周期，不能作为标称速率覆盖依据。

运行命令：

```powershell
scripts/run_spi_50m_phase_sweep_modelsim.ps1
```

## 产品建议

不改 RTL 时，当前 P4 专用路径的仿真上限是 **12 MHz**；15 MHz 不能继续
作为 50 MHz bridge 的产品设置。应把 P4 上限先降到 12 MHz，并在当前
50 MHz 产品镜像上做无重试读写和 burst 板级压力测试。12 MHz 是全相位
RTL 仿真通过值，不应在板测完成前写成最终出货签核值。若强调更大的功能
裕量，可先用 **10 MHz** 作为保守出货档。

该结论依赖当前 P4 HAL 的延后采样设置。若更换 SPI 主控、IDF 版本，或修改
`input_delay_ns`、dummy/sample-point 配置，必须重新跑对应波形和板测；
普通 Mode 0 上升沿采样并没有在本测试的 10 MHz 全相位通过。

若必须恢复 15 MHz，有两个方向：

1. 重新调度 50 MHz bridge 的 MISO，在已检测的上升沿后准备下一 bit，并
   对读/burst 首字节做提前预取。改动较小，但首 bit 的最坏理论余量仍小，
   必须重新做全相位仿真和板测，不能直接视为 30% 裕量方案。
2. 让 SPI shift engine 真正工作在外部 `spi_sck` 域，在下降沿驱动 MISO，
   用 mailbox/async FIFO 与 50 MHz 寄存器及 frame-burst 域通信。这是更稳健
   的高速方案，但需要明确 CDC、abort 和预取语义，资源与验证范围更大。

也可使用现有外部晶振经 PLL 生成的更高时钟作为过采样源，但 bridge 与
50 MHz 寄存器/burst 路径之间仍需新增 CDC；未经明确人工授权，不得用片内
振荡器绕过该问题。

## SDC 建模

`spi_sck` 不是 fabric clock。旧约束把它声明为 1 MHz clock，再给
`CS/MOSI/MISO` 100 ns I/O delay，既与当前 15 MHz P4 设置不符，也无法证明
过采样状态机的相位正确性。

当前 SDC 改为：

```tcl
set_false_path -from [get_ports {spi_cs_n spi_sck spi_mosi}]
```

这只切断异步板级输入到第一级同步器的伪同步 setup 检查；两级同步器后的
50 MHz 内部路径仍由 `osc_50m` 约束。MISO 的协议 deadline 不能用一个普通
`set_output_delay` 准确表达，必须由全相位功能仿真和板级压力测试签核。
