# HB CH128 RLE/RAW Stats Verification Report

Date: 2026-07-03

## Target

- Device: GW1N-LV9LQ144C6/I5
- Module under test: `hb_ch128_rle_raw_stats`
- Required throughput: `125MHz x 128bit/clk = 16Gb/s`
- Input format: one row per clock from `sm128_to_cm128_tile8`
- Compression decision: CH128 whole-block RLE/RAW mode map

## Functional Simulation

Command:

```powershell
powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_hb_ch128_rle_raw_stats_sim.ps1 -Vcd
```

Result:

```text
PASS tb_hb_ch128_rle_raw_stats blocks=4 last_map=fffd
```

Generated local waveform:

```text
hb_ip/reports/sim/tb_hb_ch128_rle_raw_stats.vcd
```

The testbench covers:

- all channels RLE
- all channels RAW
- even channels RLE and odd channels RAW
- strict boundary case where 63 runs selects RLE and 64 runs selects RAW

## PnR Timing

Command:

```powershell
powershell -ExecutionPolicy Bypass -File hb_ip\scripts\run_gowin_hb_ch128_stats_pr_lv9.ps1
```

Key report files generated locally:

```text
hb_ip/impl/pnr/fpga_hb_ch128_stats_pr_lv9.rpt.txt
hb_ip/impl/pnr/fpga_hb_ch128_stats_pr_lv9_tr_content.html
hb_ip/impl/pnr/fpga_hb_ch128_stats_pr_lv9.timing_paths
```

Timing result:

```text
Requested Fmax: 125.000MHz
Actual Fmax:    126.608MHz
Setup violated endpoints: 0
Hold violated endpoints:  0
Worst setup slack:        +0.102ns
```

The timing report still shows a minimum clock high-pulse-width item:

```text
Clock: clk_125m
Type: High Pulse Width
Actual Width: 1.031ns
Required Width: 1.250ns
Slack: -0.219ns
```

This item is on clocked self-test objects such as `sm_lfsr_*` and is not a
stats data-path setup/hold violation. The stats data path meets the 125MHz
constraint in this standalone PR run.

## Resource Summary

From the PnR report:

```text
Logic:       1406/8640, 17%
LUT/ALU:     1406 total, 1213 LUT, 193 ALU
SSRAM:       0
Register:    2543/6843, 38%
I/O Port:    10/121, 9%
```

No BSRAM is used by this standalone statistics validation design.

## Implementation Notes

The final RTL uses a multi-stage row pipeline:

```text
SI  register incoming row/data/tile sideband
S0  select row-pair state
S1  register 7-bit byte-change masks
S2  popcount masks
S3  add run count increment
S4  write back state and update/output mode_map
```

This keeps one 128-bit row accepted every `clk` while avoiding the earlier
single-cycle path from `cm_data` through byte comparisons, popcount, run-count
addition, and state writeback.
