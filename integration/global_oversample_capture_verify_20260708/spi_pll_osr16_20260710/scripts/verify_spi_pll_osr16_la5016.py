#!/usr/bin/env python3
"""Verify SPI-programmed PLL plus 16ch OSR1_BYPASS/OSR8_FILTER on LA5016."""

from __future__ import annotations

import argparse
import csv
import json
import re
import subprocess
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
    DEFAULT_DSL_CONVERTER,
    DEFAULT_HBPROBE_TOOLS,
    PROFILES,
    configure_profile,
    load_hbprobe_spi,
    measure_frequency,
    parse_rate,
    rate_text,
    reg_read8,
    reg_read_u32,
    reg_write8,
    scan_kingst,
    sigrok_rate_text,
    sigrok_threshold_text,
)


def parse_int(text: str) -> int:
    return int(text, 0)


def read_last_bytes(spi, dev) -> list[int]:
    return [reg_read8(spi, dev, 0x70 + index) for index in range(16)]


def expected_last_bytes(mode: int) -> list[int]:
    result = []
    for index in range(16):
        kind = index % 4
        if mode == 0:
            result.append([0xFF, 0x00, 0x0F, 0xF0][kind])
        else:
            result.append([0xFF, 0x00, 0xFF, 0x00][kind])
    return result


def choose_capture_params(pclk_hz: int, run_ms: float) -> tuple[int, int]:
    if pclk_hz >= 40_000_000:
        samplerate = 500_000_000
    elif pclk_hz >= 5_000_000:
        samplerate = 100_000_000
    else:
        samplerate = 20_000_000
    samples = max(200_000, int(samplerate * run_ms / 1000.0))
    return samplerate, min(samples, 5_000_000)


def convert_dsl(sr_path: Path, converter: Path | None, no_dsl: bool) -> str:
    if no_dsl or not converter or not converter.exists():
        return ""
    dsl_path = sr_path.with_suffix(".dsl")
    subprocess.run(
        [
            sys.executable,
            str(converter),
            str(sr_path),
            "-o",
            str(dsl_path),
            "--force",
            "--no-default-decoders",
        ],
        check=True,
    )
    return str(dsl_path)


def run_capture(args, out_dir: Path, case_name: str, pclk_hz: int) -> Path:
    if args.driver == "auto":
        driver, _scan = scan_kingst(args.sigrok)
    else:
        driver = args.driver
    samplerate, samples = choose_capture_params(pclk_hz, args.run_ms)
    sr_path = out_dir / f"{case_name}_pclk_{rate_text(pclk_hz)}.sr"
    cmd = [
        args.sigrok,
        "-d",
        driver,
        "-C",
        args.channels,
        "-c",
        f"samplerate={sigrok_rate_text(samplerate)}",
        "-c",
        f"voltage_threshold={sigrok_threshold_text(args.threshold)}",
        "--samples",
        str(samples),
        "-O",
        "srzip",
        "-o",
        str(sr_path),
    ]
    proc = subprocess.run(cmd, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, check=False)
    if proc.returncode != 0:
        raise RuntimeError(f"sigrok capture failed ({proc.returncode}):\n{proc.stdout}")
    convert_dsl(sr_path, args.dsl_converter, args.no_dsl)
    return sr_path


def start_osr(spi, dev, mode: int, channel_mask: int) -> None:
    reg_write8(spi, dev, 0x40, (mode & 0x03) << 1)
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


def validate_case(mode: int, ch0_count: int, last_bytes: list[int]) -> None:
    if ch0_count == 0:
        raise RuntimeError("OSR output counter did not move")
    expected = expected_last_bytes(mode)
    if last_bytes != expected:
        got = " ".join(f"{value:02x}" for value in last_bytes)
        exp = " ".join(f"{value:02x}" for value in expected)
        raise RuntimeError(f"last byte mismatch:\n got {got}\n exp {exp}")


def run_case(args, spi, dev, out_dir: Path, case_name: str, profile_name: str, mode: int) -> dict:
    profile = PROFILES[profile_name]
    reg = configure_profile(spi, dev, profile, args.lock_timeout_s)
    time.sleep(args.settle_ms / 1000.0)
    start_osr(spi, dev, mode, args.channel_mask)

    sr_path = None
    pclk_meas = None
    valid_meas = None
    try:
        if not args.no_capture:
            sr_path = run_capture(args, out_dir, case_name, reg["pclk_hz"])
            pclk_meas = measure_frequency(sr_path, 0)
            valid_meas = measure_frequency(sr_path, 1)
        else:
            time.sleep(args.run_ms / 1000.0)
    finally:
        stop_osr(spi, dev, mode)

    pclk_count = reg_read_u32(spi, dev, 0x50)
    ch0_count = reg_read_u32(spi, dev, 0x54)
    total_count = reg_read_u32(spi, dev, 0x58)
    last_bytes = read_last_bytes(spi, dev)
    validate_case(mode, ch0_count, last_bytes)

    row = {
        "case": case_name,
        "profile": profile_name,
        "mode": mode,
        "target_pclk_hz": reg["pclk_hz"],
        "pclk_count": pclk_count,
        "ch0_count": ch0_count,
        "total_count": total_count,
        "last_bytes": " ".join(f"{value:02x}" for value in last_bytes),
        "capture_sr": str(sr_path) if sr_path else "",
        "capture_dsl": str(sr_path.with_suffix(".dsl")) if sr_path and sr_path.with_suffix(".dsl").exists() else "",
        "pass": True,
    }
    if pclk_meas and valid_meas:
        valid_divisor = 2 if mode == 0 else 16
        measured_pclk = pclk_meas["measured_hz"]
        measured_valid = valid_meas["measured_hz"]
        expected_valid = measured_pclk / valid_divisor
        valid_error_ppm = (measured_valid - expected_valid) * 1_000_000.0 / expected_valid
        pclk_error_ppm = (measured_pclk - reg["pclk_hz"]) * 1_000_000.0 / reg["pclk_hz"]
        row.update(
            {
                "measured_pclk_hz": measured_pclk,
                "pclk_error_ppm": pclk_error_ppm,
                "measured_valid_toggle_hz": measured_valid,
                "expected_valid_toggle_hz": expected_valid,
                "valid_error_ppm": valid_error_ppm,
            }
        )
        if abs(pclk_error_ppm) > args.tolerance_ppm or abs(valid_error_ppm) > args.tolerance_ppm:
            raise RuntimeError(
                f"{case_name}: LA frequency mismatch pclk_err={pclk_error_ppm:.1f}ppm "
                f"valid_err={valid_error_ppm:.1f}ppm"
            )
    print(
        f"{case_name}: profile={profile_name} mode={mode} "
        f"pclk_count={pclk_count} ch0_count={ch0_count} total={total_count} pass=True"
    )
    return row


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--hbprobe-tools", type=Path, default=DEFAULT_HBPROBE_TOOLS)
    parser.add_argument("--spi-clock", type=parse_rate, default=1_000_000)
    parser.add_argument("--spi-mode", type=int, default=0)
    parser.add_argument("--profile-bypass", choices=sorted(PROFILES), default="160m")
    parser.add_argument("--profile-osr8", choices=sorted(PROFILES), default="20m")
    parser.add_argument("--channel-mask", type=parse_int, default=0xFFFF)
    parser.add_argument("--lock-timeout-s", type=float, default=1.0)
    parser.add_argument("--settle-ms", type=float, default=30.0)
    parser.add_argument("--run-ms", type=float, default=5.0)
    parser.add_argument("--no-capture", action="store_true")
    parser.add_argument("--sigrok", default="sigrok-cli")
    parser.add_argument("--driver", default="auto")
    parser.add_argument("--channels", default="CH0,CH1,CH2,CH3,CH4,CH5,CH6,CH7")
    parser.add_argument("--threshold", default="1.4-1.4")
    parser.add_argument("--dsl-converter", type=Path, default=DEFAULT_DSL_CONVERTER)
    parser.add_argument("--no-dsl", action="store_true")
    parser.add_argument("--tolerance-ppm", type=float, default=3000.0)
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
        fw_id_retry = reg_read8(spi, dev, 0x00)
        raise RuntimeError(
            f"unexpected FPGA id/version/probe: "
            f"0x{fw_id:02x}/0x{fw_version:02x}/0x{probe_id:02x}; id_retry=0x{fw_id_retry:02x}"
        )

    stamp = datetime.now().strftime("%Y%m%d_%H%M%S")
    out_dir = args.out_dir or (REPO_ROOT / "capture" / f"spi_pll_osr16_la5016_{stamp}")
    out_dir.mkdir(parents=True, exist_ok=True)

    rows = [
        run_case(args, spi, dev, out_dir, "osr1_bypass", args.profile_bypass, 0),
        run_case(args, spi, dev, out_dir, "osr8_filter", args.profile_osr8, 3),
    ]

    csv_path = out_dir / "results.csv"
    json_path = out_dir / "results.json"
    fields = sorted({key for row in rows for key in row})
    with csv_path.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=fields)
        writer.writeheader()
        writer.writerows(rows)
    json_path.write_text(
        json.dumps(
            {
                "created_at": stamp,
                "fw_id": fw_id,
                "fw_version": fw_version,
                "probe_id": probe_id,
                "rows": rows,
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
