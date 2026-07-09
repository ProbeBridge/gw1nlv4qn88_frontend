#!/usr/bin/env python3
import argparse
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
DEFAULT_HBPROBE_TOOLS = Path("G:/agent_test_project/daplinkv2_hw/code/hbprobe/tools")
DEFAULT_DSL_CONVERTER = Path("G:/agent_test_project/daplinkv2_hw/skill/sr_to_dsview_fast.py")


def parse_rate(text):
    value = text.strip().lower().replace("_", "")
    match = re.fullmatch(r"([0-9]+(?:\.[0-9]+)?)([kmgt]?)(?:hz)?", value)
    if not match:
        raise argparse.ArgumentTypeError(f"bad rate: {text}")
    scale = {"": 1, "k": 1_000, "m": 1_000_000, "g": 1_000_000_000}[match.group(2)]
    return int(round(float(match.group(1)) * scale))


def rate_text(hz):
    if hz % 1_000_000 == 0:
        return f"{hz // 1_000_000}M"
    if hz % 1_000 == 0:
        return f"{hz // 1_000}K"
    return f"{hz}Hz"


def sigrok_rate_text(hz):
    if hz % 1_000_000 == 0:
        return f"{hz // 1_000_000} MHz"
    if hz % 1_000 == 0:
        return f"{hz // 1_000} kHz"
    return f"{hz} Hz"


def parse_samplerate(text):
    value = text.strip().lower()
    match = re.fullmatch(r"([0-9]+(?:\.[0-9]+)?)\s*([kmgt]?)(?:hz)?", value)
    if not match:
        return float(value)
    scale = {"": 1, "k": 1_000, "m": 1_000_000, "g": 1_000_000_000}[match.group(2)]
    return float(match.group(1)) * scale


def load_hbprobe_tools(path):
    sys.path.insert(0, str(path))
    import hbprobe_fpga_spi as spi

    return spi


def read_u32_le(spi, dev, addr):
    value = 0
    for index in range(4):
        value |= spi.spi_reg_read8_checked(dev, addr + index) << (8 * index)
    return value


def wait_stable_lock(spi, dev, timeout_s):
    deadline = time.time() + timeout_s
    last = 0
    while time.time() < deadline:
        last = spi.spi_reg_read8_checked(dev, 0x21, "pll low status")
        if (last & 0x07) == 0x07:
            return last
        time.sleep(0.01)
    raise RuntimeError(f"PLL did not reach stable lock, last status=0x{last:02x}")


def configure_and_readback(spi, dev, timeout_s):
    spi.spi_reg_write8_checked(dev, 0x20, 0x00, "clock disable")
    spi.spi_reg_write8_checked(dev, 0x34, 0x01, "pll reset pulse")
    spi.spi_reg_write8_checked(dev, 0x20, 0x01, "clock enable")
    status = wait_stable_lock(spi, dev, timeout_s)
    return {
        "status": status,
        "profile_id": spi.spi_reg_read8_checked(dev, 0x22, "profile id"),
        "pre_div": spi.spi_reg_read8_checked(dev, 0x23, "pre divider"),
        "clkout_hz": read_u32_le(spi, dev, 0x24),
        "clkoutd_hz": read_u32_le(spi, dev, 0x28),
        "fclk_hz": read_u32_le(spi, dev, 0x2C),
        "pclk_hz": read_u32_le(spi, dev, 0x30),
        "idiv_sel": spi.spi_reg_read8_checked(dev, 0x35, "idiv sel"),
        "fbdiv_sel": spi.spi_reg_read8_checked(dev, 0x36, "fbdiv sel"),
        "odiv_sel": spi.spi_reg_read8_checked(dev, 0x37, "odiv sel"),
        "sdiv_sel": spi.spi_reg_read8_checked(dev, 0x38, "sdiv sel"),
    }


def scan_kingst(sigrok):
    proc = subprocess.run([sigrok, "--scan"], text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    match = re.search(r"(kingst-la2016:[^\s]+)\s+-\s+Kingst LA5016", proc.stdout)
    if not match:
        raise RuntimeError("Kingst LA5016 not found")
    return match.group(1), proc.stdout


def capture_sr(sigrok, driver, channels, threshold, samplerate, samples, output):
    cmd = [
        sigrok,
        "-d", driver,
        "-C", channels,
        "-c", f"samplerate={sigrok_rate_text(samplerate)}",
        "-c", f"voltage_threshold={threshold}",
        "--samples", str(samples),
        "-O", "srzip",
        "-o", str(output),
    ]
    proc = subprocess.run(cmd, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if proc.returncode != 0:
        raise RuntimeError(f"sigrok capture failed ({proc.returncode}):\n{proc.stdout}")
    return cmd, proc.stdout


def parse_sr_metadata(text):
    result = {}
    for line in text.splitlines():
        if "=" in line:
            key, value = line.split("=", 1)
            result[key.strip()] = value.strip()
    return result


def read_sr_words(path):
    with zipfile.ZipFile(path, "r") as zf:
        metadata = parse_sr_metadata(zf.read("metadata").decode("utf-8", errors="replace"))
        unitsize = int(metadata.get("unitsize", "2"), 0)
        payload_names = []
        for name in zf.namelist():
            match = re.fullmatch(r"logic-1-(\d+)", name)
            if match:
                payload_names.append((int(match.group(1)), name))
        payload = b"".join(zf.read(name) for _, name in sorted(payload_names))
    payload = payload[: len(payload) - (len(payload) % unitsize)]
    return metadata, [int.from_bytes(payload[i:i + unitsize], "little") for i in range(0, len(payload), unitsize)]


def measure_frequency(sr_path, bit):
    metadata, words = read_sr_words(sr_path)
    samplerate = parse_samplerate(metadata["samplerate"])
    prev = (words[0] >> bit) & 1 if words else 0
    edges = []
    for index, word in enumerate(words[1:], start=1):
        cur = (word >> bit) & 1
        if prev == 0 and cur == 1:
            edges.append(index)
        prev = cur
    if len(edges) < 2:
        raise RuntimeError(f"not enough rising edges in {sr_path}")
    cycles = len(edges) - 1
    span = edges[-1] - edges[0]
    return {
        "samplerate_hz": samplerate,
        "rising_edges": len(edges),
        "span_samples": span,
        "measured_hz": cycles * samplerate / span,
    }


def convert_dsl(converter, sr_path):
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
    return dsl_path


def main():
    parser = argparse.ArgumentParser(description="Verify static low rPLL 2-CLKDIV PCLK with SPI and LA5016")
    parser.add_argument("--hbprobe-tools", type=Path, default=DEFAULT_HBPROBE_TOOLS)
    parser.add_argument("--spi-clock", type=parse_rate, default=1_000_000)
    parser.add_argument("--spi-mode", type=int, default=0)
    parser.add_argument("--sigrok", default="sigrok-cli")
    parser.add_argument("--driver", default="auto")
    parser.add_argument("--channels", default="CH0,CH1,CH2,CH3,CH4,CH5,CH6,CH7")
    parser.add_argument("--threshold", default="1.4-1.4")
    parser.add_argument("--samplerate", type=parse_rate, default=5_000_000)
    parser.add_argument("--samples", type=int, default=500_000)
    parser.add_argument("--measure-bit", type=int, default=0)
    parser.add_argument("--lock-timeout-s", type=float, default=1.0)
    parser.add_argument("--tolerance-ppm", type=float, default=2000.0)
    parser.add_argument("--out-dir", type=Path)
    parser.add_argument("--dsl-converter", type=Path, default=DEFAULT_DSL_CONVERTER)
    args = parser.parse_args()

    spi = load_hbprobe_tools(args.hbprobe_tools)
    dev = spi.find_device()
    spi.ctrl_config(dev, args.spi_clock, args.spi_mode)
    _ = spi.spi_reg_read8_checked(dev, 0x00, "warmup")
    fw_id = spi.spi_reg_read8_checked(dev, 0x00, "id")
    fw_version = spi.spi_reg_read8_checked(dev, 0x01, "version")
    if fw_id != 0xA9:
        raise RuntimeError(f"unexpected FPGA SPI ID: 0x{fw_id:02x}")
    if fw_version != 0x63:
        raise RuntimeError(f"unexpected 2-CLKDIV low probe version: 0x{fw_version:02x}")

    reg = configure_and_readback(spi, dev, args.lock_timeout_s)
    if reg["clkoutd_hz"] // reg["pre_div"] != reg["fclk_hz"]:
        raise RuntimeError(f"FCLK readback mismatch: {reg}")
    if reg["fclk_hz"] // 4 != reg["pclk_hz"]:
        raise RuntimeError(f"PCLK readback mismatch: {reg}")

    driver, scan = scan_kingst(args.sigrok) if args.driver == "auto" else (args.driver, "")

    stamp = datetime.now().strftime("%Y%m%d_%H%M%S")
    out_dir = args.out_dir or (REPO_ROOT / "capture" / f"spi_pll_clock_la_2clkdiv_low_{rate_text(reg['pclk_hz'])}_{stamp}")
    out_dir.mkdir(parents=True, exist_ok=True)
    sr_path = out_dir / f"profile_{reg['profile_id']:02x}_pclk_{rate_text(reg['pclk_hz'])}.sr"
    cmd, sigrok_log = capture_sr(
        args.sigrok,
        driver,
        args.channels,
        args.threshold,
        args.samplerate,
        args.samples,
        sr_path,
    )
    dsl_path = convert_dsl(args.dsl_converter, sr_path)
    meas = measure_frequency(sr_path, args.measure_bit)
    measured_pclk = meas["measured_hz"]
    error_ppm = (measured_pclk - reg["pclk_hz"]) * 1_000_000.0 / reg["pclk_hz"]
    passed = abs(error_ppm) <= args.tolerance_ppm

    row = {
        **reg,
        "fw_id": fw_id,
        "fw_version": fw_version,
        "la_capture": str(sr_path),
        "dsl_capture": str(dsl_path),
        "la_samplerate_hz": meas["samplerate_hz"],
        "la_samples": args.samples,
        "la_measure_bit": args.measure_bit,
        "la_rising_edges": meas["rising_edges"],
        "measured_pclk_hz": measured_pclk,
        "pclk_error_ppm": error_ppm,
        "pass": passed,
        "sigrok_command": " ".join(str(part) for part in cmd),
        "sigrok_log": sigrok_log.strip(),
    }

    csv_path = out_dir / "results.csv"
    json_path = out_dir / "results.json"
    with csv_path.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=sorted(row))
        writer.writeheader()
        writer.writerow(row)
    json_path.write_text(json.dumps({
        "created_at": stamp,
        "driver": driver,
        "scan": scan,
        "row": row,
    }, indent=2), encoding="utf-8")

    print(
        f"profile=0x{reg['profile_id']:02x} CLKOUT={rate_text(reg['clkout_hz'])} "
        f"CLKOUTD={rate_text(reg['clkoutd_hz'])} prediv={reg['pre_div']} "
        f"FCLK={rate_text(reg['fclk_hz'])} PCLK={reg['pclk_hz']}Hz "
        f"measured={measured_pclk:.3f}Hz error={error_ppm:.2f}ppm pass={passed}"
    )
    print(f"csv: {csv_path}")
    print(f"json: {json_path}")
    print(f"sr: {sr_path}")
    print(f"dsl: {dsl_path}")
    if not passed:
        raise SystemExit("PCLK measurement failed tolerance")


if __name__ == "__main__":
    main()
