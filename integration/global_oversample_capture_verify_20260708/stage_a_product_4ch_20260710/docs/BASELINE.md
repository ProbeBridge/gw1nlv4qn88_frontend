# Stage A Product 4ch Baseline

时间：2026-07-10

本目录用于按当前产品路线验证 4 通道 Stage A，不作为旧实验路线的延续。后续验证不得偏离这里列出的边界，除非有新的设计文档明确更新。

## 当前目标

- 使用外置 50MHz 晶振。
- `PLL_SYS_FIXED` 独立产生 `sys_clk=100MHz`。
- `PLL_SAMPLE` 使用 SDIV=4 direct 路线：
  - `CLKOUT` 直接作为 IDES8 `FCLK`。
  - `CLKOUTD(SDIV=4)` 直接作为 capture `PCLK`。
  - 不插入额外 `CLKDIV/DCS/DHCEN`。
- 只验证 ch0..ch3：
  - IDES8 -> OSR1/2/4/8 -> byte pack -> raw block ring -> descriptor/status/release。
- raw ring 维持当前结构：
  - 每 4ch group 1 个 512 x 32 logical BSRAM。
  - 每通道 4 个 slot。
  - 每 slot 128B，即 32 个 u32。
  - 地址为 `{local_ch[1:0], slot[1:0], u32_idx[4:0]}`。
- descriptor 使用现有 `run_count` 统计：
  - 整个 128B block 决策 RAW 或 RLE。
  - block 内 run_count 仍按 byte 变化次数统计，供后级 encoder 生成多个 RLE run。

## 本阶段不做

- 不接 encoder。
- 不写 frame FIFO。
- 不接 CSI/MIPI TX。
- 不做 QSPI。
- 不加入内部 ILA。
- 不恢复 K10/K100/K200 低频 predivider 路线。
- 不把采样率表硬编码进 FPGA。

## 产品寄存器边界

使用 `docs/2026-07-07_global_oversample_capture_pipeline_detailed_design_cn.md` 第 5.1 到 5.14 节的产品寄存器表：

- `0x00` `CAPTURE_CTRL0`
- `0x01` `CH_EN0`
- `0x02` `CH_EN1`
- `0x03` `PLL_CTRL0 IDSEL[5:0]`
- `0x04` `PLL_CTRL1 FBDSEL[5:0]`
- `0x05` `PLL_CTRL2 ODSEL[5:0]`
- `0x06` `PLL_CTRL3 fclk_div_path[1:0]`，当前必须为 0
- `0x07` `PLL_CTRL4 pll_reset_req`
- `0x10` `CAPTURE_STATUS0`
- `0x11` `CAPTURE_STATUS1`
- `0x12/0x13` `SLOT_BUSY`

本 4ch probe 会拒绝 `CH_EN[15:4] != 0` 的启动配置，避免误判为完整 16ch 已经接入。

## 验证文件

- RTL：
  - `rtl/hb_stage_a_product_4ch_20260710.v`
  - `rtl/gowin_rpll_50m_to_100m_20260710.v`
- 仿真：
  - `sim/tb_hb_stage_a_product_4ch_20260710.v`
  - `scripts/run_stage_a_product_4ch_sim.ps1`
- Gowin PR：
  - `fpga_stage_a_product_4ch_lq144.gprj`
  - `constraints/stage_a_product_4ch_lq144.cst`
  - `constraints/stage_a_product_4ch_lq144.sdc`
  - `scripts/run_gowin_stage_a_product_4ch_lq144.ps1`

## 外部调试 pin

- pin23：`PCLK`
- pin24：`FCLK`
- pin25：sample PLL lock
- pin26：clock ready
- pin27：capture active
- pin28：任意 sticky error
- pin29：raw ring u32 write enable
- pin30：descriptor write enable
- pin38..45：SPI/control helper

输入 ch0..ch3 使用现有板级 P/N pair 占位：

- ch0：P pin58，N pin59
- ch1：P pin62，N pin63
- ch2：P pin64，N pin65
- ch3：P pin66，N pin67

当前前端使用 `TLVDS_IBUF -> IDES8`，P/N pair 在 CST 中按已验证 probe 的方式约束为 `LVDS25`。这比旧 `LVCMOS18` 输入占位更符合“Bank0 1.8V、其它 bank 3.3V/TLVDS 兼容”的产品假设；后续仍需要上板用真实输入信号确认 TLVDS 门限和相位裕量。
