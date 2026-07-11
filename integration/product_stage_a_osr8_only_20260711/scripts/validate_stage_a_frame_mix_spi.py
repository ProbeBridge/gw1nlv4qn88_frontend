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
REG_INVALID_CFG = 0x23
REG_GROUP_SEL = 0x33
REG_FRAME_CTRL = 0x34
REG_FRAME_STATUS = 0x35
REG_FRAME_LEVEL_L = 0x36
REG_FRAME_WORD_B0 = 0x38
REG_FRAME_WR_CNT_L = 0x3C
REG_FRAME_REL_CNT_L = 0x3E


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
        third = read8_once(dev, addr)
        return third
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


def clear_frame(dev):
    write8(dev, REG_CAPTURE_CTRL0, 0x00)
    write8(dev, REG_FRAME_CTRL, 0x02)
    time.sleep(0.002)


def start_capture(dev, ch_en, ctrl, run_ms):
    write8(dev, REG_FRAME_CTRL, 0x02)
    write8(dev, REG_CH_EN0, ch_en & 0xFF)
    write8(dev, REG_CH_EN1, (ch_en >> 8) & 0xFF)
    write8(dev, REG_INVALID_CFG, 0xFF)
    write8(dev, REG_CAPTURE_CTRL0, ctrl)
    time.sleep(run_ms / 1000.0)
    write8(dev, REG_CAPTURE_CTRL0, 0x00)
    time.sleep(0.002)


def wait_pll_ready(dev, timeout_ms):
    deadline = time.monotonic() + timeout_ms / 1000.0
    last = 0
    while time.monotonic() <= deadline:
        last = read8(dev, REG_STATUS0)
        if (last & 0x05) == 0x01:
            return last
        time.sleep(0.005)
    raise TimeoutError(f"PLL not ready, last STATUS0=0x{last:02x}")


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


def run(args):
    dev = find_device()
    ctrl_config(dev, args.clock, args.mode)
    read8_once(dev, REG_VERSION)
    version = read8(dev, REG_VERSION)
    build_id = read8(dev, REG_BUILD_ID)
    if version != 0xA8 or build_id != 0x3A:
        raise RuntimeError(f"unexpected bitstream VERSION=0x{version:02x} BUILD_ID=0x{build_id:02x}")
    status0 = wait_pll_ready(dev, args.timeout_ms)

    clear_frame(dev)
    select_group(dev, 0)
    start_capture(dev, 0xFFFF, 0x01, args.bypass_ms)
    select_group(dev, 0)
    bypass0_level = frame_level(dev)
    bypass0_wr = read_u16(dev, REG_FRAME_WR_CNT_L)
    bypass0_rel = read_u16(dev, REG_FRAME_REL_CNT_L)
    bypass0_words = drain_words(dev, args.max_words)
    raw0_index, raw0_header, raw0_word = find_raw_frame(bypass0_words, expected_group=0)

    clear_frame(dev)
    select_group(dev, 2)
    start_capture(dev, 0x0F00, 0x01, args.bypass_ms)
    select_group(dev, 2)
    bypass1_level = frame_level(dev)
    bypass1_wr = read_u16(dev, REG_FRAME_WR_CNT_L)
    bypass1_rel = read_u16(dev, REG_FRAME_REL_CNT_L)
    bypass1_words = drain_words(dev, args.max_words)
    raw1_index, raw1_header, raw1_word = find_raw_frame(bypass1_words, expected_group=2)

    clear_frame(dev)
    select_group(dev, 0)
    start_capture(dev, 0xFFFF, 0x07, args.osr8_ms)
    select_group(dev, 0)
    osr80_level = frame_level(dev)
    osr80_wr = read_u16(dev, REG_FRAME_WR_CNT_L)
    osr80_rel = read_u16(dev, REG_FRAME_REL_CNT_L)
    osr80_words = drain_words(dev, args.max_words)
    mix0_index, mix0_header, mix0_meta, mix0_w01, mix0_w23 = find_mix_frame(osr80_words, expected_group=0)

    clear_frame(dev)
    select_group(dev, 2)
    start_capture(dev, 0x0F00, 0x07, args.osr8_ms)
    select_group(dev, 2)
    osr81_level = frame_level(dev)
    osr81_wr = read_u16(dev, REG_FRAME_WR_CNT_L)
    osr81_rel = read_u16(dev, REG_FRAME_REL_CNT_L)
    osr81_words = drain_words(dev, args.max_words)
    mix1_index, mix1_header, mix1_meta, mix1_w01, mix1_w23 = find_mix_frame(osr81_words, expected_group=2)

    clear_frame(dev)
    result = {
        "version": f"0x{version:02x}",
        "build_id": f"0x{build_id:02x}",
        "initial_status0": f"0x{status0:02x}",
        "bypass_encoder0": {
            "level_before_pop": bypass0_level,
            "write_count": bypass0_wr,
            "release_count": bypass0_rel,
            "popped_words": len(bypass0_words),
            "raw_frame_index": raw0_index,
            "header": raw0_header,
            "raw_word": f"0x{raw0_word:08x}",
        },
        "bypass_encoder1": {
            "level_before_pop": bypass1_level,
            "write_count": bypass1_wr,
            "release_count": bypass1_rel,
            "popped_words": len(bypass1_words),
            "raw_frame_index": raw1_index,
            "header": raw1_header,
            "raw_word": f"0x{raw1_word:08x}",
        },
        "osr8_encoder0": {
            "level_before_pop": osr80_level,
            "write_count": osr80_wr,
            "release_count": osr80_rel,
            "popped_words": len(osr80_words),
            "mix_frame_index": mix0_index,
            "header": mix0_header,
            "mix_meta": f"0x{mix0_meta:08x}",
            "mix_word01": f"0x{mix0_w01:08x}",
            "mix_word23": f"0x{mix0_w23:08x}",
        },
        "osr8_encoder1": {
            "level_before_pop": osr81_level,
            "write_count": osr81_wr,
            "release_count": osr81_rel,
            "popped_words": len(osr81_words),
            "mix_frame_index": mix1_index,
            "header": mix1_header,
            "mix_meta": f"0x{mix1_meta:08x}",
            "mix_word01": f"0x{mix1_w01:08x}",
            "mix_word23": f"0x{mix1_w23:08x}",
        },
    }
    return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--clock", type=int, default=1_000_000)
    parser.add_argument("--mode", type=int, default=0)
    parser.add_argument("--timeout-ms", type=int, default=1000)
    parser.add_argument("--bypass-ms", type=float, default=5.0)
    parser.add_argument("--osr8-ms", type=float, default=8.0)
    parser.add_argument("--max-words", type=int, default=512)
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args()
    try:
        result = run(args)
    except Exception as exc:
        print(f"FAIL frame mix SPI validation: {exc}")
        return 1
    if args.json:
        print(json.dumps(result, indent=2, sort_keys=True))
    else:
        print("PASS frame mix SPI validation")
        print(json.dumps(result, indent=2, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
