#!/usr/bin/env python3
import argparse
import json
import struct
import time

import usb.core
import usb.util

try:
    import libusb_package
except ImportError:
    libusb_package = None


VID = 0x0D28
PID = 0x0205
INTERFACE_DAP = 2

CTRL_OUT = 0x40
CTRL_IN = 0xC0

REQ_FPGA_SPI_CONFIG = 0x90
REQ_FPGA_SPI_STATUS = 0x91
REQ_FPGA_SPI_XFER = 0x92
REQ_FPGA_SPI_RESULT = 0x93

MAX_XFER_BYTES = 64
XFER_F_SPI_WRITE = 0x00000003
XFER_F_SPI_READ = 0x00000004

STATUS_EXT_FMT = "<IHHIi" + ("I" * 23)
STATUS_EXT_SIZE = 108
STATUS_MAGIC = 0x46535049
XFER_REQUEST_FMT = f"<HHI{MAX_XFER_BYTES}s"
RESULT_FMT = f"<IHHIIiII{MAX_XFER_BYTES}s"
RESULT_SIZE = 92
RESULT_MAGIC = 0x46535052

REG_VERSION = 0x00
REG_BUILD_ID = 0x01
REG_STATUS0 = 0x03
REG_CAPTURE_CTRL0 = 0x04
REG_CH_EN0 = 0x05
REG_CH_EN1 = 0x06
REG_PLL_IDSEL = 0x10
REG_PLL_FBDSEL = 0x11
REG_PLL_ODSEL = 0x12
REG_PLL_CTRL = 0x13
REG_PLL_PROFILE = 0x14
REG_PLL_SDIV = 0x15
REG_INVALID_CFG = 0x23
REG_GROUP_SEL = 0x33
REG_FRAME_CTRL = 0x34
REG_FRAME_STATUS = 0x35
REG_FRAME_LEVEL_L = 0x36
REG_FRAME_WORD_B0 = 0x38
REG_FRAME_WR_CNT_L = 0x3C
REG_FRAME_REL_CNT_L = 0x3E

STATUS0_PLL_LOCK = 0x01
STATUS0_CAPTURE_ACTIVE = 0x02
STATUS0_PLL_BUSY = 0x04
STATUS0_OVERFLOW = 0x10

FRAME_STATUS_EMPTY = 0x01
FRAME_STATUS_FULL = 0x02
FRAME_STATUS_OVERFLOW = 0x04
FRAME_STATUS_WRITE_SEEN = 0x10
FRAME_STATUS_RELEASE_SEEN = 0x20
FRAME_STATUS_DESC_POP_SEEN = 0x40
FRAME_STATUS_READ_VALID = 0x80

PLL_PROFILES = {
    "160m": {
        "tag": 0x04,
        "idsel": 0x3B,
        "fbdsel": 0x38,
        "odsel": 0x3C,
        "expected_fclk_hz": 80_000_000,
        "expected_pclk_hz": 20_000_000,
    },
}


def usb_backend():
    if libusb_package is None:
        return None
    return libusb_package.get_libusb1_backend()


def find_device():
    dev = usb.core.find(idVendor=VID, idProduct=PID, backend=usb_backend())
    if dev is None:
        raise RuntimeError(f"HBProbe {VID:04x}:{PID:04x} not found")
    try:
        dev.set_configuration()
    except usb.core.USBError:
        pass
    try:
        if dev.is_kernel_driver_active(INTERFACE_DAP):
            dev.detach_kernel_driver(INTERFACE_DAP)
    except (NotImplementedError, usb.core.USBError):
        pass
    try:
        usb.util.claim_interface(dev, INTERFACE_DAP)
    except usb.core.USBError:
        pass
    return dev


def unpack_status(raw):
    values = struct.unpack(STATUS_EXT_FMT, bytes(raw)[:STATUS_EXT_SIZE])
    if values[0] != STATUS_MAGIC:
        raise RuntimeError(f"bad SPI status magic 0x{values[0]:08x}")
    return values


def unpack_result(raw):
    values = struct.unpack(RESULT_FMT, bytes(raw))
    if values[0] != RESULT_MAGIC:
        raise RuntimeError(f"bad SPI result magic 0x{values[0]:08x}")
    return {
        "tx_len": values[3],
        "rx_len": values[4],
        "error": values[5],
        "irq": values[6],
        "count": values[7],
        "data": values[8][:values[4]],
    }


def ctrl_config(dev, clock_hz, mode):
    clock_khz = int(clock_hz) // 1000
    if clock_khz <= 0 or clock_khz > 0xFFFF:
        raise ValueError("clock must be 1 kHz..65.535 MHz")
    dev.ctrl_transfer(CTRL_OUT, REQ_FPGA_SPI_CONFIG, clock_khz, mode & 0x3, None)
    raw = dev.ctrl_transfer(CTRL_IN, REQ_FPGA_SPI_STATUS, 0, 0, STATUS_EXT_SIZE)
    unpack_status(raw)


def spi_header(opcode, addr):
    return bytes((
        opcode & 0xFF,
        (addr >> 24) & 0xFF,
        (addr >> 16) & 0xFF,
        (addr >> 8) & 0xFF,
        addr & 0xFF,
    ))


def ctrl_xfer(dev, tx, rx_len, flags):
    tx = bytes(tx)
    if len(tx) > MAX_XFER_BYTES:
        raise ValueError(f"tx too long: {len(tx)} > {MAX_XFER_BYTES}")
    payload = struct.pack(
        XFER_REQUEST_FMT,
        len(tx),
        rx_len,
        flags & 0xFFFFFFFF,
        tx + bytes(MAX_XFER_BYTES - len(tx)),
    )
    dev.ctrl_transfer(CTRL_OUT, REQ_FPGA_SPI_XFER, 0, 0, payload)
    raw = dev.ctrl_transfer(CTRL_IN, REQ_FPGA_SPI_RESULT, 0, 0, RESULT_SIZE)
    result = unpack_result(raw)
    if result["error"] != 0:
        raise RuntimeError(f"SPI transfer failed: error={result['error']} tx={tx.hex(' ')}")
    return result


def read8_once(dev, addr):
    result = ctrl_xfer(dev, spi_header(0x03, addr), 1, XFER_F_SPI_READ)
    return result["data"][0] if result["data"] else 0


def read8(dev, addr):
    # The first transaction after host reclaim can be stale, and changed
    # addresses are double-read on this hardware SPI bridge.
    first = read8_once(dev, addr)
    second = read8_once(dev, addr)
    if first != second:
        return read8_once(dev, addr)
    return second


def write8(dev, addr, value):
    ctrl_xfer(dev, spi_header(0x02, addr) + bytes((value & 0xFF,)), 0, XFER_F_SPI_WRITE)


def read_u16(dev, addr):
    return read8(dev, addr) | (read8(dev, addr + 1) << 8)


def select_group(dev, group):
    write8(dev, REG_GROUP_SEL, group & 0x3)


def pop_frame_word(dev):
    write8(dev, REG_FRAME_CTRL, 0x01)
    time.sleep(0.0002)
    return (
        read8(dev, REG_FRAME_WORD_B0)
        | (read8(dev, REG_FRAME_WORD_B0 + 1) << 8)
        | (read8(dev, REG_FRAME_WORD_B0 + 2) << 16)
        | (read8(dev, REG_FRAME_WORD_B0 + 3) << 24)
    )


def frame_level(dev):
    return read_u16(dev, REG_FRAME_LEVEL_L) & 0x0FFF


def frame_status(dev):
    return read8(dev, REG_FRAME_STATUS)


def status0(dev):
    return read8(dev, REG_STATUS0)


def clear_frame(dev):
    write8(dev, REG_CAPTURE_CTRL0, 0x00)
    write8(dev, REG_FRAME_CTRL, 0x02)
    time.sleep(0.003)


def configure_capture(dev, ch_en):
    write8(dev, REG_CH_EN0, ch_en & 0xFF)
    write8(dev, REG_CH_EN1, (ch_en >> 8) & 0xFF)
    write8(dev, REG_INVALID_CFG, 0xFF)


def start_capture(dev, ch_en, ctrl, run_ms):
    write8(dev, REG_FRAME_CTRL, 0x02)
    configure_capture(dev, ch_en)
    write8(dev, REG_CAPTURE_CTRL0, ctrl)
    time.sleep(run_ms / 1000.0)
    write8(dev, REG_CAPTURE_CTRL0, 0x00)
    time.sleep(0.003)


def wait_pll_ready(dev, timeout_ms):
    deadline = time.monotonic() + timeout_ms / 1000.0
    last = 0
    while time.monotonic() <= deadline:
        last = status0(dev)
        if (last & (STATUS0_PLL_LOCK | STATUS0_PLL_BUSY)) == STATUS0_PLL_LOCK:
            return last
        time.sleep(0.005)
    raise TimeoutError(f"PLL not ready, last STATUS0=0x{last:02x}")


def configure_pll_profile(dev, profile_name, timeout_ms):
    if profile_name == "keep":
        return wait_pll_ready(dev, timeout_ms)
    profile = PLL_PROFILES[profile_name]
    write8(dev, REG_CAPTURE_CTRL0, 0x00)
    write8(dev, REG_FRAME_CTRL, 0x02)
    write8(dev, REG_PLL_PROFILE, profile["tag"])
    write8(dev, REG_PLL_IDSEL, profile["idsel"])
    write8(dev, REG_PLL_FBDSEL, profile["fbdsel"])
    write8(dev, REG_PLL_ODSEL, profile["odsel"])
    write8(dev, REG_PLL_CTRL, 0x01)
    return wait_pll_ready(dev, timeout_ms)


def pll_readback(dev):
    return {
        "profile_tag": f"0x{read8(dev, REG_PLL_PROFILE):02x}",
        "idsel": f"0x{read8(dev, REG_PLL_IDSEL):02x}",
        "fbdsel": f"0x{read8(dev, REG_PLL_FBDSEL):02x}",
        "odsel": f"0x{read8(dev, REG_PLL_ODSEL):02x}",
        "ctrl": f"0x{read8(dev, REG_PLL_CTRL):02x}",
        "sdiv": read8(dev, REG_PLL_SDIV),
    }


def wait_for_auto_stop(dev, timeout_ms):
    deadline = time.monotonic() + timeout_ms / 1000.0
    last = {
        "status0": 0,
        "frame_status": 0,
        "frame_level": 0,
        "write_count": 0,
        "release_count": 0,
    }
    while time.monotonic() <= deadline:
        st0 = status0(dev)
        fst = frame_status(dev)
        lvl = frame_level(dev)
        wr = read_u16(dev, REG_FRAME_WR_CNT_L)
        rel = read_u16(dev, REG_FRAME_REL_CNT_L)
        last = {
            "status0": st0,
            "frame_status": fst,
            "frame_level": lvl,
            "write_count": wr,
            "release_count": rel,
        }
        inactive = (st0 & STATUS0_CAPTURE_ACTIVE) == 0
        overflow_reported = (st0 & STATUS0_OVERFLOW) != 0
        frame_stop_reported = (fst & (FRAME_STATUS_FULL | FRAME_STATUS_OVERFLOW)) != 0
        if inactive and overflow_reported and frame_stop_reported:
            return last
        time.sleep(0.005)
    raise TimeoutError(
        "FIFO auto-stop not observed, "
        f"last STATUS0=0x{last['status0']:02x} "
        f"FRAME_STATUS=0x{last['frame_status']:02x} "
        f"LEVEL={last['frame_level']} WR={last['write_count']} REL={last['release_count']}"
    )


def decode_header(word):
    return {
        "tag": (word >> 24) & 0xFF,
        "group": (word >> 18) & 0x3,
        "mode": (word >> 16) & 0x3,
        "mask": (word >> 8) & 0xF,
        "block_lsb": word & 0xFF,
    }


def find_raw_frame(words, expected_group=None):
    for index in range(0, len(words) - 2):
        h = decode_header(words[index])
        if expected_group is not None and h["group"] != expected_group:
            continue
        if h["tag"] == 0xF7 and words[index + 1] >> 24 == 0xE1:
            raw = words[index + 2]
            b0 = raw & 0xFF
            b1 = (raw >> 8) & 0xFF
            b2 = (raw >> 16) & 0xFF
            b3 = (raw >> 24) & 0xFF
            if b1 == ((b0 + 0x11) & 0xFF) and b2 == ((b0 + 0x22) & 0xFF) and b3 == ((b0 + 0x33) & 0xFF):
                return index, h, raw
    raise AssertionError(f"RAW frame group={expected_group} not found in {[f'0x{x:08x}' for x in words[:16]]}")


def find_mix_frame(words, expected_group=None):
    for index in range(0, len(words) - 3):
        h = decode_header(words[index])
        if expected_group is not None and h["group"] != expected_group:
            continue
        meta = words[index + 1]
        if h["tag"] != 0xF7 or (meta >> 24) != 0xE2:
            continue
        rle_mask = (meta >> 16) & 0xF
        w01 = words[index + 2]
        w23 = words[index + 3]
        ch0 = w01 & 0xFFFF
        ch1 = (w01 >> 16) & 0xFFFF
        ch2 = w23 & 0xFFFF
        ch3 = (w23 >> 16) & 0xFFFF
        if rle_mask == 0xE and ch1 == 0x003F and ch2 == 0xFF3F and ch3 == 0x003F:
            ch0_value = (ch0 >> 8) & 0xFF
            if (ch0 & 0xFF) == 0x00 and ch0_value in (0x55, 0xAA):
                return index, h, meta, w01, w23
    raise AssertionError(f"MIX frame group={expected_group} not found in {[f'0x{x:08x}' for x in words[:24]]}")


def drain_words(dev, max_words):
    level = min(frame_level(dev), max_words)
    words = []
    for _ in range(level):
        words.append(pop_frame_word(dev))
    return words


def validate_raw_group(dev, group, ch_en, run_ms, max_words):
    clear_frame(dev)
    select_group(dev, group)
    start_capture(dev, ch_en, 0x01, run_ms)
    select_group(dev, group)
    level = frame_level(dev)
    wr = read_u16(dev, REG_FRAME_WR_CNT_L)
    rel = read_u16(dev, REG_FRAME_REL_CNT_L)
    fst = frame_status(dev)
    words = drain_words(dev, max_words)
    index, header, raw_word = find_raw_frame(words, expected_group=group)
    return {
        "level_before_pop": level,
        "frame_status_before_pop": f"0x{fst:02x}",
        "write_count": wr,
        "release_count": rel,
        "popped_words": len(words),
        "raw_frame_index": index,
        "header": header,
        "raw_word": f"0x{raw_word:08x}",
    }


def validate_mix_group(dev, group, ch_en, run_ms, max_words):
    clear_frame(dev)
    select_group(dev, group)
    start_capture(dev, ch_en, 0x07, run_ms)
    select_group(dev, group)
    level = frame_level(dev)
    wr = read_u16(dev, REG_FRAME_WR_CNT_L)
    rel = read_u16(dev, REG_FRAME_REL_CNT_L)
    fst = frame_status(dev)
    words = drain_words(dev, max_words)
    index, header, meta, w01, w23 = find_mix_frame(words, expected_group=group)
    return {
        "level_before_pop": level,
        "frame_status_before_pop": f"0x{fst:02x}",
        "write_count": wr,
        "release_count": rel,
        "popped_words": len(words),
        "mix_frame_index": index,
        "header": header,
        "mix_meta": f"0x{meta:08x}",
        "mix_word01": f"0x{w01:08x}",
        "mix_word23": f"0x{w23:08x}",
    }


def validate_overflow_stop(dev, timeout_ms):
    clear_frame(dev)
    select_group(dev, 0)
    configure_capture(dev, 0xFFFF)
    write8(dev, REG_CAPTURE_CTRL0, 0x01)
    result = wait_for_auto_stop(dev, timeout_ms)
    post_ctrl = read8(dev, REG_CAPTURE_CTRL0)
    result.update({
        "status0": f"0x{result['status0']:02x}",
        "frame_status": f"0x{result['frame_status']:02x}",
        "capture_ctrl0_after_stop": f"0x{post_ctrl:02x}",
    })
    return result


def run(args):
    dev = find_device()
    ctrl_config(dev, args.clock, args.mode)
    read8_once(dev, REG_VERSION)
    version = read8(dev, REG_VERSION)
    build_id = read8(dev, REG_BUILD_ID)
    if version != 0xA8 or build_id != 0x3A:
        raise RuntimeError(f"unexpected bitstream VERSION=0x{version:02x} BUILD_ID=0x{build_id:02x}")
    initial_status0 = configure_pll_profile(dev, args.profile, args.timeout_ms)

    result = {
        "version": f"0x{version:02x}",
        "build_id": f"0x{build_id:02x}",
        "pll_profile": args.profile,
        "pll_readback": pll_readback(dev),
        "initial_status0": f"0x{initial_status0:02x}",
        "bypass_group0": validate_raw_group(dev, 0, 0x000F, args.bypass_ms, args.max_words),
        "bypass_group2": validate_raw_group(dev, 2, 0x0F00, args.bypass_ms, args.max_words),
        "osr8_group0": validate_mix_group(dev, 0, 0x000F, args.osr8_ms, args.max_words),
        "osr8_group2": validate_mix_group(dev, 2, 0x0F00, args.osr8_ms, args.max_words),
        "overflow_stop": validate_overflow_stop(dev, args.overflow_timeout_ms),
    }
    result["post_overflow_recovery_osr8_group0"] = validate_mix_group(dev, 0, 0x000F, args.osr8_ms, args.max_words)
    clear_frame(dev)
    result["final_status0_after_clear"] = f"0x{status0(dev):02x}"
    result["final_frame_status_after_clear"] = f"0x{frame_status(dev):02x}"
    return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--clock", type=int, default=1_000_000)
    parser.add_argument("--mode", type=int, default=0)
    parser.add_argument("--timeout-ms", type=int, default=1000)
    parser.add_argument("--profile", choices=("160m", "keep"), default="160m")
    parser.add_argument("--bypass-ms", type=float, default=5.0)
    parser.add_argument("--osr8-ms", type=float, default=8.0)
    parser.add_argument("--max-words", type=int, default=512)
    parser.add_argument("--overflow-timeout-ms", type=int, default=2000)
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args()
    try:
        result = run(args)
    except Exception as exc:
        print(f"FAIL frame lean SPI validation: {exc}")
        return 1
    if args.json:
        print(json.dumps(result, indent=2, sort_keys=True))
    else:
        print("PASS frame lean SPI validation")
        print(json.dumps(result, indent=2, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
