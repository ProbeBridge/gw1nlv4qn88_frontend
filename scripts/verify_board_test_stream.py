#!/usr/bin/env python3
import csv
import sys
from pathlib import Path


SYNC = [0x55, 0xAA, 0x4C]
TYPE_RAW = 0x00
TYPE_RLE = 0x02


def read_bytes(path):
    values = []
    with Path(path).open(newline="") as fh:
        for row in csv.DictReader(fh):
            values.append(int(row["byte_hex"], 16))
    return values


def reconstruct_raw(payload, frames):
    expected = frames * 16
    if len(payload) != expected:
        raise ValueError(f"RAW payload length {len(payload)} != {expected}")
    return [payload[i * 16:(i + 1) * 16] for i in range(frames)]


def reconstruct_rle(payload, frames):
    if len(payload) % 3 != 0:
        raise ValueError(f"RLE payload length {len(payload)} is not record-aligned")
    out = [[None for _ in range(16)] for _ in range(frames)]
    pos = [0] * 16
    for i in range(0, len(payload), 3):
        ch = payload[i] & 0x0F
        run_len = payload[i + 1]
        value = payload[i + 2]
        if run_len == 0:
            raise ValueError(f"zero-length RLE record at byte {i}")
        if pos[ch] + run_len > frames:
            raise ValueError(f"RLE channel {ch} overruns frame count")
        for j in range(run_len):
            out[pos[ch] + j][ch] = value
        pos[ch] += run_len
    for ch, count in enumerate(pos):
        if count != frames:
            raise ValueError(f"RLE channel {ch} reconstructed {count}/{frames} frames")
    for frame_idx, frame in enumerate(out):
        for ch, value in enumerate(frame):
            if value is None:
                raise ValueError(f"RLE frame {frame_idx} channel {ch} missing")
    return out


def verify_counter_frames(frames):
    if not frames:
        raise ValueError("empty frame list")
    values = []
    for frame_idx, frame in enumerate(frames):
        word = 0
        for ch, byte in enumerate(frame):
            if byte == 0xFF:
                word |= 1 << ch
            elif byte != 0x00:
                raise ValueError(f"frame {frame_idx} channel {ch} unexpected byte 0x{byte:02x}")
        values.append(word)
    for idx in range(1, len(values)):
        if values[idx] != ((values[idx - 1] + 1) & 0xFFFF):
            raise ValueError(
                f"counter discontinuity frame {idx}: 0x{values[idx - 1]:04x} -> 0x{values[idx]:04x}"
            )
    return values[0], values[-1]


def parse_packets(values):
    packets = []
    i = 0
    while i + 10 <= len(values):
        if values[i:i + 3] != SYNC:
            i += 1
            continue
        packet_type = values[i + 3]
        seq = values[i + 4] | (values[i + 5] << 8)
        frames = values[i + 6]
        flags = values[i + 7]
        payload_len = values[i + 8] | (values[i + 9] << 8)
        start = i + 10
        end = start + payload_len
        if end > len(values):
            break
        payload = values[start:end]
        if packet_type == TYPE_RAW:
            frame_data = reconstruct_raw(payload, frames)
        elif packet_type == TYPE_RLE:
            frame_data = reconstruct_rle(payload, frames)
        else:
            raise ValueError(f"unknown packet type 0x{packet_type:02x} at byte {i}")
        first, last = verify_counter_frames(frame_data)
        packets.append(
            {
                "seq": seq,
                "type": packet_type,
                "frames": frames,
                "flags": flags,
                "payload_len": payload_len,
                "first": first,
                "last": last,
            }
        )
        i = end
    return packets


def main(argv):
    if len(argv) != 2:
        raise SystemExit("usage: verify_board_test_stream.py <parallel8.csv>")
    packets = parse_packets(read_bytes(argv[1]))
    if len(packets) < 2:
        raise SystemExit(f"FAIL expected at least 2 packets, got {len(packets)}")
    rle_count = sum(1 for packet in packets if packet["type"] == TYPE_RLE)
    if rle_count == 0:
        raise SystemExit("FAIL expected at least one RLE packet")
    print(
        "PASS board stream packets={} rle={} first_seq={} last_seq={} first_counter=0x{:04x} last_counter=0x{:04x}".format(
            len(packets),
            rle_count,
            packets[0]["seq"],
            packets[-1]["seq"],
            packets[0]["first"],
            packets[-1]["last"],
        )
    )


if __name__ == "__main__":
    main(sys.argv)
