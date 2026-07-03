# hb_128bit_sdpb_read 使用说明

## 目标

`hb_128bit_sdpb_read` 把 4 个 Gowin `SDPX9B` 拼成一个逻辑上的
`512 x 128bit` semi-dual-port RAM：

- Port A 写入：`wr_clk` 域，128bit/拍。
- Port B 读取：`rd_clk` 域，固定 128 拍 burst，128bit/拍输出。
- 当前产品用法：两个 128-row block 做 ping-pong buffer。
- 目标频率：写侧 125MHz，读侧 250MHz。

这个模块只负责 BSRAM 拼接和连续读 burst，不负责 overflow、block
ownership、跨时钟握手或 encoder backpressure。

## 推荐实例化

250MHz 读侧应使用 `READ_MODE=1'b1`：

```verilog
hb_128bit_sdpb_read #(
    .READ_MODE(1'b1)
) u_sdpb_read (
    .wr_clk      (wr_clk),
    .wr_en       (wr_en),
    .wr_addr     (wr_addr),
    .wr_data     (wr_data),

    .rd_clk      (rd_clk),
    .reset       (reset),
    .rd_start    (rd_start),
    .rd_block_id (rd_block_id),

    .rd_busy     (rd_busy),
    .out_valid   (out_valid),
    .out_first   (out_first),
    .out_last    (out_last),
    .out_index   (out_index),
    .out_data    (out_data),
    .out_done    (out_done)
);
```

`READ_MODE=0` 可用于低频或延迟实验，但不建议作为 250MHz encoder 读路径。
当前 standalone PnR 中，250MHz 读侧通过的是 `READ_MODE=1`。

## 端口说明

| 端口 | 方向 | 时钟域 | 说明 |
| --- | --- | --- | --- |
| `wr_clk` | input | write | SDPB Port A 写时钟 |
| `wr_en` | input | write | 写使能，高有效 |
| `wr_addr[8:0]` | input | write | 写地址，0..511 |
| `wr_data[127:0]` | input | write | 写入的 128bit 数据 |
| `rd_clk` | input | read | SDPB Port B 读时钟 |
| `reset` | input | both | 模块复位；调用方应保证复位释放干净 |
| `rd_start` | input | read | 读 burst 启动脉冲，1 个 `rd_clk` 周期 |
| `rd_block_id` | input | read | 选择 block 0 或 block 1 |
| `rd_busy` | output | read | 读地址发射阶段忙 |
| `out_valid` | output | read | `out_data/out_index/out_first/out_last` 有效 |
| `out_first` | output | read | 当前 burst 第 0 拍 |
| `out_last` | output | read | 当前 burst 第 127 拍 |
| `out_index[6:0]` | output | read | 当前 burst 输出序号，0..127 |
| `out_data[127:0]` | output | read | 读出的 128bit 数据 |
| `out_done` | output | read | 当前 burst 最后一拍输出完成，1 拍脉冲 |

## 地址映射

物理 RAM 有 512 个 128bit row。当前只使用前两个 128-row block：

```text
block 0: wr_addr/rd_addr = 0   .. 127
block 1: wr_addr/rd_addr = 128 .. 255
unused : wr_addr/rd_addr = 256 .. 511
```

写侧按以下格式写入 ping-pong block：

```verilog
wr_addr = {1'b0, wr_block_id, wr_index[6:0]};
```

读侧不暴露 `rd_addr`。`rd_start` 后，模块内部自动读取：

```text
{1'b0, rd_block_id, 7'd0}
{1'b0, rd_block_id, 7'd1}
...
{1'b0, rd_block_id, 7'd127}
```

## 读出时序约定

`rd_start` 必须是 `rd_clk` 域内的单拍脉冲。模块收到启动后，会发起一个固定
128 拍读 burst。经过 RAM/read-output latency 后：

- `out_valid` 连续拉高 128 个 `rd_clk` 周期。
- 每个 `out_valid` 周期输出一个 128bit word。
- `out_index` 与 `out_data` 对齐，从 0 递增到 127。
- `out_first` 只在 `out_index==0` 时为 1。
- `out_last` 和 `out_done` 只在 `out_index==127` 时为 1。

encoder 对接时应以 `out_valid` 作为唯一数据接收使能。模块没有 `out_ready`
或暂停能力，`out_valid` 拉高期间 encoder 必须每拍接收一个 128bit word。

## `rd_busy` 和 `out_done`

`rd_busy` 表示读地址 burst 正在发射，不等价于输出数据管线完全排空。
在 `READ_MODE=1` 下，`rd_busy` 可能早于最后一个 `out_valid` 数据拍下降。

因此：

- 判断数据 burst 完整结束，应使用 `out_done`。
- 普通 one-burst-at-a-time 调度，应在看到 `out_done` 后再发下一次 `rd_start`。
- 不要在当前 burst 未结束时再次拉高 `rd_start`。为了 250MHz 时序，RTL 没有
  在热路径里加入 `rd_start && !rd_busy` 保护。

## 读写同时进行

Gowin SDPB 支持 Port A/Port B 独立时钟，因此写侧和读侧可以同时工作。
但同一时刻不能读写同一个物理地址。调用方必须用 ping-pong ownership 保证：

- encoder 正在读 block 0 时，writer 只能写 block 1。
- encoder 正在读 block 1 时，writer 只能写 block 0。
- block 切换、full/empty、跨时钟同步不在本模块内部实现。

## 复位注意事项

`reset` 同时进入读侧控制逻辑和 SDPX9B primitive reset。系统集成时建议：

- 复位保持足够长，覆盖 `wr_clk` 和 `rd_clk`。
- 复位释放要在系统层处理好跨时钟同步。
- 复位后第一次 `rd_start` 前，应先确保目标 block 已经写满 128 row。

## 已验证结果

行为仿真命令：

```powershell
powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_128bit_sdpb_read_sim.ps1
```

覆盖内容：

- `READ_MODE=0` 和 `READ_MODE=1` 双模式。
- block0/block1 写入和读出。
- 读一个 block 的同时写另一个 block。
- 128 拍连续 `out_valid`、`out_index`、`out_first`、`out_last`、`out_done`
  和 `out_data` 校验。

PnR 验证命令：

```powershell
powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_128bit_sdpb_read_pr_lv9.ps1
```

Standalone GW1N-LV9LQ144C6/I5 PnR 结果：

```text
wr_clk constraint: 125.000MHz
wr_clk actual Fmax: 189.657MHz

rd_clk constraint: 250.000MHz
rd_clk actual Fmax: 275.811MHz

setup violated endpoints: 0
hold violated endpoints:  0

BSRAM: 4/26
  SDPX9B: 4
```

## 后续对接事项

后续 `hb_cm128_tile8_to_128bit_sdpb` 写入模块需要提供：

- block 写指针和 `wr_addr` 生成。
- block 写满标记。
- writer/encoder 之间的 ping-pong block ownership。
- 跨 `wr_clk`/`rd_clk` 的 block 可读、block 可写同步。

本读模块保持简单，不承担这些调度职责。
