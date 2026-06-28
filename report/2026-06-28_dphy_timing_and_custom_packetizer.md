# D-PHY timing parameters and custom packetizer rationale

Date: 2026-06-28

## Question

Can changing exported D-PHY timing parameters other than `I_BYTE_CLK` make the design run faster? What is the main difference between the proposed custom packetizer and the Gowin IP, and why is the custom approach likely to reach 100 MHz?

## D-PHY timing parameters

The Gowin DSI/CSI-2 TX user guide defines:

- `I_BYTE_CLK` as the operating clock.
- `I_BYTE_CLK Frequency` as the reference clock for calculating later time parameters.
- `TLPX`, `THS-PREPARE`, `THS-ZERO`, `THS-TAIL`, and `THS-EXIT` as D-PHY TX time parameters converted to cycles based on `I_BYTE_CLK`.

The current exported values are:

```text
Byte_Clk_Freq=100
TLPX=6
THS_PREPARE=6
THS_ZERO=10
THS_TAIL=7
THS_EXIT=10
```

At 100 MHz byte clock, these correspond roughly to:

```text
TLPX        60 ns
THS_PREP   60 ns
THS_ZERO  100 ns
THS_TAIL   70 ns
THS_EXIT  100 ns
```

These values affect LP/HS transition timing and burst/blanking overhead. They do not change the serial payload bit rate. In 8:1 mode:

```text
lane_rate = I_BYTE_CLK * 8
payload_input_width = lanes * 8 bits per byte clock
```

So for the current 2-lane 8:1 export:

- 50 MHz byte clock: 400 Mbps/lane, 100 MB/s payload input.
- 66.667 MHz byte clock: 533.333 Mbps/lane, 133.333 MB/s payload input.
- 100 MHz byte clock: 800 Mbps/lane, 200 MB/s payload input.

## Can timing parameters make 100 MHz close?

Very unlikely.

Changing `TLPX/THS-*` may improve effective payload bandwidth only when packets are small, because shorter transition gaps reduce per-packet overhead. For large LA frames, this overhead is already small.

It does not solve the current 100 MHz timing failure because the failing path is not an LP/HS transition counter. The critical paths are inside encrypted `MIPI_DSI_CSI2_TX_Top`, from internal BSRAM/FIFO read outputs into packetizer counter/offset control registers. Representative closed-point worst path:

```text
u_csi2_tx/.../u_data_buf/u_sdpram/.../DO[7]
  -> u_csi2_tx/.../u_data_buf/rCnt_7_s1/D
```

The 66.667 MHz closed report shows the same class of path as the worst setup path, and the 100 MHz stress run fails on the same class of internal paths. This means the limiting issue is a byte-clock fabric path in the generic packetizer, not the D-PHY entry/exit timing values.

Setting the D-PHY timing values too aggressively is risky:

- It can violate MIPI D-PHY timing requirements.
- It can reduce ESP32-P4 RX margin for HS entry, sync, and stop-state transitions.
- It can create intermittent board-level failures even if FPGA static timing still reports cleanly.

Therefore, D-PHY timing should be tuned for protocol compliance and receiver margin, not used as the primary timing-closure lever for 100 MHz.

## Gowin packetizer vs custom LA packetizer

The Gowin `MIPI_DSI_CSI2_TX_Top` is a generic DSI/CSI-2 transmitter front end. It supports multiple use cases:

- DSI and CSI-2 modes.
- DSI video modes and EoTP-related behavior.
- 1/2/3/4 lane configurations.
- 8:1 and 16:1 gearing.
- variable data type, virtual channel, word count, FS/FE and long packets.
- optional CRC generation.
- generic internal data/cmd buffering.

The implementation is encrypted, so internal pipeline placement cannot be changed. Current timing reports show it uses internal BSRAM/FIFO and has a long same-cycle path from BSRAM output through packetizer control logic into counter/offset registers.

The proposed custom packetizer is narrower:

- CSI-2 only.
- 2 lanes only for ESP32-P4.
- fixed virtual channel and a narrow set of LA data types.
- continuous clock baseline.
- LA frame stream as the only payload source.
- no DSI video mode, no DSI EoTP path, no generic video formatter.
- one explicit packet schedule: optional FS, one or more long packets, optional FE.
- overflow/truncation carried in the LA frame header.

Most importantly, it can be designed as a fully pipelined streaming formatter:

1. Read LA frame FIFO one cycle before use.
2. Register payload words immediately after FIFO/BSRAM output.
3. Generate CSI-2 header and ECC in a small registered stage.
4. Compute CRC16 in a pipeline while payload bytes stream.
5. Append CRC footer after payload.
6. Register lane splitter outputs before feeding `MIPI_TX_Advance_Top2`.
7. Keep scheduler counters separate from BSRAM read data decisions.

This deliberately avoids the current failing structure: BSRAM output feeding counter/offset feedback in the same cycle.

## Why this has a good chance at 100 MHz

The current failure does not show that GW1N-LV4 fabric cannot run at 100 MHz. It shows that this specific encrypted generic packetizer has a long internal path.

Reasons the custom path is promising:

- The D-PHY TX Advance serializer side is not the reported failing domain; `clk_bit` and `clk_bit_90` have no fabric timing paths in the report.
- The failing path is identifiable and avoidable: BSRAM read output to packetizer control feedback.
- The custom packetizer can use source-visible HDL, so every BSRAM output, CRC stage, header stage, and lane splitter stage can be registered.
- The feature set is much smaller than the vendor packetizer.
- Timing can be iterated directly with RTL changes, floorplanning, and pipeline splits.

This is not a guarantee. It still needs simulation and PnR. But it is a sound engineering route because it removes the observed root cause rather than trying to persuade the encrypted IP to retime a path we cannot edit.

## Recommended next step

Do not spend much time sweeping `TLPX/THS-*` to chase 100 MHz timing closure. Keep those parameters within D-PHY/ESP32-P4 receiver margin.

The next useful experiments are:

1. If GUI allows it, generate both IPs in 16:1 mode and test lower fabric clock for the same lane rate.
2. Try CRC-disabled packetizer once as a cheap data point.
3. Start a minimal custom CSI-2 packetizer proof:
   - fixed VC/DT,
   - fixed 2-lane stream,
   - one long packet,
   - header ECC,
   - CRC16 pipeline,
   - direct feed into `MIPI_TX_Advance_Top2`.

The first success criterion should be 100 MHz PnR on the custom packetizer plus D-PHY wrapper before integrating the LA RLE/frame FIFO.
