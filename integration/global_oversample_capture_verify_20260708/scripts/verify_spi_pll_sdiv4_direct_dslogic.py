#!/usr/bin/env python3
"""Verify the SPI-programmed SDIV=4 direct rPLL probe with DSLogic or LA5016.

The FPGA register bridge uses the current raw 8-bit SPI protocol:

    read8  = 0x03, addr, 0x00
    write8 = 0x02, addr, data
"""

from __future__ import annotations

import argparse
import configparser
import csv
import json
import re
import subprocess
import sys
import time
import zipfile
from datetime import datetime
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[3]
DEFAULT_HBPROBE_TOOLS = Path(r"D:\hbpn\probebridge\code\hbprobe\tools")
DEFAULT_DSLOGIC_CAPTURE = Path(r"D:\hbpn\probebridge\skill\capture_dslogic_u2pro16.py")
DEFAULT_DSL_CONVERTER = Path(r"G:\agent_test_project\daplinkv2_hw\skill\sr_to_dsview_fast.py")

for candidate in (
    Path(r"G:\agent_test_project\daplinkv2_hw\code\hbprobe\tools"),
    Path(r"D:\hbpn\probebridge\code\hbprobe\tools"),
):
    if candidate.exists():
        DEFAULT_HBPROBE_TOOLS = candidate
        break

for candidate in (
    Path(r"G:\agent_test_project\daplinkv2_hw\skill\sr_to_dsview_fast.py"),
    Path(r"D:\hbpn\probebridge\skill\sr_to_dsview_fast.py"),
):
    if candidate.exists():
        DEFAULT_DSL_CONVERTER = candidate
        break


PROFILES = {
    "800m":  {"tag": 0x00, "target": 800_000_000, "osr": 1, "pll_clkout": 400_000_000, "ides_fclk": 400_000_000, "pclk": 100_000_000, "idsel": 63, "fbdsel": 56, "odsel": 0x3F, "odiv": 2},
    "640m":  {"tag": 0x01, "target": 640_000_000, "osr": 1, "pll_clkout": 320_000_000, "ides_fclk": 320_000_000, "pclk": 80_000_000,  "idsel": 59, "fbdsel": 32, "odsel": 0x3F, "odiv": 2},
    "600m":  {"tag": 0x02, "target": 600_000_000, "osr": 1, "pll_clkout": 300_000_000, "ides_fclk": 300_000_000, "pclk": 75_000_000,  "idsel": 63, "fbdsel": 58, "odsel": 0x3F, "odiv": 2},
    "500m":  {"tag": 0x03, "target": 500_000_000, "osr": 1, "pll_clkout": 250_000_000, "ides_fclk": 250_000_000, "pclk": 62_500_000,  "idsel": 63, "fbdsel": 59, "odsel": 0x3F, "odiv": 2},
    "400m":  {"tag": 0x04, "target": 400_000_000, "osr": 2, "pll_clkout": 400_000_000, "ides_fclk": 400_000_000, "pclk": 100_000_000, "idsel": 63, "fbdsel": 56, "odsel": 0x3F, "odiv": 2},
    "320m":  {"tag": 0x05, "target": 320_000_000, "osr": 2, "pll_clkout": 320_000_000, "ides_fclk": 320_000_000, "pclk": 80_000_000,  "idsel": 59, "fbdsel": 32, "odsel": 0x3F, "odiv": 2},
    "300m":  {"tag": 0x06, "target": 300_000_000, "osr": 2, "pll_clkout": 300_000_000, "ides_fclk": 300_000_000, "pclk": 75_000_000,  "idsel": 63, "fbdsel": 58, "odsel": 0x3F, "odiv": 2},
    "200m":  {"tag": 0x07, "target": 200_000_000, "osr": 4, "pll_clkout": 400_000_000, "ides_fclk": 400_000_000, "pclk": 100_000_000, "idsel": 63, "fbdsel": 56, "odsel": 0x3F, "odiv": 2},
    "160m":  {"tag": 0x08, "target": 160_000_000, "osr": 4, "pll_clkout": 320_000_000, "ides_fclk": 320_000_000, "pclk": 80_000_000,  "idsel": 59, "fbdsel": 32, "odsel": 0x3F, "odiv": 2},
    "100m":  {"tag": 0x09, "target": 100_000_000, "osr": 8, "pll_clkout": 400_000_000, "ides_fclk": 400_000_000, "pclk": 100_000_000, "idsel": 63, "fbdsel": 56, "odsel": 0x3F, "odiv": 2},
    "80m":   {"tag": 0x0a, "target": 80_000_000,  "osr": 8, "pll_clkout": 320_000_000, "ides_fclk": 320_000_000, "pclk": 80_000_000,  "idsel": 59, "fbdsel": 32, "odsel": 0x3F, "odiv": 2},
    "60m":   {"tag": 0x0b, "target": 60_000_000,  "osr": 8, "pll_clkout": 240_000_000, "ides_fclk": 240_000_000, "pclk": 60_000_000,  "idsel": 59, "fbdsel": 40, "odsel": 0x3F, "odiv": 2},
    "50m":   {"tag": 0x0c, "target": 50_000_000,  "osr": 8, "pll_clkout": 200_000_000, "ides_fclk": 200_000_000, "pclk": 50_000_000,  "idsel": 63, "fbdsel": 60, "odsel": 0x3E, "odiv": 4},
    "40m":   {"tag": 0x0d, "target": 40_000_000,  "osr": 8, "pll_clkout": 160_000_000, "ides_fclk": 160_000_000, "pclk": 40_000_000,  "idsel": 59, "fbdsel": 48, "odsel": 0x3E, "odiv": 4},
    "30m":   {"tag": 0x0e, "target": 30_000_000,  "osr": 8, "pll_clkout": 120_000_000, "ides_fclk": 120_000_000, "pclk": 30_000_000,  "idsel": 59, "fbdsel": 52, "odsel": 0x3E, "odiv": 4},
    "20m":   {"tag": 0x0f, "target": 20_000_000,  "osr": 8, "pll_clkout": 80_000_000,  "ides_fclk": 80_000_000,  "pclk": 20_000_000,  "idsel": 59, "fbdsel": 56, "odsel": 0x3C, "odiv": 8},
    "10m":   {"tag": 0x10, "target": 10_000_000,  "osr": 8, "pll_clkout": 40_000_000,  "ides_fclk": 40_000_000,  "pclk": 10_000_000,  "idsel": 59, "fbdsel": 60, "odsel": 0x38, "odiv": 16},
    "5m":    {"tag": 0x11, "target": 5_000_000,   "osr": 8, "pll_clkout": 20_000_000,  "ides_fclk": 20_000_000,  "pclk": 5_000_000,   "idsel": 59, "fbdsel": 62, "odsel": 0x30, "odiv": 32},
}


def parse_rate(text: str) -> int:
    value = text.strip().lower().replace("_", "")
    match = re.fullmatch(r"([0-9]+(?:\.[0-9]+)?)([kmgt]?)(?:hz)?", value)
    if not match:
        raise argparse.ArgumentTypeError(f"bad rate: {text}")
    scale = {"": 1, "k": 1_000, "m": 1_000_000, "g": 1_000_000_000}[match.group(2)]
    return int(round(float(match.group(1)) * scale))


def parse_int(text: str) -> int:
    return int(text, 0)


def rate_text(hz: int | float) -> str:
    hz_i = int(round(hz))
    if hz_i % 1_000_000 == 0:
        return f"{hz_i // 1_000_000}M"
    if hz_i % 1_000 == 0:
        return f"{hz_i // 1_000}K"
    return f"{hz_i}Hz"


def dslogic_rate_text(hz: int) -> str:
    if hz % 1_000_000 == 0:
        return f"{hz // 1_000_000}MHz"
    if hz % 1_000 == 0:
        return f"{hz // 1_000}kHz"
    return f"{hz}Hz"


def sigrok_rate_text(hz: int) -> str:
    if hz % 1_000_000 == 0:
        return f"{hz // 1_000_000} MHz"
    if hz % 1_000 == 0:
        return f"{hz // 1_000} kHz"
    return f"{hz} Hz"


def sigrok_threshold_text(text: str) -> str:
    value = str(text).strip()
    if "-" in value:
        return value
    return f"{value}-{value}"


def dslogic_threshold_text(text: str) -> str:
    value = str(text).strip()
    if "-" in value:
        return value.split("-", 1)[0]
    return value


def dslogic_channels_text(text: str) -> str:
    value = str(text).strip()
    if re.fullmatch(r"\d+-\d+", value):
        return value
    parts = [part.strip() for part in value.split(",") if part.strip()]
    nums = []
    for part in parts:
        match = re.fullmatch(r"CH(\d+)", part, flags=re.IGNORECASE)
        if not match:
            return value
        nums.append(int(match.group(1)))
    if nums and nums == list(range(nums[0], nums[-1] + 1)):
        return f"{nums[0]}-{nums[-1]}"
    return ",".join(str(num) for num in nums)


def parse_samplerate(text: str) -> float:
    value = text.strip().lower()
    match = re.fullmatch(r"([0-9]+(?:\.[0-9]+)?)\s*([kmgt]?)(?:hz)?", value)
    if not match:
        return float(value)
    scale = {"": 1, "k": 1_000, "m": 1_000_000, "g": 1_000_000_000}[match.group(2)]
    return float(match.group(1)) * scale


def load_hbprobe_spi(path: Path):
    sys.path.insert(0, str(path))
    import hbprobe_fpga_spi as spi  # type: ignore

    return spi


def require_ok(result: dict, label: str) -> None:
    if result["error"] != 0:
        raise RuntimeError(f"{label}: spi transfer error {result['error']}")


def reg_read8(spi, dev, addr: int) -> int:
    result = spi.ctrl_xfer(dev, bytes((0x03, addr & 0xFF, 0x00)), rx_len=3, flags=spi.XFER_F_RAW)
    require_ok(result, f"read8 0x{addr:02x}")
    if len(result["data"]) < 3:
        raise RuntimeError(f"read8 0x{addr:02x}: short response")
    return result["data"][2]


def reg_write8(spi, dev, addr: int, value: int) -> None:
    result = spi.ctrl_xfer(dev, bytes((0x02, addr & 0xFF, value & 0xFF)), rx_len=0, flags=spi.XFER_F_RAW)
    require_ok(result, f"write8 0x{addr:02x}")


def reg_read_u32(spi, dev, addr: int) -> int:
    value = 0
    for index in range(4):
        value |= reg_read8(spi, dev, addr + index) << (8 * index)
    return value


def reg_write_u32(spi, dev, addr: int, value: int) -> None:
    for index in range(4):
        reg_write8(spi, dev, addr + index, (value >> (8 * index)) & 0xFF)


def wait_ready(spi, dev, timeout_s: float) -> int:
    deadline = time.time() + timeout_s
    last = 0
    while time.time() < deadline:
        last = reg_read8(spi, dev, 0x21)
        if (last & 0x07) == 0x07:
            return last
        time.sleep(0.01)
    raise RuntimeError(f"PLL did not reach enable+lock+2ms-stable, last status=0x{last:02x}")


def configure_profile(spi, dev, entry: dict, timeout_s: float) -> dict:
    reg_write8(spi, dev, 0x20, 0x00)
    reg_write8(spi, dev, 0x22, entry["tag"])
    reg_write_u32(spi, dev, 0x24, entry["target"])
    reg_write_u32(spi, dev, 0x28, entry["ides_fclk"])
    reg_write_u32(spi, dev, 0x2C, entry["pclk"])
    reg_write8(spi, dev, 0x30, entry["idsel"])
    reg_write8(spi, dev, 0x31, entry["fbdsel"])
    reg_write8(spi, dev, 0x33, entry["odsel"])
    reg_write_u32(spi, dev, 0x38, entry["pll_clkout"])
    reg_write8(spi, dev, 0x34, 0x01)
    reg_write8(spi, dev, 0x20, 0x01)
    status = wait_ready(spi, dev, timeout_s)

    reg = {
        "status": status,
        "topology": reg_read8(spi, dev, 0x23),
        "config_tag": reg_read8(spi, dev, 0x22),
        "target_rate_hz": reg_read_u32(spi, dev, 0x24),
        "ides_fclk_hz": reg_read_u32(spi, dev, 0x28),
        "pclk_hz": reg_read_u32(spi, dev, 0x2C),
        "idsel": reg_read8(spi, dev, 0x30),
        "fbdsel": reg_read8(spi, dev, 0x31),
        "sdiv": reg_read8(spi, dev, 0x32),
        "odsel": reg_read8(spi, dev, 0x33),
        "pll_clkout_hz": reg_read_u32(spi, dev, 0x38),
        "lock_stable_count": reg_read8(spi, dev, 0x35)
        | (reg_read8(spi, dev, 0x36) << 8)
        | (reg_read8(spi, dev, 0x37) << 16),
    }
    expected = {
        "topology": 0xD4,
        "config_tag": entry["tag"],
        "target_rate_hz": entry["target"],
        "ides_fclk_hz": entry["ides_fclk"],
        "pclk_hz": entry["pclk"],
        "idsel": entry["idsel"],
        "fbdsel": entry["fbdsel"],
        "sdiv": 4,
        "odsel": entry["odsel"],
        "pll_clkout_hz": entry["pll_clkout"],
    }
    for key, value in expected.items():
        if reg[key] != value:
            raise RuntimeError(f"{key} readback mismatch: got {reg[key]}, expected {value}")
    if reg["pclk_hz"] * 4 != reg["ides_fclk_hz"]:
        raise RuntimeError(f"PCLK/FCLK mismatch: pclk={reg['pclk_hz']} fclk={reg['ides_fclk_hz']}")
    return reg


def choose_capture(pclk_hz: int, analyzer: str = "dslogic") -> tuple[int, int]:
    if analyzer == "la5016":
        if pclk_hz >= 40_000_000:
            samplerate = 500_000_000
            cycles = 1000
        elif pclk_hz >= 5_000_000:
            samplerate = 100_000_000
            cycles = 500
        else:
            samplerate = 20_000_000
            cycles = 300
        samples = max(200_000, int(samplerate * cycles / max(pclk_hz, 1)))
        return samplerate, min(samples, 5_000_000)

    if pclk_hz >= 80_000_000:
        samplerate = 500_000_000
        cycles = 1000
    elif pclk_hz >= 40_000_000:
        samplerate = 250_000_000
        cycles = 800
    elif pclk_hz >= 5_000_000:
        samplerate = 100_000_000
        cycles = 500
    else:
        samplerate = 20_000_000
        cycles = 300
    samples = max(200_000, int(samplerate * cycles / max(pclk_hz, 1)))
    return samplerate, min(samples, 5_000_000)


def sr_output_path(requested: Path) -> Path:
    if requested.name.startswith(("ds_", "hb_")):
        return requested.with_suffix(".sr")
    return requested.with_name(f"ds_{requested.stem}.sr")


def capture_dslogic(args, profile_name: str, reg: dict, out_dir: Path) -> Path:
    samplerate, samples = choose_capture(reg["pclk_hz"], "dslogic")
    requested = out_dir / f"{profile_name}_tag_{reg['config_tag']:02x}_pclk_{rate_text(reg['pclk_hz'])}.sr"
    cmd = [
        sys.executable,
        str(args.dslogic_capture),
        "--samplerate", dslogic_rate_text(samplerate),
        "--samples", str(samples),
        "--channels", dslogic_channels_text(args.channels),
        "--out", str(requested),
        "--threshold", dslogic_threshold_text(args.threshold),
        "--trigger", args.trigger,
        "--trigger-pos", str(args.trigger_pos),
        "--no-default-decoders",
    ]
    subprocess.run(cmd, check=True)
    return sr_output_path(requested)


def scan_kingst(sigrok: str) -> tuple[str, str]:
    proc = subprocess.run(
        [sigrok, "--scan"],
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        check=False,
    )
    match = re.search(r"(kingst-la2016:[^\s]+)\s+-\s+Kingst LA5016", proc.stdout)
    if not match:
        raise RuntimeError("Kingst LA5016 not found in sigrok-cli --scan output")
    return match.group(1), proc.stdout


def kingst_driver(args) -> str:
    if args.driver != "auto":
        return args.driver
    cached = getattr(args, "_la5016_driver", None)
    if cached:
        return cached
    driver, scan = scan_kingst(args.sigrok)
    args._la5016_driver = driver
    args._la5016_scan = scan
    return driver


def capture_la5016(args, profile_name: str, reg: dict, out_dir: Path) -> Path:
    samplerate, samples = choose_capture(reg["pclk_hz"], "la5016")
    sr_path = out_dir / f"la5016_{profile_name}_tag_{reg['config_tag']:02x}_pclk_{rate_text(reg['pclk_hz'])}.sr"
    driver = kingst_driver(args)
    cmd = [
        args.sigrok,
        "-d", driver,
        "-C", args.channels,
        "-c", f"samplerate={sigrok_rate_text(samplerate)}",
        "-c", f"voltage_threshold={sigrok_threshold_text(args.threshold)}",
        "--samples", str(samples),
        "-O", "srzip",
        "-o", str(sr_path),
    ]
    proc = subprocess.run(cmd, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, check=False)
    if proc.returncode != 0:
        raise RuntimeError(f"sigrok LA5016 capture failed ({proc.returncode}):\n{proc.stdout}")
    convert_dsl_if_possible(args, sr_path)
    return sr_path


def convert_dsl_if_possible(args, sr_path: Path) -> Path | None:
    if args.no_dsl:
        return None
    if not args.dsl_converter or not args.dsl_converter.exists():
        print(f"warning: DSView converter not found, skip .dsl: {args.dsl_converter}")
        return None
    dsl_path = sr_path.with_suffix(".dsl")
    subprocess.run(
        [
            sys.executable,
            str(args.dsl_converter),
            str(sr_path),
            "-o",
            str(dsl_path),
            "--force",
            "--no-default-decoders",
        ],
        check=True,
    )
    return dsl_path


def resolve_analyzer(args) -> str:
    cached = getattr(args, "_resolved_analyzer", None)
    if cached:
        return cached
    if args.analyzer != "auto":
        args._resolved_analyzer = args.analyzer
        return args._resolved_analyzer
    try:
        kingst_driver(args)
        args._resolved_analyzer = "la5016"
        return args._resolved_analyzer
    except Exception:
        pass
    if args.dslogic_capture.exists():
        args._resolved_analyzer = "dslogic"
        return args._resolved_analyzer
    raise RuntimeError("no supported logic analyzer found: LA5016 via sigrok-cli or DSLogic helper")


def capture_with_analyzer(args, profile_name: str, reg: dict, out_dir: Path) -> Path:
    analyzer = resolve_analyzer(args)
    if analyzer == "la5016":
        return capture_la5016(args, profile_name, reg, out_dir)
    if analyzer == "dslogic":
        return capture_dslogic(args, profile_name, reg, out_dir)
    raise RuntimeError(f"unsupported analyzer: {analyzer}")


def read_sr_words(path: Path) -> tuple[dict, list[int]]:
    with zipfile.ZipFile(path, "r") as zf:
        cfg = configparser.ConfigParser()
        cfg.optionxform = str
        cfg.read_string(zf.read("metadata").decode("utf-8", errors="replace"))
        dev = cfg["device 1"]
        metadata = {
            "samplerate": dev["samplerate"],
            "unitsize": dev.get("unitsize", "1"),
        }
        payload_names = []
        for name in zf.namelist():
            match = re.fullmatch(r"logic-1-(\d+)", name)
            if match:
                payload_names.append((int(match.group(1)), name))
        if "logic-1-1" in zf.namelist() and not payload_names:
            payload_names.append((1, "logic-1-1"))
        payload = b"".join(zf.read(name) for _, name in sorted(payload_names))
    unitsize = int(metadata["unitsize"], 0)
    payload = payload[:len(payload) - (len(payload) % unitsize)]
    words = [
        int.from_bytes(payload[index:index + unitsize], "little")
        for index in range(0, len(payload), unitsize)
    ]
    return metadata, words


def measure_frequency(sr_path: Path, bit: int) -> dict:
    metadata, words = read_sr_words(sr_path)
    samplerate = parse_samplerate(metadata["samplerate"])
    if not words:
        raise RuntimeError(f"empty capture: {sr_path}")
    prev = (words[0] >> bit) & 1
    edges = []
    for index, word in enumerate(words[1:], start=1):
        cur = (word >> bit) & 1
        if prev == 0 and cur == 1:
            edges.append(index)
        prev = cur
    if len(edges) < 2:
        raise RuntimeError(f"not enough rising edges on bit {bit}: {sr_path}")
    cycles = len(edges) - 1
    span = edges[-1] - edges[0]
    return {
        "samplerate_hz": samplerate,
        "rising_edges": len(edges),
        "span_samples": span,
        "measured_hz": cycles * samplerate / span,
    }


def open_device(args):
    spi = load_hbprobe_spi(args.hbprobe_tools)
    dev = spi.find_device()
    spi.ctrl_config(dev, args.spi_clock, args.spi_mode)
    return spi, dev


def add_common_args(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("--hbprobe-tools", type=Path, default=DEFAULT_HBPROBE_TOOLS)
    parser.add_argument("--spi-clock", type=parse_rate, default=1_000_000)
    parser.add_argument("--spi-mode", type=int, default=0)


def command_smoke(args) -> int:
    spi, dev = open_device(args)
    _ = reg_read8(spi, dev, 0x00)
    fw_id = reg_read8(spi, dev, 0x00)
    version = reg_read8(spi, dev, 0x01)
    topology = reg_read8(spi, dev, 0x23)
    sdiv = reg_read8(spi, dev, 0x32)
    status = reg_read8(spi, dev, 0x21)
    reg_write8(spi, dev, 0x02, args.scratch)
    scratch = reg_read8(spi, dev, 0x02)
    print(
        f"id=0x{fw_id:02x} version=0x{version:02x} topology=0x{topology:02x} "
        f"sdiv={sdiv} status=0x{status:02x} scratch=0x{scratch:02x}"
    )
    if fw_id != 0xA9 or version != 0x65 or topology != 0xD4 or sdiv != 4 or scratch != args.scratch:
        raise RuntimeError("SDIV4 direct SPI smoke failed")
    return 0


def run_profiles(args, selected: list[str]) -> list[dict]:
    spi, dev = open_device(args)
    _ = reg_read8(spi, dev, 0x00)
    fw_id = reg_read8(spi, dev, 0x00)
    version = reg_read8(spi, dev, 0x01)
    if fw_id != 0xA9 or version != 0x65:
        raise RuntimeError(f"unexpected FPGA id/version: 0x{fw_id:02x}/0x{version:02x}")

    stamp = datetime.now().strftime("%Y%m%d_%H%M%S")
    analyzer_label = "spi_pll_sdiv4_direct"
    if args.capture:
        analyzer_label += f"_{resolve_analyzer(args)}"
    else:
        analyzer_label += "_spi"
    out_dir = args.out_dir or (REPO_ROOT / "capture" / f"{analyzer_label}_{stamp}")
    out_dir.mkdir(parents=True, exist_ok=True)

    rows = []
    for name in selected:
        entry = PROFILES[name]
        reg = configure_profile(spi, dev, entry, args.lock_timeout_s)
        time.sleep(args.settle_ms / 1000.0)
        row = {
            **reg,
            "profile": name,
            "osr": entry["osr"],
            "odiv": entry["odiv"],
            "pass": True,
        }
        if args.capture:
            sr_path = capture_with_analyzer(args, name, reg, out_dir)
            pclk_meas = measure_frequency(sr_path, 0)
            measured_pclk = pclk_meas["measured_hz"]
            pclk_error_ppm = (measured_pclk - reg["pclk_hz"]) * 1_000_000.0 / reg["pclk_hz"]
            row.update({
                "capture_sr": str(sr_path),
                "capture_dsl": str(sr_path.with_suffix(".dsl")) if sr_path.with_suffix(".dsl").exists() else "",
                "analyzer": resolve_analyzer(args),
                "la_samplerate_hz": pclk_meas["samplerate_hz"],
                "la_rising_edges": pclk_meas["rising_edges"],
                "measured_pclk_hz": measured_pclk,
                "pclk_error_ppm": pclk_error_ppm,
            })
            if args.max_fclk_measure_hz > 0 and reg["ides_fclk_hz"] <= args.max_fclk_measure_hz:
                fclk_meas = measure_frequency(sr_path, 1)
                measured_fclk = fclk_meas["measured_hz"]
                fclk_error_ppm = (measured_fclk - reg["ides_fclk_hz"]) * 1_000_000.0 / reg["ides_fclk_hz"]
                row.update({
                    "measured_fclk_hz": measured_fclk,
                    "fclk_error_ppm": fclk_error_ppm,
                    "fclk_rising_edges": fclk_meas["rising_edges"],
                })
                row["pass"] = abs(pclk_error_ppm) <= args.tolerance_ppm and abs(fclk_error_ppm) <= args.tolerance_ppm
            else:
                row["pass"] = abs(pclk_error_ppm) <= args.tolerance_ppm
        rows.append(row)

        suffix = ""
        if args.capture:
            suffix = f" measured_pclk={row['measured_pclk_hz']:.3f}Hz pclk_error={row['pclk_error_ppm']:.2f}ppm"
            if "measured_fclk_hz" in row:
                suffix += f" measured_fclk={row['measured_fclk_hz']:.3f}Hz fclk_error={row['fclk_error_ppm']:.2f}ppm"
            suffix += f" pass={row['pass']}"
        print(
            f"profile={name} tag=0x{reg['config_tag']:02x} "
            f"IDIV/FBDIV/ODIV={(64 - reg['idsel'])}/{(64 - reg['fbdsel'])}/{entry['odiv']} "
            f"ODSEL=0x{reg['odsel']:02x} CLKOUT={rate_text(reg['pll_clkout_hz'])} "
            f"FCLK={rate_text(reg['ides_fclk_hz'])} PCLK={rate_text(reg['pclk_hz'])} "
            f"status=0x{reg['status']:02x}{suffix}"
        )

    csv_path = out_dir / "results.csv"
    json_path = out_dir / "results.json"
    fields = sorted({key for row in rows for key in row})
    with csv_path.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=fields)
        writer.writeheader()
        writer.writerows(rows)
    json_path.write_text(json.dumps({
        "created_at": stamp,
        "fw_id": fw_id,
        "fw_version": version,
        "rows": rows,
    }, indent=2), encoding="utf-8")
    print(f"csv: {csv_path}")
    print(f"json: {json_path}")
    return rows


def command_configure(args) -> int:
    failed = [row for row in run_profiles(args, [args.profile]) if not row["pass"]]
    return 1 if failed else 0


def command_sweep(args) -> int:
    selected = args.profiles or list(PROFILES)
    failed = [row for row in run_profiles(args, selected) if not row["pass"]]
    return 1 if failed else 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_smoke = sub.add_parser("smoke")
    add_common_args(p_smoke)
    p_smoke.add_argument("--scratch", type=parse_int, default=0xD4)
    p_smoke.set_defaults(func=command_smoke)

    for name, handler in (("configure", command_configure), ("sweep", command_sweep)):
        p = sub.add_parser(name)
        add_common_args(p)
        p.add_argument("--lock-timeout-s", type=float, default=1.0)
        p.add_argument("--settle-ms", type=float, default=30.0)
        p.add_argument("--capture", action="store_true")
        p.add_argument("--analyzer", choices=("auto", "dslogic", "la5016"), default="auto")
        p.add_argument("--dslogic-capture", type=Path, default=DEFAULT_DSLOGIC_CAPTURE)
        p.add_argument("--sigrok", default="sigrok-cli")
        p.add_argument("--driver", default="auto")
        p.add_argument("--channels", default="CH0,CH1,CH2,CH3,CH4,CH5,CH6,CH7")
        p.add_argument("--threshold", default="1.4-1.4")
        p.add_argument("--trigger", default="CH0=r")
        p.add_argument("--trigger-pos", default="10")
        p.add_argument("--dsl-converter", type=Path, default=DEFAULT_DSL_CONVERTER)
        p.add_argument("--no-dsl", action="store_true")
        p.add_argument("--tolerance-ppm", type=float, default=3000.0)
        p.add_argument(
            "--max-fclk-measure-hz",
            type=parse_rate,
            default=0,
            help="Optionally measure CH1 raw FCLK up to this frequency; default disables FCLK pass gating.",
        )
        p.add_argument("--out-dir", type=Path)
        if name == "configure":
            p.add_argument("profile", choices=sorted(PROFILES))
        else:
            p.add_argument("--profiles", nargs="*", choices=sorted(PROFILES))
        p.set_defaults(func=handler)

    args = parser.parse_args()
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
