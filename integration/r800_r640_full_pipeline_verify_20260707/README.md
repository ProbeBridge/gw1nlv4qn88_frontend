# R800/R640 Full Pipeline Verification Snapshot

Created on 2026-07-07 as an isolated verification tree for the locked design in
`docs/r800_r640_pipeline_design_2026-07-07_185517.md`.

This tree must follow that document unless a newer explicitly timestamped design
document supersedes it.

Key locked constraints:

- R800 and R640 are both online.
- Four physical 4-channel groups select one of the two rates only while capture
  is stopped.
- Filter output is written into a per-channel raw block ring.
- Each channel block is 128 bytes and has four 128-byte slots.
- Statistics are generated during the collector stage and must provide enough
  information for the encoder to know payload length before writing the frame
  FIFO.
- RLE is multi-run inside one 128-byte channel block.
- RLE token format is u16: `{value[7:0], len_minus1[7:0]}`. Two tokens are
  packed into one u32 payload entry.
- Direct frame FIFO path does not use the old stage buffer.
- Two encoders handle 16 channels as two 8-channel domains.

Copied source categories:

- `rtl/`: high-bandwidth frontend, raw ring/stat, and encoder reference RTL.
- `src_rtl/`: shared FPGA RAM/FIFO and CSI packetizer RTL.
- `sim/`: existing baseline testbenches.
- `scripts/`: existing baseline simulation scripts.
- `mipi/`: Advance MIPI TX generated wrapper files used by the final output path.

New integration-only modules, testbenches, scripts, and validation notes should
be added under this directory first.

Current validation report:

- `docs/r800_r640_direct_pipeline_validation_2026-07-07.md`
