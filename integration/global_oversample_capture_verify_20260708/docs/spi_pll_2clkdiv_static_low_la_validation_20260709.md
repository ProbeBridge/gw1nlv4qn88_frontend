# SPI PLL 2-CLKDIV 静态低频上板验证

日期：2026-07-09

## 结论

`K=200` 级联分频方案已被本验证取代为低频反例：它可以产生 125KS/s，但会占用 `CLKDIV 6/6`，不适合作为 GW1N-LV4 产品路线。

本次新增独立 probe，使用显式 PLL reset、2ms lock 稳定判定和 Gowin 文档要求的 `rPLL/PLLO -> DHCEN -> CLKDIV` 连接方式。两个静态低频 profile 均完成 PR、SRAM 烧录、SPI 读回和 LA5016 外部抓波验证：

```text
osc_50m
  -> static rPLL
  -> CLKOUTD(SDIV=2)
  -> DHCEN
  -> one fixed FCLK predivider CLKDIV
  -> capture FCLK
  -> CLKDIV/4
  -> capture PCLK on FPGA pin23 / LA CH0
```

关键结论：

- `125KS/s` 可以用最多 2 个 `CLKDIV` 精确覆盖。
- `97.65625KS/s` 是当前已板测通过的更低边界点，使用官方 `FOUTMIN=3.125MHz` 的 `CLKOUT`。
- 两个 profile 均使用 `ODIV=128` 静态 rPLL 参数，不能直接等价为“单 bitstream 运行时动态 ODIV 切换已可用”。产品若要在一个 bitstream 内同时覆盖高速和这些低速 profile，还需要后续验证官方可运行时重配方式，或重新验证 `DYN_ODIV_SEL` 在加入显式 reset、2ms lock 判定和 DHCEN 后是否可用。

## 官方约束依据

本地文档依据：

- `download/text/DS100E_GW1N_series_FPGA_Products_Data_Sheet.txt`
  - GW1N-4 C6/I5：`FPFDMIN=3MHz`。
  - GW1N-4 C6/I5：`FVCOMIN=400MHz`。
  - GW1N-4 C6/I5：`FOUTMIN=3.125MHz`。
  - 低于 PLL 输出下限时需要 cascade divider。
- `download/text/UG286E_Gowin_Clock_User_Guide.txt`
  - rPLL `LOCK` 在锁定过程中可能有毛刺，必须连续监测至少 2ms。
  - rPLL/PLLO 继续驱动 `CLKDIV` 时应在中间连接 `DHCEN`。
  - `CLKOUTD` 的 `DYN_SDIV_SEL` 是静态 defparam，取值为 2 到 128 的偶数。
  - GW1N-4 的 `CLKDIV` 支持 `DIV_MODE=2/3.5/4/5`；本验证只使用 `/4` 和 `/5`。

## 验证 profile

| profile | rPLL static params | CLKOUT | CLKOUTD | FCLK prediv | FCLK | PCLK | LA measured PCLK | error |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `0x15` | `IDIV_SEL=9`, `FBDIV_SEL=0`, `ODIV_SEL=128`, `SDIV=2` | 5MHz | 2.5MHz | `/5` | 500KHz | 125KHz | 124969.346Hz | -245.23ppm |
| `0x97` | `IDIV_SEL=15`, `FBDIV_SEL=0`, `ODIV_SEL=128`, `SDIV=2` | 3.125MHz | 1.5625MHz | `/4` | 390.625KHz | 97.65625KHz | 97632.222Hz | -243.49ppm |

`0x97` profile 的 SPI 只读 shadow register 以整数 Hz 返回 `97656`，精确理论值为 `97656.25Hz`。

约 `-245ppm` 的共同误差与此前 LA5016 测量中的固定时基偏差一致，不是某个 profile 独有频偏。

## PR 资源

两个 bitstream 均 PR 通过，0 setup violated endpoints，0 hold violated endpoints。

| profile | Logic | Register | CLS | PRIMARY | CLKDIV | DHCEN | rPLL | sys Fmax |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `125KS/s` | 255/4608 | 172/3756 | 189/2304 | 6/8 | 2/6 | 1/12 | 1/2 | 74.011MHz |
| `97.65625KS/s` | 254/4608 | 172/3756 | 189/2304 | 6/8 | 2/6 | 1/12 | 1/2 | 71.760MHz |

关键报告文件：

```text
integration/global_oversample_capture_verify_20260708/impl/pnr/fpga_spi_pll_clock_la_2clkdiv_low_125k_lq144.rpt.txt
integration/global_oversample_capture_verify_20260708/impl/pnr/fpga_spi_pll_clock_la_2clkdiv_low_97k_lq144.rpt.txt
integration/global_oversample_capture_verify_20260708/impl/pnr/fpga_spi_pll_clock_la_2clkdiv_low_125k_lq144_tr_content.html
integration/global_oversample_capture_verify_20260708/impl/pnr/fpga_spi_pll_clock_la_2clkdiv_low_97k_lq144_tr_content.html
```

## 烧录与抓波证据

OpenOCD SRAM load 均成功：

```text
reports/openocd_spi_pll_clock_la/program_2clkdiv_low_125k_20260709_183415.log
reports/openocd_spi_pll_clock_la/program_2clkdiv_low_97k_20260709_183442.log
```

关键 OpenOCD 输出：

```text
JTAG ID      = 0x1100381b
transfer     = 145848 bytes, 1166784 bits
final status = 0x0001f020
```

LA5016 抓波：

```text
capture/spi_pll_clock_la_2clkdiv_low_125K_20260709_183430/
capture/spi_pll_clock_la_2clkdiv_low_97656Hz_20260709_183459/
```

每个目录包含：

```text
profile_*.sr
profile_*.dsl
results.csv
results.json
```

`.dsl` 由 `G:\agent_test_project\daplinkv2_hw\skill\sr_to_dsview_fast.py` 从 `.sr` 转换生成，未嵌入协议 decoder，仅用于打开波形确认时钟。

## 对产品路线的影响

本次结果确认：如果允许使用静态低频 rPLL profile，低频硬件下限不需要 K200 这类多级 `CLKDIV` 链，两个 `CLKDIV` 足够：

```text
one CLKDIV = optional FCLK predivider (/4 or /5)
one CLKDIV = mandatory PCLK /4
```

但这还不是完整产品闭环。产品目标是 stopped-capture 时按寄存器/软件配置切换采样率，而高速 profile 通常需要 `ODIV=2`，低速 profile 需要 `ODIV=128`。当前已经板测失败过的 `DYN_ODIV_SEL` 不能直接作为产品能力写入基线。后续必须补一个“带显式 reset + 2ms lock 判定 + DHCEN”的动态 ODIV probe：

```text
ODIV=2 high profile
ODIV=128 low profile
stopped-capture switch
LA verify both PCLK outputs
```

若该动态 ODIV probe 失败，产品文档必须把硬件低频支持限定为静态 profile 或重新定义最低硬件采样率。
