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
    return out


def frame_to_samples(frame):
    samples = []
    for bit_idx in range(8):
        word = 0
        for ch, byte in enumerate(frame):
            if (byte >> bit_idx) & 1:
                word |= 1 << ch
        samples.append(word)
    return samples


def verify_counter_frames(frames):
    samples = []
    for frame in frames:
        samples.extend(frame_to_samples(frame))
    if not samples:
        raise ValueError("empty sample list")
    for idx in range(1, len(samples)):
        expected = (samples[idx - 1] + 1) & 0xFFFF
        if samples[idx] != expected:
            raise ValueError(
                f"counter discontinuity sample {idx}: 0x{samples[idx - 1]:04x} -> 0x{samples[idx]:04x}, expected 0x{expected:04x}"
            )
    return samples[0], samples[-1], len(samples)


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
        first, last, sample_count = verify_counter_frames(frame_data)
        packets.append(
            {
                "seq": seq,
                "type": packet_type,
                "frames": frames,
                "flags": flags,
                "payload_len": payload_len,
                "first": first,
                "last": last,
                "sample_count": sample_count,
            }
        )
        i = end
    return packets


def main(argv):
    if len(argv) != 2:
        raise SystemExit("usage: verify_1g4b_selftest_stream.py <parallel8.csv>")
    packets = parse_packets(read_bytes(argv[1]))
    if len(packets) < 2:
        raise SystemExit(f"FAIL expected at least 2 packets, got {len(packets)}")
    raw_count = sum(1 for packet in packets if packet["type"] == TYPE_RAW)
    if raw_count == 0:
        raise SystemExit("FAIL expected at least one RAW packet")
    print(
        "PASS 1g4b selftest packets={} raw={} first_seq={} last_seq={} first_sample=0x{:04x} last_sample=0x{:04x} samples={}".format(
            len(packets),
            raw_count,
            packets[0]["seq"],
            packets[-1]["seq"],
            packets[0]["first"],
            packets[-1]["last"],
            sum(packet["sample_count"] for packet in packets),
        )
    )


if __name__ == "__main__":
    main(sys.argv)
