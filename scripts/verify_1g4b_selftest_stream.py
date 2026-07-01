#!/usr/bin/env python3
import csv
import sys
from pathlib import Path


SYNC = [0x55, 0xAA, 0x4C]
TYPE_RAW = 0x00
TYPE_MIX = 0x02
TYPE_RAW16 = 0x03
TYPE_MIX16 = 0x04
EXPECTED_1G_MIX_MASK = 0xFE0F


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


def payload_words(payload):
    if len(payload) & 1:
        raise ValueError(f"16-bit payload has odd byte length {len(payload)}")
    return [payload[i] | (payload[i + 1] << 8) for i in range(0, len(payload), 2)]


def reconstruct_raw16(payload, frames):
    if frames & 1:
        raise ValueError(f"RAW16 frame count must be even, got {frames}")
    units = frames // 2
    words = payload_words(payload)
    expected = units * 16
    if len(words) != expected:
        raise ValueError(f"RAW16 payload words {len(words)} != {expected}")
    out = [[0 for _ in range(16)] for _ in range(frames)]
    pos = 0
    for unit_idx in range(units):
        for ch in range(16):
            word = words[pos]
            pos += 1
            out[unit_idx * 2][ch] = word & 0xFF
            out[unit_idx * 2 + 1][ch] = (word >> 8) & 0xFF
    return out


def reconstruct_mix(payload, frames):
    if len(payload) < 2:
        raise ValueError("MIX payload missing channel mask")
    mask = payload[0] | (payload[1] << 8)
    pos_in = 2
    out = [[None for _ in range(16)] for _ in range(frames)]
    record_counts = [0] * 16
    for ch in range(16):
        frame_pos = 0
        if (mask >> ch) & 1:
            if pos_in >= len(payload):
                raise ValueError(f"MIX channel {ch} missing RLE count")
            record_count = payload[pos_in]
            pos_in += 1
            record_counts[ch] = record_count
            for _ in range(record_count):
                if pos_in + 2 > len(payload):
                    raise ValueError(f"MIX channel {ch} truncated RLE record")
                run_len = payload[pos_in]
                value = payload[pos_in + 1]
                pos_in += 2
                if run_len == 0:
                    raise ValueError(f"MIX channel {ch} has zero-length RLE record")
                if frame_pos + run_len > frames:
                    raise ValueError(f"MIX channel {ch} overruns frame count")
                for j in range(run_len):
                    out[frame_pos + j][ch] = value
                frame_pos += run_len
        else:
            if pos_in + frames > len(payload):
                raise ValueError(f"MIX channel {ch} truncated RAW bytes")
            for frame_idx in range(frames):
                out[frame_idx][ch] = payload[pos_in + frame_idx]
            pos_in += frames
            frame_pos = frames
        if frame_pos != frames:
            raise ValueError(f"MIX channel {ch} reconstructed {frame_pos}/{frames} frames")
    if pos_in != len(payload):
        raise ValueError(f"MIX payload has {len(payload) - pos_in} trailing bytes")
    return out, mask, record_counts


def reconstruct_mix16(payload, frames):
    if frames & 1:
        raise ValueError(f"MIX16 frame count must be even, got {frames}")
    units = frames // 2
    words = payload_words(payload)
    if not words:
        raise ValueError("MIX16 payload missing channel mask")
    mask = words[0]
    pos_in = 1
    out = [[None for _ in range(16)] for _ in range(frames)]
    record_counts = [0] * 16
    raw_channels = []
    for ch in range(16):
        if (mask >> ch) & 1:
            if pos_in >= len(words):
                raise ValueError(f"MIX16 channel {ch} missing RLE count")
            record_count = words[pos_in]
            pos_in += 1
            record_counts[ch] = record_count
            unit_pos = 0
            for _ in range(record_count):
                if pos_in + 2 > len(words):
                    raise ValueError(f"MIX16 channel {ch} truncated RLE record")
                run_units = words[pos_in]
                value = words[pos_in + 1]
                pos_in += 2
                if run_units == 0:
                    raise ValueError(f"MIX16 channel {ch} has zero-length RLE record")
                if unit_pos + run_units > units:
                    raise ValueError(f"MIX16 channel {ch} overruns unit count")
                for unit_idx in range(unit_pos, unit_pos + run_units):
                    out[unit_idx * 2][ch] = value & 0xFF
                    out[unit_idx * 2 + 1][ch] = (value >> 8) & 0xFF
                unit_pos += run_units
            if unit_pos != units:
                raise ValueError(f"MIX16 channel {ch} reconstructed {unit_pos}/{units} units")
        else:
            raw_channels.append(ch)
    for unit_idx in range(units):
        for ch in raw_channels:
            if pos_in >= len(words):
                raise ValueError(f"MIX16 unit {unit_idx} channel {ch} truncated RAW word")
            value = words[pos_in]
            pos_in += 1
            out[unit_idx * 2][ch] = value & 0xFF
            out[unit_idx * 2 + 1][ch] = (value >> 8) & 0xFF
    if pos_in != len(words):
        raise ValueError(f"MIX16 payload has {len(words) - pos_in} trailing words")
    return out, mask, record_counts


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
        mix_mask = None
        record_counts = None
        if packet_type == TYPE_RAW:
            frame_data = reconstruct_raw(payload, frames)
        elif packet_type == TYPE_MIX:
            frame_data, mix_mask, record_counts = reconstruct_mix(payload, frames)
        elif packet_type == TYPE_RAW16:
            frame_data = reconstruct_raw16(payload, frames)
        elif packet_type == TYPE_MIX16:
            frame_data, mix_mask, record_counts = reconstruct_mix16(payload, frames)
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
                "mix_mask": mix_mask if packet_type in (TYPE_MIX, TYPE_MIX16) else None,
                "record_counts": record_counts if packet_type in (TYPE_MIX, TYPE_MIX16) else None,
                "first": first,
                "last": last,
                "sample_count": sample_count,
            }
        )
        i = end
    return packets


def main(argv):
    if len(argv) not in (2, 3):
        raise SystemExit("usage: verify_1g4b_selftest_stream.py <parallel8.csv> [raw|mix|rle|any]")
    expected_type = argv[2] if len(argv) == 3 else "any"
    if expected_type == "rle":
        expected_type = "mix"
    if expected_type not in ("raw", "mix", "any"):
        raise SystemExit(f"unknown expected packet type: {expected_type}")
    packets = parse_packets(read_bytes(argv[1]))
    if len(packets) < 1:
        raise SystemExit(f"FAIL expected at least 1 packet, got {len(packets)}")
    raw_count = sum(1 for packet in packets if packet["type"] in (TYPE_RAW, TYPE_RAW16))
    mix_count = sum(1 for packet in packets if packet["type"] in (TYPE_MIX, TYPE_MIX16))
    if expected_type == "raw" and raw_count != len(packets):
        raise SystemExit(f"FAIL expected all RAW packets, got raw={raw_count} mix={mix_count}")
    if expected_type == "mix":
        if mix_count != len(packets):
            raise SystemExit(f"FAIL expected all MIX packets, got raw={raw_count} mix={mix_count}")
        if packets[0]["mix_mask"] != EXPECTED_1G_MIX_MASK:
            raise SystemExit(
                "FAIL expected 1G mix mask 0x{:04x}, got 0x{:04x}".format(
                    EXPECTED_1G_MIX_MASK, packets[0]["mix_mask"]
                )
            )
    print(
        "PASS 1g4b selftest packets={} raw={} mix={} first_seq={} last_seq={} first_sample=0x{:04x} last_sample=0x{:04x} samples={}".format(
            len(packets),
            raw_count,
            mix_count,
            packets[0]["seq"],
            packets[-1]["seq"],
            packets[0]["first"],
            packets[-1]["last"],
            sum(packet["sample_count"] for packet in packets),
        )
    )


if __name__ == "__main__":
    main(sys.argv)
