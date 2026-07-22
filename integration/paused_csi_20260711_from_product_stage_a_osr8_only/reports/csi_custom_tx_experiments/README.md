# Custom CSI-2 TX Experiments

This tree replaces the resource-heavy generic Gowin CSI-2 packetizer and its
command/data buffers with a fixed-function two-lane RAW8 formatter. The Gowin
`MIPI_TX_Advance_TLVDS_Top` serializer/TLVDS boundary, rPLL, and DCS resources
remain in use. No command or payload BSRAM is instantiated.

## Build Status

| Build | Profile | PNR | Board result | Frozen bitstream |
| --- | --- | --- | --- | --- |
| F1 | 500 Mbps/lane, runtime packet gap | Setup `+5.245 ns`, hold `+0.708 ns` | Passed; 60-second stress with zero PHY/packet/boundary/CRC/ECC/drop errors | `build_f1_custom_2lane_500m_1920x546/artifacts/fpga_csi2_f1_custom_2lane_500m_1920x546_default_clock_polarity.fs` (`0125e7bb...`) |
| F2 | 800 Mbps/lane, fixed packet gap 0 | Setup `+0.311 ns`, hold `+0.708 ns` | Passed 10/10 frames and 60-second 1.456 Gbps stress with zero CSI/DMA errors | `artifacts/f2_11fe1f48/f2_800m_timing_clean.fs` (`11fe1f48...`) |
| F3 | 500 Mbps/lane, logical `00 -> 55` clock experiment | Timing-clean | Failed 0/3; FPGA reported 548/548 but P4 detected no HS activity | Diagnostic only; do not use as a product baseline |
| F4C | 1000 Mbps/lane, one-hot predecode, fixed packet/frame gap 0 | Setup `+0.599 ns`, hold `+0.536 ns` | Passed 10/10 frames and 60-second stress; 1.819 Gbps measured lower bound, 1.835 Gbps cycle-exact payload, zero errors/drops | `build_f4c_custom_2lane_1000m_predecode/f4c_1000m_timing_clean.fs` (`dc735c38...`) |
| F7 | 1000 Mbps/lane, external-50-MHz programmable frame gap | Setup `+0.216 ns`, hold `+0.708 ns` | 200 us gap passed 3.25 hours and 2.571 TB at 1.758 Gbps; 120 us exposed one rare P4 bridge discard after 3.58 hours | `build_f7_custom_2lane_1000m_sys_framegap/f7_1000m_sysgap_timing_clean.fs` (`0dd699e1...`) |

F1 established that this board and low-level wrapper require whole clock-lane
polarity inversion: the serializer command is zero/trail `0xff` and active
`0x55`. F3 changed zero/trail to `0x00`; P4 then received no bytes and reported
no PHY, packet, boundary, or sequence interrupt, so the F3 path was stopped.

F2 preserves the F1 physical clock convention. It removes the runtime packet
gap cone and fixes the extra packet gap at zero to meet 100 MHz timing and
maximize payload bandwidth. Registers `0x18` and `0x28` read zero, and writes
to `0x28` are ignored.

F4C replaces the priority next-state cone with independent one-hot equations,
parallel output predecode, and local phase counters. At the 125 MHz byte clock
it closes timing with 0.599 ns setup margin while using 705 logic, 536
registers, and no BSRAM. Its 60-second run moved 13,825,244,160 payload bytes;
the P4 counter lower bound was 1,819.447 Mbps. The cycle-exact steady schedule
is 1,834.787 Mbps, 91.739% of the two-lane line rate.

F7 keeps the timing-clean fixed-function packetizer and moves the inter-frame
timer to the board's external 50 MHz clock, returning `core_start` through a
toggle CDC. A 120 us gap passed short tests but produced one P4 bridge discard
after about 3.58 hours. The conservative 200 us setting then passed 3.25 hours,
2,452,357 measured frames, and 2.571 TB with every CSI CRC/ECC, drop,
starvation, USB, and FPGA-underflow diagnostic at zero.

## Reproducibility

- F1 current manifest: `build_f1_custom_2lane_500m_1920x546/f1_clean_build_20260719.sha256`
- F2 frozen snapshot and manifest: `artifacts/f2_11fe1f48/`
- F4C frozen snapshot and manifest: `build_f4c_custom_2lane_1000m_predecode/`
- F7 frozen snapshot, long-run evidence, and manifest: `build_f7_custom_2lane_1000m_sys_framegap/`

The frozen F2, F4C, and F7 directories are the validated 800 and 1000 Mbps
board baselines. Integrity evidence is stored with each snapshot; F7's
`RESULTS.md` records both the long-run failure boundary and conservative pass.
