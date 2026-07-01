#!/usr/bin/env python3
"""Check BUS_COUNTER16 descriptors emitted by the adaptive RTL testbench."""

from __future__ import annotations

import csv
import sys
from pathlib import Path


TOK_SYNC = 0xF0B2
TOK_BUS_COUNTER16 = 0xF510
TOK_ERROR = 0xF0EF

EXPECTED = {
    "counter_step1_64_groups": (0x0000, 0x0001, 64 * 8),
    "counter_step3_17_groups": (0x1234, 0x0003, 17 * 8),
    "counter_step1_output_stall": (0x0100, 0x0001, 32 * 8),
}


def read_words(csv_path: Path) -> dict[str, list[int]]:
    by_case: dict[str, list[int]] = {}
    with csv_path.open(newline="") as fh:
        for row in csv.DictReader(fh):
            case_name = row["case_name"].strip()
            by_case.setdefault(case_name, []).append(int(row["word_hex"], 16))
    return by_case


def decode_counter16(words: list[int]) -> tuple[int, int, int]:
    if len(words) != 6:
        raise ValueError(f"descriptor has {len(words)} words, expected 6")
    if words[0] != TOK_SYNC or words[1] != TOK_BUS_COUNTER16:
        raise ValueError(f"bad header 0x{words[0]:04x},0x{words[1]:04x}")
    start = words[2]
    step = words[3]
    count = words[4] | (words[5] << 16)
    return start, step, count


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        raise SystemExit("usage: check_bpd2_adaptive_counter16.py <adaptive_counter16_words.csv>")

    csv_path = Path(argv[1])
    by_case = read_words(csv_path)
    errors: list[str] = []

    for case_name, expected in EXPECTED.items():
        words = by_case.get(case_name)
        if words is None:
            errors.append(f"{case_name}: missing descriptor")
            continue
        try:
            got = decode_counter16(words)
        except ValueError as exc:
            errors.append(f"{case_name}: {exc}")
            continue
        if got != expected:
            errors.append(f"{case_name}: decoded {got}, expected {expected}")
            continue

        start, step, count = got
        samples = [((start + i * step) & 0xFFFF) for i in range(count)]
        if samples[0] != start:
            errors.append(f"{case_name}: reconstructed first sample mismatch")
        if samples[-1] != ((start + (count - 1) * step) & 0xFFFF):
            errors.append(f"{case_name}: reconstructed last sample mismatch")

    corrupt_words = by_case.get("counter_corrupt_overflow", [])
    expected_error = [TOK_SYNC, TOK_ERROR, 0x0002, 16, 0]
    if corrupt_words != expected_error:
        errors.append(f"counter_corrupt_overflow: expected {expected_error}, got {corrupt_words}")

    for error in errors:
        print(f"FAIL {error}")
    if errors:
        return 1

    print(f"PASS {csv_path}: {len(EXPECTED)} BUS_COUNTER16 descriptors decode bit-exact")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
