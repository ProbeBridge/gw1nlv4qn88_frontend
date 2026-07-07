#!/usr/bin/env python3
import csv
import json
import struct
import sys
import zipfile
from pathlib import Path


def write_sr(sr_path, probes, samples, samplerate="100 MHz"):
    payload = b"".join(struct.pack("<I", sample) for sample in samples)
    metadata = [
        "[global]",
        "sigrok version=0.5.2",
        "",
        "[device 1]",
        "capturefile=logic-1",
        f"total probes={len(probes)}",
        f"samplerate={samplerate}",
        "total analog=0",
        "unitsize=4",
    ]
    metadata += [f"probe{idx + 1}={name}" for idx, name in enumerate(probes)]
    metadata.append("")
    with zipfile.ZipFile(sr_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("version", "2\n")
        zf.writestr("metadata", "\n".join(metadata))
        zf.writestr("logic-1-1", payload)


def write_parallel_decoder_json(path, label):
    decoder = {
        "id": "parallel",
        "channel": [{"clk": 0}] + [{f"d{i}": i + 1} for i in range(8)],
        "options": {
            "clock_edge": "rising",
            "wordsize": 1,
            "endianness": "little",
        },
        "version": 2,
        "label": label,
        "stacked decoders": [],
        "view_index": 0,
        "show": {
            "parallel": True,
            "items": True,
            "words": True,
        },
    }
    path.write_text(json.dumps([decoder], indent=2), encoding="utf-8")


def lane_samples(values):
    samples = []
    for value in values:
        base = value << 1
        samples.append(base)
        samples.append(base | 1)
    samples.append(0)
    return samples


def main(argv):
    if len(argv) != 4:
        raise SystemExit("usage: parallel16_words_to_parallel8_sr.py <words.csv> <out-dir> <prefix>")
    csv_path = Path(argv[1])
    out_dir = Path(argv[2])
    prefix = argv[3]
    out_dir.mkdir(parents=True, exist_ok=True)

    lane0 = []
    lane1 = []
    with csv_path.open(newline="") as fh:
        for row in csv.DictReader(fh):
            lane0.append(int(row["lane0_hex"], 16))
            lane1.append(int(row["lane1_hex"], 16))

    probes = ["clk"] + [f"d{i}" for i in range(8)]
    write_sr(out_dir / f"{prefix}_lane0.sr", probes, lane_samples(lane0))
    write_sr(out_dir / f"{prefix}_lane1.sr", probes, lane_samples(lane1))
    write_parallel_decoder_json(out_dir / f"{prefix}_parallel8_decoder.json", "CSI2 lane parallel8")
    print(out_dir / f"{prefix}_lane0.sr")
    print(out_dir / f"{prefix}_lane1.sr")


if __name__ == "__main__":
    main(sys.argv)
