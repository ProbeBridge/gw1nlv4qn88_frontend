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

PROFILE_TABLE = {
    2: [
        {"tag": 0, "target": 800_000_000, "ides_fclk": 400_000_000, "pclk": 100_000_000, "idsel": 63, "fbdsel": 48, "odsel": 0b111111, "path": 0, "path_k": 1},
        {"tag": 1, "target": 600_000_000, "ides_fclk": 300_000_000, "pclk": 75_000_000, "idsel": 63, "fbdsel": 52, "odsel": 0b111111, "path": 0, "path_k": 1},
        {"tag": 2, "target": 500_000_000, "ides_fclk": 250_000_000, "pclk": 62_500_000, "idsel": 63, "fbdsel": 54, "odsel": 0b111111, "path": 0, "path_k": 1},
        {"tag": 3, "target": 400_000_000, "ides_fclk": 400_000_000, "pclk": 100_000_000, "idsel": 63, "fbdsel": 48, "odsel": 0b111111, "path": 0, "path_k": 1},
        {"tag": 4, "target": 300_000_000, "ides_fclk": 300_000_000, "pclk": 75_000_000, "idsel": 63, "fbdsel": 52, "odsel": 0b111111, "path": 0, "path_k": 1},
        {"tag": 5, "target": 200_000_000, "ides_fclk": 400_000_000, "pclk": 100_000_000, "idsel": 63, "fbdsel": 48, "odsel": 0b111111, "path": 0, "path_k": 1},
        {"tag": 6, "target": 100_000_000, "ides_fclk": 400_000_000, "pclk": 100_000_000, "idsel": 63, "fbdsel": 48, "odsel": 0b111111, "path": 0, "path_k": 1},
        {"tag": 7, "target": 80_000_000, "ides_fclk": 320_000_000, "pclk": 80_000_000, "idsel": 59, "fbdsel": 0, "odsel": 0b111111, "path": 0, "path_k": 1},
        {"tag": 8, "target": 60_000_000, "ides_fclk": 240_000_000, "pclk": 60_000_000, "idsel": 59, "fbdsel": 16, "odsel": 0b111111, "path": 0, "path_k": 1},
        {"tag": 9, "target": 50_000_000, "ides_fclk": 200_000_000, "pclk": 50_000_000, "idsel": 63, "fbdsel": 56, "odsel": 0b111111, "path": 0, "path_k": 1},
        {"tag": 10, "target": 40_000_000, "ides_fclk": 160_000_000, "pclk": 40_000_000, "idsel": 59, "fbdsel": 32, "odsel": 0b111111, "path": 0, "path_k": 1},
        {"tag": 11, "target": 30_000_000, "ides_fclk": 120_000_000, "pclk": 30_000_000, "idsel": 59, "fbdsel": 40, "odsel": 0b111111, "path": 0, "path_k": 1},
        {"tag": 12, "target": 20_000_000, "ides_fclk": 80_000_000, "pclk": 20_000_000, "idsel": 59, "fbdsel": 48, "odsel": 0b111111, "path": 0, "path_k": 1},
        {"tag": 13, "target": 10_000_000, "ides_fclk": 40_000_000, "pclk": 10_000_000, "idsel": 63, "fbdsel": 48, "odsel": 0b111111, "path": 1, "path_k": 10},
        {"tag": 14, "target": 5_000_000, "ides_fclk": 20_000_000, "pclk": 5_000_000, "idsel": 63, "fbdsel": 56, "odsel": 0b111111, "path": 1, "path_k": 10},
        {"tag": 15, "target": 2_000_000, "ides_fclk": 8_000_000, "pclk": 2_000_000, "idsel": 59, "fbdsel": 48, "odsel": 0b111111, "path": 1, "path_k": 10},
        {"tag": 16, "target": 1_000_000, "ides_fclk": 4_000_000, "pclk": 1_000_000, "idsel": 63, "fbdsel": 48, "odsel": 0b111111, "path": 2, "path_k": 100},
        {"tag": 17, "target": 500_000, "ides_fclk": 2_000_000, "pclk": 500_000, "idsel": 63, "fbdsel": 56, "odsel": 0b111111, "path": 2, "path_k": 100},
        {"tag": 18, "target": 200_000, "ides_fclk": 800_000, "pclk": 200_000, "idsel": 59, "fbdsel": 48, "odsel": 0b111111, "path": 2, "path_k": 100},
        {"tag": 19, "target": 125_000, "ides_fclk": 500_000, "pclk": 125_000, "idsel": 59, "fbdsel": 44, "odsel": 0b111111, "path": 3, "path_k": 200},
        {"tag": 20, "target": 100_000, "ides_fclk": 400_000, "pclk": 100_000, "idsel": 59, "fbdsel": 48, "odsel": 0b111111, "path": 3, "path_k": 200},
    ],
}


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


def write_u32_le(spi, dev, addr, value, label):
    for index in range(4):
        spi.spi_reg_write8_checked(dev, addr + index, (value >> (8 * index)) & 0xFF, f"{label}[{index}]")


def wait_lock(spi, dev, timeout_s):
    deadline = time.time() + timeout_s
    last = 0
    while time.time() < deadline:
        last = spi.spi_reg_read8_checked(dev, 0x21, "pll status")
        if (last & 0x07) == 0x03:
            return last
        time.sleep(0.01)
    raise RuntimeError(f"PLL did not lock, last status=0x{last:02x}")


def configure_profile(spi, dev, entry, timeout_s):
    spi.spi_reg_write8_checked(dev, 0x20, 0x00, "clock disable")
    spi.spi_reg_write8_checked(dev, 0x22, entry["tag"], "config tag")
    write_u32_le(spi, dev, 0x24, entry["target"], "target rate")
    write_u32_le(spi, dev, 0x28, entry["ides_fclk"], "ides fclk")
    write_u32_le(spi, dev, 0x2C, entry["pclk"], "pclk")
    spi.spi_reg_write8_checked(dev, 0x30, entry["idsel"], "pll idsel")
    spi.spi_reg_write8_checked(dev, 0x31, entry["fbdsel"], "pll fbdsel")
    spi.spi_reg_write8_checked(dev, 0x33, entry["odsel"], "pll odsel")
    spi.spi_reg_write8_checked(dev, 0x35, entry["path"], "fclk path")
    spi.spi_reg_write8_checked(dev, 0x20, 0x01, "clock enable")
    status = wait_lock(spi, dev, timeout_s)
    read_tag = spi.spi_reg_read8_checked(dev, 0x22, "config tag readback")
    target_hz = read_u32_le(spi, dev, 0x24)
    ides_fclk_hz = read_u32_le(spi, dev, 0x28)
    pclk_hz = read_u32_le(spi, dev, 0x2C)
    idsel = spi.spi_reg_read8_checked(dev, 0x30, "idsel")
    fbdsel = spi.spi_reg_read8_checked(dev, 0x31, "fbdsel")
    sdiv = spi.spi_reg_read8_checked(dev, 0x32, "sdiv")
    odsel = spi.spi_reg_read8_checked(dev, 0x33, "odsel")
    fclk_path = spi.spi_reg_read8_checked(dev, 0x35, "fclk path")
    fclk_path_k = spi.spi_reg_read8_checked(dev, 0x36, "fclk path k")
    if read_tag != entry["tag"]:
        raise RuntimeError(f"config tag mismatch: got {read_tag}, expected {entry['tag']}")
    if target_hz != entry["target"]:
        raise RuntimeError(f"target rate mismatch: got {target_hz}, expected {entry['target']}")
    if ides_fclk_hz != entry["ides_fclk"]:
        raise RuntimeError(f"IDES FCLK shadow mismatch: got {ides_fclk_hz}, expected {entry['ides_fclk']}")
    if pclk_hz != entry["pclk"]:
        raise RuntimeError(f"PCLK shadow mismatch: got {pclk_hz}, expected {entry['pclk']}")
    if idsel != entry["idsel"] or fbdsel != entry["fbdsel"] or odsel != entry["odsel"]:
        raise RuntimeError(
            f"PLL readback mismatch: idsel/fbdsel/odsel got {idsel}/{fbdsel}/{odsel}, "
            f"expected {entry['idsel']}/{entry['fbdsel']}/{entry['odsel']}"
        )
    if fclk_path != entry["path"] or fclk_path_k != entry["path_k"]:
        raise RuntimeError(
            f"FCLK path readback mismatch: got path={fclk_path} K={fclk_path_k}, "
            f"expected path={entry['path']} K={entry['path_k']}"
        )
    if pclk_hz * 4 != ides_fclk_hz:
        raise RuntimeError(f"pclk/fclk readback mismatch: pclk={pclk_hz}, ides_fclk={ides_fclk_hz}")
    return {
        "status": status,
        "config_tag": entry["tag"],
        "target_rate_hz": target_hz,
        "ides_fclk_hz": ides_fclk_hz,
        "pclk_hz": pclk_hz,
        "idsel": idsel,
        "fbdsel": fbdsel,
        "sdiv": sdiv,
        "odsel": odsel,
        "fclk_path": fclk_path,
        "fclk_path_k": fclk_path_k,
    }


def scan_kingst(sigrok):
    proc = subprocess.run([sigrok, "--scan"], text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    match = re.search(r"(kingst-la2016:[^\s]+)\s+-\s+Kingst LA5016", proc.stdout)
    if not match:
        raise RuntimeError("Kingst LA5016 not found")
    return match.group(1), proc.stdout


def choose_capture(pclk_hz):
    if pclk_hz >= 50_000_000:
        samplerate = 500_000_000
    elif pclk_hz >= 5_000_000:
        samplerate = 100_000_000
    elif pclk_hz >= 500_000:
        samplerate = 20_000_000
    else:
        samplerate = 5_000_000
    cycles = 500 if pclk_hz >= 1_000_000 else 80
    samples = max(200_000, int(samplerate * cycles / max(pclk_hz, 1)))
    samples = min(samples, 5_000_000)
    return samplerate, samples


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
    words = [int.from_bytes(payload[i:i + unitsize], "little") for i in range(0, len(payload), unitsize)]
    return metadata, words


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


def main():
    parser = argparse.ArgumentParser(description="Verify SPI-selected PLL FCLK/PCLK with LA5016")
    parser.add_argument("--hbprobe-tools", type=Path, default=DEFAULT_HBPROBE_TOOLS)
    parser.add_argument("--spi-clock", type=parse_rate, default=1_000_000)
    parser.add_argument("--spi-mode", type=int, default=0)
    parser.add_argument("--sigrok", default="sigrok-cli")
    parser.add_argument("--driver", default="auto")
    parser.add_argument("--channels", default="CH0,CH1,CH2,CH3,CH4,CH5,CH6,CH7")
    parser.add_argument("--threshold", default="1.4-1.4")
    parser.add_argument("--measure-bit", type=int, default=0)
    parser.add_argument("--profiles", nargs="*", type=parse_rate)
    parser.add_argument("--sdiv", type=int, choices=sorted(PROFILE_TABLE), help="expected fixed CLKOUTD SDIV bitstream")
    parser.add_argument("--out-dir", type=Path)
    parser.add_argument("--settle-ms", type=float, default=30.0)
    parser.add_argument("--lock-timeout-s", type=float, default=1.0)
    parser.add_argument("--tolerance-ppm", type=float, default=1000.0)
    args = parser.parse_args()

    spi = load_hbprobe_tools(args.hbprobe_tools)
    dev = spi.find_device()
    spi.ctrl_config(dev, args.spi_clock, args.spi_mode)
    _ = spi.spi_reg_read8_checked(dev, 0x00, "warmup")
    fw_id = spi.spi_reg_read8_checked(dev, 0x00, "id")
    fw_version = spi.spi_reg_read8_checked(dev, 0x01, "version")
    detected_sdiv = spi.spi_reg_read8_checked(dev, 0x32, "sdiv")
    if fw_id != 0xA9:
        raise RuntimeError(f"unexpected FPGA SPI ID: 0x{fw_id:02x}")
    if fw_version != 0x62:
        raise RuntimeError(f"unexpected FPGA SPI/PLL dynamic version: 0x{fw_version:02x}")
    if args.sdiv is not None and detected_sdiv != args.sdiv:
        raise RuntimeError(f"SDIV bitstream mismatch: got {detected_sdiv}, expected {args.sdiv}")
    if detected_sdiv not in PROFILE_TABLE:
        raise RuntimeError(f"no host-side PLL table for detected SDIV={detected_sdiv}")

    table = PROFILE_TABLE[detected_sdiv]
    wanted = set(args.profiles) if args.profiles else {entry["target"] for entry in table}
    selected = [entry for entry in table if entry["target"] in wanted]
    missing = wanted - {entry["target"] for entry in selected}
    if missing:
        raise RuntimeError(f"unsupported requested rates for SDIV={detected_sdiv}: {sorted(missing)}")

    driver, scan = scan_kingst(args.sigrok) if args.driver == "auto" else (args.driver, "")

    stamp = datetime.now().strftime("%Y%m%d_%H%M%S")
    out_dir = args.out_dir or (REPO_ROOT / "capture" / f"spi_pll_clock_la_sdiv{detected_sdiv}_{stamp}")
    out_dir.mkdir(parents=True, exist_ok=True)

    rows = []
    for entry in selected:
        reg = configure_profile(spi, dev, entry, args.lock_timeout_s)
        time.sleep(args.settle_ms / 1000.0)
        samplerate, samples = choose_capture(reg["pclk_hz"])
        sr_path = out_dir / f"cfg{entry['tag']:02d}_target_{rate_text(entry['target'])}.sr"
        cmd, sigrok_log = capture_sr(
            args.sigrok,
            driver,
            args.channels,
            args.threshold,
            samplerate,
            samples,
            sr_path,
        )
        meas = measure_frequency(sr_path, args.measure_bit)
        measured_pclk = meas["measured_hz"]
        measured_ides_fclk = measured_pclk * 4.0
        error_ppm = (measured_pclk - reg["pclk_hz"]) * 1_000_000.0 / reg["pclk_hz"]
        row = {
            **reg,
            "la_capture": str(sr_path),
            "la_samplerate_hz": meas["samplerate_hz"],
            "la_samples": samples,
            "la_measure_bit": args.measure_bit,
            "la_rising_edges": meas["rising_edges"],
            "measured_pclk_hz": measured_pclk,
            "measured_ides_fclk_hz": measured_ides_fclk,
            "pclk_error_ppm": error_ppm,
            "pass": abs(error_ppm) <= args.tolerance_ppm,
            "sigrok_command": " ".join(str(part) for part in cmd),
            "sigrok_log": sigrok_log.strip(),
        }
        rows.append(row)
        print(
            f"cfg {entry['tag']:02d} target={rate_text(entry['target'])} "
            f"K={reg['fclk_path_k']} "
            f"ODSEL=0x{reg['odsel']:02x} "
            f"PCLK={rate_text(reg['pclk_hz'])} measured={measured_pclk:.3f}Hz "
            f"error={error_ppm:.2f}ppm pass={row['pass']}"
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
        "driver": driver,
        "fw_id": fw_id,
        "fw_version": fw_version,
        "detected_sdiv": detected_sdiv,
        "scan": scan,
        "rows": rows,
    }, indent=2), encoding="utf-8")
    print(f"csv: {csv_path}")
    print(f"json: {json_path}")
    failed = [row for row in rows if not row["pass"]]
    if failed:
        raise SystemExit(f"{len(failed)} profiles failed tolerance")


if __name__ == "__main__":
    main()
