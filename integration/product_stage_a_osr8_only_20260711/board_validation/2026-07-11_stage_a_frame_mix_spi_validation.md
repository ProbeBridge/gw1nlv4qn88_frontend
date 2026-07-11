# 2026-07-11 Stage-A S8 Frame FIFO RAW/RLE Mix SPI Validation

## Scope

This stage extends S7 frame FIFO readback from "frame data exists" to "SPI can pop and decode frame FIFO content and verify RAW/RLE mix semantics".

The implemented S8 mix is intentionally minimal and board-verifiable:

- RAW frame keeps the S7 3-word shape: `0xf7` header, `0xe1` RAW metadata, one RAW summary word.
- MIX frame uses a 4-word shape: `0xf7` header, `0xe2` MIX metadata, two packed 32-bit payload words.
- RLE token format follows the earlier design rule: u16 `{value[7:0], len_minus1[7:0]}`.
- Two u16 slots are packed into each u32 payload word.
- The current S8 encoder uses the selected group summary byte as the minimum payload source. Full 128B raw-ring block scan and multi-run RLE generation are the next stage.

## Implemented Format

Frame word 0 is unchanged:

```text
{8'hf7, 4'h0, group[1:0], osr_mode[1:0], 4'h0, ch_mask[3:0], block_count[7:0]}
```

RAW frame:

```text
word0 = 0xf7 header
word1 = {8'he1, 6'b0, group[1:0], block_count[15:0]}
word2 = selected group last raw word summary
```

MIX frame:

```text
word0 = 0xf7 header
word1 = {8'he2, 4'h0, rle_mask[3:0], block_count[15:0]}
word2 = {slot_ch1[15:0], slot_ch0[15:0]}
word3 = {slot_ch3[15:0], slot_ch2[15:0]}
slot  = {value[7:0], len_minus1[7:0]}
```

For S8, a byte value of `0x00` or `0xff` is emitted as an RLE token with `len_minus1=0x3f`, matching the 64-word 4ch block summary used in this stage. Other bytes are emitted as RAW summary slots with `len_minus1=0x00`. The `rle_mask` identifies which slots are RLE tokens.

## Simulation

Command:

```powershell
powershell -ExecutionPolicy Bypass -File integration\product_stage_a_osr8_only_20260711\scripts\run_stage_a_frame_sim.ps1
```

Result:

```text
PASS tb_pb_stage_a_frame_top_20260711 bypass_g0=00 g1=40 g2=80 g3=c0 frame_words=2048 releases=76
```

New checks added to the testbench:

- Bypass path pops FIFO words over SPI and requires `0xf7/e1/raw`.
- RAW summary word must satisfy the 4ch pattern relation `ch1=ch0+0x11`, `ch2=ch0+0x22`, `ch3=ch0+0x33`.
- OSR8 path pops FIFO words over SPI and requires `0xf7/e2/mix01/mix23`.
- MIX metadata must report `rle_mask=0xe`.
- MIX payload must decode to ch0 RAW slot plus ch1/ch2/ch3 RLE tokens: `0x003f`, `0xff3f`, `0x003f`.
- Overflow-stop simulation remains covered.

## Gowin Implementation

Command:

```powershell
powershell -ExecutionPolicy Bypass -File integration\product_stage_a_osr8_only_20260711\scripts\run_gowin_stage_a_frame_lq144.ps1
```

Result:

| item | value |
| --- | ---: |
| Logic | 2472 / 4608, 54% |
| Register | 2796 / 3756, 75% |
| BSRAM | 8 / 10, 80% |
| I/O Port | 14 / 120 |
| rPLL | 1 / 2 |
| setup violated endpoints | 0 |
| hold violated endpoints | 0 |
| `osc_50m` Fmax | 65.928 MHz |
| `spi_sck` Fmax | 78.736 MHz |
| `capture_pclk_20m` Fmax | 69.206 MHz |

The mix logic increases logic use versus S7 but does not add BSRAM and does not introduce timing violations.

## SRAM Programming

Command:

```powershell
python D:\hbpn\probebridge\code\hbprobe\tools\hb_gowin_program.py upload --target sram --no-progress integration\product_stage_a_osr8_only_20260711\impl\pnr\fpga_stage_a_frame_lq144.fs
python D:\hbpn\probebridge\code\hbprobe\tools\hb_gowin_program.py program-sram --no-progress
```

Result:

| item | value |
| --- | ---: |
| bitstream size | 1773030 bytes |
| CRC32 | `0x28899608` / 680067336 |
| IDCODE | `0x1100481b` / 285227035 |
| USERCODE | `0x49be` / 18878 |
| state | programmed |

## USB-SPI FIFO Readback Validation

Script:

```powershell
python integration\product_stage_a_osr8_only_20260711\scripts\validate_stage_a_frame_mix_spi.py --bypass-ms 0 --osr8-ms 0 --max-words 512 --json
```

The script is self-contained in this directory. It uses hardware SPI mode 0 through the HBProbe USB-SPI bridge, drains the first read after host reclaim, and double-reads changed register addresses.

Board result, non-full FIFO run:

```json
{
  "build_id": "0x37",
  "bypass": {
    "level_before_pop": 858,
    "popped_words": 512,
    "raw_frame_index": 0,
    "raw_word": "0x7261503f",
    "release_count": 264,
    "write_count": 858
  },
  "osr8": {
    "level_before_pop": 160,
    "mix_frame_index": 0,
    "mix_meta": "0xe20e0001",
    "mix_word01": "0x003f5500",
    "mix_word23": "0x003fff3f",
    "popped_words": 160,
    "release_count": 40,
    "write_count": 160
  },
  "version": "0xa8"
}
```

Decoded evidence:

- RAW frame was found at FIFO index 0: header tag `0xf7`, group 0, mode 0, mask `0xf`, followed by `0xe1` metadata and raw word `0x7261503f`.
- RAW word satisfies the expected 4ch bypass relation: `0x50=0x3f+0x11`, `0x61=0x3f+0x22`, `0x72=0x3f+0x33`.
- MIX frame was found at FIFO index 0: header tag `0xf7`, group 0, mode 3, mask `0xf`, metadata `0xe20e0001`.
- `mix_meta` decodes as tag `0xe2`, `rle_mask=0xe`, block count 1.
- `mix_word01=0x003f5500` decodes ch0 as RAW summary value `0x55`, ch1 as RLE token `{value=0x00, len_minus1=0x3f}`.
- `mix_word23=0x003fff3f` decodes ch2 as RLE token `{value=0xff, len_minus1=0x3f}`, ch3 as RLE token `{value=0x00, len_minus1=0x3f}`.

## Environment Note

After a later attempt to reprogram SRAM for an extra clean-status rerun, the P4 USB vendor request handler stopped responding. The device still enumerated as HB Probe Basic with CDC, CMSIS-DAP, Bridge, and Logic Analyzer interfaces, but SPI status and the generic reset vendor request timed out. No Python/openocd process was holding the device. This is recorded as a P4 USB/firmware recovery issue, not as a failure of the S8 FIFO content check above.

Before the next board session, power-cycle or otherwise reset the ESP32-P4 firmware, then rerun:

```powershell
python integration\product_stage_a_osr8_only_20260711\scripts\validate_stage_a_frame_mix_spi.py --bypass-ms 0 --osr8-ms 0 --max-words 512 --json
```

## Conclusion

S8 passes simulation, Gowin implementation, SRAM programming, and USB-SPI FIFO content validation. The FIFO readback now verifies both RAW and RLE/MIX frame payload semantics rather than only checking that frame words exist. The next implementation step is replacing the S8 summary-byte RLE source with real raw-ring block scan and multi-run RLE descriptors.
