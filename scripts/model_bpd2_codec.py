#!/usr/bin/env python3
"""Small executable model for the proposed BPD2 LA compression format.

The model is intentionally conservative: it counts output words, not entropy.
The hardware target is one 16-bit word per 125 MHz pclk group after the frame
header has been emitted.
"""

from __future__ import annotations

import argparse
import random
from dataclasses import dataclass
from typing import Callable, Iterable, List


ChannelBytes = List[int]
TraceGen = Callable[[int], ChannelBytes]


@dataclass
class CodecResult:
    name: str
    mode: str
    groups: int
    words: int
    payload_words: int
    max_fifo_level: int
    overflow: bool
    expected_overflow: bool

    @property
    def words_per_group(self) -> float:
        return self.payload_words / self.groups if self.groups else 0.0

    @property
    def gbps_at_125m(self) -> float:
        return self.words_per_group * 16.0 * 125.0 / 1000.0


def popcount(value: int) -> int:
    return int(value).bit_count()


def active_bytes(group: ChannelBytes, mask: int) -> List[int]:
    return [group[ch] & 0xFF for ch in range(16) if (mask >> ch) & 1]


def simulate_fifo(produced_per_group: Iterable[int], depth: int = 32, prefill: int = 4) -> tuple[int, bool]:
    level = prefill
    max_level = level
    overflow = False
    for produced in produced_per_group:
        level = max(0, level - 1)
        level += produced
        if level > depth:
            overflow = True
        max_level = max(max_level, level)
    return max_level, overflow


def encode_fixed_mask(name: str, trace: List[ChannelBytes], mask: int, expected_overflow: bool = False) -> CodecResult:
    active_count = popcount(mask)
    header_words = 4
    end_words = 1

    if active_count > 2:
        payload_words = len(trace) * ((active_count + 1) // 2)
        return CodecResult(
            name=name,
            mode=f"fixed mask=0x{mask:04x}",
            groups=len(trace),
            words=header_words + payload_words + end_words,
            payload_words=payload_words,
            max_fifo_level=32,
            overflow=True,
            expected_overflow=expected_overflow,
        )

    produced = []
    pending_byte = False
    payload_words = 0
    for group in trace:
        byte_count = len(active_bytes(group, mask))
        if byte_count == 2:
            produced.append(1)
            payload_words += 1
        elif byte_count == 1:
            if pending_byte:
                produced.append(1)
                payload_words += 1
                pending_byte = False
            else:
                produced.append(0)
                pending_byte = True
        else:
            produced.append(0)
    if pending_byte:
        payload_words += 1

    max_level, overflow = simulate_fifo(produced)
    return CodecResult(
        name=name,
        mode=f"fixed mask=0x{mask:04x}",
        groups=len(trace),
        words=header_words + payload_words + end_words,
        payload_words=payload_words,
        max_fifo_level=max_level,
        overflow=overflow,
        expected_overflow=expected_overflow,
    )


def encode_event(name: str, trace: List[ChannelBytes], expected_overflow: bool = False) -> CodecResult:
    prev = [0] * 16
    run_len = 0
    header_words = 4
    end_words = 1
    payload_words = 0
    produced = []

    for group in trace:
        mask = 0
        for ch, value in enumerate(group):
            if (value & 0xFF) != prev[ch]:
                mask |= 1 << ch
        changed = popcount(mask)

        if changed == 0:
            run_len += 1
            produced.append(0)
        elif changed == 1:
            words = 1
            if run_len:
                words += 1
                run_len = 0
            produced.append(words)
            payload_words += words
        elif changed == 2:
            words = 2
            if run_len:
                words += 1
                run_len = 0
            produced.append(words)
            payload_words += words
        else:
            # RAW_ESCAPE would be needed here; this is above the 2Gbps product
            # guarantee unless the burst is short enough to be absorbed.
            words = (changed + 1) // 2 + 1
            if run_len:
                words += 1
                run_len = 0
            produced.append(words)
            payload_words += words
        prev = [value & 0xFF for value in group]

    if run_len:
        payload_words += 1

    max_level, overflow = simulate_fifo(produced)
    return CodecResult(
        name=name,
        mode="event",
        groups=len(trace),
        words=header_words + payload_words + end_words,
        payload_words=payload_words,
        max_fifo_level=max_level,
        overflow=overflow,
        expected_overflow=expected_overflow,
    )


def make_trace(groups: int, gen: TraceGen) -> List[ChannelBytes]:
    return [gen(i) for i in range(groups)]


def static_trace(_: int) -> ChannelBytes:
    return [0] * 16


def one_clock(ch: int) -> TraceGen:
    def gen(i: int) -> ChannelBytes:
        values = [0] * 16
        values[ch] = i & 0xFF
        return values

    return gen


def two_clocks(ch0: int, ch1: int) -> TraceGen:
    def gen(i: int) -> ChannelBytes:
        values = [0] * 16
        values[ch0] = i & 0xFF
        values[ch1] = (i * 3) & 0xFF
        return values

    return gen


def sparse_bus(period: int = 16) -> TraceGen:
    state = [0] * 16

    def gen(i: int) -> ChannelBytes:
        if i % period == 0:
            state[0] = (state[0] + 1) & 0xFF
        if i % (period * 5) == 0:
            state[3] = (state[3] + 0x11) & 0xFF
        return list(state)

    return gen


def random_trace(seed: int = 1) -> TraceGen:
    rng = random.Random(seed)

    def gen(_: int) -> ChannelBytes:
        return [rng.randrange(256) for _ in range(16)]

    return gen


def print_results(results: List[CodecResult]) -> None:
    print("name,mode,groups,words,payload_words,words_per_group,gbps,max_fifo_level,overflow,expected")
    for r in results:
        print(
            f"{r.name},{r.mode},{r.groups},{r.words},{r.payload_words},"
            f"{r.words_per_group:.4f},{r.gbps_at_125m:.3f},"
            f"{r.max_fifo_level},{int(r.overflow)},{int(r.expected_overflow)}"
        )


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--groups", type=int, default=1024)
    args = parser.parse_args()

    traces = {
        "static": make_trace(args.groups, static_trace),
        "one_fast_ch0": make_trace(args.groups, one_clock(0)),
        "two_fast_ch0_ch1": make_trace(args.groups, two_clocks(0, 1)),
        "sparse_bus": make_trace(args.groups, sparse_bus()),
        "random16": make_trace(args.groups, random_trace()),
    }

    results = [
        encode_event("static_event", traces["static"]),
        encode_event("sparse_event", traces["sparse_bus"]),
        encode_event("one_fast_event", traces["one_fast_ch0"]),
        encode_event("two_fast_event", traces["two_fast_ch0_ch1"], expected_overflow=True),
        encode_event("random16_event", traces["random16"], expected_overflow=True),
        encode_fixed_mask("one_fast_fixed", traces["one_fast_ch0"], mask=0x0001),
        encode_fixed_mask("two_fast_fixed", traces["two_fast_ch0_ch1"], mask=0x0003),
        encode_fixed_mask("three_fast_fixed", traces["random16"], mask=0x0007, expected_overflow=True),
    ]

    print_results(results)
    bad = [r for r in results if r.overflow != r.expected_overflow]
    if bad:
        for r in bad:
            print(f"unexpected overflow result: {r.name} overflow={r.overflow} expected={r.expected_overflow}")
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
