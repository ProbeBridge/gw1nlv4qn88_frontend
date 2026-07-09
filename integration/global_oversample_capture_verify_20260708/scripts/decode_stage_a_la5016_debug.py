#!/usr/bin/env python3
import argparse
import csv
import json
import re
import zipfile
from pathlib import Path


def parse_metadata(text):
    result = {}
    for line in text.splitlines():
        if "=" not in line:
            continue
        key, value = line.split("=", 1)
        result[key.strip()] = value.strip()
    return result


def read_sr_samples(path):
    with zipfile.ZipFile(path, "r") as zf:
        metadata = parse_metadata(zf.read("metadata").decode("utf-8", errors="replace"))
        unitsize = int(metadata.get("unitsize", "2"), 0)
        logic_files = []
        for name in zf.namelist():
            match = re.fullmatch(r"logic-1-(\d+)", name)
            if match:
                logic_files.append((int(match.group(1)), name))
        if not logic_files:
            raise ValueError(f"no logic-1-* payload in {path}")
        payload = b"".join(zf.read(name) for _, name in sorted(logic_files))

    if len(payload) % unitsize != 0:
        payload = payload[: len(payload) - (len(payload) % unitsize)]
    samples = [
        int.from_bytes(payload[index : index + unitsize], "little")
        for index in range(0, len(payload), unitsize)
    ]
    return metadata, samples


def bit(value, index):
    return (value >> index) & 1


def decode_payload(words):
    payload = [word & 0x03FF for word in words]
    w1 = payload[1]
    w2 = payload[2]
    w3 = payload[3]
    w6 = payload[6]
    return {
        "frame_counter": payload[0],
        "stage_error": bit(w1, 9),
        "desc_full": bit(w1, 8),
        "desc_empty": bit(w1, 7),
        "desc_latched_valid": bit(w1, 6),
        "desc_rd_valid": bit(w1, 5),
        "desc_wr_en": bit(w1, 4),
        "raw_wr_en": bit(w1, 3),
        "ila_armed": bit(w1, 2),
        "ila_done": bit(w1, 1),
        "ila_triggered": bit(w1, 0),
        "capture_active": bit(w2, 9),
        "byte_valid_to_ring": (w2 >> 5) & 0x0F,
        "wrq_level": (w2 >> 1) & 0x0F,
        "desc_emit_count_lsb": bit(w2, 0),
        "raw_wr_en_w3": bit(w3, 9),
        "raw_wr_addr": w3 & 0x01FF,
        "desc_wr_count": payload[4],
        "raw_wr_count": payload[5],
        "desc_latch_count": (w6 >> 5) & 0x1F,
        "stage_start_count": w6 & 0x1F,
        "slot_busy_low10": payload[7],
    }


def collect_frames(samples, max_frames=None):
    frames = []
    current = []
    current_start = None
    prev_sck = bit(samples[0], 0) if samples else 0
    prev_cs_n = bit(samples[0], 1) if samples else 1

    for sample_index, sample in enumerate(samples):
        sck = bit(sample, 0)
        cs_n = bit(sample, 1)
        if prev_cs_n == 0 and cs_n == 1:
            if current:
                frames.append((current_start, current))
                if max_frames is not None and len(frames) >= max_frames:
                    break
            current = []
            current_start = None
        if prev_sck == 0 and sck == 1 and cs_n == 0:
            word = (sample >> 2) & 0x3FFF
            if current_start is None:
                current_start = sample_index
            current.append(word)
        prev_sck = sck
        prev_cs_n = cs_n

    if current and (max_frames is None or len(frames) < max_frames):
        frames.append((current_start, current))
    return frames


def decode_frames(frames):
    decoded = []
    for frame_index, (sample_index, words) in enumerate(frames):
        if len(words) != 8:
            decoded.append({
                "frame_index": frame_index,
                "sample_index": sample_index,
                "valid": 0,
                "word_count": len(words),
                "raw_words": [f"0x{word:04x}" for word in words],
            })
            continue
        tags = [(word >> 10) & 0x0F for word in words]
        valid = tags == list(range(8))
        item = {
            "frame_index": frame_index,
            "sample_index": sample_index,
            "valid": 1 if valid else 0,
            "word_count": len(words),
            "raw_words": [f"0x{word:04x}" for word in words],
        }
        item.update(decode_payload(words))
        decoded.append(item)
    return decoded


def write_csv(path, rows):
    if not rows:
        return
    fieldnames = sorted({key for row in rows for key in row.keys() if key != "raw_words"})
    fieldnames.append("raw_words")
    with path.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=fieldnames)
        writer.writeheader()
        for row in rows:
            out = dict(row)
            out["raw_words"] = " ".join(row.get("raw_words", []))
            writer.writerow(out)


def main():
    parser = argparse.ArgumentParser(description="Decode Stage-A 14-lane LA5016 debug bus from sigrok .sr")
    parser.add_argument("sr", type=Path)
    parser.add_argument("--out-prefix", type=Path)
    parser.add_argument("--max-frames", type=int, default=None)
    parser.add_argument("--no-json", action="store_true", help="write CSV only and skip the large JSON dump")
    args = parser.parse_args()

    prefix = args.out_prefix or args.sr.with_suffix("")
    metadata, samples = read_sr_samples(args.sr)
    frames = collect_frames(samples, max_frames=args.max_frames)
    decoded = decode_frames(frames)

    csv_path = prefix.with_suffix(".stage_a_bus.csv")
    json_path = prefix.with_suffix(".stage_a_bus.json")
    write_csv(csv_path, decoded)
    if not args.no_json:
        with json_path.open("w", encoding="utf-8") as f:
            json.dump({
                "input": str(args.sr),
                "metadata": metadata,
                "sample_count": len(samples),
                "frame_count": len(decoded),
                "valid_frame_count": sum(1 for row in decoded if row.get("valid")),
                "frames": decoded,
            }, f, indent=2)

    valid = sum(1 for row in decoded if row.get("valid"))
    print(f"decoded frames={len(decoded)} valid={valid} samples={len(samples)}")
    print(f"csv={csv_path}")
    if args.no_json:
        print("json=skipped")
    else:
        print(f"json={json_path}")


if __name__ == "__main__":
    main()
