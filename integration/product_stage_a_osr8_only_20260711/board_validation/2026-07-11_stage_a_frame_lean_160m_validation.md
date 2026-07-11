# 2026-07-11 Stage-A S10 Resource-Lean Frame 160MS/s Validation

## Scope

This report validates the S10 resource-lean frame baseline:

- `VERSION=0xa8`, `BUILD_ID=0x3a`.
- One pipelined replay encoder.
- One 512x32 async frame FIFO.
- Frame FIFO write side runs on the second rPLL fast clock at 80 MHz.
- USB-SPI read side runs in the `sys_clk` domain.
- Product PLL profile `160m`: sample `FCLK=80MHz`, `PCLK=20MHz`, fast clock `80MHz`.
- Frame FIFO full/overflow must stop capture in FPGA hardware.

## RTL Fixes In This Validation

- `pb_stage_a_frame_lean_top_20260711.v`
  - `STATUS0[4]` now reports only S10 frame FIFO stop request. Raw ring pointer wrap remains visible through selected-group `STAGE_STATUS[2]`, but does not force global overflow-stop in S10.
  - Added sys-to-fast clear toggle CDC so `FRAME_CTRL[1]` clears the fast-domain replay encoder state.
- `pb_frame_async_fifo_20260711.v`
  - Split clear into `wr_clear` and `rd_clear`.
  - Added read-domain overflow-clear holdoff so stale write-domain overflow toggles cannot re-latch overflow after clear.
- `validate_stage_a_frame_lean_spi.py`
  - Added hardware USB-SPI validation for `BUILD_ID=0x3a`.
  - Checks bypass RAW group0/group2, OSR8 MIX group0/group2, FIFO overflow-stop, clear, and post-overflow restart.

## Simulation

Command:

```powershell
powershell -ExecutionPolicy Bypass -File integration\product_stage_a_osr8_only_20260711\scripts\run_stage_a_frame_lean_modelsim.ps1
```

Result:

```text
PASS tb_pb_stage_a_frame_lean_top_20260711 frame_words=514 releases=22
Errors: 0, Warnings: 0
```

ModelSim was used because the full top-level test is now large enough that `vvp` is slow for repeated timing/debug iterations.

## Gowin PR

Bitstream:

```text
integration\product_stage_a_osr8_only_20260711\impl\pnr\fpga_stage_a_frame_lean_lq144.fs
```

Final PR result after the FIFO clear CDC fix:

| item | result |
| --- | ---: |
| Logic | 2214 / 4608, 49% |
| Register | 2458 / 3756, 66% |
| CLS | 1882 / 2304, 82% |
| BSRAM | 5 / 10 |
| rPLL | 2 / 2 |
| LW clock | 8 / 8 |
| setup violated endpoints | 0 |
| hold violated endpoints | 0 |
| `capture_pclk_20m` Actual Fmax | 77.051 MHz |
| `fast_80m` Actual Fmax | 85.232 MHz |

The earlier 125 MHz exploration remains rejected for now. 80 MHz gives `80MHz * 32bit = 2.56Gbps` frame FIFO write bandwidth and is acceptable for the current product-stage baseline.

## Programming

P4 firmware was restored by reflashing the existing `D:\hbpn\probebridge\code\hbprobe` build through COM4. No P4 source code was changed in this step.

FPGA SRAM programming:

```text
expected_crc32=0x5e70aa9f
received_size=1773030
state=programmed
idcode=0x1100481b
usercode=0x7d03
```

## USB-SPI Validation

Command:

```powershell
python integration\product_stage_a_osr8_only_20260711\scripts\validate_stage_a_frame_lean_spi.py --bypass-ms 0 --osr8-ms 0 --max-words 512 --overflow-timeout-ms 2000 --json
```

Key results:

| check | result |
| --- | --- |
| version/build | `VERSION=0xa8`, `BUILD_ID=0x3a` |
| PLL readback | `IDSEL=0x3b`, `FBDSEL=0x38`, `ODSEL=0x3c`, `SDIV=4`, `profile_tag=0x04` |
| bypass group0 | header group 0, mask 15, mode 0, RAW word `0x7261503f`, 512 words popped |
| bypass group2 | header group 2, mask 15, mode 0, RAW word `0xf2e1d0bf`, 512 words popped |
| OSR8 group0 | header group 0, mode 3, MIX meta `0xe20e0001`, payload `0x003f5500`, `0x003fff3f` |
| OSR8 group2 | header group 2, mode 3, MIX meta `0xe20e0001`, payload `0x003f5500`, `0x003fff3f` |
| overflow-stop | `STATUS0=0x11`, `FRAME_STATUS=0x76`, `FRAME_LEVEL=512`, `CAPTURE_CTRL0=0x00` |
| clear result | `final_FRAME_STATUS=0x01`, `final_STATUS0=0x01` |
| post-overflow recovery | OSR8 group0 starts and pops 80 words successfully |

Conclusion: FIFO full/overflow stops capture, software clear removes the sticky condition, and capture can restart without stale overflow blocking `start`.

## DSLogic Validation

Capture command:

```powershell
python D:\hbpn\probebridge\skill\capture_dslogic_u2pro16.py --samplerate 1GHz --samples 1000000 --channels 0-7 --out integration\product_stage_a_osr8_only_20260711\board_validation\captures\ds_stage_a_frame_lean_80m_overflow_stop_final.sr --trigger CH5=r --trigger-pos 10 --threshold 1.8 --no-default-decoders --verbose
```

Capture files:

```text
integration\product_stage_a_osr8_only_20260711\board_validation\captures\ds_stage_a_frame_lean_80m_overflow_stop_final.sr
integration\product_stage_a_osr8_only_20260711\board_validation\captures\ds_stage_a_frame_lean_80m_overflow_stop_final.dsl
```

DSLogic result:

| signal | DSLogic channel | measured |
| --- | ---: | ---: |
| FCLK | CH0 | 79.999687 MHz |
| PCLK | CH1 | 20.000000 MHz |
| fast clock | CH2 | 79.999687 MHz |
| capture active width | CH5 | 128401 ns |
| frame FIFO full to active falling | CH6 to CH5 | 85 ns |
| frame write toggle edges | CH3 | 514 |
| raw slot release toggle edges | CH4 | 158 |
| underflow edges | CH7 | 0 |

The capture had one trigger and no DSLogic overflow. This validates the external pin timing for the final S10 bitstream.

## Remaining Issues

- P4 USB once remained enumerated but stopped responding to vendor control transfers after an earlier timeout. Libusb reset did not recover it; reflashing the existing firmware through COM4 restored operation. This validation did not change P4 source code, so the exact recurrence condition remains open.
- S10 uses both rPLLs. Future features cannot assume another PLL is available.
- CLS usage is 82%, which is already above the 75% hard-stop threshold for adding major features. Logic 49% and Register 66% alone understate the feasibility risk.
- LW clock usage is 8/8, so reset/CDC/debug networks must be reduced before adding MIPI CSI TX or SPI-to-SWD/JTAG logic.
- Register usage is now below the 70% hard stop but still high at 66%; future debug registers must be added only behind compile-time validation switches.

## Next Optimization Method

For later timing/resource exploration, run 2 to 4 simulation and PR strategies in parallel. Each PR strategy must use an independent implementation directory such as `impl/pnr_fast80_seed1`, `impl/pnr_fast80_seed2`, or `impl/pnr_fast80_retime`, so reports and bitstreams do not overwrite each other. The single-lane S10 result above remains the current board-validated baseline.
