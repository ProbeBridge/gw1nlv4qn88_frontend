# F7 2-Lane 1 Gbps CSI-2 TX Results

## Status

F7 is timing-clean and hardware-validated at 2 lanes x 1 Gbps/lane. The
packetizer runs at a 125 MHz byte clock and reports build ID `0xF7`.

## Frame-gap architecture

- The programmable inter-frame timer runs from the board's external 50 MHz
  clock (`osc_50m`); it does not use the FPGA internal oscillator.
- Gap values are 50 MHz ticks (20 ns/tick). SPI registers `0x13` and `0x24`
  hold the low and high bytes; metadata register `0x2B` reports 50 MHz.
- Frame completion crosses from the 125 MHz byte-clock domain to 50 MHz with
  a toggle synchronizer. The delayed start crosses back with another toggle
  synchronizer and produces a one-cycle `core_start` pulse.
- The initial start delay is 32 ticks. Continuous mode reloads the gap after
  each completed frame; single-shot mode suppresses the next start.

## Verification

All three ModelSim runs completed with 0 errors and 0 warnings:

- `sim_sys_frame_gap.log`: external-50-MHz gap scheduler and single-shot PASS.
- `sim_protocol.log`: two full-geometry frames, CSI-2 header ECC and payload
  CRC PASS.
- `sim_shell.log`: shell/PHY bundle, HS/LP alignment, telemetry and gap ABI
  PASS.

Gowin PNR at the constrained 125 MHz byte clock completed timing analysis
with 0 setup and 0 hold violated endpoints. Worst setup slack is `+0.216 ns`;
worst hold slack is `+0.708 ns`.

| Resource | Usage |
| --- | ---: |
| Logic | 731 / 4608 (16%) |
| Registers | 554 / 3756 (15%) |
| CLS | 539 / 2304 (24%) |
| BSRAM | 0 |
| IOLOGIC | 6 / 100 (6%) |
| OSER8 | 3 |

Frozen SRAM image:

`f7_1000m_sysgap_timing_clean.fs`

SHA-256:

`0dd699e1603cb975d24995504b7af4226ce8682f61fe66e4d7fe554b296fc0bb`

## Hardware gap sweep

The short hardware sweep on 2026-07-22 found the empirical P4 re-arm boundary
between 95 us and 100 us:

- 5000 ticks (100 us): PASS.
- 4750 ticks (95 us): bridge discard asserted after about 2 seconds.
- 4500 and 4250 ticks: bridge discard asserted.
- 5500 through 9000 ticks: PASS in the 3-second threshold sweep.

Threshold table:

`D:\hbpn\probebridge\capture\csi_gap_sweep\threshold_20260722_2305\threshold_summary.csv`

At 5000 ticks, the 60-second run passed with 12,854 measured frames and
13,475,105,280 payload bytes. The logged summary rate was 1787.830941 Mbps;
normal one-second intervals were approximately 1.77-1.81 Gbps. CSI RX errors,
sticky errors, drops and starvation all remained zero.

60-second log:

`D:\hbpn\probebridge\capture\csi_gap_sweep\g5000_60s\csi_2lane_1g_stress_20260722_230633_5592.log`

The summary rate includes the final drain sample after TX stops and therefore
slightly understates steady-state throughput.

The selected 6000-tick setting was then independently rechecked for 60
seconds. It passed with 12,802 measured frames, 13,420,592,640 payload bytes,
1788.011743 Mbps average payload, and zero CSI RX errors, sticky errors, drops,
or starvation. This run used the corrected host measurement endpoint, so the
post-TX drain is excluded from the throughput denominator.

6000-tick preflight log:

`D:\hbpn\probebridge\capture\csi_link_stress\f7_g6000_preflight_60s_20260722\csi_2lane_1g_stress_20260722_231310_30936.log`

## Overnight setting

Use 6000 ticks (120 us) for the unattended overnight run. This adds 20 us of
re-arm margin over the shortest passing setting and remains well below the
200 us preflight setting. Treat 5000 ticks as a measured boundary result, not
as a production-safe margin.

A seven-hour unattended run started at 2026-07-22 23:14 local time with
five-second sampling, a 1750 Mbps sustained-rate threshold, stop-on-error, and
Windows sleep prevention. Its live text/CSV logs are under:

`D:\hbpn\probebridge\capture\csi_link_stress\overnight_f7_g6000_20260722`

## Overnight result

The 6000-tick (120 us) run stopped on its first error after 12,880.031 seconds
(3 h 34 min 40.031 s), at 2026-07-23 02:49:30 local time. It had received
2,745,732 measured frames before detection; the graceful drain completed at
2,745,735 frames and 2,878,408,915,200 payload bytes.

The first and only detected fault was:

`csi_brg_int_raw_masked=0x00000004`

The bridge raw value changed from its normal `0x00000020` to `0x00000024`.
All CSI host PHY-fatal, packet-fatal, frame-boundary, frame-sequence, CRC,
payload-CRC, data-ID and corrected-ECC status fields remained zero. Receiver
error events, dropped frames, buffer starvation, P4 task errors/timeouts, USB
poll errors, no-progress windows, low-rate windows and FPGA payload underflow
also remained zero. The ring high-water mark was 2 of 4 buffers. FPGA identity
stayed at version/build `0xC7`/`0xF7`, and the startup discard clear count
stayed exactly 1 for every measured sample.

Across the 2,575 clean five-second windows, interval payload throughput
averaged 1787.829915 Mbps and ranged from 1782.666592 to 1793.394776 Mbps.
The final summary reported 1787.822880 Mbps after the three-frame drain.
Termination was `stop_on_error`; launcher stderr was empty.

This long run invalidates 6000 ticks as a guaranteed lossless setting. Since
no CSI protocol, FPGA-underflow, USB, software-drop or starvation diagnostic
accompanied the isolated bridge discard, the evidence is consistent with a
rare P4 DMA re-arm latency excursion. Use a larger gap for the next long-run
baseline, or remove the per-frame DMA re-arm exposure in the P4 receive path.

Archived overnight text and CSV logs:

`board/g6000_3h34m_fail.log`

`board/g6000_3h34m_fail.csv`

## 10000-tick recovery result

The recovery run at 10000 ticks (200 us) completed its requested 11,700.015
seconds (3 h 15 min 0.015 s) with `result=PASS` and
`termination=duration_complete`. The measured endpoint received 2,452,357
frames and 2,570,854,890,240 payload bytes. After final pipeline accounting,
the P4 stop response reported 2,452,444 frames and 2,570,946,094,080 bytes.

All 2,339 normal five-second sample windows passed. Their interval payload
rate averaged 1757.851278 Mbps and ranged from 1752.215885 to 1765.148764
Mbps. The duration-wide summary rate was 1757.847244 Mbps.

Receiver error events and sticky indicators remained zero. Every CSI host
PHY-fatal, packet-fatal, PHY, frame-boundary, frame-sequence, CRC,
payload-CRC, data-ID and corrected-ECC status field remained zero. The bridge
raw value stayed at its normal `0x00000020`, with bridge status zero. Dropped
frames, buffer starvation, P4 task errors/timeouts, USB poll errors,
no-progress windows, low-rate windows and FPGA payload underflow all remained
zero. Ring occupancy was 1 or 2 of 4 buffers, with a high-water mark of 2.
FPGA identity stayed at version/build `0xC7`/`0xF7`, and the startup discard
clear count stayed exactly 1 in every sample. Launcher stderr was empty.

Archived recovery logs:

`board/g10000_3h15m_pass.log`

`board/g10000_3h15m_pass.csv`

The log and CSV SHA-256 values are
`bec720da765136264cdf21fe599542e8a9286d594c31b3e98ee3066891265ee7`
and `4537a3a4710d11a76a355cbe34bb47fdd31784209f14189d6d75435bf93ac33e`,
respectively.

## Effective gap recommendation

This recovery run supersedes the earlier 6000-tick recommendation. Use 10000
ticks (200 us) as the host stress tool's conservative default and long-run
baseline; 6000 ticks must remain an explicit experimental setting because it
produced a bridge discard after about 3.58 hours. The host tool now defines
`DEFAULT_FRAME_GAP_TICKS = 10000`; a final default-argument hardware smoke
test confirmed the FPGA readback at 10000 ticks and passed for 10 seconds.
The 200 us result is a successful 3.25-hour qualification run, not proof of
indefinite or production-temperature operation. Eliminating the P4's
per-frame DMA re-arm exposure remains the preferred route to recovering
payload bandwidth with stronger timing margin.

Default-argument smoke log:

`D:\hbpn\probebridge\capture\csi_link_stress\f7_default_g10000_postrun_smoke_20260723\csi_2lane_1g_stress_20260723_060904_25820.log`
