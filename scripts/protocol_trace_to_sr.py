#!/usr/bin/env python3
import csv
import struct
import sys
import zipfile
from pathlib import Path


def write_sr(sr_path, probes, samples, samplerate="1 MHz", unitsize=1):
    payload = bytes(samples) if unitsize == 1 else b"".join(struct.pack("<I", s) for s in samples)
    metadata = [
        "[global]",
        "sigrok version=0.5.2",
        "",
        "[device 1]",
        "capturefile=logic-1",
        f"total probes={len(probes)}",
        f"samplerate={samplerate}",
        "total analog=0",
        f"unitsize={unitsize}",
    ]
    metadata += [f"probe{idx + 1}={name}" for idx, name in enumerate(probes)]
    metadata.append("")
    with zipfile.ZipFile(sr_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("version", "2\n")
        zf.writestr("metadata", "\n".join(metadata))
        zf.writestr("logic-1-1", payload)


def make_parlio(base):
    rows = list(csv.DictReader((base / "protocol_parlio.csv").open()))
    lo_samples = []
    hi_samples = []
    for row in rows:
        word = int(row["word_hex"], 16)
        lo = word & 0xFF
        hi = (word >> 8) & 0xFF
        lo_samples += [lo << 1, (lo << 1) | 0x1]
        hi_samples += [hi << 1, (hi << 1) | 0x1]
    write_sr(base / "protocol_parlio_lo.sr", ["clk"] + [f"d{i}" for i in range(8)], lo_samples, unitsize=4)
    write_sr(base / "protocol_parlio_hi.sr", ["clk"] + [f"d{i}" for i in range(8)], hi_samples, unitsize=4)


def make_ides(base):
    for ch in range(16):
        samples = []
        with (base / "protocol_ides8.csv").open(newline="") as fh:
            for row in csv.DictReader(fh):
                channel_major = int(row["channel_major_hex"], 16)
                byte = (channel_major >> (ch * 8)) & 0xFF
                samples += [byte << 1, (byte << 1) | 0x1]
        write_sr(base / f"protocol_ides8_ch{ch:02d}.sr", ["pclk"] + [f"d{i}" for i in range(8)], samples, unitsize=4)


def make_spi(base):
    samples = []
    cs = 1
    clk = 0
    mosi = 0
    miso = 0
    with (base / "protocol_spi.csv").open(newline="") as fh:
        for row in csv.DictReader(fh):
            if row["event"] == "begin":
                cs = 0
                samples.append(clk | (miso << 1) | (mosi << 2) | (cs << 3))
            elif row["event"] == "bit":
                mosi = int(row["value"])
                clk = 0
                samples.append(clk | (miso << 1) | (mosi << 2) | (cs << 3))
                clk = 1
                samples.append(clk | (miso << 1) | (mosi << 2) | (cs << 3))
                clk = 0
                samples.append(clk | (miso << 1) | (mosi << 2) | (cs << 3))
                # Deassert CS after every 32-bit command.
                if len(samples) >= 96 and (len([s for s in samples if (s & 1)]) % 32) == 0:
                    pass
            if row["event"] == "begin" and len(samples) > 1:
                samples[-2] |= 0x8
        samples.append(0x8)
    write_sr(base / "protocol_spi.sr", ["clk", "miso", "mosi", "cs"], samples)


def make_swj(base):
    swd_samples = []
    jtag_samples = []
    swclk = swdio = tms = tdi = tdo = 0
    with (base / "protocol_swj.csv").open(newline="") as fh:
        for row in csv.DictReader(fh):
            if row["event"] == "swd_bit":
                swdio = int(row["a"])
                swd_samples += [swdio, swdio | 0x1, swdio]
            elif row["event"] == "jtag_bit":
                tms, tdi, tdo = int(row["a"]), int(row["b"]), int(row["c"])
                value = tdi | (tdo << 1) | (0 << 2) | (tms << 3)
                jtag_samples += [value, value | 0x4, value]
    write_sr(base / "protocol_swd.sr", ["swclk", "swdio"], swd_samples or [0])
    write_sr(base / "protocol_jtag.sr", ["tdi", "tdo", "tck", "tms"], jtag_samples or [0])


def main(argv):
    if len(argv) != 2:
        raise SystemExit("usage: protocol_trace_to_sr.py <reports/sim>")
    base = Path(argv[1])
    make_spi(base)
    make_ides(base)
    make_parlio(base)
    make_swj(base)


if __name__ == "__main__":
    main(sys.argv)
