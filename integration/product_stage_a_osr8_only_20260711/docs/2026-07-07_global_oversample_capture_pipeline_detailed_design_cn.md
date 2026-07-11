# 2026-07-07 全局同频 Oversample Capture Pipeline 详细设计说明书

本文件是原详细设计说明书的自包含修订副本，作为 `product_stage_a_osr8_only_20260711` 目录的执行基线。后续 RTL、仿真、PR、USB-SPI 板测和 DSLogic 抓波都必须以本文件为准。

## 1. 设计目标

16 路输入使用一个全局 capture 配置和一个 `channel_enable[15:0]`。所有启用通道同频采集，FPGA 硬件配置的是滤波或直通后的有效采样率 `hardware_sample_rate`。

当前产品化路线：

- 采样时钟固定采用 `SDIV=4 direct`。
- `PLL_SAMPLE CLKOUT` 直接作为 IDES8 `FCLK`。
- `PLL_SAMPLE CLKOUTD(SDIV=4)` 直接作为 capture `PCLK`。
- 不额外使用 `CLKDIV/DCS/DHCEN`。
- 不使用 QSPI。
- 不使用 FPGA 内部 ILA。
- FPGA RTL 不内置固定采样率表。
- 软件通过 USB-SPI 写入 PLL 参数、capture mode、channel mask 和 start/stop。
- 产品 datapath 只实现 `OSR1_BYPASS` 与 `OSR8_FILTER`。

mode `1` 和 mode `2` 是 reserved invalid 编码。RTL 可以保存它们的 shadow 值用于调试读回，但 start 前必须拒绝，不能进入 capture datapath。

## 2. 数据路径

每个 4ch storage group：

```text
TLVDS input x4
  -> IDES8 x4
  -> bypass or majority8 processor
  -> per-channel byte pack
  -> 32-bit raw block ring
  -> descriptor/stat FIFO
  -> fast replay encoder
```

16ch 全局结构：

```text
global FCLK/PCLK
  -> 16x IDES8
  -> global mode processor
  -> channel mask gate
  -> 4x 4ch raw block ring
  -> descriptor queue
  -> replay encoder
  -> frame FIFO
  -> output or USB-SPI debug readback
```

raw-ring read、encoder、frame FIFO、control/status 运行在独立 fast clock 域。`PLL_SYS_FIXED` 只提供 fast/system clock，`PLL_SAMPLE` 只提供 capture `FCLK/PCLK`。两者不得合并。

## 3. 采样率与时钟

定义：

```text
hardware_sample_rate = FPGA 输出给后级 encoder/PC 的有效采样率
physical_rate        = IDES8 输入端物理采样率
FCLK                 = physical_rate / 2
PCLK                 = physical_rate / 8
```

当前时钟关系：

```text
PLL CLKOUT           = FCLK
PLL CLKOUTD(SDIV=4)  = CLKOUT / 4 = PCLK
extra divider        = none
```

`OSR1_BYPASS` 下：

```text
physical_rate = hardware_sample_rate
FCLK          = hardware_sample_rate / 2
PCLK          = hardware_sample_rate / 8
```

`OSR8_FILTER` 下：

```text
physical_rate = hardware_sample_rate * 8
FCLK          = hardware_sample_rate * 4
PCLK          = hardware_sample_rate
```

`5MS/s` 以下暂不作为硬件 profile。低于该值的用户显示或导出采样率由 PC 端基于已验证硬件采样率继续处理。

## 4. 已验证采样 profile

下表是软件计算和板级验收使用的 profile，不是 FPGA 内部 lookup table。

| hardware_sample_rate | mode | physical_rate | FCLK | PCLK | max enabled channels |
| ---: | --- | ---: | ---: | ---: | ---: |
| 800M | bypass | 800M | 400M | 100M | 2 |
| 640M | bypass | 640M | 320M | 80M | 2 |
| 600M | bypass | 600M | 300M | 75M | 2 |
| 500M | bypass | 500M | 250M | 62.5M | 3 |
| 400M | bypass | 400M | 200M | 50M | 4 |
| 320M | bypass | 320M | 160M | 40M | 5 |
| 300M | bypass | 300M | 150M | 37.5M | 5 |
| 200M | bypass | 200M | 100M | 25M | 8 |
| 160M | bypass | 160M | 80M | 20M | 10 |
| 100M | majority8 | 800M | 400M | 100M | 16 |
| 80M | majority8 | 640M | 320M | 80M | 16 |
| 60M | majority8 | 480M | 240M | 60M | 16 |
| 50M | majority8 | 400M | 200M | 50M | 16 |
| 40M | majority8 | 320M | 160M | 40M | 16 |
| 30M | majority8 | 240M | 120M | 30M | 16 |
| 20M | majority8 | 160M | 80M | 20M | 16 |
| 10M | majority8 | 80M | 40M | 10M | 16 |
| 5M | majority8 | 40M | 20M | 5M | 16 |

PLL 动态端口写入值：

| hardware_sample_rate | IDIV / FBDIV / ODIV | IDSEL / FBDSEL / ODSEL | FVCO |
| ---: | --- | --- | ---: |
| 800M | 1 / 8 / 2 | 63 / 56 / `0x3f` | 800M |
| 640M | 5 / 32 / 2 | 59 / 32 / `0x3f` | 640M |
| 600M | 1 / 6 / 2 | 63 / 58 / `0x3f` | 600M |
| 500M | 1 / 5 / 2 | 63 / 59 / `0x3f` | 500M |
| 400M | 1 / 4 / 4 | 63 / 60 / `0x3e` | 800M |
| 320M | 5 / 16 / 4 | 59 / 48 / `0x3e` | 640M |
| 300M | 1 / 3 / 4 | 63 / 61 / `0x3e` | 600M |
| 200M | 1 / 2 / 8 | 63 / 62 / `0x3c` | 800M |
| 160M | 5 / 8 / 8 | 59 / 56 / `0x3c` | 640M |
| 100M | 1 / 8 / 2 | 63 / 56 / `0x3f` | 800M |
| 80M | 5 / 32 / 2 | 59 / 32 / `0x3f` | 640M |
| 60M | 5 / 24 / 2 | 59 / 40 / `0x3f` | 480M |
| 50M | 1 / 4 / 4 | 63 / 60 / `0x3e` | 800M |
| 40M | 5 / 16 / 4 | 59 / 48 / `0x3e` | 640M |
| 30M | 5 / 12 / 4 | 59 / 52 / `0x3e` | 480M |
| 20M | 5 / 8 / 8 | 59 / 56 / `0x3c` | 640M |
| 10M | 5 / 4 / 16 | 59 / 60 / `0x38` | 640M |
| 5M | 5 / 2 / 32 | 59 / 62 / `0x30` | 640M |

软件必须按 Gowin dynamic port 编码写 `IDSEL/FBDSEL/ODSEL`，不能把实际 `IDIV/FBDIV/ODIV` 直接写入端口字段。

## 5. 寄存器接口

全局 capture 使用 8-bit register bank。宽字段拆成多个 8-bit 寄存器。配置寄存器只能在 stopped-state 写入。

### 5.1 产品寄存器

| addr | name | access | reset | description |
| ---: | --- | --- | ---: | --- |
| `0x00` | `VERSION` | RO | impl | bitstream version |
| `0x01` | `BUILD_ID` | RO | impl | build id or stage id |
| `0x02` | `SCRATCH` | RW | `0x00` | USB-SPI smoke register |
| `0x03` | `STATUS0` | RO | impl | lock/active/busy/error summary |
| `0x04` | `CAPTURE_CTRL0` | RW guarded | `0x00` | start/stop/mode |
| `0x05` | `CH_EN0` | RW guarded | `0x0f` | channel enable low byte |
| `0x06` | `CH_EN1` | RW guarded | `0x00` | channel enable high byte |
| `0x10` | `PLL_IDSEL` | RW guarded | profile | PLL dynamic IDSEL |
| `0x11` | `PLL_FBDSEL` | RW guarded | profile | PLL dynamic FBDSEL |
| `0x12` | `PLL_ODSEL` | RW guarded | profile | PLL dynamic ODSEL |
| `0x13` | `PLL_CTRL` | RW guarded | `0x00` | PLL relock pulse and fclk_div_path |
| `0x14` | `PLL_PROFILE_TAG` | RW guarded | `0x00` | software profile tag for debug readback |
| `0x15` | `PLL_SDIV` | RO | `0x04` | static bitstream SDIV value |
| `0x20` | `COUNT0_L` | RO | `0x00` | stage counter low byte |
| `0x21` | `COUNT0_H` | RO | `0x00` | stage counter high byte |
| `0x22` | `LAST_BYTE0` | RO | `0x00` | selected channel or stage lane0 last byte |
| `0x23` | `INVALID_CFG` | RO/W1C | `0x00` | invalid start reason bits |
| `0x24` | `STAGE_PTR_L` | RO | `0x00` | stage pointer low byte |
| `0x25` | `STAGE_PTR_H` | RO | `0x00` | stage pointer high byte |
| `0x26` | `BLOCK_COUNT_L` | RO | `0x00` | raw ring block count low byte |
| `0x27` | `BLOCK_COUNT_H` | RO | `0x00` | raw ring block count high byte |
| `0x28` | `STAGE_STATUS` | RO | `0x00` | stage-specific status bits |
| `0x29` | `DROP_COUNT` | RO | `0x00` | stage drop count low byte |
| `0x2a` | `OVERFLOW_COUNT` | RO | `0x00` | stage overflow count low byte |
| `0x2b` | `RAW_WORD0_B0` | RO | `0x00` | debug raw word byte 0 |
| `0x2c` | `RAW_WORD0_B1` | RO | `0x00` | debug raw word byte 1 |
| `0x2d` | `RAW_WORD0_B2` | RO | `0x00` | debug raw word byte 2 |
| `0x2e` | `RAW_WORD0_B3` | RO | `0x00` | debug raw word byte 3 |
| `0x2f` | `DESC_LEVEL` | RO | `0x00` | descriptor FIFO level |
| `0x30` | `DESC_OVF_COUNT` | RO | `0x00` | descriptor FIFO overflow count low byte |
| `0x31` | `STAGE_RD_ADDR_L` | RW | `0x00` | debug raw read address low byte |
| `0x32` | `STAGE_RD_ADDR_H` | RW | `0x00` | debug raw read address high byte |
| `0x33` | `GROUP_SEL` | RW | `0x00` | S6+ selected 4ch group; S9+ bit1 also selects encoder frame FIFO readback |
| `0x34` | `FRAME_CTRL` | WO/RO | `0x00` | write bit0 pop, bit1 clear; read zero |
| `0x35` | `FRAME_STATUS` | RO | impl | frame FIFO/status summary |
| `0x36` | `FRAME_LEVEL_L` | RO | `0x00` | frame FIFO level low byte |
| `0x37` | `FRAME_LEVEL_H` | RO | `0x00` | frame FIFO level high nibble in bits `[3:0]` |
| `0x38` | `FRAME_WORD_B0` | RO | `0x00` | last popped frame word byte 0 |
| `0x39` | `FRAME_WORD_B1` | RO | `0x00` | last popped frame word byte 1 |
| `0x3a` | `FRAME_WORD_B2` | RO | `0x00` | last popped frame word byte 2 |
| `0x3b` | `FRAME_WORD_B3` | RO | `0x00` | last popped frame word byte 3 |
| `0x3c` | `FRAME_WR_CNT_L` | RO | `0x00` | frame FIFO write count low byte |
| `0x3d` | `FRAME_WR_CNT_H` | RO | `0x00` | frame FIFO write count high byte |
| `0x3e` | `FRAME_REL_CNT_L` | RO | `0x00` | raw slot release count low byte |
| `0x3f` | `FRAME_REL_CNT_H` | RO | `0x00` | raw slot release count high byte |

S1 register-smoke bitstream 固定为 `VERSION=0xa8`、`BUILD_ID=0x31`。S2 PLL SDIV4 bitstream 固定为 `VERSION=0xa8`、`BUILD_ID=0x32`。S3 OSR8-only lane4 bitstream 固定为 `VERSION=0xa8`、`BUILD_ID=0x33`。S4 4ch raw ring bitstream 固定为 `VERSION=0xa8`、`BUILD_ID=0x34`。S5 4ch Stage-A top bitstream 固定为 `VERSION=0xa8`、`BUILD_ID=0x35`。S6 16ch capture group top bitstream 固定为 `VERSION=0xa8`、`BUILD_ID=0x36`。S7/S8 单 frame FIFO 验证 bitstream 使用 `BUILD_ID=0x37`。S9 dual encoder frame bitstream 固定为 `VERSION=0xa8`、`BUILD_ID=0x38`。S10 resource-lean single encoder frame bitstream 固定为 `VERSION=0xa8`、`BUILD_ID=0x3a`。后续阶段可以更新 `BUILD_ID`，但必须保持 `VERSION` 和寄存器语义可读回。

`COUNT0_L/H` 与 `LAST_BYTE0` 是阶段可复用观测寄存器。S1 register-smoke 使用 `COUNT0` 记录 accepted start 次数，`LAST_BYTE0` 保持 smoke 默认值。S3 lane4 将 `COUNT0` 映射为 lane0 输出 byte event 计数，将 `LAST_BYTE0` 映射为 lane0 最近输出 byte；在 bypass 下 event rate 等于 PCLK，在 OSR8 下 event rate 等于 PCLK/8。S4/S5 raw ring 将 `COUNT0` 映射为 raw ring write count，将 `LAST_BYTE0` 映射为最近 raw word 的 byte0，`RAW_WORD0_B0..B3` 映射为 `STAGE_RD_ADDR` 指定地址的 32-bit raw word。S6 起，`GROUP_SEL` 选择 4 个 4ch group 中的一个，`COUNT0/PTR/BLOCK/STATUS/DROP/OVF/RAW_WORD/DESC` 共用窗口读回 selected group。

`RAW_WORD0_B0..B3` 只在 selected group 的 `COUNT0>0` 且 `STAGE_STATUS.write_seen=1` 时表示有效 raw data。disabled group 不清空 BSRAM 内容，可能读到旧 raw word；软件必须以 `COUNT0` 和 `STAGE_STATUS` 判断有效性。

S9 frame 架构为 2 个 replay encoder 和 2 个 frame FIFO。encoder0 处理 group0/group1，encoder1 处理 group2/group3。每个 encoder 拥有一个 512x32 frame FIFO；`GROUP_SEL[1]` 选择 `FRAME_*` 寄存器窗口读 encoder0 FIFO 还是 encoder1 FIFO。`GROUP_SEL=0/1` 读 encoder0 FIFO，`GROUP_SEL=2/3` 读 encoder1 FIFO。

S10 resource-lean frame 架构改为 1 个 pipelined replay encoder 和 1 个 512x32 async frame FIFO，`BUILD_ID=0x3a`。`GROUP_SEL` 仍选择 raw/debug group，但 `FRAME_*` 寄存器固定读这个单 frame FIFO，不再用 `GROUP_SEL[1]` 选择不同 FIFO。S10 fast clock 由第二个 rPLL 产生 80 MHz，参数为 `IDIV=5/FBDIV=8/ODIV=8`，动态端口编码为 `IDSEL=59/FBDSEL=56/ODSEL=0x3c`，`FVCO=640MHz`。

`FRAME_CTRL/FRAME_STATUS/FRAME_LEVEL/FRAME_WORD/FRAME_WR_CNT/FRAME_REL_CNT` 读写当前 selected frame FIFO。S9 中 selected FIFO 由 `GROUP_SEL[1]` 决定；S10 中只有单个 frame FIFO。`FRAME_CTRL[0]` 写 1 弹出 selected FIFO 的一个 32-bit frame word，`FRAME_CTRL[1]` 写 1 清 frame FIFO、last word、write count、release count 和 frame error sticky 状态。`FRAME_WORD_B0..B3` 是最近一次 pop 后锁存的 little-endian 32-bit word；只有 `FRAME_STATUS.frame_read_valid=1` 时表示本次 pop 有效。

S4/S5 `STAGE_STATUS` bit 定义：

| bit | name | description |
| ---: | --- | --- |
| 0 | `write_seen` | raw ring 至少完成一次 full 4ch group write |
| 1 | `block_seen` | raw ring 至少完成一次 block commit |
| 2 | `overflow_seen` | raw ring write pointer 至少 wrap 一次 |
| 3 | `drop_seen` | 出现过 partial valid group，被计为 drop |
| 4 | `desc_overflow_seen` | descriptor FIFO level 满后继续 push |
| 5 | `ring_enable_now` | ring 当前 enable |
| 6 | `partial_group_now` | 当前周期看到 partial valid group |
| 7 | `full_group_now` | 当前周期看到 full 4ch valid group |

### 5.2 `CAPTURE_CTRL0`

| bits | field | access | reset | description |
| --- | --- | --- | ---: | --- |
| `[0]` | `capture_enable` | RW guarded | `0` | write 1 to request start, write 0 to stop |
| `[2:1]` | `osr_mode` | RW guarded | `0` | `0=bypass`, `3=majority8`; `1` and `2` are reserved invalid |
| `[7:3]` | reserved | RW guarded | `0` | must be zero |

`CAPTURE_CTRL0` 读回值为 `{5'b0, osr_mode_shadow, capture_active}`。写 bit0=1 表示 start request，写 bit0=0 表示 stop request。stop 后 `capture_active` 清 0，但 `osr_mode_shadow` 保留最近一次已写入的 mode，便于调试确认 rejected mode 或 active mode。

Reserved invalid mode values must not start capture. On invalid start, `capture_active` remains 0, `osr_mode_shadow` still records the written reserved value, and `INVALID_CFG` records the reason.

### 5.3 `INVALID_CFG`

`INVALID_CFG` is W1C. It records start rejection reasons and guarded-write violations:

| bit | name | description |
| ---: | --- | --- |
| 0 | `zero_channel_enable` | start requested while `channel_enable == 0` |
| 1 | `invalid_osr_mode` | start requested with mode `1` or `2` |
| 2 | `invalid_pll_shadow` | PLL shadow is not legal, PLL is not locked, or PLL is busy |
| 3 | `fclk_div_path_nonzero` | `PLL_CTRL.fclk_div_path != 0` |
| 4 | `ctrl_reserved_nonzero` | `CAPTURE_CTRL0[7:3]` was nonzero on start request |
| 5 | `guarded_write_blocked` | guarded config write attempted while capture was active |
| 7:6 | reserved | read zero |

### 5.4 `STATUS0`

| bit | name | description |
| ---: | --- | --- |
| 0 | `pll_lock` | sample PLL usable lock status; S2 maps this to lock-stable `pll_ready` |
| 1 | `capture_active` | active capture state |
| 2 | `pll_busy` | PLL reconfiguration in progress |
| 3 | `invalid_start_cfg` | last start request rejected |
| 4 | `overflow` | S1-S9 reports raw ring/descriptor/frame overflow summary; S10 reports frame FIFO full or frame FIFO overflow only |
| 7:5 | reserved | read zero |

产品要求：任一 frame FIFO full 或 overflow 不是单纯状态位，必须在 FPGA 硬件内强制停止采样。frame top 将 frame FIFO full/overflow 接入 capture register bank 的 `force_stop`，使 `capture_active` 自动清 0，并通过 `STATUS0.overflow` 报告。S10 同时同步写域 `wr_full/wr_overflow_seen` 和读域 full/overflow，避免 sys 域漏掉 fast 域满信号。S10 为避免调试 ring wrap 污染产品 stop 条件，`STATUS0[4]` 只报告 frame FIFO stop request；raw ring pointer wrap 仍保留在 selected-group `STAGE_STATUS[2]` 中。软件在重新 start 前必须写 `FRAME_CTRL[1]=1` 清 frame FIFO 和 sticky 状态。`force_stop` 只强制 `capture_active=0`，不得阻断 `GROUP_SEL`、`FRAME_CTRL.clear`、通道配置和错误清除等非启动写操作。

### 5.5 `PLL_CTRL`, `PLL_PROFILE_TAG`, `PLL_SDIV`

`PLL_CTRL[0]` 是 write-only relock pulse。写 1 时触发 sample PLL reset/relock；读回始终为 0。`PLL_CTRL[1]` 是 `fclk_div_path`，当前产品路线必须保持 0，start 前若为 1 必须拒绝并置位 `INVALID_CFG[3]`。`PLL_CTRL[7:2]` 当前保留，软件必须写 0。

`PLL_PROFILE_TAG` 仅用于软件 profile 标识和 debug pin 读回，不参与 FPGA 内部采样率查表。RTL 不根据该字段决定 PLL 参数，软件仍必须显式写入 `PLL_IDSEL/FBDSEL/ODSEL`。

`PLL_SDIV` 是只读 bitstream 静态值，当前固定为 `0x04`。它用于让 USB-SPI smoke 和上位机确认当前镜像确实是 `CLKOUTD(SDIV=4)` 路线。

### 5.6 `FRAME_STATUS`

S9 `FRAME_STATUS` bit 定义。所有字段均对应 `GROUP_SEL[1]` 选择的 frame FIFO，除 `STATUS0.overflow` 之外。S10 只有一个 frame FIFO，因此 `FRAME_STATUS` 固定对应这个 FIFO，`GROUP_SEL` 不参与 frame FIFO readback 选择：

| bit | name | description |
| ---: | --- | --- |
| 0 | `fifo_empty` | frame FIFO is empty |
| 1 | `fifo_full` | frame FIFO is full |
| 2 | `fifo_overflow_seen` | write attempted while frame FIFO full |
| 3 | `fifo_underflow_seen` | pop attempted while frame FIFO empty |
| 4 | `frame_write_seen` | at least one frame word has been written |
| 5 | `frame_release_seen` | at least one raw slot release has completed |
| 6 | `desc_pop_seen` | at least one descriptor has been popped by the encoder |
| 7 | `frame_read_valid` | last `FRAME_CTRL[0]` pop returned a valid word |

Minimal S7/S8 frame word format:

| word | format |
| ---: | --- |
| 0 | `{8'hf7, 4'h0, group[1:0], osr_mode[1:0], 4'h0, ch_mask[3:0], block_count[7:0]}` |
| 1 RAW | `{8'he1, 6'b0, group[1:0], block_count[15:0]}` |
| 2 RAW | selected group last raw word summary |
| 1 MIX | `{8'he2, 4'h0, rle_mask[3:0], block_count[15:0]}` |
| 2 MIX | `{slot_ch1[15:0], slot_ch0[15:0]}` |
| 3 MIX | `{slot_ch3[15:0], slot_ch2[15:0]}` |

S8/S9 `slot` is a u16 `{value[7:0], len_minus1[7:0]}`. When the corresponding `rle_mask` bit is 1, the slot is interpreted as an RLE token. When the bit is 0, the same slot carries a RAW summary byte with `len_minus1=0`. This is the minimum SPI-verifiable RAW/RLE mix format. The final product RLE path must replace the current summary-byte source with real raw-ring block scan and multi-run RLE descriptors.

## 6. Majority8 规则

majority8 processor 对每个 channel 独立运行：

```text
ones >= 5 -> filtered bit = 1
ones <= 3 -> filtered bit = 0
ones == 4 -> filtered bit holds previous value
```

bypass 不进入 majority8 累计，直接把 IDES8 byte 送入后级。

## 7. 自包含模块清单

后续文件必须放在本目录：

- `rtl/pb_spi_reg_bridge_20260711.v`
- `rtl/pb_capture_reg_bank_20260711.v`
- `rtl/pb_capture_reg_bank_16ch_20260711.v`
- `rtl/pb_rpll_sdiv4_dyn_20260711.v`
- `rtl/pb_sample_clock_ctrl_20260711.v`
- `rtl/pb_osr8_filter_20260711.v`
- `rtl/pb_osr8_lane4_20260711.v`
- `rtl/pb_raw_ring_4ch_20260711.v`
- `rtl/pb_block_descriptor_fifo_20260711.v`
- `rtl/pb_stage_a_raw_ring_lq144_top_20260711.v`
- `rtl/pb_stage_a_4ch_top_20260711.v`
- `rtl/pb_stage_a_4ch_group_20260711.v`
- `rtl/pb_stage_a_16ch_capture_top_20260711.v`
- `rtl/pb_replay_encoder_20260711.v`
- `rtl/pb_replay_encoder_pipe_20260711.v`
- `rtl/pb_frame_fifo_20260711.v`
- `rtl/pb_frame_async_fifo_20260711.v`
- `rtl/pb_frame_reg_overlay_20260711.v`
- `rtl/pb_stage_a_frame_top_20260711.v`
- `rtl/pb_stage_a_frame_lean_top_20260711.v`
- `rtl/pb_fast_clock_80_20260711.v`

约束和工程文件也必须放在本目录，不得通过相对路径引用其它目录。

## 8. 板级验证约束

本机外置 LA 为 DSLogic，当前固定接线：

| DSLogic channel | FPGA pin | current S7 signal |
| ---: | ---: | --- |
| CH0 | 23 | FCLK, gated by PLL ready |
| CH1 | 24 | PCLK, gated by PLL ready |
| CH2 | 25 | descriptor pop toggle |
| CH3 | 26 | frame FIFO write toggle |
| CH4 | 27 | raw slot release toggle |
| CH5 | 28 | capture active in PCLK domain |
| CH6 | 29 | frame FIFO overflow/full seen |
| CH7 | 30 | frame FIFO underflow seen |

对 SPI 时序抓波必须设置 CS 下降沿触发。对时钟功能验证，必须在阶段报告中记录 debug pin 映射和 DSLogic 频率测量。

## 9. 分阶段执行计划

准备项 P0：目录和文档

- 建立自包含目录。
- 写入本设计文档和模块验证计划。
- 执行文本检查，确认不残留已移除模式名称。

功能阶段 S1：SPI register bank

- 仿真：scratch、version、guarded write、reserved invalid mode reject。
- PR：最小 USB-SPI register bitstream。
- 上板：USB-SPI 读 version、写读 scratch、验证合法 mode start 和 reserved invalid mode reject。

功能阶段 S2：PLL SDIV=4 direct

- 状态：已通过。
- 仿真：PLL control FSM 和 register shadow。
- PR：sample PLL + debug clock bitstream。
- 上板：USB-SPI 写 `800M/400M/100M/5M` 代表 profile 并读 lock/ready，DSLogic CH0 验证 5 MHz 与 100 MHz PCLK。
- 记录：`board_validation/2026-07-11_stage_a_pll_sdiv4_validation.md`。

功能阶段 S3：OSR8-only lane4

- 状态：已通过。
- 仿真：bypass、majority8、tie case hold。
- PR：lane4 test-pattern bitstream。
- 上板：USB-SPI 读 last-byte/valid_count，DSLogic 验证 valid 速率。
- 记录：`board_validation/2026-07-11_stage_a_lane4_validation.md`。

功能阶段 S4：4ch raw ring

- 状态：已通过。
- 仿真：raw write pointer、block descriptor、overflow。
- PR：4ch ring bitstream。
- 上板：USB-SPI 读 pointer/count/raw sample，DSLogic 抓 write enable 与 block commit。
- 记录：`board_validation/2026-07-11_stage_a_raw_ring_validation.md`。

功能阶段 S5：4ch Stage-A top

- 状态：已通过。
- 仿真：SPI + PLL + lane4 + raw ring 集成。
- PR：4ch full bitstream。
- 上板：USB-SPI 完成 capture start/stop/status/raw readback，DSLogic 验证 PCLK/valid/block commit。
- 记录：`board_validation/2026-07-11_stage_a_4ch_validation.md`。

功能阶段 S6：16ch capture top

- 状态：已通过。
- 仿真：4 个 group、channel mask、descriptor 顺序。
- PR：16ch capture bitstream。
- 上板：USB-SPI 验证不同 channel mask 的 per-group counter，DSLogic 抓全局 PCLK 与 selected group commit。
- 记录：`board_validation/2026-07-11_stage_a_16ch_capture_validation.md`。

功能阶段 S7：Replay encoder and frame FIFO

- 状态：已通过。
- 仿真：descriptor replay、3-word RAW summary frame、slot release、FIFO clear、overflow-stop。
- PR：capture-to-frame bitstream，setup/hold violated endpoints 均为 0。
- 上板：USB-SPI 读 frame header/payload 摘要/slot release count，DSLogic 抓 encoder pop、frame write、release pulse。
- overflow-stop：frame FIFO full/overflow 后 FPGA 硬件强制停止采样，USB-SPI 和 DSLogic 均已验证。
- 记录：`board_validation/2026-07-11_stage_a_frame_validation.md`。

功能阶段 S8：Frame FIFO RAW/RLE mix SPI readback

- 状态：已通过。
- 仿真：通过 SPI pop FIFO 解码 `0xf7/e1/raw` 与 `0xf7/e2/mix01/mix23`。
- PR：setup/hold violated endpoints 均为 0，Logic 2472/4608，Register 2796/3756，BSRAM 8/10。
- 上板：USB-SPI 读取 FIFO 内容并校验 RAW word 与 RLE token，`mix_meta=0xe20e0001`，`mix_word01=0x003f5500`，`mix_word23=0x003fff3f`。
- 记录：`board_validation/2026-07-11_stage_a_frame_mix_spi_validation.md`。

注意：S7 不是第一次上板。S1 到 S7 每个功能阶段都必须有板级证据。

## 10. 执行约束

- 每个功能阶段完成后更新 `reports/` 或 `board_validation/`。
- 任意寄存器变更必须同步更新本文件第 5 章。
- 任意 debug pin 变更必须同步更新阶段报告。
- 任意 clock-resource 变更必须重新 PR 并重新做 DSLogic 时钟验证。
- 提交前必须检查本目录不引用外部 RTL、约束、脚本。
