# 2026-07-07 全局同频 Oversample Capture Pipeline 详细设计说明书

本文是当前 capture pipeline 的详细设计说明书和执行基线。后续 RTL 实现、仿真、PR 验证、报告更新必须按本文执行，除非出现日期更新或版本号更高的设计文档。

本文取代此前 `group0/group1` 可选不同采样率的复杂方案。后续用户侧配置只保留全局同频 capture 配置和 `channel_enable[15:0]`。

## 1. 设计目标

16 路输入使用一个全局 capture 配置和一个 `channel_enable[15:0]`。所有启用通道同频采集，用户配置的是滤波/抽取后的有效采样率 `target_rate`，但 FPGA 内部无需知道自己的采样率，也不得硬编码采样率表或根据固定表自动推导 PLL/FCLK/PCLK。软件或控制寄存器负责写入 `PLL_SAMPLE` 参数和 `osr_mode`。FPGA datapath 只按寄存器锁存后的配置工作，在 IDES8 后执行 `OSR1_BYPASS` 或 `OSR2/OSR4/OSR8` 过采样窗口滤波/抽取，然后按 4 路一组写入 4 块 raw block ring。后级 encoder 在独立 fast clock 域按 descriptor replay 读取 raw ring，生成 RAW/RLE frame payload。

核心目标：

- 用户侧只暴露全局 capture 配置和 `channel_enable[15:0]`，不暴露 per-group 采样率。
- 所有启用通道使用同一个 `target_rate`，不支持同一帧内不同通道不同采样率。
- 配置切换是 stopped-capture 操作。
- 采样前端用寄存器配置的 `PLL_SAMPLE` 和固定 `CLKDIV/4` 控制物理过采样率。
- IDES8 后实现 `osr_mode=OSR1_BYPASS/OSR2/OSR4/OSR8`。其中 `OSR2/OSR4/OSR8` 是 filter datapath，`OSR1_BYPASS` 是不滤波直通路径。
- FPGA RTL 不内置固定采样率表。`popcount(channel_enable) * target_rate <= 1.6GS/s` 由软件根据寄存器目标配置校验；硬件只检查 `channel_enable != 0`、`osr_mode` 合法和 capture start/stop 顺序。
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

全局 active capture profile 由 8-bit capture register bank 配置，配置只在 `capture_enable=0` 时允许修改。FPGA RTL 不根据 `target_rate` 做固定表查找；`target_rate`、`physical_rate`、PLL 参数和 `osr_mode` 的关系由软件或上层控制逻辑计算后写入 byte 寄存器。FPGA 不需要保存 `target_rate` 元数据。

定义：

```text
target_rate   = 用户看到的有效采样率
physical_rate = IDES8 输入端物理采样率
OSR           = physical_rate / target_rate
FCLK          = physical_rate / 2
PCLK          = physical_rate / 8
```

`OSR` 表示 oversampling ratio，即过采样窗口长度，不是 clock divider，也不是 Gowin `CLKDIV` 参数。当前 capture datapath 支持 `OSR1_BYPASS/OSR2/OSR4/OSR8`；其中 `hb_oversample_filter_decim` 只实现 `OSR2/OSR4/OSR8` filter，`OSR1_BYPASS` 是绕过 filter 的直通路径。`OSR8` 时为 `majority8`；不允许多级 majority 级联。

基础 clock 来源：

```text
PLL_SYS_FIXED:
  osc_50m
    -> rPLL_sys: sys_clk = 100MHz

PLL_SAMPLE:
  osc_50m
    -> register-programmed rPLL
    -> CLKOUT = pll_out = capture FCLK
    -> fixed CLKDIV/4 = capture PCLK
```

系统时钟和采样时钟必须使用两颗不同 PLL：`PLL_SYS_FIXED` 只提供 `sys_clk`，`PLL_SAMPLE` 只提供 capture `FCLK/PCLK`。即使 `physical_rate=800MS/s` 时 capture `PCLK=100MHz`，也不得把 capture PCLK 作为 `sys_clk` 来源。任意时刻全系统只有一个 active capture profile，所有启用通道同频。

示例软件配置表：

下表只用于说明软件如何计算寄存器配置，不是 FPGA 内部硬编码支持表，也不是 RTL lookup table。产品允许的频率集合由软件、PLL 参数合法性、PR 验证结果和 `1.6GS/s` 总有效采样率约束共同决定。

| target_rate | physical_rate | osr_mode | FCLK | PCLK | PLL | max enabled channels |
| ---: | ---: | --- | ---: | ---: | --- | ---: |
| 800M | 800M | OSR1_BYPASS | 400M | 100M | PLL_SAMPLE | 2 |
| 400M | 800M | OSR2 | 400M | 100M | PLL_SAMPLE | 4 |
| 320M | 640M | OSR2 | 320M | 80M | PLL_SAMPLE | 5 |
| 200M | 800M | OSR4 | 400M | 100M | PLL_SAMPLE | 8 |
| 100M | 800M | OSR8 | 400M | 100M | PLL_SAMPLE | 16 |
| 80M | 640M | OSR8 | 320M | 80M | PLL_SAMPLE | 16 |
| 50M | 400M | OSR8 | 200M | 50M | PLL_SAMPLE | 16 |
| 40M | 320M | OSR8 | 160M | 40M | PLL_SAMPLE | 16 |
| 20M | 160M | OSR8 | 80M | 20M | PLL_SAMPLE | 16 |
| 10M | 80M | OSR8 | 40M | 10M | PLL_SAMPLE | 16 |
| 5M | 40M | OSR8 | 20M | 5M | PLL_SAMPLE | 16 |
| 2M | 16M | OSR8 | 8M | 2M | PLL_SAMPLE | 16 |
| 1M | 8M | OSR8 | 4M | 1M | PLL_SAMPLE | 16 |

有效配置判定：

```text
enabled_channels = popcount(channel_enable)
total_effective_sample_rate = enabled_channels * target_rate
valid = (enabled_channels > 0) && (total_effective_sample_rate <= 1.6GS/s)
```

软件必须在写寄存器前完成上述校验。低速 `16M/8M physical_rate` 等 `PLL_SAMPLE` 配置必须通过 Gowin PR 独立验证后才能列入软件可选配置。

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

### 5.1 寄存器列表

| Offset | Register | Access | Reset | Function |
| ---: | --- | --- | --- | --- |
| `0x00` | `CAPTURE_CTRL0` | RW / mixed | `0x00` | Capture enable and OSR mode. |
| `0x01` | `CH_EN0` | RW / guarded | `0x00` | `channel_enable[7:0]`. |
| `0x02` | `CH_EN1` | RW / guarded | `0x00` | `channel_enable[15:8]`. |
| `0x03` | `PLL_CTRL0` | RW / guarded | `0x00` | Gowin rPLL `IDIV_SEL`. |
| `0x04` | `PLL_CTRL1` | RW / guarded | `0x00` | Gowin rPLL `FBDIV_SEL`. |
| `0x05` | `PLL_CTRL2` | RW / guarded | `0x00` | Gowin rPLL `ODIV_SEL` code. |
| `0x06` | `PLL_CTRL3` | RW / guarded | `0x00` | PLL control flags. |
| `0x10` | `CAPTURE_STATUS0` | RO | `0x01` | Capture flow status. |
| `0x11` | `CAPTURE_STATUS1` | W1C | `0x00` | Sticky error/status flags. |
| `0x12` | `SLOT_BUSY0` | RO | `0x00` | `slot_busy_mask[7:0]`. |
| `0x13` | `SLOT_BUSY1` | RO | `0x00` | `slot_busy_mask[15:8]`. |

Note 1: `guarded` 字段只能在 `CAPTURE_CTRL0.capture_enable=0` 时修改。采样运行时写 guarded 字段必须被硬件忽略，并置位 `CAPTURE_STATUS1.cfg_write_blocked`。

Note 2: `mixed` 表示同一个 8-bit 寄存器内既有普通 RW 位，也有 guarded 位，具体以 bit 展开表为准。

Note 3: W1C 位写 `1` 清除，写 `0` 保持；RO 位由硬件维护，软件写入无效。

### 5.2 `CAPTURE_CTRL0` (`0x00`)

Reset value: `0x00`

| Bits | Field | Access | Reset | Description |
| ---: | --- | --- | --- | --- |
| `[7:3]` | `reserved` | RW guarded | `0` | Reserved, write `0`. |
| `[2:1]` | `osr_mode[1:0]` | RW guarded | `0` | Oversampling ratio mode. |
| `[0]` | `capture_enable` | RW | `0` | Capture enable. |

Note 1: `osr_mode` encoding is `0=OSR1_BYPASS`，`1=OSR2_FILTER`，`2=OSR4_FILTER`，`3=OSR8_FILTER`。这里的 OSR 是过采样滤波窗口，不是 clock divider。

Note 2: `capture_enable` 从 `0` 写 `1` 时，硬件锁存 `CAPTURE_CTRL0[2:1]`、`CH_EN0/1`、`PLL_CTRL0/1/2/3` 为 active profile，配置 `PLL_SAMPLE`，等待 lock/warmup 后开始写 raw ring。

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

Note 1: 软件必须保证合并后的 `channel_enable[15:0] != 0`，并在写寄存器前校验总有效采样率不超过 `1.6GS/s`。

### 5.5 `PLL_CTRL0` (`0x03`)

Reset value: `0x00`

| Bits | Field | Access | Reset | Description |
| ---: | --- | --- | --- | --- |
| `[7:6]` | `reserved` | RW guarded | `0` | Reserved, write `0`. |
| `[5:0]` | `pll_idiv_sel[5:0]` | RW guarded | `0` | Gowin rPLL `IDIV_SEL`. |

Note 1: 软件必须按 Gowin rPLL IP 的 `IDIV_SEL` 语义写入该字段，RTL 不用采样率表反向推导。

### 5.6 `PLL_CTRL1` (`0x04`)

Reset value: `0x00`

| Bits | Field | Access | Reset | Description |
| ---: | --- | --- | --- | --- |
| `[7:6]` | `reserved` | RW guarded | `0` | Reserved, write `0`. |
| `[5:0]` | `pll_fbdiv_sel[5:0]` | RW guarded | `0` | Gowin rPLL `FBDIV_SEL`. |

Note 1: 软件必须按 Gowin rPLL IP 的 `FBDIV_SEL` 语义写入该字段，并保证 PFD/VCO 范围合法。

### 5.7 `PLL_CTRL2` (`0x05`)

Reset value: `0x00`

| Bits | Field | Access | Reset | Description |
| ---: | --- | --- | --- | --- |
| `[7:4]` | `reserved` | RW guarded | `0` | Reserved, write `0`. |
| `[3:0]` | `pll_odiv_code[3:0]` | RW guarded | `0` | Gowin rPLL `ODIV_SEL` code. |

Note 1: `pll_odiv_code` 映射为 `0=2`，`1=4`，`2=8`，`3=16`，`4=32`，`5=48`，`6=64`，`7=80`，`8=96`，`9=112`，`10=128`，其它编码非法。

### 5.8 `PLL_CTRL3` (`0x06`)

Reset value: `0x00`

| Bits | Field | Access | Reset | Description |
| ---: | --- | --- | --- | --- |
| `[7:1]` | `reserved` | RW guarded | `0` | Reserved, write `0`. |
| `[0]` | `pll_reset_req` | RW guarded | `0` | PLL reset/re-lock request. |

Note 1: `pll_reset_req=1` requests `PLL_SAMPLE` reset/re-lock during the next start sequence. Software should set it after changing PLL parameters.

Note 2: `PLL_SAMPLE CLKOUT` 直接连接 capture `FCLK`，`FCLK` 经固定 `CLKDIV/4` 生成 capture `PCLK`。

### 5.9 `CAPTURE_STATUS0` (`0x10`)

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

### 5.10 `CAPTURE_STATUS1` (`0x11`)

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

Note 1: `invalid_start_cfg` 覆盖 `channel_enable=0`、`pll_odiv_code` 非法、`osr_mode` 非法或 PLL 参数未通过本地合法性检查等启动前错误。

Note 2: `cfg_write_blocked` 表示 `capture_enable=1` 时软件尝试修改 guarded 字段，该写入必须被硬件忽略。

### 5.11 `SLOT_BUSY0` (`0x12`)

Reset value: `0x00`

| Bits | Field | Access | Reset | Description |
| ---: | --- | --- | --- | --- |
| `[7:0]` | `slot_busy_mask[7:0]` | RO | `0x00` | Raw ring slot busy bitmap low byte. |

Note 1: `slot_busy_mask[group_id*4 + slot]=1` 表示该 group/slot 已提交 descriptor 且尚未 release。

### 5.12 `SLOT_BUSY1` (`0x13`)

Reset value: `0x00`

| Bits | Field | Access | Reset | Description |
| ---: | --- | --- | --- | --- |
| `[7:0]` | `slot_busy_mask[15:8]` | RO | `0x00` | Raw ring slot busy bitmap high byte. |

Note 1: `slot_busy_mask[15:0]` 是调试和流控可视状态，不参与正常采样率推导。

### 5.13 Capture start/stop 流程

1. 软件确认 `CAPTURE_STATUS0.idle=1` 且 `CAPTURE_CTRL0.capture_enable=0`。
2. 软件写 guarded 配置寄存器：`CAPTURE_CTRL0.osr_mode`、`CH_EN0/1`、`PLL_CTRL0/1/2/3`。
3. 软件写 `CAPTURE_CTRL0.capture_enable=1`。
4. 硬件锁存 byte register bank 为 active profile，复位 capture datapath，配置/等待 `PLL_SAMPLE`，等待 PCLK warmup。
5. `clock_ready=1` 且 `warmup_done=1` 后，硬件置 `capture_active=1` 并开始采样。
6. 软件写 `CAPTURE_CTRL0.capture_enable=0` 请求停止。
7. 硬件停止接收新样本，等待必要 slot/release 安全点，复位 capture datapath，最终置 `idle=1`。

## 6. Clock Selector

clock selector 按 active profile 中锁存的 `PLL_CTRL0/1/2/3` 字段配置 `PLL_SAMPLE`。`PLL_SAMPLE CLKOUT` 直接作为 capture `FCLK`，再经固定 `CLKDIV/4` 生成 capture `PCLK`。RTL 不根据采样率枚举做固定 profile 查表。

推荐模块边界：

```text
hb_global_sample_clock_select
  input  osc_50m
  input  reset
  input  capture_disable
  input  pll_idiv_sel_active[5:0]
  input  pll_fbdiv_sel_active[5:0]
  input  pll_odiv_code_active[3:0]
  input  pll_reset_req_active
  input  osr_mode_active[1:0]
  output capture_fclk
  output capture_pclk
  output osr_mode_to_datapath[1:0]
  output capture_clock_ready
```

实现要求：

- capture FCLK 必须来自 `PLL_SAMPLE CLKOUT`；capture PCLK 必须来自 `capture_fclk` 的固定 `CLKDIV/4`。
- `sys_clk` 来源必须来自独立 `PLL_SYS_FIXED`，不得经过 `hb_global_sample_clock_select`。
- 底层使用 Gowin rPLL、CLKDIV primitive 或已验证 wrapper。
- PLL 参数来自 start 时锁存的 active `PLL_CTRL0/1/2/3` 字段。
- `osr_mode_active` 只传递给 datapath，不反向推导 clock 参数。
- clock switch 控制路径按 stopped-state control path 约束。
- PR 报告必须单独列出 `PLL_SYS_FIXED`、`PLL_SAMPLE`、`CLKDIV`、`DHCEN`、`PRIMARY/GCLK` 占用；若实现额外使用 DCS，也必须单独列出并说明用途。
- LV4/LV9 都必须独立验证 clock resource 和 pin placement。

## 7. Oversample Filter / Decimator

每个通道每个 PCLK 从 IDES8 得到 8 个 raw sample bit。

capture datapath 的 `OSR1_BYPASS` 不进入 `hb_oversample_filter_decim`，直接把 IDES8 byte 作为 8 个连续 sample 输出到后级 byte pack。`hb_oversample_filter_decim` 只实现三种过采样窗口滤波/抽取规则：

```text
osr_mode=OSR2:
  每 2 个 sample 输出 1bit。
  00 -> 0
  11 -> 1
  01 -> 保持上一 filtered bit
  10 -> 保持上一 filtered bit
  即两个 sample 相同时才更新输出；两个 sample 不同时判为不稳定窗口，用保持上一输出的方式过滤单 sample 毛刺。
  真实边沿可能因此最多延迟 1 个 target sample 周期。

osr_mode=OSR4:
  每 4 个 sample 输出 1bit。
  ones > 2 -> 1
  ones < 2 -> 0
  ones = 2 -> 取窗口最后一个 sample。

osr_mode=OSR8:
  每 8 个 sample 输出 1bit。
  ones >= 5 -> 1
  ones <= 3 -> 0
  ones = 4 -> 取窗口最后一个 sample。
```

滤波后按 channel byte 打包。`OSR1_BYPASS` 每个 PCLK 每通道直接产生 1 个 channel byte；`OSR2/OSR4/OSR8` 需要跨多个 PCLK 累计 filtered bit 后产生 channel byte。4 个通道并行输出：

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
  - 旧 fixed majority8 filter 参考。新实现应抽象为 `hb_oversample_filter_decim`，只支持 `OSR2/OSR4/OSR8` filter。`OSR1_BYPASS` 在 filter 外部实现。

- `hb_ip/rtl/hb_pllo_4group_dcs_clock_probe.v`
  - DHCEN、CLKDIV、DCS primitive wrapper 和 clock-resource 验证参考。复用时必须拆分为独立 `PLL_SYS_FIXED` 与 `PLL_SAMPLE`，且不能把 DCS 作为必须路径。

复用时应按本文模块边界重构，不直接把 PR probe top 当产品 top。

## 13. 分阶段执行计划

### 阶段 A：单 storage group 全局 profile capture

实现 1 个 4ch group：

- 全局 capture register 配置和 `channel_enable`。
- capture start/stop。
- IDES8 + `OSR1_BYPASS/OSR2/OSR4/OSR8` oversample processing。
- per-channel contiguous raw ring。
- descriptor/stat。
- release FIFO。

验收：

- 仿真通过至少 4 组代表性 `PLL_SAMPLE/CLKDIV/osr_mode` 寄存器配置，不依赖 RTL 内部采样率表。
- `OSR1_BYPASS` 直通路径必须覆盖 800M 示例配置。
- `OSR2` 一致性滤波规则必须覆盖 `00/11` 更新和 `01/10` 保持上一输出。
- `OSR4/OSR8` 平票规则必须覆盖。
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


