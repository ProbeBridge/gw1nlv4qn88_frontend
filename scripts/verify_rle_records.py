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
        trigger = frame == 10
        if trigger:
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


def read_events(path):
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
            raise AssertionError(f"missing value word after header at word {i}: 0x{hdr:04x}")
        valw = words[i + 1]
        if hdr >> 12 != 0xA:
            raise AssertionError(f"bad header magic at word {i}: 0x{hdr:04x}")
        if valw >> 8 != 0x5A:
            raise AssertionError(f"bad value magic at word {i + 1}: 0x{valw:04x}")
        ch = (hdr >> 8) & 0xF
        run = ((hdr >> 2) & 0x3F) + 1
        value = valw & 0xFF
        events.append(("record", ch, run, value))
        i += 2
    return events


def main(argv):
    if len(argv) != 2:
        raise SystemExit("usage: verify_rle_records.py <words.csv>")
    got = read_events(argv[1])
    exp = expected_events()
    if got != exp:
        for idx, (g, e) in enumerate(zip(got, exp)):
            if g != e:
                raise AssertionError(f"event {idx}: got {g}, expected {e}")
        raise AssertionError(f"event count got {len(got)}, expected {len(exp)}")
    records = sum(1 for event in got if event[0] == "record")
    triggers = sum(1 for event in got if event[0] == "trigger")
    print(f"PASS RLE events: {records} records, {triggers} trigger marks")


if __name__ == "__main__":
    main(sys.argv)
