#!/usr/bin/env python3
import csv
import sys
from pathlib import Path


def pattern_byte(frame_idx, chan_idx):
    if chan_idx == 0:
        return 0x00
    if chan_idx == 1:
        return 0xFF if frame_idx < 16 else 0x00
    if chan_idx == 2:
        return 0x55 if frame_idx & 1 else 0xAA
    if chan_idx == 3:
        return frame_idx & 0xFF
    if chan_idx == 4:
        return 0x11 if frame_idx < 8 else (0x22 if frame_idx < 24 else 0x33)
    return chan_idx & 0xFF


def expected_events(frame_count=32):
    prev = [None] * 16
    run = [0] * 16
    events = []
    for frame in range(frame_count):
        if frame == 10:
            events.append(("trigger",))
        for ch in range(16):
            val = pattern_byte(frame, ch)
            if prev[ch] is None:
                prev[ch] = val
                run[ch] = 1
            elif val == prev[ch] and run[ch] != 63:
                run[ch] += 1
            else:
                events.append(("record", ch, run[ch], prev[ch]))
                prev[ch] = val
                run[ch] = 1
    for ch in range(16):
        events.append(("record", ch, run[ch], prev[ch]))
    return events


def decode_spi(path):
    words = []
    current = None
    bits = []
    with Path(path).open(newline="") as fh:
        for row in csv.DictReader(fh):
            if row["event"] == "begin":
                if current is not None:
                    raise AssertionError("nested SPI transaction")
                current = int(row["value"], 16)
                bits = []
            elif row["event"] == "bit":
                bits.append(int(row["value"]))
                if len(bits) == 32:
                    word = 0
                    for bit in bits:
                        word = (word << 1) | bit
                    if word != current:
                        raise AssertionError(f"SPI decoded 0x{word:08x}, expected marker 0x{current:08x}")
                    words.append(word)
                    current = None
    return words


def decode_ides(path):
    frames = []
    with Path(path).open(newline="") as fh:
        for row in csv.DictReader(fh):
            frame = int(row["frame"])
            value = int(row["channel_major_hex"], 16)
            trigger = int(row["trigger"])
            expected = 0
            for ch in range(16):
                expected |= pattern_byte(frame, ch) << (ch * 8)
            if value != expected:
                raise AssertionError(f"IDES frame {frame}: got 0x{value:032x}, expected 0x{expected:032x}")
            if trigger != (1 if frame == 10 else 0):
                raise AssertionError(f"IDES trigger mismatch on frame {frame}: {trigger}")
            frames.append((frame, value, trigger))
    return frames


def decode_parlio(path):
    words = []
    with Path(path).open(newline="") as fh:
        for row in csv.DictReader(fh):
            words.append(int(row["word_hex"], 16))
    events = []
    i = 0
    while i < len(words):
        hdr = words[i]
        if hdr == 0xF001:
            events.append(("trigger",))
            i += 1
            continue
        if i + 1 >= len(words):
            raise AssertionError(f"PARLIO dangling header 0x{hdr:04x}")
        valw = words[i + 1]
        if hdr >> 12 != 0xA or valw >> 8 != 0x5A:
            raise AssertionError(f"PARLIO bad pair 0x{hdr:04x} 0x{valw:04x}")
        events.append(("record", (hdr >> 8) & 0xF, ((hdr >> 2) & 0x3F) + 1, valw & 0xFF))
        i += 2
    return events


def decode_swj(path):
    swd = []
    jtag = []
    jtag_begin = None
    with Path(path).open(newline="") as fh:
        for row in csv.DictReader(fh):
            event = row["event"]
            if event == "swd_bit":
                swd.append(int(row["a"]))
            elif event == "jtag_begin":
                jtag_begin = (int(row["a"], 16), int(row["b"], 16))
            elif event == "jtag_bit":
                jtag.append((int(row["a"]), int(row["b"]), int(row["c"])))
    swd_word = sum(bit << idx for idx, bit in enumerate(swd[:16]))
    if len(jtag) != 21:
        raise AssertionError(f"JTAG bit count mismatch: {len(jtag)}")
    if jtag[:3] != [(1, 0, 1), (0, 0, 1), (0, 0, 1)]:
        raise AssertionError(f"JTAG TAP entry mismatch: {jtag[:3]}")
    if jtag[19:] != [(1, 0, 1), (0, 0, 1)]:
        raise AssertionError(f"JTAG TAP exit mismatch: {jtag[19:]}")
    jtag_shift = jtag[3:19]
    jtag_tms = sum(tms << idx for idx, (tms, _tdi, _tdo) in enumerate(jtag_shift))
    jtag_tdi = sum(tdi << idx for idx, (_tms, tdi, _tdo) in enumerate(jtag_shift))
    jtag_tdo = sum(tdo << idx for idx, (_tms, _tdi, tdo) in enumerate(jtag_shift))
    return swd_word, jtag_begin, jtag_tms, jtag_tdi, jtag_tdo


def main(argv):
    if len(argv) != 2:
        raise SystemExit("usage: decode_protocol_trace.py <reports/sim>")
    base = Path(argv[1])
    spi = decode_spi(base / "protocol_spi.csv")
    ides = decode_ides(base / "protocol_ides8.csv")
    parlio = decode_parlio(base / "protocol_parlio.csv")
    swd_word, jtag_begin, jtag_tms, jtag_tdi, jtag_tdo = decode_swj(base / "protocol_swj.csv")

    if spi != [0x1000003C, 0x2003FFFF, 0x8000A5C3, 0xA00035F0]:
        raise AssertionError(f"SPI words mismatch: {[hex(x) for x in spi]}")
    if len(ides) != 32:
        raise AssertionError(f"IDES frame count mismatch: {len(ides)}")
    if parlio != expected_events():
        for idx, (got, exp) in enumerate(zip(parlio, expected_events())):
            if got != exp:
                raise AssertionError(f"PARLIO event {idx}: got {got}, expected {exp}")
        raise AssertionError(f"PARLIO event count got {len(parlio)}, expected {len(expected_events())}")
    if swd_word != 0xA5C3:
        raise AssertionError(f"SWD decoded 0x{swd_word:04x}")
    if jtag_begin != (0x35F0, 0xC33C):
        raise AssertionError(f"JTAG begin marker mismatch: {jtag_begin}")
    if jtag_tms != 0x8000 or jtag_tdi != 0xC33C or jtag_tdo != (0xC33C ^ 0xFFFF):
        raise AssertionError(
            f"JTAG decoded tms=0x{jtag_tms:04x} tdi=0x{jtag_tdi:04x} tdo=0x{jtag_tdo:04x}"
        )

    print("PASS protocol trace decode: SPI, IDES8-equivalent, SWD, JTAG, RLE/PARLIO")


if __name__ == "__main__":
    main(sys.argv)
