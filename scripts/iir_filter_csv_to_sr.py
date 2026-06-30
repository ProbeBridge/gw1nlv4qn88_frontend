#!/usr/bin/env python3
import csv
import struct
import sys
import zipfile
from pathlib import Path


PROBES = (
    ["clk"] +
    [f"ch0_in_b{i}" for i in range(8)] +
    [f"ch0_out_b{i}" for i in range(8)] +
    [f"ch1_out_b{i}" for i in range(8)] +
    [f"ch2_out_b{i}" for i in range(8)] +
    [f"ch3_in_b{i}" for i in range(8)] +
    [f"ch3_out_b{i}" for i in range(8)]
)


def add_byte(sample, offset, value):
    for bit in range(8):
        if (value >> bit) & 1:
            sample |= 1 << (offset + bit)
    return sample


def row_sample(row):
    sample = 0
    sample = add_byte(sample, 1, int(row["ch0_in"], 16))
    sample = add_byte(sample, 9, int(row["ch0_out"], 16))
    sample = add_byte(sample, 17, int(row["ch1_out"], 16))
    sample = add_byte(sample, 25, int(row["ch2_out"], 16))
    sample = add_byte(sample, 33, int(row["ch3_in"], 16))
    sample = add_byte(sample, 41, int(row["ch3_out"], 16))
    return sample


def write_sr(sr_path, samples, samplerate="125 MHz"):
    payload = b"".join(struct.pack("<Q", sample) for sample in samples)
    metadata = [
        "[global]",
        "sigrok version=0.5.2",
        "",
        "[device 1]",
        "capturefile=logic-1",
        f"total probes={len(PROBES)}",
        f"samplerate={samplerate}",
        "total analog=0",
        "unitsize=8",
    ]
    metadata += [f"probe{idx + 1}={name}" for idx, name in enumerate(PROBES)]
    metadata.append("")
    with zipfile.ZipFile(sr_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("version", "2\n")
        zf.writestr("metadata", "\n".join(metadata))
        zf.writestr("logic-1-1", payload)


def main(argv):
    if len(argv) != 3:
        raise SystemExit("usage: iir_filter_csv_to_sr.py <iir_glitch_filter.csv> <out.sr>")
    csv_path = Path(argv[1])
    sr_path = Path(argv[2])
    sr_path.parent.mkdir(parents=True, exist_ok=True)
    samples = []
    with csv_path.open(newline="") as fh:
        for row in csv.DictReader(fh):
            sample = row_sample(row)
            samples.append(sample)
            samples.append(sample | 1)
    samples.append(0)
    write_sr(sr_path, samples)
    print(sr_path)


if __name__ == "__main__":
    main(sys.argv)
