#!/usr/bin/env python3
import csv
import json
import struct
import sys
import zipfile
from pathlib import Path


def write_sr(sr_path, probes, samples, samplerate="25 MHz"):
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


def main(argv):
    if len(argv) != 3:
        raise SystemExit("usage: lv4_parlio_csv_to_sr.py <parlio.csv> <out-dir>")
    csv_path = Path(argv[1])
    out_dir = Path(argv[2])
    out_dir.mkdir(parents=True, exist_ok=True)

    lo_samples = []
    hi_samples = []
    with csv_path.open(newline="") as fh:
        for row in csv.DictReader(fh):
            word = int(row["word_hex"], 16)
            lo = word & 0xFF
            hi = (word >> 8) & 0xFF
            lo_samples += [lo << 1, (lo << 1) | 1]
            hi_samples += [hi << 1, (hi << 1) | 1]

    probes = ["clk"] + [f"d{i}" for i in range(8)]
    write_sr(out_dir / "lv4_skeleton_parlio_lo.sr", probes, lo_samples)
    write_sr(out_dir / "lv4_skeleton_parlio_hi.sr", probes, hi_samples)
    write_parallel_decoder_json(out_dir / "parallel8_decoder.json", "PARLIO parallel8")


if __name__ == "__main__":
    main(sys.argv)
