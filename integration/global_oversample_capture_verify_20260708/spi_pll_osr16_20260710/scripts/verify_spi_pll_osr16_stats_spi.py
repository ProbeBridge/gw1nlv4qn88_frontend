#!/usr/bin/env python3
"""Verify SPI-programmed PLL and the encoder frame FIFOs through SPI readback."""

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
    load_hbprobe_spi,
    parse_rate,
    reg_read8,
    reg_write8,
)


def parse_int(text: str) -> int:
    return int(text, 0)


def wait_ready(spi, dev, timeout_s: float) -> int:
    deadline = time.monotonic() + timeout_s
    last = 0
    while time.monotonic() < deadline:
        last = reg_read8(spi, dev, 0x21)
        if (last & 0x07) == 0x07:
            return last
        time.sleep(0.01)
    raise RuntimeError(f"PLL did not reach enable+lock+stable, last status=0x{last:02x}")


def configure_profile(spi, dev, entry: dict, timeout_s: float) -> dict:
    reg_write8(spi, dev, 0x20, 0x00)
    reg_write8(spi, dev, 0x30, entry["idsel"])
    reg_write8(spi, dev, 0x31, entry["fbdsel"])
    reg_write8(spi, dev, 0x33, entry["odsel"])
    reg_write8(spi, dev, 0x34, 0x01)
    reg_write8(spi, dev, 0x20, 0x01)
    status = wait_ready(spi, dev, timeout_s)

    reg = {
        "status": status,
        "topology": reg_read8(spi, dev, 0x23),
        "target_rate_hz": entry["target"],
        "ides_fclk_hz": entry["ides_fclk"],
        "pclk_hz": entry["pclk"],
        "idsel": reg_read8(spi, dev, 0x30),
        "fbdsel": reg_read8(spi, dev, 0x31),
        "sdiv": reg_read8(spi, dev, 0x32),
        "odsel": reg_read8(spi, dev, 0x33),
        "pll_clkout_hz": entry["pll_clkout"],
        "lock_stable_count": reg_read8(spi, dev, 0x35)
        | (reg_read8(spi, dev, 0x36) << 8)
        | (reg_read8(spi, dev, 0x37) << 16),
    }
    expected = {
        "topology": 0xD4,
        "idsel": entry["idsel"],
        "fbdsel": entry["fbdsel"],
        "sdiv": 4,
        "odsel": entry["odsel"],
    }
    for key, value in expected.items():
        if reg[key] != value:
            raise RuntimeError(f"{key} readback mismatch: got {reg[key]}, expected {value}")
    if entry["pclk"] * 4 != entry["ides_fclk"]:
        raise RuntimeError(f"profile PCLK/FCLK mismatch: pclk={entry['pclk']} fclk={entry['ides_fclk']}")
    return reg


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


def parse_frame_header(data: int) -> dict:
    return {
        "magic": (data >> 24) & 0xFF,
        "channel": (data >> 20) & 0x0F,
        "seq": (data >> 12) & 0xFF,
        "mode_rle": (data >> 11) & 0x01,
        "payload_u32": (data >> 2) & 0x1FF,
        "slot": data & 0x03,
    }


def select_frame_fifo(spi, dev, fifo_sel: int) -> None:
    reg_write8(spi, dev, 0x60, (fifo_sel & 0x01) << 2)
    time.sleep(0.0002)


def read_frame_level(spi, dev, fifo_sel: int) -> int:
    select_frame_fifo(spi, dev, fifo_sel)
    lo = reg_read8(spi, dev, 0x61)
    hi = reg_read8(spi, dev, 0x62) & 0x03
    return (hi << 8) | lo


def wait_frame_level(spi, dev, fifo_sel: int, min_level: int, timeout_s: float = 0.2) -> int:
    deadline = time.monotonic() + timeout_s
    level = 0
    while time.monotonic() < deadline:
        level = read_frame_level(spi, dev, fifo_sel)
        if level >= min_level:
            return level
        time.sleep(0.001)
    raise RuntimeError(f"frame FIFO{fifo_sel} level {level}, expected at least {min_level}")


def pop_frame_word(spi, dev, fifo_sel: int) -> dict:
    reg_write8(spi, dev, ((fifo_sel & 0x01) << 2) | 0x01)
    time.sleep(0.0002)
    meta = reg_read8(spi, dev, 0x63)
    if not (meta & 0x10):
        raise RuntimeError(f"frame FIFO{fifo_sel} pop did not produce valid data: meta=0x{meta:02x}")
    data = (
        reg_read8(spi, dev, 0x64)
        | (reg_read8(spi, dev, 0x65) << 8)
        | (reg_read8(spi, dev, 0x66) << 16)
        | (reg_read8(spi, dev, 0x67) << 24)
    )
    return {"tag": meta & 0x0F, "data": data}


def validate_frame_fifo(spi, dev, fifo_sel: int, channel_base: int) -> list[dict]:
    wait_frame_level(spi, dev, fifo_sel, 6)
    expected = [
        {"tag": 0xF, "header": {"channel": channel_base + 0, "mode_rle": 1, "payload_u32": 1}},
        {"tag": 0x2, "data": 0x000080FF},
        {"tag": 0xF, "header": {"channel": channel_base + 1, "mode_rle": 1, "payload_u32": 1}},
        {"tag": 0x2, "data": 0x40FF4000},
        {"tag": 0xF, "header": {"channel": channel_base + 2, "mode_rle": 0, "payload_u32": 32}},
        {"tag": 0x1, "data": 0x55AA55AA},
    ]
    observed = [pop_frame_word(spi, dev, fifo_sel) for _ in expected]
    for idx, (got, exp) in enumerate(zip(observed, expected)):
        if got["tag"] != exp["tag"]:
            raise RuntimeError(
                f"frame FIFO{fifo_sel} u32 {idx}: tag got 0x{got['tag']:x}, expected 0x{exp['tag']:x}"
            )
        if "header" in exp:
            header = parse_frame_header(got["data"])
            if header["magic"] != 0xFB:
                raise RuntimeError(f"frame FIFO{fifo_sel} u32 {idx}: bad header magic: {header}")
            for key, value in exp["header"].items():
                if header[key] != value:
                    raise RuntimeError(f"frame FIFO{fifo_sel} u32 {idx}: header {key} got {header[key]} expected {value}: {header}")
        elif got["data"] != exp["data"]:
            raise RuntimeError(
                f"frame FIFO{fifo_sel} u32 {idx}: data got 0x{got['data']:08x}, expected 0x{exp['data']:08x}"
            )
    return observed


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
    reg_write8(spi, dev, 0x60, 0x02)
    time.sleep(0.002)
    start_osr(spi, dev, mode, args.channel_mask, args.stat_pattern)
    time.sleep(args.run_ms / 1000.0)

    rows = []
    if args.check_stats:
        rows = [read_stat_channel(spi, dev, channel) for channel in range(16)]
        validate_stats(rows)
    stop_osr(spi, dev, mode)
    time.sleep(args.encoder_drain_ms / 1000.0)
    frame_words0 = validate_frame_fifo(spi, dev, 0, 0)
    frame_words1 = []
    if args.fifo_count >= 2:
        frame_words1 = validate_frame_fifo(spi, dev, 1, 8)
    reg_write8(spi, dev, 0x46, 0x00)

    print(
        f"{case_name}: profile={profile_name} mode={mode} "
        f"pclk={reg['pclk_hz']} stats_checked={args.check_stats} fifo_count={args.fifo_count} frame_fifo_pass=True"
    )
    return {
        "case": case_name,
        "profile": profile_name,
        "mode": mode,
        "target_pclk_hz": reg["pclk_hz"],
        "rows": rows,
        "frame_fifo0_words": frame_words0,
        "frame_fifo1_words": frame_words1,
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
    parser.add_argument("--check-stats", action="store_true")
    parser.add_argument("--fifo-count", type=int, choices=(1, 2), default=1)
    parser.add_argument("--lock-timeout-s", type=float, default=1.0)
    parser.add_argument("--settle-ms", type=float, default=30.0)
    parser.add_argument("--run-ms", type=float, default=1.0)
    parser.add_argument("--encoder-drain-ms", type=float, default=5.0)
    parser.add_argument("--out-dir", type=Path)
    args = parser.parse_args()

    spi = load_hbprobe_spi(args.hbprobe_tools)
    dev = spi.find_device()
    spi.ctrl_config(dev, args.spi_clock, args.spi_mode)

    _ = reg_read8(spi, dev, 0x00)
    fw_id = reg_read8(spi, dev, 0x00)
    fw_version = reg_read8(spi, dev, 0x01)
    probe_id = reg_read8(spi, dev, 0x3C)
    if fw_id != 0xA9 or fw_version != 0x68 or probe_id != 0x16:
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
