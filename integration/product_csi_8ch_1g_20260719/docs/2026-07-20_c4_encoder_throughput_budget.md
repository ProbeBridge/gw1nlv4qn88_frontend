# C4 encoder throughput budget

## Rates

- Four channels at 160 MS/s produce 640 Mbit/s, or 80 Mbyte/s.
- One 1024-sample block/channel arrives every 6.4 us, or every 320 clocks
  at a 50 MHz encoder clock.
- The 32-bit raw-ring read port and 32-bit frame-FIFO write port each have a
  1.6 Gbit/s peak rate at 50 MHz. They are independent and may operate in the
  same clock cycle.
- An all-RAW block requires 128 payload reads plus eight metadata rereads:
  136 ring transactions, 85 Mbyte/s average, and 42.5% read-port occupancy.
- The E3 output is three header words plus at most 128 aligned payload words:
  131 FIFO writes, 81.875 Mbyte/s average, and 40.94% write-port occupancy.
  A four-channel 63-run RLE block has the same physical word count because
  each 126-byte channel payload is padded to 128 bytes.

## Acceptance tests

The budget test covers all RAW, all one-run RLE, and 30-run/63-run RLE with
boundaries distributed uniformly, concentrated at the block front, and
concentrated at the block back. Every case checks exactly 136 ring reads, the
expected FIFO word count, no encoder/capacity error, and completion within the
320-clock source interval.

Run the functional no-drop gate from the repository root:

```powershell
powershell -ExecutionPolicy Bypass -File integration/product_csi_8ch_1g_20260719/scripts/run_c4_encoder_budget_modelsim.ps1
```

The measured response-registered implementation completes in the following
number of 50 MHz clocks:

| Pattern | Cycles | Reserve to 320 |
| --- | ---: | ---: |
| All RAW | 179 | 141 |
| RLE30 uniform / back / front | 246 / 262 / 274 | 74 / 58 / 46 |
| RLE63 uniform / back / front | 247 / 279 / 311 | 73 / 41 / 9 |
| One-run RLE | 247 | 73 |

The normal gate enforces the no-drop limit of 320 clocks. The optional strict
mode checks the aspirational 224-clock limit, which reserves 30% of the source
interval:

```powershell
powershell -ExecutionPolicy Bypass -File integration/product_csi_8ch_1g_20260719/scripts/run_c4_encoder_budget_modelsim.ps1 -StrictBudget
```

The current RLE cases intentionally fail that strict characterization. The
worst case passes sustained input by nine clocks, or 2.81%, and is not a 30%
service-reserve signoff. This result assumes `frame_ready=1` and no downstream
admission stall; it cannot be extrapolated to whole-system jitter margin.

The 224-clock service target is separate from static timing margin. The latest
timing-driven PNR reports 60.793 MHz Fmax for the external 50 MHz domain, a
17.8% clock-period reserve under `1 - target/Fmax`. Meeting the project's 30%
period-margin objective would require at least 71.429 MHz reported Fmax. Both
limitations are recorded as open product risks rather than hidden by
constraints or a higher clock.

The encoder clock is the board's external 50 MHz pin-98 reference. On-chip
oscillator primitives are prohibited without explicit human authorization and
are rejected by the build-time source/netlist audit.
