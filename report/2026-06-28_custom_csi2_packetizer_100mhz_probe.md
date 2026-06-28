# Custom CSI-2 Packetizer 100 MHz Probe

Time: 2026-06-28 12:40 HKT

## Scope

This task implemented and verified a minimal LA-specific CSI-2 packetizer path:

`test payload -> csi2_la_packetizer -> MIPI_TX_Advance_Top2`

The path intentionally does not instantiate Gowin `MIPI_DSI_CSI2_TX_Top`. This directly tests the proposed timing-closure route: remove the encrypted generic packetizer and feed the D-PHY TX wrapper with a simple deterministic CSI-2 byte stream.

## Implemented files

- `src/rtl/csi2_la_packetizer.v`
  - Emits CSI-2 frame-start short packet, one custom long packet, CRC16, and frame-end short packet.
  - Uses custom data type `0x30`, virtual channel `0`, and a fixed 64-byte payload for this first probe.
  - Outputs one 16-bit word per byte clock as lane0/lane1 bytes.
  - Computes header ECC and payload CRC in RTL.
- `src/rtl/csi2_la_dphy_probe_top.v`
  - Connects the packetizer output directly to GUI-exported `MIPI_TX_Advance_Top2`.
  - Generates a small deterministic payload internally for PnR and waveform proof.
- `sim/tb_csi2_la_packetizer.v`
  - Simulates one 64-byte CSI-2 frame at 100 MHz byte clock.
- `scripts/check_csi2_la_packet.py`
  - Independently checks the emitted byte stream, ECC, and CRC.
- `scripts/parallel16_words_to_parallel8_sr.py`
  - Converts lane byte CSV into two 8-bit parallel `.sr` captures and decoder JSON.
- `scripts/run_csi2_la_packetizer_sim.ps1`
  - Runs Icarus simulation, packet checker, VCD copy, SR export, and DSL export.
- `constraints/csi2_la_dphy_probe.sdc`
  - Constrains `byteclk` to 100 MHz and D-PHY bit clocks to 800 MHz for this probe.
- `fpga_csi2_la_dphy_probe.gprj`
  - Minimal Gowin project for the custom packetizer plus `MIPI_TX_Advance_Top2`.
- `scripts/run_gowin_csi2_la_dphy_probe.ps1`
  - Runs Gowin synthesis, PnR, timing report, and bitstream generation.

## CSI-2 frame format in this probe

At two lanes and 8 bits per lane per `byteclk`, one output cycle carries two CSI-2 bytes:

- Frame Start short packet: 4 bytes, 2 cycles.
- Long packet header: 4 bytes, 2 cycles.
- Payload: 64 bytes, 32 cycles.
- Payload CRC16: 2 bytes, 1 cycle.
- Frame End short packet: 4 bytes, 2 cycles.

Total: 78 CSI-2 bytes, 39 HS data cycles.

This is still a packetizer proof, not the final LA frame format. The next integration step is to replace the internal test payload with the real LA frame FIFO/RLE payload stream and map overflow/drop flags into the LA frame header.

## Simulation result

Command:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_csi2_la_packetizer_sim.ps1
```

Result:

- `PASS tb_csi2_la_packetizer`
- `PASS reports\sim\csi2_la_packetizer_words.csv: 78 CSI-2 bytes match expected packet`

Generated key waveform/capture files:

- `caputure/csi2_la_packetizer/tb_csi2_la_packetizer.vcd`
- `caputure/csi2_la_packetizer/csi2_la_packetizer_words.csv`
- `caputure/csi2_la_packetizer/csi2_la_packetizer_lane0.sr`
- `caputure/csi2_la_packetizer/csi2_la_packetizer_lane1.sr`
- `caputure/csi2_la_packetizer/csi2_la_packetizer_lane0.dsl`
- `caputure/csi2_la_packetizer/csi2_la_packetizer_lane1.dsl`
- `caputure/csi2_la_packetizer/csi2_la_packetizer_parallel8_decoder.json`

The `.dsl` files include embedded built-in parallel decoder configuration through the existing `sr_to_dsview_fast.py` flow. No custom protocol decoder was introduced.

## Gowin 100 MHz PnR result

Command:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_gowin_csi2_la_dphy_probe.ps1
```

Result:

- Synthesis, placement, routing, timing analysis, and bitstream generation completed.
- Device: `GW1N-LV4QN88C6/I5`
- `byteclk` constraint: 100.000 MHz, 10.000 ns.
- `byteclk` actual Fmax: 129.361 MHz.
- Setup violated endpoints: 0.
- Hold violated endpoints: 0.
- Worst setup slack: +2.270 ns.
- Worst hold slack: +0.708 ns.
- TNS for `byteclk`, `clk_bit`, `clk_bit_90`: 0.000.

Resource usage:

- Logic: 239/4608, 6%.
- LUT/ALU/ROM16: 223 LUT, 16 ALU, 0 ROM16.
- Registers: 112/3624, 4%.
- I/O ports: 18/71, 26%.
- IOLOGIC: 6/56, 11%.
- OSER8: 3.
- BSRAM: 0.

Important detail: the timing report says there are no conventional fabric timing paths for `clk_bit` and `clk_bit_90`. The meaningful closure result here is the 100 MHz `byteclk` fabric domain. The high-speed bit clocks are consumed by the D-PHY/OSER path, so hardware link validation is still required.

## Why this differs from the Gowin encrypted packetizer path

The earlier minimal GUI-exported path still failed at 100 MHz because the critical path was inside encrypted `MIPI_DSI_CSI2_TX_Top`, around its generic packetizer FIFO/BSRAM and offset/control logic. Removing the rest of the LA design did not solve that, so the bottleneck was not RLE or the frame builder.

This probe replaces that block with a tiny fixed-purpose streaming formatter:

- No generic DSI/video/multi-mode packet scheduling.
- No internal BSRAM packet buffer.
- One registered 16-bit lane word per `byteclk`.
- Short deterministic state machine for FS/long payload/CRC/FE.

The PnR result confirms the reason for the proposal: once the encrypted generic packetizer is removed, the minimal custom formatter closes 100 MHz with useful margin on GW1N-LV4 QN88.

## Remaining risks

- This validates fabric timing and packet byte correctness, not ESP32-P4 hardware reception.
- The current QN88 `MIPI_TX_Advance_Top2` implementation still reports HS pins as LVCMOS33D/ELVDS-style outputs in Gowin PnR. The previous electrical compatibility concern with ESP32-P4 MIPI CSI RX remains.
- D-PHY LP/HS timing in this proof is a minimal sequence; board bring-up may need tuned `TLPX`, `THS-PREPARE`, `THS-ZERO`, `THS-TAIL`, and `THS-EXIT`.
- Final LA integration still needs a real frame FIFO input, variable payload handling, overflow/drop flags, and larger-frame bandwidth testing.

## Next step

Use this packetizer style as the 100 MHz+ baseline. The next engineering step should connect `frame_fifo -> CSI-2 long packet payload`, choose a fixed LA frame container size for P4 CSI RX, and run a longer randomized simulation covering payload lengths, overflow flags, and back-to-back frames.
