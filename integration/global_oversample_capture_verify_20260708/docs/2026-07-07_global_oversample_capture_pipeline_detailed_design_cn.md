# 2026-07-07 全局同频 Oversample Capture Pipeline 详细设计说明书

本文是当前 capture pipeline 的详细设计说明书和执行基线。后续 RTL 实现、仿真、PR 验证、报告更新必须按本文执行，除非出现日期更新或版本号更高的设计文档。

本文取代此前 `group0/group1` 可选不同采样率的复杂方案。后续用户侧配置只保留全局同频 capture 配置和 `channel_enable[15:0]`。

## 1. 设计目标

16 路输入使用一个全局 capture 配置和一个 `channel_enable[15:0]`。所有启用通道同频采集，FPGA 硬件配置的是滤波/抽取后的有效采样率 `hardware_sample_rate`。2026-07-09 板测结论：GW1N-LV4 当前产品采样时钟主线改为 `SDIV=4 direct`，即 `PLL_SAMPLE CLKOUT` 直接作为 IDES8 `FCLK`，`PLL_SAMPLE CLKOUTD(SDIV=4)` 直接作为 capture `PCLK`。该路线不额外消耗 `CLKDIV/DCS/DHCEN`，已通过 USB-SPI 动态写入 PLL 参数并由外部 DSLogic/LA5016 在 CH0/FPGA pin23 抓取 `PCLK` 验证 `800MS/s` 到 `5MS/s` 全部 lock。`5MS/s` 以下暂不纳入硬件 profile，用户显示/导出低频由 PC 端基于 `5MS/s` 或更高硬件采样率继续处理。历史 `K=200` 多级 `CLKDIV` 路线虽然能产生 `125KS/s`，但会占满 `CLKDIV 6/6`，不得作为 GW1N-LV4 产品路线；独立 `2-CLKDIV` 静态低频 probe 和动态 ODIV probe 仅保留为低频 PLL 可 lock 的实验依据。FPGA 内部无需知道用户显示采样率，也不得硬编码采样率表或根据固定表自动推导 PLL/FCLK/PCLK。软件或控制寄存器负责写入 `PLL_SAMPLE` 参数、`pll_odsel` 和 `osr_mode`。产品 datapath 只保留 `OSR1_BYPASS` 与 `OSR8_FILTER` 两种模式；此前使用 `OSR2/OSR4` 的采样率必须通过降低 PLL `FCLK/PCLK` 并切到 `OSR1_BYPASS` 实现，不再进入 OSR2/4 filter。FPGA datapath 按寄存器锁存后的配置工作，在 IDES8 后输出 bypass byte 或 OSR8 majority filtered byte，然后按 4 路一组写入 4 块 raw block ring。后级 encoder 在独立 fast clock 域按 descriptor replay 读取 raw ring，生成 RAW/RLE frame payload。

核心目标：

- 用户侧只暴露全局 capture 配置和 `channel_enable[15:0]`，不暴露 per-group 采样率。
- 所有启用通道使用同一个 `hardware_sample_rate`，不支持同一帧内不同通道不同硬件采样率。
- 配置切换是 stopped-capture 操作。
- 采样前端用寄存器配置的 `PLL_SAMPLE` 控制 capture `FCLK/PCLK`：`CLKOUT` 直接输出 `FCLK`，`CLKOUTD(SDIV=4)` 直接输出 `PCLK=FCLK/4`。`DYN_SDIV_SEL` 固定为 defparam `4`，不作为运行时寄存器；当前 `800MS/s..5MS/s` 路线不使用额外 `CLKDIV/DCS/DHCEN`。
- IDES8 后产品只实现 `osr_mode=OSR1_BYPASS/OSR8_FILTER`。`OSR1_BYPASS` 是不滤波直通路径；`OSR8_FILTER` 是 majority8 滤波/抽取路径。`OSR2/OSR4` 编码保留为非法产品配置。
- FPGA RTL 不内置固定采样率表。`popcount(channel_enable) * hardware_sample_rate <= 1.6GS/s` 由软件根据寄存器目标配置校验；硬件只检查 `channel_enable != 0`、`osr_mode in {OSR1_BYPASS, OSR8_FILTER}`、PLL 参数合法和 capture start/stop 顺序。
- 每组使用 1 块 BSRAM 作为 raw block ring，raw ring 逻辑接口固定为 32-bit。
- capture side 只写 raw 和统计 descriptor。
- RLE token 在 fast replay encoder 中重新生成。
- raw-ring read、encoder、frame FIFO、CSI/SPI/control 运行在独立 fast clock 域。

## 2. 总体数据路径

每个 4ch storage group：

```text
TLVDS input x4
  -> IDES8 x4
  -> oversample filter/decimator
  -> per-channel byte pack
  -> per-channel 4-byte word pack
  -> 1x 32-bit raw block ring
  -> descriptor/stat FIFO
  -> fast replay encoder
```

全局结构：

```text
global FCLK/PCLK
  -> 16x IDES8
  -> global OSR processor
  -> channel mask gate
  -> 4x 4ch raw block ring
  -> shared/grouped descriptor queue
  -> 2x or 4x replay encoder
  -> frame FIFO
  -> CSI2 / OSPI / PARLIO output path
```

## 3. 寄存器配置的采样率、物理过采样率与 FCLK/PCLK

全局 active capture profile 由 8-bit capture register bank 配置，配置只在 `capture_enable=0` 时允许修改。FPGA RTL 不根据 `hardware_sample_rate` 做固定表查找；`hardware_sample_rate`、`physical_rate`、PLL 参数和 `osr_mode` 的关系由软件或上层控制逻辑计算后写入 byte 寄存器。`fclk_div_path` 在当前 `SDIV=4 direct` 基线中保留但必须为 `0`。FPGA 不需要保存 `hardware_sample_rate` 或 `user_output_rate` 元数据。

定义：

```text
hardware_sample_rate = FPGA 输出给后级 encoder/PC 的有效采样率，SDIV=4 direct 当前已验证 800MS/s..5MS/s
user_output_rate     = PC 端显示/导出的用户采样率，可低于硬件采样率
physical_rate        = IDES8 输入端物理采样率
OSR                  = physical_rate / hardware_sample_rate
FCLK                 = physical_rate / 2
PCLK                 = physical_rate / 8
```

`OSR` 表示 oversampling ratio，即过采样窗口长度，不是 clock divider，也不是 Gowin `CLKDIV` 参数。当前产品 capture datapath 只支持 `OSR1_BYPASS` 和 `OSR8_FILTER`。`OSR1_BYPASS` 是绕过 filter 的直通路径，`OSR8_FILTER` 为单级 `majority8`；不允许多级 majority 级联。`OSR2/OSR4` 不进入产品实现，软件遇到原本需要 OSR2/4 的目标采样率时，必须改为降低 PLL 频率并写 `OSR1_BYPASS`。

基础 clock 来源：

```text
PLL_SYS_FIXED:
  osc_50m
    -> rPLL_sys: sys_clk = 100MHz

PLL_SAMPLE:
  osc_50m
    -> register-programmed rPLL
    -> CLKOUT = capture FCLK
    -> CLKOUTD(SDIV=4) = capture PCLK
```

系统时钟和采样时钟必须使用两颗不同 PLL：`PLL_SYS_FIXED` 只提供 `sys_clk`，`PLL_SAMPLE` 只提供 capture `FCLK/PCLK`。无论某个 capture profile 的 `PCLK` 频率是否接近或等于 `sys_clk`，都不得把 capture PCLK 作为 `sys_clk` 来源。任意时刻全系统只有一个 active capture profile，所有启用通道同频。

示例软件配置表：

下表只用于说明软件如何计算寄存器配置，不是 FPGA 内部硬编码支持表，也不是 RTL lookup table。产品允许的频率集合由软件、PLL 参数合法性、PR 验证结果和 `1.6GS/s` 总有效采样率约束共同决定。

`IDES8` 使用 DDR 采样，所以下表中的 `FCLK` 是 `physical_rate/2`，不是 `physical_rate`。例如 `hardware_sample_rate=800M` 且 `OSR1_BYPASS` 时，`physical_rate=800M`，`IDES8 FCLK=400M`，`PCLK=100M`。

产品采样时钟路线固定为 `PLL CLKOUT -> IDES8 FCLK`，同时 `PLL CLKOUTD(SDIV=4) -> IDES8 PCLK`。`DYN_SDIV_SEL` 在当前 Gowin rPLL primitive 中是 defparam，不是运行时端口，因此 `SDIV` 不进入产品寄存器表。当前 `800MS/s..5MS/s` 主线不使用 `CLKDIV`，也不再需要 `fclk_div_path` 选择器：

```text
CLKOUT        = FCLK
CLKOUTD /4    = PCLK
extra CLKDIV  = 0
```

历史 `K=1/10/100/200` 多级路径已被废弃。它可以作为理解频率推导的实验记录，但 `K=200` probe 的资源是 `CLKDIV 6/6`，没有产品余量。2026-07-09 的 `2-CLKDIV` 静态低频 probe 已验证 `125KS/s` 和 `97.65625KS/s` 可以 lock，动态 ODIV probe 也验证了 stopped-state 下 `ODIV=2 <-> ODIV=128` 可切换；这些结果只证明低频 PLL 参数和操作流程可行，不作为当前产品主线。当前主线先覆盖 `800MS/s..5MS/s`，更低用户档位由 PC 端降采样处理。

`SDIV=4 direct` 计算约束为：50MHz 输入；`CLKOUT=CLKIN*FBDIV/IDIV`；`CLKOUTD=CLKOUT/4`；`FVCO=CLKOUT*ODIV`；并按 DS100-3.3.3E Table 3-21 的 GW1N-4 C6/I5 列限制为 `FPFD>=3MHz`、`FVCO=400..1000MHz`、`CLKOUT=3.125..500MHz`。验证 bitstream 为 `fpga_spi_pll_sdiv4_direct_la_lq144.fs`，2026-07-10 按产品 `OSR1_BYPASS/OSR8_FILTER` profile 重新用 LA5016 验证，原始结果在 `capture/spi_pll_sdiv4_direct_la5016_20260710_162304/results.csv`。

2026-07-10 追加完成 `SPI 设置 PLL + 16 路 OSR1_BYPASS/OSR8_FILTER` 最小集成验证，固定目录为 `integration/global_oversample_capture_verify_20260708/spi_pll_osr16_20260710`。该 probe 复用 `0x20..0x3b` SPI 动态 PLL 协议，新增 `0x40..0x7f` OSR 控制/状态/last-byte 读回；PR 资源为 `Logic 707/4608=16%`、`Register 470/3756=13%`、`CLS 549/2304=24%`、`rPLL 1/2`、`CLKDIV/DCS/DHCEN/BSRAM/SSRAM=0`。`capture_pclk_130_margin` 约束 `130.005MHz`，Actual Fmax `147.565MHz`，setup/hold violated endpoints 均为 0。板级 LA5016 最高 PCLK 100MHz 验证结果在 `capture/spi_pll_osr16_la5016_20260710_165004/results.csv`：`OSR1_BYPASS` 用 `800m` profile，CH1 输出节拍为 PCLK/2；`OSR8_FILTER` 用 `100m` profile，CH1 输出节拍为 PCLK/16；16 路 last-byte 分别符合 `ff 00 0f f0` 重复和 `ff 00 ff 00` 重复。详细记录见 `spi_pll_osr16_20260710/docs/README.md`。

时钟链路和 LA5016 验证结果：

| hardware_sample_rate | OSR | physical_rate | FCLK = CLKOUT | PCLK = CLKOUTD | SDIV | max enabled channels | LA measured PCLK |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 800M | 1 | 800M | 400M | 100M | 4 | 2 | 99.975196M |
| 640M | 1 | 640M | 320M | 80M | 4 | 2 | 79.980356M |
| 600M | 1 | 600M | 300M | 75M | 4 | 2 | 74.981770M |
| 500M | 1 | 500M | 250M | 62.5M | 4 | 3 | 62.484499M |
| 400M | 1 | 400M | 200M | 50M | 4 | 4 | 50.004871M |
| 320M | 1 | 320M | 160M | 40M | 4 | 5 | 39.988217M |
| 300M | 1 | 300M | 150M | 37.5M | 4 | 5 | 37.490821M |
| 200M | 1 | 200M | 100M | 25M | 4 | 8 | 24.993922M |
| 160M | 1 | 160M | 80M | 20M | 4 | 10 | 19.995038M |
| 100M | 8 | 800M | 400M | 100M | 4 | 16 | 99.975692M |
| 80M | 8 | 640M | 320M | 80M | 4 | 16 | 79.980356M |
| 60M | 8 | 480M | 240M | 60M | 4 | 16 | 59.985317M |
| 50M | 8 | 400M | 200M | 50M | 4 | 16 | 50.044157M |
| 40M | 8 | 320M | 160M | 40M | 4 | 16 | 39.990204M |
| 30M | 8 | 240M | 120M | 30M | 4 | 16 | 29.992508M |
| 20M | 8 | 160M | 80M | 20M | 4 | 16 | 19.995038M |
| 10M | 8 | 80M | 40M | 10M | 4 | 16 | 9.997569M |
| 5M | 8 | 40M | 20M | 5M | 4 | 16 | 4.998784M |

rPLL 实际参数和 SPI 动态端口编码如下。`IDIV/FBDIV/ODIV` 是公式使用的实际值；`IDSEL/FBDSEL/ODSEL` 才是 SPI 写入 Gowin dynamic port 的编码值：

| hardware_sample_rate | IDIV / FBDIV / ODIV | IDSEL / FBDSEL / ODSEL | FVCO | status |
| ---: | --- | --- | ---: | --- |
| 800M | 1 / 8 / 2 | 63 / 56 / `0x3f` | 800M | PR + USB-SPI + LA5016 pass |
| 640M | 5 / 32 / 2 | 59 / 32 / `0x3f` | 640M | PR + USB-SPI + LA5016 pass |
| 600M | 1 / 6 / 2 | 63 / 58 / `0x3f` | 600M | PR + USB-SPI + LA5016 pass |
| 500M | 1 / 5 / 2 | 63 / 59 / `0x3f` | 500M | PR + USB-SPI + LA5016 pass |
| 400M | 1 / 4 / 4 | 63 / 60 / `0x3e` | 800M | PR + USB-SPI + LA5016 pass |
| 320M | 5 / 16 / 4 | 59 / 48 / `0x3e` | 640M | PR + USB-SPI + LA5016 pass |
| 300M | 1 / 3 / 4 | 63 / 61 / `0x3e` | 600M | PR + USB-SPI + LA5016 pass |
| 200M | 1 / 2 / 8 | 63 / 62 / `0x3c` | 800M | PR + USB-SPI + LA5016 pass |
| 160M | 5 / 8 / 8 | 59 / 56 / `0x3c` | 640M | PR + USB-SPI + LA5016 pass |
| 100M | 1 / 8 / 2 | 63 / 56 / `0x3f` | 800M | PR + USB-SPI + LA5016 pass |
| 80M | 5 / 32 / 2 | 59 / 32 / `0x3f` | 640M | PR + USB-SPI + LA5016 pass |
| 60M | 5 / 24 / 2 | 59 / 40 / `0x3f` | 480M | PR + USB-SPI + LA5016 pass |
| 50M | 1 / 4 / 4 | 63 / 60 / `0x3e` | 800M | PR + USB-SPI + LA5016 pass |
| 40M | 5 / 16 / 4 | 59 / 48 / `0x3e` | 640M | PR + USB-SPI + LA5016 pass |
| 30M | 5 / 12 / 4 | 59 / 52 / `0x3e` | 480M | PR + USB-SPI + LA5016 pass |
| 20M | 5 / 8 / 8 | 59 / 56 / `0x3c` | 640M | PR + USB-SPI + LA5016 pass |
| 10M | 5 / 4 / 16 | 59 / 60 / `0x38` | 640M | PR + USB-SPI + LA5016 pass |
| 5M | 5 / 2 / 32 | 59 / 62 / `0x30` | 640M | PR + USB-SPI + LA5016 pass |

有效配置判定：

```text
enabled_channels = popcount(channel_enable)
total_hardware_sample_rate = enabled_channels * hardware_sample_rate
valid = (enabled_channels > 0) && (total_hardware_sample_rate <= 1.6GS/s)
```

软件必须在写寄存器前完成上述校验。`SPI dynamic IDSEL/FBDSEL/ODSEL` 是高云动态端口编码，关系为 `IDSEL=64-IDIV`、`FBDSEL=64-FBDIV`；`ODSEL` 必须按 Gowin rPLL ODSEL comparison table 写入，例如 `2->0x3f`、`4->0x3e`、`8->0x3c`、`16->0x38`、`32->0x30`、`80->0x18`、`128->0x00`。软件不得把表中的实际 `IDIV/FBDIV/ODIV` 数值直接写入动态端口字段。

上表是软件参数计算和板测验收结果，不是 FPGA 内部表。FPGA 仍然只按寄存器锁存后的 PLL 参数、`osr_mode` 和 start/stop 流程工作，不根据采样率枚举做 lookup。外部 LA 本次直接验收 CH0 `PCLK`；CH1 原始 `FCLK` 可接出辅助观察，但 `320M/400M` 量级已经超过普通 LA 直接可靠计数范围，正式验收以 `PCLK=FCLK/4`、PLL 参数回读、lock stable 和 LA5016 CH0 频率为准。LA5016 实测频率包含分析仪采样时钟误差，PLL profile 的目标频率由上表整数 PLL 参数精确产生。

`5MS/s` 以下暂不做硬件 profile。若用户选择 `2M/1M/500K/200K/100K/50K` 等低频显示或导出档位，当前产品策略是从 `5MS/s` 或更高硬件采样率在 PC 端继续滤波降采样。后续如果必须硬件支持 `5MS/s` 以下，应另立低频 profile，按官方 PLL 范围重新计算并重新做 PR、USB-SPI、外部 LA 验证。

## 4. 系统主时钟与输出时钟

系统主时钟定义为 `sys_clk`，用于 raw-ring read、descriptor arbitration、replay encoder、frame staging、SPI/control 寄存器同步后的主状态机。

本执行基线中：

```text
sys_clk = PLL_SYS_FIXED output = 100MHz
```

来源：

```text
osc_50m
  -> rPLL_sys
  -> sys_clk
```

要求：

- `PLL_SYS_FIXED` 在系统运行期间保持启用，用作 `sys_clk` 来源。
- `PLL_SAMPLE` 只提供 capture `FCLK/PCLK`，不提供 `sys_clk`。
- capture clock profile 可切换，但只能在 `capture_enable=0` 的 stopped-capture 状态修改并在下一次 start 时生效。
- 所有 capture profile 都通过 raw ring descriptor/release CDC 接入 `sys_clk` 域；不得因为 `capture_pclk` 频率等于 100MHz 就省略 CDC。
- `sys_clk` 不从 `PLL_SAMPLE` 或任意 capture profile 派生。
- `sys_clk` 不从 CSI TX byte clock 派生。

CSI2 输出域使用独立 `tx_byteclk`：

```text
tx_byteclk = 125MHz
```

`tx_byteclk` 用于 CSI2 packetizer / MIPI TX 2-lane 输出域。frame FIFO 或 container FIFO 负责 `sys_clk -> tx_byteclk` 的跨域。CSI2 2Gbps line-rate 验证必须在 `tx_byteclk=125MHz` 输出域单独完成。

## 5. 寄存器接口

全局 capture 使用 8-bit register bank。宽字段必须拆成多个 8-bit 寄存器，RTL 不再定义 32-bit/64-bit 逻辑寄存器接口。

2026-07-09 的 SDIV=4 direct 板测收敛出以下寄存器边界：

- 产品寄存器只保存当前 start 所需的 active profile：`osr_mode`、`channel_enable`、`IDSEL/FBDSEL/ODSEL`、`pll_reset_req`。`SDIV=4` 是 bitstream/static defparam，不是运行时寄存器。产品合法 `osr_mode` 只有 `OSR1_BYPASS` 与 `OSR8_FILTER`。
- 产品寄存器不保存 `hardware_sample_rate` 或 `user_output_rate`。`hardware_sample_rate` 是软件根据 PLL profile 和 `osr_mode` 计算出的 FPGA 实际采样率；`user_output_rate` 属于 PC/上层元数据，可通过 PC 端重采样低于硬件采样率。
- 当前产品主线不使用 `fclk_div_path`，该字段必须为 `0`。非零写入只能作为非法配置处理，不能在 RTL 内部解释为隐藏分频表。
- 本章 5.1 到 5.14 是产品寄存器边界。5.15 只记录 `spi_pll_sdiv4_direct_la_lq144_top` 验证 probe 的调试寄存器，不能原样复制为最终产品 register map。

### 5.1 寄存器列表

| Offset | Register | Access | Reset | Function |
| ---: | --- | --- | --- | --- |
| `0x00` | `CAPTURE_CTRL0` | RW / mixed | `0x00` | Capture enable and OSR mode. |
| `0x01` | `CH_EN0` | RW / guarded | `0x00` | `channel_enable[7:0]`. |
| `0x02` | `CH_EN1` | RW / guarded | `0x00` | `channel_enable[15:8]`. |
| `0x03` | `PLL_CTRL0` | RW / guarded | `0x00` | Gowin rPLL dynamic `IDSEL`. |
| `0x04` | `PLL_CTRL1` | RW / guarded | `0x00` | Gowin rPLL dynamic `FBDSEL`. |
| `0x05` | `PLL_CTRL2` | RW / guarded | `0x3f` | Gowin rPLL dynamic `ODSEL`. |
| `0x06` | `PLL_CTRL3` | RW / guarded | `0x00` | Reserved for future fixed FCLK path selection. |
| `0x07` | `PLL_CTRL4` | RW / guarded | `0x00` | PLL control flags. |
| `0x10` | `CAPTURE_STATUS0` | RO | `0x01` | Capture flow status. |
| `0x11` | `CAPTURE_STATUS1` | W1C | `0x00` | Sticky error/status flags. |
| `0x12` | `SLOT_BUSY0` | RO | `0x00` | `slot_busy_mask[7:0]`. |
| `0x13` | `SLOT_BUSY1` | RO | `0x00` | `slot_busy_mask[15:8]`. |

Note 1: `guarded` 字段只能在 `CAPTURE_CTRL0.capture_enable=0` 时修改。采样运行时写 guarded 字段必须被硬件忽略，并置位 `CAPTURE_STATUS1.cfg_write_blocked`。

Note 2: `mixed` 表示同一个 8-bit 寄存器内既有普通 RW 位，也有 guarded 位，具体以 bit 展开表为准。

Note 3: W1C 位写 `1` 清除，写 `0` 保持；RO 位由硬件维护，软件写入无效。

Note 4: `0x20..0x3b` 在 SDIV=4 direct 验证 bitstream 中存在，但属于 5.15 的 validation-probe-only 调试寄存器；产品寄存器表不得依赖这些地址保存采样率元数据。

### 5.2 `CAPTURE_CTRL0` (`0x00`)

Reset value: `0x00`

| Bits | Field | Access | Reset | Description |
| ---: | --- | --- | --- | --- |
| `[7:3]` | `reserved` | RW guarded | `0` | Reserved, write `0`. |
| `[2:1]` | `osr_mode[1:0]` | RW guarded | `0` | Oversampling ratio mode. |
| `[0]` | `capture_enable` | RW | `0` | Capture enable. |

Note 1: `osr_mode` encoding is `0=OSR1_BYPASS`，`3=OSR8_FILTER`。`1=OSR2_FILTER` 和 `2=OSR4_FILTER` 仅保留编码，产品 start 时必须判为非法配置并置位 `invalid_start_cfg`。这里的 OSR 是过采样滤波窗口，不是 clock divider。

Note 2: `capture_enable` 从 `0` 写 `1` 时，硬件锁存 `CAPTURE_CTRL0[2:1]`、`CH_EN0/1`、`PLL_CTRL0/1/2/3/4` 为 active profile，配置 `PLL_SAMPLE`，等待 lock/warmup 后开始写 raw ring。

Note 3: `capture_enable` 从 `1` 写 `0` 时请求停止采样。停止过程中硬件不接收新样本，完成必要 slot/release 安全处理后复位 capture datapath，并回到 idle。

### 5.3 `CH_EN0` (`0x01`)

Reset value: `0x00`

| Bits | Field | Access | Reset | Description |
| ---: | --- | --- | --- | --- |
| `[7:0]` | `channel_enable[7:0]` | RW guarded | `0x00` | Enable bitmap for `ch0..ch7`. |

Note 1: `channel_enable[n]=1` enables `chn`。

### 5.4 `CH_EN1` (`0x02`)

Reset value: `0x00`

| Bits | Field | Access | Reset | Description |
| ---: | --- | --- | --- | --- |
| `[7:0]` | `channel_enable[15:8]` | RW guarded | `0x00` | Enable bitmap for `ch8..ch15`. |

Note 1: 软件必须保证合并后的 `channel_enable[15:0] != 0`，并在写寄存器前校验总硬件有效采样率不超过 `1.6GS/s`。

### 5.5 `PLL_CTRL0` (`0x03`)

Reset value: `0x00`

| Bits | Field | Access | Reset | Description |
| ---: | --- | --- | --- | --- |
| `[7:6]` | `reserved` | RW guarded | `0` | Reserved, write `0`. |
| `[5:0]` | `pll_idsel[5:0]` | RW guarded | `0` | Gowin rPLL dynamic `IDSEL`. |

Note 1: 软件必须按 Gowin rPLL dynamic `IDSEL` 语义写入该字段。若目标实际分频值为 `IDIV`，则动态端口编码为 `IDSEL=64-IDIV`。RTL 不用采样率表反向推导。

Note 2: 软件只能写入已按官方 PLL 范围和板测结果确认的 profile。精确 `4MS/s/2MS/s/1MS/s/500KS/s` 等用户显示档位不能从该字段反推或承诺；若没有精确合法 profile，应由 PC 端从更高合法硬件采样率重采样。

### 5.6 `PLL_CTRL1` (`0x04`)

Reset value: `0x00`

| Bits | Field | Access | Reset | Description |
| ---: | --- | --- | --- | --- |
| `[7:6]` | `reserved` | RW guarded | `0` | Reserved, write `0`. |
| `[5:0]` | `pll_fbdsel[5:0]` | RW guarded | `0` | Gowin rPLL dynamic `FBDSEL`. |

Note 1: 软件必须按 Gowin rPLL dynamic `FBDSEL` 语义写入该字段。若目标实际反馈倍频值为 `FBDIV`，则动态端口编码为 `FBDSEL=64-FBDIV`，并保证 PFD/VCO 范围合法。

Note 2: 对当前 50MHz 输入约束，软件必须保持 `FPFD=50MHz/IDIV >= 3MHz`、`FVCO=CLKOUT*ODIV` 落在官方范围内，并检查 `CLKOUT` 输出范围。RTL 不做浮点/分数频率计算。

### 5.7 `PLL_CTRL2` (`0x05`)

Reset value: `0x3f`

| Bits | Field | Access | Reset | Description |
| ---: | --- | --- | --- | --- |
| `[7:6]` | `reserved` | RW guarded | `0` | Reserved, write `0`. |
| `[5:0]` | `pll_odsel[5:0]` | RW guarded | `0x3f` | Gowin rPLL dynamic `ODSEL`. |

Note 1: 软件必须按 Gowin rPLL ODSEL comparison table 写入该字段。当前 `SDIV=4 direct` 板测已验证 `ODIV=2/4/8/16/32` 可在 stopped-state 通过 USB-SPI 配置并重新 lock；历史动态低频 probe 另验证 `ODIV=128 -> 0x00` 可用，但它不是 SDIV=4 direct 主线的验收结果。`ODIV=64/128` 若要进入 SDIV=4 direct 产品 profile，必须补做对应 bitstream 的 USB-SPI + 外部 LA 验证。未验证编码不得作为产品配置使用。

Note 2: `pll_odsel` 只能在 stopped-capture 状态切换。切换后必须 reset/re-lock `PLL_SAMPLE`，并重新 warmup capture datapath。

### 5.8 `PLL_CTRL3` (`0x06`)

Reset value: `0x00`

| Bits | Field | Access | Reset | Description |
| ---: | --- | --- | --- | --- |
| `[7:2]` | `reserved` | RW guarded | `0` | Reserved, write `0`. |
| `[1:0]` | `fclk_div_path[1:0]` | RW guarded | `0` | Reserved; current SDIV=4 direct path requires `0`. |

Note 1: 当前产品基线不使用 FCLK predivider，`fclk_div_path` 必须写 `0` 并在 RTL 中按 reserved 处理。LV4 产品基线不得使用会占满 `CLKDIV` 的 `K10/K100/K200` 多级链。

Note 2: 2026-07-09 历史低频 probe 验证过单级 FCLK predivider `/5` 和 `/4`，再接固定 `PCLK /4`，总计 `CLKDIV 2/6`。这些结果不进入当前 `800MS/s..5MS/s` 主线；若后续恢复 predivider/profile，必须作为新的 clock selector 方案重新做 PR、USB-SPI 和 LA 验证。

### 5.9 `PLL_CTRL4` (`0x07`)

Reset value: `0x00`

| Bits | Field | Access | Reset | Description |
| ---: | --- | --- | --- | --- |
| `[7:1]` | `reserved` | RW guarded | `0` | Reserved, write `0`. |
| `[0]` | `pll_reset_req` | RW guarded | `0` | PLL reset/re-lock request. |

Note 1: `pll_reset_req=1` requests `PLL_SAMPLE` reset/re-lock during the next start sequence. Software should set it after changing PLL parameters.

Note 2: capture `FCLK` 来自 `PLL_SAMPLE CLKOUT`；capture `PCLK` 来自同一颗 `PLL_SAMPLE` 的 `CLKOUTD(SDIV=4)`，即 `PCLK=FCLK/4`。

### 5.10 `CAPTURE_STATUS0` (`0x10`)

Reset value: `0x01`

| Bits | Field | Access | Reset | Description |
| ---: | --- | --- | --- | --- |
| `[7]` | `reserved` | RO | `0` | Reserved. |
| `[6]` | `stopping` | RO | `0` | Stop sequence active. |
| `[5]` | `warmup_done` | RO | `0` | PCLK warmup completed. |
| `[4]` | `clock_ready` | RO | `0` | Capture clock ready. |
| `[3]` | `pll_lock` | RO | `0` | `PLL_SAMPLE` locked. |
| `[2]` | `capture_active` | RO | `0` | Capture running. |
| `[1]` | `starting` | RO | `0` | Start sequence active. |
| `[0]` | `idle` | RO | `1` | Capture idle. |

Note 1: `starting/capture_active/stopping/idle` 是互斥流程状态。复位后 `idle=1`；启动过程中 `starting=1`；进入采样后 `capture_active=1`；停止过程中 `stopping=1`。

### 5.11 `CAPTURE_STATUS1` (`0x11`)

Reset value: `0x00`

| Bits | Field | Access | Reset | Description |
| ---: | --- | --- | --- | --- |
| `[7:6]` | `reserved` | W1C | `0` | Reserved. |
| `[5]` | `cdc_error` | W1C | `0` | CDC error sticky flag. |
| `[4]` | `slot_overrun` | W1C | `0` | Slot overrun sticky flag. |
| `[3]` | `release_overflow` | W1C | `0` | Release queue overflow sticky flag. |
| `[2]` | `desc_overflow` | W1C | `0` | Descriptor queue overflow sticky flag. |
| `[1]` | `invalid_start_cfg` | W1C | `0` | Invalid start config sticky flag. |
| `[0]` | `cfg_write_blocked` | W1C | `0` | Blocked config write sticky flag. |

Note 1: `invalid_start_cfg` 覆盖 `channel_enable=0`、`pll_odsel` 非法、`fclk_div_path` 非零、`osr_mode` 非法或 PLL 参数未通过本地合法性检查等启动前错误。

Note 2: `cfg_write_blocked` 表示 `capture_enable=1` 时软件尝试修改 guarded 字段，该写入必须被硬件忽略。

### 5.12 `SLOT_BUSY0` (`0x12`)

Reset value: `0x00`

| Bits | Field | Access | Reset | Description |
| ---: | --- | --- | --- | --- |
| `[7:0]` | `slot_busy_mask[7:0]` | RO | `0x00` | Raw ring slot busy bitmap low byte. |

Note 1: `slot_busy_mask[group_id*4 + slot]=1` 表示该 group/slot 已提交 descriptor 且尚未 release。

### 5.13 `SLOT_BUSY1` (`0x13`)

Reset value: `0x00`

| Bits | Field | Access | Reset | Description |
| ---: | --- | --- | --- | --- |
| `[7:0]` | `slot_busy_mask[15:8]` | RO | `0x00` | Raw ring slot busy bitmap high byte. |

Note 1: `slot_busy_mask[15:0]` 是调试和流控可视状态，不参与正常采样率推导。

### 5.14 Capture start/stop 流程

1. 软件确认 `CAPTURE_STATUS0.idle=1` 且 `CAPTURE_CTRL0.capture_enable=0`。
2. 软件写 guarded 配置寄存器：`CAPTURE_CTRL0.osr_mode`、`CH_EN0/1`、`PLL_CTRL0/1/2/3/4`，并保证 `PLL_CTRL3.fclk_div_path=0`。
3. 软件写 `CAPTURE_CTRL0.capture_enable=1`。
4. 硬件锁存 byte register bank 为 active profile，复位 capture datapath，配置/等待 `PLL_SAMPLE`，等待 PCLK warmup。
5. `clock_ready=1` 且 `warmup_done=1` 后，硬件置 `capture_active=1` 并开始采样。
6. 软件写 `CAPTURE_CTRL0.capture_enable=0` 请求停止。
7. 硬件停止接收新样本，等待必要 slot/release 安全点，复位 capture datapath，最终置 `idle=1`。

### 5.15 SDIV=4 direct validation probe 寄存器

本节只记录 `spi_pll_sdiv4_direct_la_lq144_top` 的验证寄存器，目的是让 USB-SPI 脚本和外部 LA 结果可复现。该 probe 直接使用当前 raw 8-bit SPI protocol：`read8 = 0x03, addr, 0x00`，`write8 = 0x02, addr, data`。这些地址不是产品寄存器分配承诺。

| Offset | Access | Function |
| ---: | --- | --- |
| `0x00` | RO | probe ID，固定 `0xa9`。 |
| `0x01` | RO | probe firmware version，SDIV=4 direct 验证版本为 `0x65`。 |
| `0x02` | RW | scratch register，用于 SPI read/write smoke。 |
| `0x03` | RO | write transaction counter。 |
| `0x04` | RO | read transaction counter。 |
| `0x05` | RO | last accessed address。 |
| `0x06` | RO | last write data。 |
| `0x08` | RO | IRQ debug bit。 |
| `0x20` | RW | probe clock enable，bit0 有效；写入会触发 PLL reset hold。 |
| `0x21` | RO | probe status：`{4'd0, pll_reset, lock_stable, pll_lock, clk_enable}`；脚本以低 3 bit 为 `0x7` 判定 ready。 |
| `0x22` | RW | config tag，LA CH5..CH7 输出低 3 bit。 |
| `0x23` | RO | topology marker，SDIV=4 direct 固定 `0xd4`。 |
| `0x24..0x27` | RW/RO shadow | target hardware sample rate，little-endian，仅用于脚本回读校验。 |
| `0x28..0x2b` | RW/RO shadow | expected IDES8 `FCLK`，little-endian，仅用于脚本回读校验。 |
| `0x2c..0x2f` | RW/RO shadow | expected `PCLK`，little-endian，仅用于脚本回读校验。 |
| `0x30` | RW/RO | dynamic `IDSEL[5:0]`，写入会触发 PLL reset hold。 |
| `0x31` | RW/RO | dynamic `FBDSEL[5:0]`，写入会触发 PLL reset hold。 |
| `0x32` | RO | static `SDIV` readback，当前为 `4`。 |
| `0x33` | RW/RO | dynamic `ODSEL[5:0]`，写入会触发 PLL reset hold。 |
| `0x34` | WO | bit0 写 `1` 请求 PLL reset hold；读回固定 `0`。 |
| `0x35..0x37` | RO | lock stable counter，little-endian 17-bit。 |
| `0x38..0x3b` | RW/RO shadow | expected PLL `CLKOUT/FCLK`，little-endian，仅用于脚本回读校验。 |

probe 中 `0x24..0x2f` 和 `0x38..0x3b` 都是 host-side 验证 shadow，不参与 RTL 频率生成。正式产品若需要保存 profile ID、用户显示采样率或 PC 重采样目标，应放在上层协议或另行设计的产品寄存器中，不能沿用这些 probe shadow 地址。

## 6. Clock Selector

clock selector 按 active profile 中锁存的 `PLL_CTRL0/1/2/4` 字段配置 `PLL_SAMPLE`，并要求 `PLL_CTRL3.fclk_div_path=0`。capture `FCLK` 来自 `PLL_SAMPLE CLKOUT`；capture `PCLK` 来自 `PLL_SAMPLE CLKOUTD(SDIV=4)`。RTL 不根据采样率枚举做固定 profile 查表。

推荐模块边界：

```text
hb_global_sample_clock_select
  input  osc_50m
  input  reset
  input  capture_disable
  input  pll_idsel_active[5:0]
  input  pll_fbdsel_active[5:0]
  input  pll_odsel_active[5:0]
  input  fclk_div_path_active[1:0]     // must be 0 in current SDIV=4 direct baseline
  input  pll_reset_req_active
  input  osr_mode_active[1:0]
  output capture_fclk
  output capture_pclk
  output osr_mode_to_datapath[1:0]
  output capture_clock_ready
```

实现要求：

- capture FCLK 必须来自 `PLL_SAMPLE CLKOUT`。
- capture PCLK 必须来自 `PLL_SAMPLE CLKOUTD(SDIV=4)`，不得再额外插入 `CLKDIV/4`。
- `DYN_SDIV_SEL` 不进入产品寄存器表；当前产品基线固定为 `SDIV=4`。
- `fclk_div_path_active` 当前只能为 `0`；其它 clock profile 合法性由软件在写寄存器前校验。
- `sys_clk` 来源必须来自独立 `PLL_SYS_FIXED`，不得经过 `hb_global_sample_clock_select`。
- 底层使用 Gowin rPLL、CLKDIV primitive 或已验证 wrapper。
- PLL 参数来自 start 时锁存的 active `PLL_CTRL0/1/2/3/4` 字段。
- `osr_mode_active` 只传递给 datapath，不反向推导 clock 参数。
- clock switch 控制路径按 stopped-state control path 约束。
- PR 报告必须单独列出 `PLL_SYS_FIXED`、`PLL_SAMPLE`、`PRIMARY/GCLK` 占用；若实现额外使用 `CLKDIV/DHCEN/DCS`，也必须单独列出并说明用途。
- LV4/LV9 都必须独立验证 clock resource 和 pin placement。

## 7. Oversample Filter / Decimator

每个通道每个 PCLK 从 IDES8 得到 8 个 raw sample bit。

capture datapath 的 `OSR1_BYPASS` 不进入 `hb_oversample_filter_decim`，直接把 IDES8 byte 作为 8 个连续 sample 输出到后级 byte pack。产品 `hb_oversample_filter_decim` 只实现 `OSR8_FILTER` 这一种过采样窗口滤波/抽取规则：

```text
osr_mode=OSR8:
  每 8 个 sample 输出 1bit。
  ones >= 5 -> 1
  ones <= 3 -> 0
  ones = 4 -> 保持上一 filtered bit。
```

`OSR2/OSR4` 不在产品 RTL 中实现；对应目标频率由软件降低 PLL `FCLK/PCLK` 后选择 `OSR1_BYPASS`。滤波后按 channel byte 打包。`OSR1_BYPASS` 每个 PCLK 每通道直接产生 1 个 channel byte；`OSR8_FILTER` 需要跨 8 个 PCLK 累计 filtered bit 后产生 1 个 channel byte。4 个通道并行输出：

```text
byte_valid[3:0]
byte_ch0
byte_ch1
byte_ch2
byte_ch3
```

后续 raw ring 写入只接收完整 channel byte，不接收 raw IDES byte。

## 8. Raw Block Ring

每个 4ch group 使用 1 块 BSRAM，raw ring 逻辑接口固定为 32-bit：

```text
512 x 32 logical payload
```

逻辑划分：

```text
4 channels/group
512 bytes/channel
4 slots/channel
128 bytes/slot
32 words/slot
32 bits/word
```

地址布局：

```text
addr[8:0] = {local_ch[1:0], slot[1:0], word_idx[4:0]}
```

写入规则：

- 每通道累计 4 个连续 byte 后形成 1 个 32-bit word。
- `word_idx` 从 0 到 31。
- `slot` 从 0 到 3 循环。
- 一个 slot 写满 128B 后提交 descriptor。
- descriptor 被 fast side 读取并完成 replay 后，通过 release FIFO 释放 slot。

raw ring 写入接口：

```text
wr_data[31:0] = channel_payload_word
```

若底层 Gowin primitive 或本地 wrapper 暴露 36-bit 物理端口，高 4 bit 不属于 raw ring 协议接口，必须固定为 0 或在 wrapper 内部忽略。channel、slot、mode、sequence 等元数据只写入 descriptor，不写入 raw ring payload 高位。

## 9. Capture-Side Stat / Descriptor

capture side 对每个 channel block 统计 RLE 决策所需信息：

```text
run_count
first_byte
last_byte
block_seq
slot
local_ch
```

每个 128B block 完成时生成 descriptor：

```text
group_id
local_ch
slot
block_seq
mode
run_count
first_byte
last_byte
```

mode 计算：

```text
raw_payload_bytes = 128
rle_payload_bytes = run_count * 2
mode = (rle_payload_bytes < raw_payload_bytes) ? RLE : RAW
```

descriptor FIFO 可以先用小深度 FF FIFO 做仿真闭环。产品化版本优先使用 shared BSRAM FIFO 或 SSRAM FIFO，降低 FF 占用。

## 10. Fast Replay Encoder

encoder/read side 在 `sys_clk` 域运行，输入为 descriptor 和 raw ring read port。

处理流程：

1. 取 descriptor。
2. 根据 `{group_id, local_ch, slot}` 读取 32 个 32-bit raw words。
3. `mode=RAW` 时直接输出 128B payload。
4. `mode=RLE` 时 replay 128B raw 数据并重新生成 `{run_len_minus1, value}` token。
5. 写 frame FIFO。
6. 通过 release FIFO 释放 slot。

推荐先验证两种 encoder 组织：

- 2 个 replay encoder，每个负责 2 个 group。
- 1 个 shared replay encoder，按 descriptor 仲裁所有 group。

验收以 CSI/frame FIFO 输入带宽为准。

## 11. Frame FIFO / Output

frame FIFO 接收 replay encoder 输出的完整 frame payload。frame FIFO 写侧在 `sys_clk` 域，CSI2 读侧在 `tx_byteclk` 域。CSI2 路径优先验证：

```text
frame FIFO
  -> CSI2 packetizer / CRC
  -> MIPI TX 2-lane
```

输出侧验证顺序：

1. FIFO 到 CSI2 在 `tx_byteclk=125MHz` 下达到 2Gbps line-rate 对应 byte clock。
2. replay encoder 到 frame FIFO 满足持续输入。
3. capture raw ring 到 replay encoder 的 descriptor/slot release 闭环稳定。
4. 不同 capture register 配置和 `channel_enable` 切换后 frame 顺序正确。

## 12. 可复用模块

当前可复用基础：

- `hb_ip/rtl/hb_prediv8_2rate_clkcascade_probe.v`
  - CLKDIV 级联、fast/slow capture profile、fast read-side 边界，可作为 PLL/CLKDIV 验证参考。

- `hb_ip/rtl/hb_prediv8_4x4_cdc_ring_probe.v`
  - 4 个 storage group、raw ring、descriptor/release CDC。

- `hb_ip/rtl/hb_group4_prediv8_majority_filter.v`
  - 旧 fixed majority8 filter 参考。新实现应抽象为 `hb_oversample_filter_decim`，产品只支持 `OSR8_FILTER`；`OSR1_BYPASS` 在 filter 外部实现，`OSR2/OSR4` 不进入产品 datapath。

- `hb_ip/rtl/hb_pllo_4group_dcs_clock_probe.v`
  - DHCEN、CLKDIV、DCS primitive wrapper 和 clock-resource 验证参考。复用时必须拆分为独立 `PLL_SYS_FIXED` 与 `PLL_SAMPLE`，且不能把 DCS 作为必须路径。

复用时应按本文模块边界重构，不直接把 PR probe top 当产品 top。

## 13. 分阶段执行计划

### 阶段 A：单 storage group 全局 profile capture

实现 1 个 4ch group：

- 全局 capture register 配置和 `channel_enable`。
- capture start/stop。
- IDES8 + `OSR1_BYPASS/OSR8_FILTER` oversample processing。
- per-channel contiguous raw ring。
- descriptor/stat。
- release FIFO。

验收：

- 仿真通过至少 4 组代表性 `PLL_SAMPLE/CLKDIV/osr_mode` 寄存器配置，不依赖 RTL 内部采样率表。
- `OSR1_BYPASS` 直通路径必须覆盖当前合法最高候选 `800M` 示例配置，并覆盖 `640M/600M/500M/400M/320M/300M/200M/160M` 等 SDIV=4 direct 配置。
- `OSR8_FILTER` majority8 规则必须覆盖 `ones>=5`、`ones<=3` 和 `ones=4` 保持上一 filtered bit。
- `OSR2/OSR4` 写入必须在 start 前被判为非法配置，不得进入 capture datapath。
- `PLL_SYS_FIXED` 与 `PLL_SAMPLE` 分离后，CDC/descriptor/release 路径必须保持稳定。
- block sequence、slot release、descriptor 顺序正确。
- PR 报告包含 PCLK/FCLK timing 和 clock resource。

### 阶段 B：4group capture ring

实现 4 个 4ch group：

- 4 个 storage group 共享同一个 active capture profile。
- 每组 1 块 raw ring BSRAM。
- descriptor/release CDC 到 fast read side。

验收：

- 不同寄存器配置下的 block 产生速率符合预期。
- `channel_enable` 关闭的通道不得写 raw ring 或产生 descriptor。
- fast read side 不被低速 group 拖慢。
- BSRAM raw ring 固定为 4 块。

### 阶段 C：Replay encoder

接入 replay encoder：

- descriptor 仲裁。
- RAW passthrough。
- RLE replay token 生成。
- frame FIFO 写入。
- slot release。

验收：

- RAW/RLE 混合 frame 内容正确。
- 不同 storage group、不同 `channel_enable` 下 frame 顺序正确。
- encoder fast clock 满足目标吞吐。

### 阶段 D：CSI2/output closed path

接入当前最佳 CSI2/frame FIFO 路径：

- frame FIFO 到 CSI2。
- CRC/ECC/packetizer。
- MIPI TX 2-lane。

验收：

- FIFO -> CSI2 达到目标 line-rate。
- capture -> encoder -> frame FIFO -> CSI2 完整仿真通过。
- PR 报告区分 nominal pass 和 margin pass。

## 14. 执行约束

后续实现必须遵守：

- 新 RTL 模块名、测试名、报告名必须带日期或明确版本。
- 任何 capture register map、PLL/CLKDIV 配置接口或 OSR/filter mode 扩展必须更新本文或创建更新日期的替代文档。
- 任何 clock-resource 变更必须重新跑 PR。
- 任何 raw ring 地址布局变更必须同步更新 encoder replay 文档和仿真。
- 任何 `sys_clk` 或 `tx_byteclk` 来源变更必须更新本文或创建更新日期的替代文档。
- 每完成一个阶段，必须把结果写入同目录报告。

当前执行基线为：

```text
2026-07-07_r800_r640_capture_pipeline_design_cn.md
```

除非出现日期更新或版本号更高的设计文档，后续工作必须按本文执行。


