# F2 800 Mbps Timing-Clean Snapshot

Frozen on 2026-07-19 from the second wrapper-complete clean Gowin build.
This directory is the only F2 artifact approved for board testing.

## Bitstream

- File: `f2_800m_timing_clean.fs`
- SHA-256: `11fe1f48b9fd8e86a96d990d8c6b1ee53e02e51425d1f476ea3d902cbecadb7b`
- Board status: not programmed or tested when frozen

The earlier `baf055...` file came from an orphan `gw_sh` process after its
outer build wrapper timed out. It was overwritten and was never frozen. The
second build used the same sources, completed the wrapper checks, generated
the synthesis netlist, and produced the `11fe1f48...` file above.

## Fixed Profile

- Two CSI-2 data lanes, RAW8 VC0, 1920 bytes by 546 lines
- 800 Mbps per lane, 100 MHz gear-8 byte clock
- Packet gap fixed at zero for maximum payload bandwidth
- SPI writes to `0x28` are ignored; `0x18` and `0x28` read as zero
- Board-proven clock-lane polarity retained: zero/trail `0xff`, run `0x55`

## Verification

- Setup violations: 0; worst setup: `+0.311 ns`
- Hold violations: 0; worst hold: `+0.708 ns`
- Byte-clock Fmax: `103.206 MHz`
- Logic: 702; registers: 520; BSRAM: 0
- OSER8: 3; DCS: 2; rPLL: 1
- Generic `MIPI_DSI_CSI2_TX`, `u_cmd_buf`, and `u_data_buf` are absent

`sim_protocol.log` verifies two complete 548-packet frames, ECC, CRC, byte
striping, and fixed-zero gap behavior. `sim_shell.log` verifies the registered
PHY bundle, HS/LP alignment, telemetry, and the fixed-gap SPI ABI. Both logs
end with zero errors and warnings.

The exact build tree is under `src/common` and `src/project`. Run
`src/project/build.ps1` for a rebuild. Rebuilds may produce a different `.fs`
hash, so board testing must use the frozen file above. Use
`run_protocol_sim.ps1` and `run_shell_sim.ps1` to rerun the two simulations.

