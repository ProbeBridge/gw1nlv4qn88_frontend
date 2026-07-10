#!/usr/bin/env python3
"""Verify SPI-programmed PLL plus 16ch block statistics through SPI readback."""

from __future__ import annotations

import argparse
import csv
import json
import sys
import time
from datetime import datetime
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
INTEGRATION_ROOT = ROOT.parent
REPO_ROOT = INTEGRATION_ROOT.parents[1]
PLL_HELPER_DIR = INTEGRATION_ROOT / "scripts"
sys.path.insert(0, str(PLL_HELPER_DIR))

from verify_spi_pll_sdiv4_direct_dslogic import (  # type: ignore
    DEFAULT_HBPROBE_TOOLS,
    PROFILES,
    configure_profile,
    load_hbprobe_spi,
    parse_rate,
    reg_read8,
    reg_write8,
)


def parse_int(text: str) -> int:
    return int(text, 0)


def read_stat_channel(spi, dev, channel: int) -> dict:
    base = 0x80 + channel * 8
    seq = reg_read8(spi, dev, base + 0)
    run_count = reg_read8(spi, dev, base + 1)
    rle_low = reg_read8(spi, dev, base + 2)
    rle_high = reg_read8(spi, dev, base + 3) & 0x01
    payload_low = reg_read8(spi, dev, base + 4)
    flags = reg_read8(spi, dev, base + 5)
    last_byte = reg_read8(spi, dev, base + 6)
    live_count = reg_read8(spi, dev, base + 7) & 0x7F
    return {
        "channel": channel,
        "block_seq": seq,
        "run_count": run_count,
        "rle_payload_bytes": (rle_high << 8) | rle_low,
        "selected_payload_bytes": ((flags >> 1) & 0x01) << 8 | payload_low,
        "block_valid": flags & 0x01,
        "mode_rle": (flags >> 2) & 0x01,
        "last_byte": last_byte,
        "live_count": live_count,
    }


def expected_stat(channel: int) -> dict:
    kind = channel % 4
    if kind == 0:
        return {"run_count": 1, "rle_payload_bytes": 2, "selected_payload_bytes": 2, "mode_rle": 1, "last_byte": 0xFF}
    if kind == 1:
        return {"run_count": 2, "rle_payload_bytes": 4, "selected_payload_bytes": 4, "mode_rle": 1, "last_byte": 0xFF}
    if kind == 2:
        return {"run_count": 128, "rle_payload_bytes": 256, "selected_payload_bytes": 128, "mode_rle": 0, "last_byte": 0x55}
    return {"run_count": 64, "rle_payload_bytes": 128, "selected_payload_bytes": 128, "mode_rle": 0, "last_byte": 0xF0}


def validate_stats(rows: list[dict]) -> None:
    for row in rows:
        if not row["block_valid"] or row["block_seq"] == 0:
            raise RuntimeError(f"ch{row['channel']}: no completed block: {row}")
        exp = expected_stat(row["channel"])
        for key, value in exp.items():
            if row[key] != value:
                raise RuntimeError(f"ch{row['channel']}: {key} got {row[key]} expected {value}: {row}")


def start_osr(spi, dev, mode: int, channel_mask: int, stat_pattern: int) -> None:
    reg_write8(spi, dev, 0x40, (mode & 0x03) << 1)
    reg_write8(spi, dev, 0x46, stat_pattern & 0x03)
    reg_write8(spi, dev, 0x41, channel_mask & 0xFF)
    reg_write8(spi, dev, 0x42, (channel_mask >> 8) & 0xFF)
    reg_write8(spi, dev, 0x45, 0xFF)
    reg_write8(spi, dev, 0x40, 0x01 | ((mode & 0x03) << 1))
    time.sleep(0.002)
    status = reg_read8(spi, dev, 0x44)
    error = reg_read8(spi, dev, 0x45)
    if error or not (status & 0x04):
        raise RuntimeError(f"OSR did not start: status=0x{status:02x} error=0x{error:02x}")


def stop_osr(spi, dev, mode: int) -> None:
    reg_write8(spi, dev, 0x40, (mode & 0x03) << 1)
    time.sleep(0.002)


def run_case(args, spi, dev, case_name: str, profile_name: str, mode: int) -> dict:
    profile = PROFILES[profile_name]
    reg = configure_profile(spi, dev, profile, args.lock_timeout_s)
    time.sleep(args.settle_ms / 1000.0)
    start_osr(spi, dev, mode, args.channel_mask, args.stat_pattern)
    time.sleep(args.run_ms / 1000.0)

    rows = [read_stat_channel(spi, dev, channel) for channel in range(16)]
    validate_stats(rows)
    stop_osr(spi, dev, mode)
    reg_write8(spi, dev, 0x46, 0x00)

    print(f"{case_name}: profile={profile_name} mode={mode} pclk={reg['pclk_hz']} stats_pass=True")
    return {
        "case": case_name,
        "profile": profile_name,
        "mode": mode,
        "target_pclk_hz": reg["pclk_hz"],
        "rows": rows,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--hbprobe-tools", type=Path, default=DEFAULT_HBPROBE_TOOLS)
    parser.add_argument("--spi-clock", type=parse_rate, default=1_000_000)
    parser.add_argument("--spi-mode", type=int, default=0)
    parser.add_argument("--profile-bypass", choices=sorted(PROFILES), default="160m")
    parser.add_argument("--profile-osr8", choices=sorted(PROFILES), default="20m")
    parser.add_argument("--channel-mask", type=parse_int, default=0xFFFF)
    parser.add_argument("--stat-pattern", type=parse_int, default=1)
    parser.add_argument("--lock-timeout-s", type=float, default=1.0)
    parser.add_argument("--settle-ms", type=float, default=30.0)
    parser.add_argument("--run-ms", type=float, default=1.0)
    parser.add_argument("--out-dir", type=Path)
    args = parser.parse_args()

    spi = load_hbprobe_spi(args.hbprobe_tools)
    dev = spi.find_device()
    spi.ctrl_config(dev, args.spi_clock, args.spi_mode)

    _ = reg_read8(spi, dev, 0x00)
    fw_id = reg_read8(spi, dev, 0x00)
    fw_version = reg_read8(spi, dev, 0x01)
    probe_id = reg_read8(spi, dev, 0x3C)
    if fw_id != 0xA9 or fw_version != 0x67 or probe_id != 0x16:
        raise RuntimeError(f"unexpected FPGA id/version/probe: 0x{fw_id:02x}/0x{fw_version:02x}/0x{probe_id:02x}")

    stamp = datetime.now().strftime("%Y%m%d_%H%M%S")
    out_dir = args.out_dir or (REPO_ROOT / "capture" / f"spi_pll_osr16_stats_spi_{stamp}")
    out_dir.mkdir(parents=True, exist_ok=True)

    cases = [
        run_case(args, spi, dev, "osr1_bypass_stats", args.profile_bypass, 0),
        run_case(args, spi, dev, "osr8_filter_stats", args.profile_osr8, 3),
    ]

    flat_rows = []
    for case in cases:
        for row in case["rows"]:
            flat_rows.append(
                {
                    "case": case["case"],
                    "profile": case["profile"],
                    "mode": case["mode"],
                    "target_pclk_hz": case["target_pclk_hz"],
                    **row,
                }
            )

    csv_path = out_dir / "results.csv"
    json_path = out_dir / "results.json"
    fields = [
        "case",
        "profile",
        "mode",
        "target_pclk_hz",
        "channel",
        "block_seq",
        "block_valid",
        "run_count",
        "rle_payload_bytes",
        "selected_payload_bytes",
        "mode_rle",
        "last_byte",
        "live_count",
    ]
    with csv_path.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=fields)
        writer.writeheader()
        writer.writerows(flat_rows)
    json_path.write_text(
        json.dumps(
            {
                "created_at": stamp,
                "fw_id": fw_id,
                "fw_version": fw_version,
                "probe_id": probe_id,
                "cases": cases,
            },
            indent=2,
        ),
        encoding="utf-8",
    )
    print(f"csv: {csv_path}")
    print(f"json: {json_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
