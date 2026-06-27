#!/usr/bin/env python3
import csv
import struct
import sys
import zipfile
from pathlib import Path


def rows_to_samples(csv_path):
    samples = []
    clk = 0
    with Path(csv_path).open(newline="") as fh:
        for row in csv.DictReader(fh):
            word = int(row["word_hex"], 16)
            for clk in (0, 1):
                sample = clk | (1 << 1)
                for bit in range(16):
                    sample |= ((word >> bit) & 1) << (bit + 2)
                samples.append(sample)
        samples.append(0)
    return samples


def write_sr(csv_path, sr_path):
    samples = rows_to_samples(csv_path)
    payload = b"".join(struct.pack("<I", s) for s in samples)
    metadata = [
        "[global]",
        "sigrok version=0.5.2",
        "",
        "[device 1]",
        "capturefile=logic-1",
        "total probes=18",
        "samplerate=1 MHz",
        "total analog=0",
        "unitsize=4",
        "probe1=pclk",
        "probe2=valid",
    ]
    metadata += [f"probe{idx + 3}=data{idx}" for idx in range(16)]
    metadata.append("")
    with zipfile.ZipFile(sr_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("version", "2\n")
        zf.writestr("metadata", "\n".join(metadata))
        zf.writestr("logic-1-1", payload)


def main(argv):
    if len(argv) != 3:
        raise SystemExit("usage: csv_words_to_sr.py <words.csv> <out.sr>")
    write_sr(argv[1], argv[2])
    print(argv[2])


if __name__ == "__main__":
    main(sys.argv)
