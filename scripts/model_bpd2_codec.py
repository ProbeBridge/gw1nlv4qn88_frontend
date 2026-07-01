#!/usr/bin/env python3
"""Executable golden model for candidate LA compression formats.

The model is intentionally conservative: it counts 16-bit output words and
checks whether a candidate can fit the 2Gbps validation output budget
(one 16-bit word per 125 MHz pclk group). It is a sizing and selection model,
not an entropy benchmark.
"""

from __future__ import annotations

import argparse
import math
import random
from dataclasses import dataclass
from typing import Callable, Iterable, List


ChannelBytes = List[int]
Trace = List[ChannelBytes]
TraceGen = Callable[[int], ChannelBytes]

WORDS_PER_GROUP_BUDGET = 1.0
RAW_BYTES_PER_GROUP = 16


@dataclass
class CodecResult:
    name: str
    mode: str
    groups: int
    words: int
    payload_words: int
    max_fifo_level: int
    overflow: bool
    expected_overflow: bool = False
    lossless: bool = True
    reason: str = ""

    @property
    def raw_bytes(self) -> int:
        return self.groups * RAW_BYTES_PER_GROUP

    @property
    def encoded_bytes(self) -> int:
        return self.words * 2

    @property
    def compression_ratio(self) -> float:
        return self.raw_bytes / self.encoded_bytes if self.encoded_bytes else math.inf

    @property
    def words_per_group(self) -> float:
        return self.payload_words / self.groups if self.groups else 0.0

    @property
    def gbps_at_125m(self) -> float:
        return self.words_per_group * 16.0 * 125.0 / 1000.0

    @property
    def realtime_ok(self) -> bool:
        return self.lossless and not self.overflow and self.words_per_group <= WORDS_PER_GROUP_BUDGET


def ceil_div(a: int, b: int) -> int:
    return (a + b - 1) // b


def popcount(value: int) -> int:
    return int(value).bit_count()


def active_bytes(group: ChannelBytes, mask: int) -> List[int]:
    return [group[ch] & 0xFF for ch in range(16) if (mask >> ch) & 1]


def active_nonzero_mask(trace: Trace) -> int:
    mask = 0
    for group in trace:
        for ch, value in enumerate(group):
            if value & 0xFF:
                mask |= 1 << ch
    return mask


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


def frame_to_samples(group: ChannelBytes) -> List[int]:
    samples = []
    for bit_idx in range(8):
        sample = 0
        for ch, byte in enumerate(group):
            if (byte >> bit_idx) & 1:
                sample |= 1 << ch
        samples.append(sample)
    return samples


def trace_to_samples(trace: Trace) -> List[int]:
    samples: List[int] = []
    for group in trace:
        samples.extend(frame_to_samples(group))
    return samples


def samples_to_group(samples: List[int]) -> ChannelBytes:
    group = [0] * 16
    for bit_idx, sample in enumerate(samples):
        for ch in range(16):
            if (sample >> ch) & 1:
                group[ch] |= 1 << bit_idx
    return group


def zigzag16(value: int) -> int:
    value &= 0xFFFF
    if value & 0x8000:
        value -= 0x10000
    return (value << 1) if value >= 0 else ((-value << 1) - 1)


def rice_bits(values: Iterable[int], k: int) -> int:
    total = 0
    for value in values:
        mapped = zigzag16(value)
        total += (mapped >> k) + 1 + k
    return total


def trace_exact_counter(trace: Trace) -> tuple[bool, int, int, int]:
    samples = trace_to_samples(trace)
    if not samples:
        return False, 0, 0, 0
    start = samples[0]
    step = ((samples[1] - samples[0]) & 0xFFFF) if len(samples) > 1 else 0
    expected = start
    for sample in samples:
        if sample != expected:
            return False, start, step, len(samples)
        expected = (expected + step) & 0xFFFF
    return True, start, step, len(samples)


def encode_fixed_mask(name: str, trace: Trace, mask: int, expected_overflow: bool = False) -> CodecResult:
    active_count = popcount(mask)
    header_words = 4
    end_words = 1

    if active_count > 2:
        payload_words = len(trace) * ceil_div(active_count, 2)
        return CodecResult(
            name=name,
            mode=f"BPD_FIXED_MASK mask=0x{mask:04x}",
            groups=len(trace),
            words=header_words + payload_words + end_words,
            payload_words=payload_words,
            max_fifo_level=32,
            overflow=True,
            expected_overflow=expected_overflow,
            reason="fixed mask has more than two bytes per group",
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
        mode=f"BPD_FIXED_MASK mask=0x{mask:04x}",
        groups=len(trace),
        words=header_words + payload_words + end_words,
        payload_words=payload_words,
        max_fifo_level=max_level,
        overflow=overflow,
        expected_overflow=expected_overflow,
    )


def encode_auto_fixed_mask(name: str, trace: Trace) -> CodecResult:
    mask = active_nonzero_mask(trace)
    if popcount(mask) > 2:
        return CodecResult(
            name=name,
            mode=f"BPD_FIXED_MASK mask=0x{mask:04x}",
            groups=len(trace),
            words=0,
            payload_words=0,
            max_fifo_level=0,
            overflow=True,
            lossless=False,
            reason="nonzero channel mask does not fit fixed2",
        )
    return encode_fixed_mask(name, trace, mask)


def encode_bpd_event(name: str, trace: Trace, expected_overflow: bool = False) -> CodecResult:
    prev = [0] * 16
    run_len = 0
    header_words = 4
    end_words = 1
    payload_words = 0
    produced = []
    lossless = True
    reason = ""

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
            words = 1 + (1 if run_len else 0)
            run_len = 0
            produced.append(words)
            payload_words += words
        elif changed == 2:
            words = 2 + (1 if run_len else 0)
            run_len = 0
            produced.append(words)
            payload_words += words
        else:
            words = ceil_div(changed, 2) + 1 + (1 if run_len else 0)
            run_len = 0
            produced.append(words)
            payload_words += words
            lossless = False
            reason = "BPD_EVENT only covers up to two changed bytes per group"
        prev = [value & 0xFF for value in group]

    if run_len:
        payload_words += 1

    max_level, fifo_overflow = simulate_fifo(produced)
    overflow = fifo_overflow or not lossless
    return CodecResult(
        name=name,
        mode="BPD_EVENT",
        groups=len(trace),
        words=header_words + payload_words + end_words,
        payload_words=payload_words,
        max_fifo_level=max_level,
        overflow=overflow,
        expected_overflow=expected_overflow,
        lossless=lossless,
        reason=reason,
    )


def encode_event_vcd(name: str, trace: Trace) -> CodecResult:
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
        else:
            words = 1 + ceil_div(changed, 2)
            if run_len:
                words += 1
                run_len = 0
            produced.append(words)
            payload_words += words
        prev = [value & 0xFF for value in group]

    if run_len:
        payload_words += 1

    max_level, fifo_overflow = simulate_fifo(produced)
    rate_overflow = (payload_words / len(trace)) > WORDS_PER_GROUP_BUDGET if trace else False
    return CodecResult(
        name=name,
        mode="EVENT_VCD_MASK",
        groups=len(trace),
        words=header_words + payload_words + end_words,
        payload_words=payload_words,
        max_fifo_level=max_level,
        overflow=fifo_overflow or rate_overflow,
        reason="above one output word per group" if rate_overflow else "",
    )


def encode_mix16_const_raw(name: str, trace: Trace) -> CodecResult:
    groups = len(trace)
    units = ceil_div(groups, 2)
    values_by_ch: List[List[int]] = [[] for _ in range(16)]
    for unit_idx in range(units):
        g0 = trace[unit_idx * 2]
        g1 = trace[unit_idx * 2 + 1] if (unit_idx * 2 + 1) < groups else [0] * 16
        for ch in range(16):
            values_by_ch[ch].append((g0[ch] & 0xFF) | ((g1[ch] & 0xFF) << 8))

    const_mask = 0
    const_count = 0
    for ch, values in enumerate(values_by_ch):
        if values and all(value == values[0] for value in values):
            const_mask |= 1 << ch
            const_count += 1

    raw_count = 16 - const_count
    payload_words = 1 + const_count * 3 + raw_count * units
    header_words = 5
    words_per_group = payload_words / groups if groups else 0.0
    overflow = words_per_group > WORDS_PER_GROUP_BUDGET
    return CodecResult(
        name=name,
        mode=f"MIX16_CONST_RAW mask=0x{const_mask:04x}",
        groups=groups,
        words=header_words + payload_words,
        payload_words=payload_words,
        max_fifo_level=0,
        overflow=overflow,
        reason="encoded stream above 2Gbps budget" if overflow else "",
    )


def encode_raw_escape(name: str, trace: Trace) -> CodecResult:
    payload_words = len(trace) * 8
    header_words = 5
    return CodecResult(
        name=name,
        mode="RAW_ESCAPE",
        groups=len(trace),
        words=header_words + payload_words,
        payload_words=payload_words,
        max_fifo_level=0,
        overflow=True,
        reason="raw 16ch stream is 16Gbps, above 2Gbps output budget",
    )


def encode_bus_counter16(name: str, trace: Trace) -> CodecResult:
    exact, start, step, samples = trace_exact_counter(trace)
    header_words = 6
    if not exact:
        return CodecResult(
            name=name,
            mode="BUS_COUNTER16",
            groups=len(trace),
            words=0,
            payload_words=0,
            max_fifo_level=0,
            overflow=True,
            lossless=False,
            reason="trace is not an exact 16-bit stride counter",
        )

    # mode, width/flags, start, step, count_lo, count_hi
    decoded = [((start + i * step) & 0xFFFF) for i in range(samples)]
    if decoded != trace_to_samples(trace):
        raise AssertionError("BUS_COUNTER16 decoder check failed")

    return CodecResult(
        name=name,
        mode=f"BUS_COUNTER16 step=0x{step:04x}",
        groups=len(trace),
        words=header_words,
        payload_words=header_words,
        max_fifo_level=0,
        overflow=False,
    )


def encode_bus_delta_rice(name: str, trace: Trace) -> CodecResult:
    samples = trace_to_samples(trace)
    header_words = 6
    if not samples:
        return CodecResult(name, "BUS_DELTA_RICE", len(trace), header_words, header_words, 0, False)

    start = samples[0]
    step = ((samples[1] - samples[0]) & 0xFFFF) if len(samples) > 1 else 0
    residuals = []
    expected = start
    for sample in samples:
        residuals.append((sample - expected) & 0xFFFF)
        expected = (expected + step) & 0xFFFF

    best_k = 0
    best_bits = None
    for k in range(0, 9):
        bits = rice_bits(residuals, k)
        if best_bits is None or bits < best_bits:
            best_bits = bits
            best_k = k

    assert best_bits is not None
    payload_words = ceil_div(best_bits, 16)
    words_per_group = payload_words / len(trace) if trace else 0.0
    overflow = words_per_group > WORDS_PER_GROUP_BUDGET
    return CodecResult(
        name=name,
        mode=f"BUS_DELTA_RICE k={best_k}",
        groups=len(trace),
        words=header_words + payload_words,
        payload_words=payload_words,
        max_fifo_level=0,
        overflow=overflow,
        reason="Rice residual stream above 2Gbps budget" if overflow else "",
    )


def make_trace(groups: int, gen: TraceGen) -> Trace:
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


def counter16_group(start: int = 0, step: int = 1) -> TraceGen:
    def gen(i: int) -> ChannelBytes:
        samples = [((start + (i * 8 + bit_idx) * step) & 0xFFFF) for bit_idx in range(8)]
        return samples_to_group(samples)

    return gen


def sparse_bus(period: int = 16) -> TraceGen:
    state = [0] * 16

    def gen(i: int) -> ChannelBytes:
        if i % period == 0:
            state[0] = (state[0] + 1) & 0xFF
        if i % (period * 5) == 0:
            state[3] = ((state[3] + 0x11) & 0xFF)
        return list(state)

    return gen


def spi_like() -> TraceGen:
    def gen(i: int) -> ChannelBytes:
        group = [0] * 16
        burst = (i % 64) < 16
        if burst:
            group[0] = 0x55
            group[1] = 0x00 if ((i // 2) & 1) else 0xFF
            group[2] = 0x00
        else:
            group[0] = 0x00
            group[1] = 0x00
            group[2] = 0xFF
        return group

    return gen


def uart_like() -> TraceGen:
    def gen(i: int) -> ChannelBytes:
        group = [0] * 16
        phase = i % 96
        if phase < 12:
            pattern = [0x00, 0x66, 0x99, 0xFF, 0x18, 0xE7]
            group[0] = pattern[(phase // 2) % len(pattern)]
        else:
            group[0] = 0xFF
        return group

    return gen


def random_trace(seed: int = 1) -> TraceGen:
    rng = random.Random(seed)

    def gen(_: int) -> ChannelBytes:
        return [rng.randrange(256) for _ in range(16)]

    return gen


def build_traces(groups: int) -> dict[str, Trace]:
    return {
        "static16": make_trace(groups, static_trace),
        "one_fast_channel": make_trace(groups, one_clock(0)),
        "two_fast_channels": make_trace(groups, two_clocks(0, 1)),
        "counter16": make_trace(groups, counter16_group()),
        "sparse_bus": make_trace(groups, sparse_bus()),
        "spi_like": make_trace(groups, spi_like()),
        "uart_like": make_trace(groups, uart_like()),
        "random16": make_trace(groups, random_trace()),
    }


def bpd2_baseline_results(groups: int) -> List[CodecResult]:
    traces = {
        "static": make_trace(groups, static_trace),
        "one_fast_ch0": make_trace(groups, one_clock(0)),
        "two_fast_ch0_ch1": make_trace(groups, two_clocks(0, 1)),
        "sparse_bus": make_trace(groups, sparse_bus()),
        "random16": make_trace(groups, random_trace()),
    }
    return [
        encode_bpd_event("static_event", traces["static"]),
        encode_bpd_event("sparse_event", traces["sparse_bus"]),
        encode_bpd_event("one_fast_event", traces["one_fast_ch0"]),
        encode_bpd_event("two_fast_event", traces["two_fast_ch0_ch1"], expected_overflow=True),
        encode_bpd_event("random16_event", traces["random16"], expected_overflow=True),
        encode_fixed_mask("one_fast_fixed", traces["one_fast_ch0"], mask=0x0001),
        encode_fixed_mask("two_fast_fixed", traces["two_fast_ch0_ch1"], mask=0x0003),
        encode_fixed_mask("three_fast_fixed", traces["random16"], mask=0x0007, expected_overflow=True),
    ]


def candidate_results(name: str, trace: Trace) -> List[CodecResult]:
    return [
        encode_auto_fixed_mask(name, trace),
        encode_bpd_event(name, trace),
        encode_event_vcd(name, trace),
        encode_bus_counter16(name, trace),
        encode_bus_delta_rice(name, trace),
        encode_mix16_const_raw(name, trace),
        encode_raw_escape(name, trace),
    ]


def select_candidate(candidates: List[CodecResult]) -> CodecResult:
    eligible = [c for c in candidates if c.realtime_ok]
    if not eligible:
        base = candidates[0]
        return CodecResult(
            name=base.name,
            mode="OVERFLOW",
            groups=base.groups,
            words=0,
            payload_words=0,
            max_fifo_level=max((c.max_fifo_level for c in candidates), default=0),
            overflow=True,
            lossless=False,
            reason="no lossless candidate fits the 2Gbps budget",
        )
    return min(eligible, key=lambda c: (c.words, c.payload_words, c.mode))


def adaptive_results(groups: int) -> tuple[List[CodecResult], dict[str, List[CodecResult]]]:
    traces = build_traces(groups)
    selected = []
    all_candidates = {}
    for name, trace in traces.items():
        candidates = candidate_results(name, trace)
        all_candidates[name] = candidates
        selected.append(select_candidate(candidates))
    return selected, all_candidates


def print_bpd2_results(results: List[CodecResult]) -> None:
    print("name,mode,groups,words,payload_words,words_per_group,gbps,max_fifo_level,overflow,expected")
    for r in results:
        print(
            f"{r.name},{r.mode},{r.groups},{r.words},{r.payload_words},"
            f"{r.words_per_group:.4f},{r.gbps_at_125m:.3f},"
            f"{r.max_fifo_level},{int(r.overflow)},{int(r.expected_overflow)}"
        )


def print_candidate_table(all_candidates: dict[str, List[CodecResult]]) -> None:
    print("trace,mode,lossless,realtime_ok,words,payload_words,words_per_group,gbps,ratio,max_fifo,overflow,reason")
    for trace_name, candidates in all_candidates.items():
        for r in candidates:
            print(
                f"{trace_name},{r.mode},{int(r.lossless)},{int(r.realtime_ok)},"
                f"{r.words},{r.payload_words},{r.words_per_group:.4f},"
                f"{r.gbps_at_125m:.3f},{r.compression_ratio:.2f},"
                f"{r.max_fifo_level},{int(r.overflow)},{r.reason}"
            )


def print_adaptive_summary(selected: List[CodecResult]) -> None:
    print("trace,selected_mode,groups,raw_bytes,encoded_words,encoded_bytes,compression_ratio,words_per_group,gbps,overflow,reason")
    for r in selected:
        print(
            f"{r.name},{r.mode},{r.groups},{r.raw_bytes},{r.words},{r.encoded_bytes},"
            f"{r.compression_ratio:.2f},{r.words_per_group:.4f},"
            f"{r.gbps_at_125m:.3f},{int(r.overflow)},{r.reason}"
        )


def self_check(selected: List[CodecResult]) -> int:
    by_name = {result.name: result for result in selected}
    errors = []

    counter = by_name.get("counter16")
    if not counter or counter.overflow or counter.gbps_at_125m > 2.0 or counter.compression_ratio < 8.0:
        errors.append("counter16 did not meet >=8:1 and <=2Gbps")
    elif not counter.mode.startswith("BUS_COUNTER16") and not counter.mode.startswith("BUS_DELTA_RICE"):
        errors.append(f"counter16 selected unexpected mode {counter.mode}")

    random_result = by_name.get("random16")
    if not random_result or not random_result.overflow:
        errors.append("random16 should overflow")

    two_fast = by_name.get("two_fast_channels")
    if not two_fast or two_fast.overflow or not two_fast.mode.startswith("BPD_FIXED_MASK"):
        errors.append("two_fast_channels should select BPD_FIXED_MASK")

    sparse = by_name.get("sparse_bus")
    if not sparse or sparse.overflow:
        errors.append("sparse_bus should fit the 2Gbps budget")

    for error in errors:
        print(f"SELF_CHECK_FAIL {error}")
    if errors:
        return 1
    print("SELF_CHECK_PASS adaptive model")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--groups", type=int, default=1024)
    parser.add_argument("--mode", choices=["bpd2", "adaptive", "all"], default="all")
    parser.add_argument("--candidates", action="store_true", help="print every adaptive candidate, not only the selected mode")
    parser.add_argument("--self-check", action="store_true")
    args = parser.parse_args()

    if args.mode in ("bpd2", "all"):
        print("[bpd2]")
        baseline = bpd2_baseline_results(args.groups)
        print_bpd2_results(baseline)
        bad = [r for r in baseline if r.overflow != r.expected_overflow]
        if bad:
            for r in bad:
                print(f"unexpected overflow result: {r.name} overflow={r.overflow} expected={r.expected_overflow}")
            return 1

    selected: List[CodecResult] = []
    if args.mode in ("adaptive", "all"):
        selected, all_candidates = adaptive_results(args.groups)
        print("[adaptive_candidates]")
        if args.candidates:
            print_candidate_table(all_candidates)
        else:
            print("use --candidates to print every candidate")
        print("[adaptive_selected]")
        print_adaptive_summary(selected)

    if args.self_check:
        if not selected:
            selected, _ = adaptive_results(args.groups)
        return self_check(selected)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
