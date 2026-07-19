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

F1 established that this board and low-level wrapper require whole clock-lane
polarity inversion: the serializer command is zero/trail `0xff` and active
`0x55`. F3 changed zero/trail to `0x00`; P4 then received no bytes and reported
no PHY, packet, boundary, or sequence interrupt, so the F3 path was stopped.

F2 preserves the F1 physical clock convention. It removes the runtime packet
gap cone and fixes the extra packet gap at zero to meet 100 MHz timing and
maximize payload bandwidth. Registers `0x18` and `0x28` read zero, and writes
to `0x28` are ignored.

## Reproducibility

- F1 current manifest: `build_f1_custom_2lane_500m_1920x546/f1_clean_build_20260719.sha256`
- F2 frozen snapshot and manifest: `artifacts/f2_11fe1f48/`

Only the frozen F2 copy under `artifacts/f2_11fe1f48` is the validated 800 Mbps
board baseline.  The integrity evidence is
`../csi_bank25_matrix_clockfix/board/board_matrix_20260719_194418.csv`; detailed
throughput results are in
`../csi_2lane_payload_experiments/BOARD_THROUGHPUT_20260719.md`.
