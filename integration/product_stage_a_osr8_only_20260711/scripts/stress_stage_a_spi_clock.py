#!/usr/bin/env python3
"""Run no-retry register stress against the active Stage-A SPI bridge."""

import argparse
import json
from pathlib import Path
import time

import validate_stage_a_ides_stats_frame_spi as validator


PATTERNS = (0x00, 0xFF, 0x55, 0xAA, 0x0F, 0xF0, 0x33, 0xCC)


def parse_int(value):
    return int(value, 0)


def run(args):
    result = {
        "clock_hz": args.clock,
        "iterations": args.iterations,
        "transactions": 0,
        "mismatches": [],
        "ok": False,
    }
    dev = None
    start = time.perf_counter()
    try:
        dev = validator.find_device()
        validator.ctrl_config(dev, args.clock, args.mode)
        for iteration in range(args.iterations):
            low = PATTERNS[iteration & 7]
            high = PATTERNS[(iteration + 3) & 7]

            validator.write8(dev, validator.REG_CH_EN0, low)
            result["transactions"] += 1
            actual_low = validator.read8_once(dev, validator.REG_CH_EN0)
            result["transactions"] += 1
            validator.write8(dev, validator.REG_CH_EN1, high)
            result["transactions"] += 1
            actual_high = validator.read8_once(dev, validator.REG_CH_EN1)
            result["transactions"] += 1

            if actual_low != low or actual_high != high:
                result["mismatches"].append({
                    "iteration": iteration,
                    "low_expected": low,
                    "low_actual": actual_low,
                    "high_expected": high,
                    "high_actual": actual_high,
                })
                break

            if (iteration & 0x3F) == 0:
                version = validator.read8_once(dev, validator.REG_VERSION)
                build_id = validator.read8_once(dev, validator.REG_BUILD_ID)
                result["transactions"] += 2
                if version != args.expected_version or build_id != args.expected_build_id:
                    result["mismatches"].append({
                        "iteration": iteration,
                        "version": version,
                        "build_id": build_id,
                    })
                    break

        validator.write8(dev, validator.REG_CH_EN0, 0xFF)
        validator.write8(dev, validator.REG_CH_EN1, 0x00)
        result["transactions"] += 2
        expected_min = args.iterations * 4 + ((args.iterations + 63) // 64) * 2
        result["ok"] = not result["mismatches"] and result["transactions"] >= expected_min
    except Exception as exc:
        result["exception"] = f"{type(exc).__name__}: {exc}"
    finally:
        result["elapsed_s"] = time.perf_counter() - start
        if dev is not None:
            validator.close_device(dev)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--clock", type=parse_int, default=validator.DEFAULT_SPI_CLOCK_HZ)
    parser.add_argument("--iterations", type=parse_int, default=25_000)
    parser.add_argument("--mode", type=parse_int, default=0)
    parser.add_argument("--expected-version", type=parse_int, default=0xA8)
    parser.add_argument(
        "--expected-build-id",
        type=parse_int,
        default=validator.DEFAULT_EXPECTED_BUILD_ID,
    )
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    if args.iterations <= 0:
        parser.error("--iterations must be positive")

    result = run(args)
    rendered = json.dumps(result, indent=2)
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(rendered + "\n", encoding="utf-8")
    print(rendered)
    return 0 if result["ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
