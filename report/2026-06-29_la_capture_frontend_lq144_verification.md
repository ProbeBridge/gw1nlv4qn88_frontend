# 2026-06-29 LA Capture Frontend LQ144 Verification

## Scope

Verified the first LQ144 capture frontend step:

```text
GW1N-LV4LQ144C6/I5
  -> Gowin 16-lane IDES8 IP
  -> sample-major to channel-major transpose
  -> compact capture_word/capture_valid output for PnR visibility
```

No token compressor is implemented. The product compression baseline remains `RAW_BLOCK + CH_RLE_BLOCK` mix; compression is outside this capture-frontend verification step.

The current Gowin DDR/IDES8 IP uses DDR sampling. The timing constraint used here is:

```text
fclk = 200 MHz
effective input sample rate = 400 Msps
pclk = 50 MHz
```

## RTL Added

- `src/rtl/la_capture_frontend_lq144.v`
  - Instantiates the existing `la_frontend_16bit_core`.
  - Keeps `sample_major[127:0]` and `channel_major[127:0]` internal.
  - Exposes only `pclk_out`, `capture_valid`, and `capture_word[15:0]` so the design fits package IO and the transpose datapath is preserved through PnR.

Simulation uses:

- `sim/gowin_ddr_16bit_sim.v`
  - Behavioral 16-lane 1:8 DDR deserializer model.
- `sim/tb_la_capture_frontend_lq144.v`
  - Drives 64 deterministic frames.
  - Verifies `sample_major`, `channel_major`, and delayed `capture_word`.

## Simulation Result

Command:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_capture_frontend_lq144_sim.ps1
```

Result:

```text
PASS la_capture_frontend_lq144 frames=64
```

Generated waveforms:

```text
wave/la_capture_frontend_lq144/la_capture_frontend_lq144_pass.vcd
wave/la_capture_frontend_lq144/la_capture_frontend_lq144_pass.sr
wave/la_capture_frontend_lq144/la_capture_frontend_lq144_pass.dsl
```

The conversion path was:

```text
VCD -> sigrok-cli srzip -> skill/sr_to_dsview_fast.py -> DSView DSL
```

## Gowin PnR Result

Command:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_gowin_la_capture_frontend_lq144.ps1
```

Gowin tool:

```text
V1.9.11.02 (64-bit)
```

Confirmed target:

```text
Part Number: GW1N-LV4LQ144C6/I5
Device:      GW1N-4
```

The project file now uses the LQ144 internal device code:

```xml
<Device name="GW1N-4" pn="GW1N-LV4LQ144C6/I5">gw1n4-011</Device>
```

PnR completed, bitstream generation completed, and power analysis completed.

Archived reports:

```text
report/artifacts/la_capture_frontend_lq144/fpga_la_capture_frontend_lq144.rpt.txt
report/artifacts/la_capture_frontend_lq144/fpga_la_capture_frontend_lq144.timing_paths
report/artifacts/la_capture_frontend_lq144/gw_sh.log
```

## Resource Summary

From the successful LQ144 PnR report:

```text
Logic:     49/4608   (2%)
Register: 145/3756  (4%)
I/O Port: 37/120    (31%)
IOLOGIC:  32/100    (16 IDES8)
CLKDIV:   1/6       (17%)
GCLK_PIN: 2/6       (34%)
```

The low LUT count is expected because the hardware IDES8 performs deserialization; fabric logic is mainly the registered transpose and compact capture visibility output.

## Timing Closure

Timing constraints:

```text
fclk: 5.000 ns, 200 MHz
pclk: 20.000 ns, 50 MHz, constrained on synthesized net pclk_out_d
```

STA summary:

```text
Paths analyzed:                356
Endpoints analyzed:            358
Setup violated endpoints:        0
Hold violated endpoints:         0
Worst setup slack:          12.153 ns
Worst hold slack:            1.053 ns
```

Conclusion: the LQ144 capture frontend closes timing under the current clock-only constraints.

Important limitation: this is not final board-level timing signoff. The current run has no physical pin constraints and no input/output delay constraints. The report validates the internal IDES8-to-transpose-to-capture wrapper timing on `GW1N-LV4LQ144C6/I5`; final PCB pin placement, external clock quality, input receiver topology, and board delay constraints still need a later timing pass.
