#!/usr/bin/env python3
"""Capture and strictly validate product RAW/RLE frames over the HBProbe SPI bridge."""

import argparse
import hashlib
import json
from pathlib import Path
import struct
import sys
import time

try:
    import usb.core
    import usb.util
except ImportError:
    usb = None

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
DEFAULT_SPI_CLOCK_HZ = 15_000_000
DEFAULT_EXPECTED_BUILD_ID = 0x40
FRAME_BURST_MIN_BUILD_ID = 0x3D
FRAME_BURST_SAFE_AUTO_MIN_BUILD_ID = 0x3F
TRIGGER_MIN_BUILD_ID = 0x3E
EIGHT_CHANNEL_BUILD_IDS = {0x3C, 0x3D, 0x3E, 0x3F, 0x40}

REG_VERSION = 0x00
REG_BUILD_ID = 0x01
REG_STATUS0 = 0x03
REG_CAPTURE_CTRL0 = 0x04
REG_CH_EN0 = 0x05
REG_CH_EN1 = 0x06
REG_INPUT_CTRL = 0x07
REG_PLL_IDSEL = 0x10
REG_PLL_FBDSEL = 0x11
REG_PLL_ODSEL = 0x12
REG_PLL_CTRL = 0x13
REG_PLL_PROFILE = 0x14
REG_PLL_SDIV = 0x15
REG_TRIGGER_CTRL = 0x18
REG_TRIGGER_MASK0 = 0x19
REG_TRIGGER_MASK1 = 0x1A
REG_TRIGGER_VAL0 = 0x1B
REG_TRIGGER_VAL1 = 0x1C
REG_TRIGGER_STATUS = 0x1D
REG_TRIGGER_BLOCK0 = 0x1E
REG_TRIGGER_BLOCK1 = 0x1F
REG_TRIGGER_OFFSET0 = 0x20
REG_TRIGGER_OFFSET1 = 0x21
REG_INVALID_CFG = 0x23
REG_FRAME_CTRL = 0x34
REG_FRAME_STATUS = 0x35
REG_FRAME_LEVEL_L = 0x36
REG_FRAME_WORD_B0 = 0x38
REG_FRAME_WR_CNT_L = 0x3C
REG_FRAME_REL_CNT_L = 0x3E

STATUS0_PLL_LOCK = 0x01
STATUS0_CAPTURE_ACTIVE = 0x02
STATUS0_PLL_BUSY = 0x04
STATUS0_INVALID_START = 0x08
STATUS0_OVERFLOW = 0x10

FRAME_STATUS_EMPTY = 0x01
FRAME_STATUS_FULL = 0x02
FRAME_STATUS_OVERFLOW = 0x04
FRAME_STATUS_UNDERFLOW = 0x08
FRAME_STATUS_WRITE_SEEN = 0x10
FRAME_STATUS_CAPACITY_STOP = 0x20
FRAME_STATUS_ENCODER_ERROR = 0x40
FRAME_STATUS_READ_VALID = 0x80

TRIGGER_STATUS_ARMED = 0x01
TRIGGER_STATUS_FIRED = 0x02
TRIGGER_STATUS_COMPLETE = 0x04

TRIGGER_MODES = {
    "off": 0,
    "level": 0,
    "rise": 1,
    "fall": 2,
}

PLL_PROFILES = {
    "direct_800m": {
        "tag": 0x80,
        "idsel": 0x3F,
        "fbdsel": 0x38,
        "odsel": 0x3F,
        "ctrl": 0x01,
        "expected_fclk_hz": 400_000_000,
        "expected_pclk_hz": 100_000_000,
    },
    "direct_160m": {
        "tag": 0x16,
        "idsel": 0x3B,
        "fbdsel": 0x38,
        "odsel": 0x3C,
        "ctrl": 0x01,
        "expected_fclk_hz": 80_000_000,
        "expected_pclk_hz": 20_000_000,
    },
    "div_2m": {
        "tag": 0x82,
        "idsel": 0x3B,
        "fbdsel": 0x3E,
        "odsel": 0x30,
        "ctrl": 0x03,
        "expected_fclk_hz": 1_000_000,
        "expected_pclk_hz": 250_000,
    },
}


class FrameValidationError(AssertionError):
    pass


def parse_int(value):
    return int(value, 0)


def usb_backend():
    if libusb_package is None:
        return None
    return libusb_package.get_libusb1_backend()


def find_device():
    if usb is None:
        raise RuntimeError("PyUSB is not installed; install pyusb and libusb-package")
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


def close_device(dev):
    if usb is not None and dev is not None:
        try:
            usb.util.release_interface(dev, INTERFACE_DAP)
        except usb.core.USBError:
            pass
        usb.util.dispose_resources(dev)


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
    if not 0 <= rx_len <= MAX_XFER_BYTES:
        raise ValueError(f"rx too long: {rx_len} > {MAX_XFER_BYTES}")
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
    first = read8_once(dev, addr)
    second = read8_once(dev, addr)
    if first != second:
        return read8_once(dev, addr)
    return second


def write8(dev, addr, value):
    ctrl_xfer(dev, spi_header(0x02, addr) + bytes((value & 0xFF,)), 0, XFER_F_SPI_WRITE)


def read_u16(dev, addr):
    return read8(dev, addr) | (read8(dev, addr + 1) << 8)


def status0(dev):
    return read8(dev, REG_STATUS0)


def frame_status(dev):
    return read8(dev, REG_FRAME_STATUS)


def frame_level(dev):
    return read_u16(dev, REG_FRAME_LEVEL_L) & 0x0FFF


def stable_frame_level(dev):
    """Return a conservative level while the encoder may still be writing."""
    return min(frame_level(dev), frame_level(dev), frame_level(dev))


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
    write8(dev, REG_PLL_CTRL, profile["ctrl"])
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


def clear_capture_and_fifo(dev, settle_ms):
    write8(dev, REG_CAPTURE_CTRL0, 0x00)
    write8(dev, REG_FRAME_CTRL, 0x02)
    write8(dev, REG_INVALID_CFG, 0xFF)
    time.sleep(settle_ms / 1000.0)


def configure_capture(dev, channel_mask, synthetic):
    if not 0 < channel_mask <= 0xFFFF:
        raise ValueError("channel mask must enable at least one of 16 channels")
    write8(dev, REG_CH_EN0, channel_mask & 0xFF)
    write8(dev, REG_CH_EN1, (channel_mask >> 8) & 0xFF)
    write8(dev, REG_INPUT_CTRL, 0x01 if synthetic else 0x00)
    readback_mask = read8(dev, REG_CH_EN0) | (read8(dev, REG_CH_EN1) << 8)
    readback_source = read8(dev, REG_INPUT_CTRL) & 0x01
    if readback_mask != channel_mask:
        raise RuntimeError(
            f"channel mask readback mismatch: wrote 0x{channel_mask:04x}, read 0x{readback_mask:04x}"
        )
    if readback_source != int(synthetic):
        raise RuntimeError(
            f"input source readback mismatch: wrote {int(synthetic)}, read {readback_source}"
        )


def trigger_capable(version, build_id):
    return version == 0xA8 and build_id >= TRIGGER_MIN_BUILD_ID


def encode_trigger_ctrl(mode, pre_blocks, post_blocks):
    if mode not in TRIGGER_MODES:
        raise ValueError(f"unknown trigger mode {mode!r}")
    if pre_blocks not in (0, 1, 2):
        raise ValueError("trigger pre-block count must be 0..2")
    if post_blocks not in (0, 1, 2, 3):
        raise ValueError("trigger post-block count must be 0..3")
    if mode == "off":
        return 0
    return (
        0x01 |
        (TRIGGER_MODES[mode] << 1) |
        (pre_blocks << 3) |
        (post_blocks << 5)
    )


def validate_trigger_config(mode, mask, value, pre_blocks, post_blocks,
                            valid_mask=0xFFFF):
    ctrl = encode_trigger_ctrl(mode, pre_blocks, post_blocks)
    if not 0 <= mask <= 0xFFFF:
        raise ValueError("trigger mask must be 0x0000..0xffff")
    if not 0 <= value <= 0xFFFF:
        raise ValueError("trigger value must be 0x0000..0xffff")
    if mode != "off":
        if mask == 0:
            raise ValueError("enabled trigger mask must be nonzero")
        if mask & ~valid_mask:
            raise ValueError(
                f"trigger mask 0x{mask:04x} uses unavailable channels; "
                f"valid mask is 0x{valid_mask:04x}"
            )
    return ctrl


def decode_trigger_ctrl(ctrl):
    mode_bits = (ctrl >> 1) & 0x3
    mode_names = {0: "level", 1: "rise", 2: "fall", 3: "invalid"}
    enabled = bool(ctrl & 0x01)
    return {
        "raw": f"0x{ctrl:02x}",
        "enabled": enabled,
        "mode": mode_names[mode_bits] if enabled else "off",
        "pre_blocks": (ctrl >> 3) & 0x3,
        "post_blocks": (ctrl >> 5) & 0x3,
        "reserved_bit7": bool(ctrl & 0x80),
    }


def trigger_config_snapshot(dev):
    ctrl = read8(dev, REG_TRIGGER_CTRL)
    mask = read_u16(dev, REG_TRIGGER_MASK0)
    value = read_u16(dev, REG_TRIGGER_VAL0)
    result = decode_trigger_ctrl(ctrl)
    result.update({
        "mask": f"0x{mask:04x}",
        "value": f"0x{value:04x}",
    })
    return result


def configure_trigger(dev, mode, mask, value, pre_blocks, post_blocks,
                      valid_mask=0xFFFF):
    ctrl = validate_trigger_config(
        mode, mask, value, pre_blocks, post_blocks, valid_mask
    )
    write8(dev, REG_TRIGGER_CTRL, 0x00)
    write8(dev, REG_TRIGGER_MASK0, mask & 0xFF)
    write8(dev, REG_TRIGGER_MASK1, (mask >> 8) & 0xFF)
    write8(dev, REG_TRIGGER_VAL0, value & 0xFF)
    write8(dev, REG_TRIGGER_VAL1, (value >> 8) & 0xFF)
    write8(dev, REG_TRIGGER_CTRL, ctrl)

    readback = trigger_config_snapshot(dev)
    if int(readback["raw"], 0) != ctrl:
        raise RuntimeError(
            f"trigger control readback mismatch: wrote 0x{ctrl:02x}, "
            f"read {readback['raw']}"
        )
    if int(readback["mask"], 0) != mask:
        raise RuntimeError(
            f"trigger mask readback mismatch: wrote 0x{mask:04x}, "
            f"read {readback['mask']}"
        )
    if int(readback["value"], 0) != value:
        raise RuntimeError(
            f"trigger value readback mismatch: wrote 0x{value:04x}, "
            f"read {readback['value']}"
        )
    return readback


def trigger_status_snapshot(dev):
    coherent = False
    status = 0
    block_id = 0
    sample_offset = 0
    for _ in range(5):
        status_before = read8(dev, REG_TRIGGER_STATUS)
        block_id = read_u16(dev, REG_TRIGGER_BLOCK0)
        sample_offset = (
            read8(dev, REG_TRIGGER_OFFSET0) |
            ((read8(dev, REG_TRIGGER_OFFSET1) & 0x03) << 8)
        )
        status = read8(dev, REG_TRIGGER_STATUS)
        if status == status_before:
            coherent = True
            break
    return {
        "raw": f"0x{status:02x}",
        "armed": bool(status & TRIGGER_STATUS_ARMED),
        "fired": bool(status & TRIGGER_STATUS_FIRED),
        "complete": bool(status & TRIGGER_STATUS_COMPLETE),
        "block_id": block_id,
        "sample_offset": sample_offset,
        "coherent": coherent,
    }


def trigger_snapshot(dev):
    return {
        "supported": True,
        "config": trigger_config_snapshot(dev),
        "status": trigger_status_snapshot(dev),
    }


def wait_trigger_complete(dev, timeout_ms):
    deadline = time.monotonic() + timeout_ms / 1000.0
    last = None
    while time.monotonic() <= deadline:
        last = trigger_status_snapshot(dev)
        if last["coherent"] and last["complete"]:
            if not last["fired"]:
                raise FrameValidationError(
                    "trigger completed without recording a fired state"
                )
            return last
        status = frame_status(dev)
        if status & (
                FRAME_STATUS_OVERFLOW |
                FRAME_STATUS_CAPACITY_STOP |
                FRAME_STATUS_ENCODER_ERROR):
            raise FrameValidationError(
                f"frame path stopped before trigger completion: "
                f"FRAME_STATUS=0x{status:02x}"
            )
        time.sleep(0.001)
    detail = "no status" if last is None else (
        f"armed={int(last['armed'])} fired={int(last['fired'])} "
        f"complete={int(last['complete'])}"
    )
    raise TimeoutError(f"trigger did not complete within {timeout_ms} ms ({detail})")


def start_capture(dev):
    write8(dev, REG_CAPTURE_CTRL0, 0x01)
    invalid_cfg = read8(dev, REG_INVALID_CFG)
    st0 = status0(dev)
    if (st0 & STATUS0_INVALID_START) or invalid_cfg:
        raise RuntimeError(
            f"capture start rejected: STATUS0=0x{st0:02x} INVALID_CFG=0x{invalid_cfg:02x}"
        )


def stop_capture(dev):
    write8(dev, REG_CAPTURE_CTRL0, 0x00)


def wait_for_fifo_word(dev, timeout_ms, context):
    deadline = time.monotonic() + timeout_ms / 1000.0
    last_status = 0
    last_level = 0
    while time.monotonic() <= deadline:
        last_status = frame_status(dev)
        last_level = frame_level(dev)
        if last_status & FRAME_STATUS_ENCODER_ERROR:
            raise FrameValidationError(
                f"encoder error while waiting for {context}: FRAME_STATUS=0x{last_status:02x}"
            )
        if last_level:
            return last_status, last_level
        time.sleep(0.001)
    raise FrameValidationError(
        f"truncated FIFO stream while waiting for {context}: "
        f"FRAME_STATUS=0x{last_status:02x} LEVEL={last_level}"
    )


def wait_for_fifo_words(dev, minimum, timeout_ms, context):
    if minimum <= 0:
        raise ValueError("minimum FIFO word count must be positive")
    deadline = time.monotonic() + timeout_ms / 1000.0
    last_status = 0
    last_level = 0
    while time.monotonic() <= deadline:
        last_status = frame_status(dev)
        last_level = stable_frame_level(dev)
        if last_status & FRAME_STATUS_ENCODER_ERROR:
            raise FrameValidationError(
                f"encoder error while waiting for {context}: "
                f"FRAME_STATUS=0x{last_status:02x}"
            )
        if last_status & FRAME_STATUS_OVERFLOW:
            raise FrameValidationError(
                f"FIFO overflow while waiting for {context}: "
                f"FRAME_STATUS=0x{last_status:02x}"
            )
        if last_level >= minimum:
            return last_status, last_level
        time.sleep(0.001)
    raise FrameValidationError(
        f"truncated FIFO stream while waiting for {context}: need {minimum} words, "
        f"FRAME_STATUS=0x{last_status:02x} LEVEL={last_level}"
    )


def pop_frame_word(dev, timeout_ms, context):
    wait_for_fifo_word(dev, timeout_ms, context)
    write8(dev, REG_FRAME_CTRL, 0x01)
    deadline = time.monotonic() + timeout_ms / 1000.0
    last_status = 0
    while time.monotonic() <= deadline:
        last_status = frame_status(dev)
        if last_status & FRAME_STATUS_ENCODER_ERROR:
            raise FrameValidationError(
                f"encoder error while popping {context}: FRAME_STATUS=0x{last_status:02x}"
            )
        if last_status & FRAME_STATUS_READ_VALID:
            return (
                read8(dev, REG_FRAME_WORD_B0)
                | (read8(dev, REG_FRAME_WORD_B0 + 1) << 8)
                | (read8(dev, REG_FRAME_WORD_B0 + 2) << 16)
                | (read8(dev, REG_FRAME_WORD_B0 + 3) << 24)
            )
        if last_status & FRAME_STATUS_UNDERFLOW:
            raise FrameValidationError(
                f"FIFO underflow while popping {context}: FRAME_STATUS=0x{last_status:02x}"
            )
        time.sleep(0.0002)
    raise TimeoutError(
        f"FIFO pop did not become valid for {context}: FRAME_STATUS=0x{last_status:02x}"
    )


def decode_word0(word):
    return {
        "tag": (word >> 24) & 0xFF,
        "reserved": (word >> 23) & 0x1,
        "source_synthetic": bool((word >> 22) & 0x1),
        "group": (word >> 20) & 0x3,
        "channel_mask": (word >> 16) & 0xF,
        "block_id": word & 0xFFFF,
    }


def decode_word1(word):
    return {
        "tag": (word >> 24) & 0xFF,
        "rle_mask": (word >> 20) & 0xF,
        "slot": (word >> 18) & 0x3,
        "frame_words": (word >> 10) & 0xFF,
        "payload_bytes": word & 0x3FF,
    }


def expected_counter16_channel(block_id, global_channel):
    """Return the 128 channel-major bytes for one 1024-sample counter16 block."""
    if not 0 <= global_channel < 16:
        raise ValueError("global channel must be 0..15")
    first_count = (block_id * 1024) & 0xFFFF
    result = bytearray()
    for byte_index in range(128):
        value = 0
        for sample_bit in range(8):
            count = (first_count + byte_index * 8 + sample_bit) & 0xFFFF
            value |= ((count >> global_channel) & 0x1) << sample_bit
        result.append(value)
    return bytes(result)


def _fail(message):
    raise FrameValidationError(message)


def parse_frame_words(
        words,
        counter_check="auto",
        expected_source=None,
        expected_channel_mask=None):
    """Parse exactly one frame. Extra or missing words are validation failures."""
    words = [int(word) & 0xFFFFFFFF for word in words]
    if len(words) < 3:
        _fail(f"truncated frame header: got {len(words)} words, need 3")

    header = decode_word0(words[0])
    meta = decode_word1(words[1])
    sizes = [(words[2] >> (8 * channel)) & 0xFF for channel in range(4)]

    if header["tag"] != 0xF7:
        _fail(f"bad W0 tag 0x{header['tag']:02x}, expected 0xf7")
    if header["reserved"] != 0:
        _fail("W0 reserved bit 23 is nonzero")
    if meta["tag"] != 0xE3:
        _fail(f"bad W1 tag 0x{meta['tag']:02x}, expected 0xe3")
    if header["channel_mask"] == 0:
        _fail("frame has no enabled channels")
    if meta["frame_words"] < 3:
        _fail(f"invalid declared frame_words={meta['frame_words']}")
    if len(words) < meta["frame_words"]:
        _fail(
            f"truncated frame: declared {meta['frame_words']} words, got {len(words)}"
        )
    if len(words) > meta["frame_words"]:
        _fail(
            f"trailing words after frame: declared {meta['frame_words']} words, got {len(words)}"
        )
    if expected_source is not None and header["source_synthetic"] != bool(expected_source):
        _fail(
            f"source mismatch: frame synthetic={int(header['source_synthetic'])}, "
            f"expected {int(bool(expected_source))}"
        )
    if expected_channel_mask is not None:
        expected_local = (expected_channel_mask >> (4 * header["group"])) & 0xF
        if header["channel_mask"] != expected_local:
            _fail(
                f"group {header['group']} channel mask 0x{header['channel_mask']:x}, "
                f"expected 0x{expected_local:x} from global mask 0x{expected_channel_mask:04x}"
            )

    if meta["rle_mask"] & ~header["channel_mask"]:
        _fail(
            f"RLE mask 0x{meta['rle_mask']:x} includes a disabled channel "
            f"(enabled 0x{header['channel_mask']:x})"
        )

    expected_payload_bytes = 0
    expected_frame_words = 3
    for channel, size in enumerate(sizes):
        enabled = bool(header["channel_mask"] & (1 << channel))
        is_rle = bool(meta["rle_mask"] & (1 << channel))
        if not enabled:
            if size != 0:
                _fail(f"disabled channel {channel} has nonzero size {size}")
            continue
        if is_rle:
            if size < 2 or size > 126 or (size & 1):
                _fail(f"channel {channel} invalid RLE size {size}; expected even 2..126")
        elif size != 128:
            _fail(f"channel {channel} invalid RAW size {size}; expected 128")
        expected_payload_bytes += size
        expected_frame_words += (size + 3) // 4

    if meta["payload_bytes"] != expected_payload_bytes:
        _fail(
            f"payload byte count mismatch: declared {meta['payload_bytes']}, "
            f"sizes sum to {expected_payload_bytes}"
        )
    if meta["frame_words"] != expected_frame_words:
        _fail(
            f"frame word count mismatch: declared {meta['frame_words']}, "
            f"metadata requires {expected_frame_words}"
        )

    payload_index = 3
    channels = []
    for channel, size in enumerate(sizes):
        enabled = bool(header["channel_mask"] & (1 << channel))
        if not enabled:
            channels.append({
                "local_channel": channel,
                "global_channel": header["group"] * 4 + channel,
                "enabled": False,
                "mode": "disabled",
                "size_bytes": 0,
                "tokens": [],
                "decoded": b"",
            })
            continue

        channel_words = (size + 3) // 4
        stored = b"".join(
            word.to_bytes(4, "little")
            for word in words[payload_index:payload_index + channel_words]
        )
        payload_index += channel_words
        encoded = stored[:size]
        padding = stored[size:]
        if any(padding):
            _fail(f"channel {channel} has nonzero word padding {padding.hex()}")

        is_rle = bool(meta["rle_mask"] & (1 << channel))
        tokens = []
        if is_rle:
            decoded = bytearray()
            for offset in range(0, size, 2):
                token = int.from_bytes(encoded[offset:offset + 2], "little")
                value = (token >> 8) & 0xFF
                run_length = (token & 0xFF) + 1
                if tokens and tokens[-1]["value"] == value:
                    _fail(
                        f"channel {channel} has adjacent RLE tokens with value 0x{value:02x}"
                    )
                tokens.append({"value": value, "run_length": run_length})
                decoded.extend(bytes((value,)) * run_length)
            if len(decoded) != 128:
                _fail(
                    f"channel {channel} RLE expands to {len(decoded)} bytes, expected 128"
                )
            decoded = bytes(decoded)
            mode = "rle"
        else:
            decoded = encoded
            mode = "raw"
            if len(decoded) != 128:
                _fail(f"channel {channel} RAW payload is {len(decoded)} bytes, expected 128")

        run_count = 1 + sum(
            decoded[index] != decoded[index - 1]
            for index in range(1, len(decoded))
        )
        if is_rle and run_count > 63:
            _fail(f"channel {channel} uses RLE for {run_count} runs; limit is 63")
        if not is_rle and run_count < 64:
            _fail(
                f"channel {channel} uses RAW for {run_count} runs; policy requires RLE"
            )
        if is_rle and len(tokens) != run_count:
            _fail(
                f"channel {channel} has {len(tokens)} RLE tokens for {run_count} actual runs"
            )

        channels.append({
            "local_channel": channel,
            "global_channel": header["group"] * 4 + channel,
            "enabled": True,
            "mode": mode,
            "size_bytes": size,
            "run_count": run_count,
            "tokens": tokens,
            "decoded": decoded,
        })

    if payload_index != len(words):
        _fail(f"payload parser stopped at word {payload_index}, frame has {len(words)} words")

    if counter_check not in ("auto", "on", "off"):
        raise ValueError("counter_check must be auto, on, or off")
    if counter_check == "on" and not header["source_synthetic"]:
        _fail("counter check was required but frame source is IDES")
    check_counter = counter_check == "on" or (
        counter_check == "auto" and header["source_synthetic"]
    )
    if check_counter:
        for channel in channels:
            if not channel["enabled"]:
                continue
            expected = expected_counter16_channel(
                header["block_id"], channel["global_channel"]
            )
            if channel["decoded"] != expected:
                mismatch = next(
                    index for index, pair in enumerate(zip(channel["decoded"], expected))
                    if pair[0] != pair[1]
                )
                _fail(
                    f"synthetic counter mismatch: block {header['block_id']} global channel "
                    f"{channel['global_channel']} byte {mismatch}, got "
                    f"0x{channel['decoded'][mismatch]:02x}, expected 0x{expected[mismatch]:02x}"
                )

    return {
        "header": header,
        "meta": meta,
        "sizes": sizes,
        "channels": channels,
        "words": words,
        "counter_checked": check_counter,
    }


def frame_to_json(frame):
    channels = []
    for channel in frame["channels"]:
        item = {key: value for key, value in channel.items() if key != "decoded"}
        if channel["enabled"]:
            item["decoded_sha256"] = hashlib.sha256(channel["decoded"]).hexdigest()
            item["decoded_preview"] = channel["decoded"][:16].hex()
        channels.append(item)
    return {
        "header": frame["header"],
        "meta": frame["meta"],
        "sizes": frame["sizes"],
        "channels": channels,
        "counter_checked": frame["counter_checked"],
        "words": [f"0x{word:08x}" for word in frame["words"]],
    }


def read_one_frame_legacy(
        dev,
        timeout_ms,
        frame_index,
        counter_check,
        expected_source,
        expected_channel_mask):
    words = [pop_frame_word(dev, timeout_ms, f"frame {frame_index} W0")]
    if ((words[0] >> 24) & 0xFF) != 0xF7:
        _fail(f"frame {frame_index} starts with 0x{words[0]:08x}, not an F7 header")
    words.append(pop_frame_word(dev, timeout_ms, f"frame {frame_index} W1"))
    meta = decode_word1(words[1])
    if meta["tag"] != 0xE3:
        _fail(f"frame {frame_index} W1 has tag 0x{meta['tag']:02x}, expected 0xe3")
    declared_words = meta["frame_words"]
    if declared_words < 3 or declared_words > 131:
        _fail(f"frame {frame_index} declares invalid length {declared_words}")
    for word_index in range(2, declared_words):
        words.append(
            pop_frame_word(dev, timeout_ms, f"frame {frame_index} word {word_index}")
        )
    return parse_frame_words(
        words,
        counter_check=counter_check,
        expected_source=expected_source,
        expected_channel_mask=expected_channel_mask,
    )


def burst_read_words(dev, word_count):
    if not 0 < word_count <= MAX_XFER_BYTES // 4:
        raise ValueError("burst word count must be 1..16")
    expected_bytes = word_count * 4
    result = ctrl_xfer(
        dev,
        spi_header(0x0B, expected_bytes),
        expected_bytes,
        XFER_F_SPI_READ,
    )
    data = bytes(result["data"])
    if len(data) != expected_bytes:
        raise FrameValidationError(
            f"frame burst returned {len(data)} bytes, expected {expected_bytes}"
        )
    return [
        int.from_bytes(data[offset:offset + 4], "little")
        for offset in range(0, expected_bytes, 4)
    ]


def read_one_frame_burst(
        dev,
        timeout_ms,
        frame_index,
        counter_check,
        expected_source,
        expected_channel_mask,
        burst_bytes):
    if burst_bytes not in (32, 64):
        raise ValueError("frame burst size must be 32 or 64 bytes")

    wait_for_fifo_words(dev, 2, timeout_ms, f"frame {frame_index} header")
    words = burst_read_words(dev, 2)
    if ((words[0] >> 24) & 0xFF) != 0xF7:
        _fail(
            f"frame {frame_index} burst starts with 0x{words[0]:08x}, "
            "not an F7 header"
        )
    meta = decode_word1(words[1])
    if meta["tag"] != 0xE3:
        _fail(
            f"frame {frame_index} burst W1 has tag 0x{meta['tag']:02x}, "
            "expected 0xe3"
        )
    declared_words = meta["frame_words"]
    if declared_words < 3 or declared_words > 131:
        _fail(f"frame {frame_index} declares invalid length {declared_words}")

    remaining = declared_words - len(words)
    maximum_words = burst_bytes // 4
    while remaining:
        _, level = wait_for_fifo_words(
            dev, 1, timeout_ms, f"frame {frame_index} burst payload"
        )
        request_words = min(remaining, maximum_words, level)
        words.extend(burst_read_words(dev, request_words))
        remaining -= request_words

    return parse_frame_words(
        words,
        counter_check=counter_check,
        expected_source=expected_source,
        expected_channel_mask=expected_channel_mask,
    )


def select_frame_read_transport(requested, version, build_id):
    burst_capable = version == 0xA8 and build_id >= FRAME_BURST_MIN_BUILD_ID
    if requested == "auto":
        burst_safe_auto = (
            version == 0xA8 and
            build_id >= FRAME_BURST_SAFE_AUTO_MIN_BUILD_ID
        )
        return "burst" if burst_safe_auto else "legacy"
    if requested == "burst" and not burst_capable:
        raise RuntimeError(
            f"frame burst requires VERSION=0xa8 BUILD_ID>=0x{FRAME_BURST_MIN_BUILD_ID:02x}; "
            f"device is VERSION=0x{version:02x} BUILD_ID=0x{build_id:02x}"
        )
    return requested


def read_one_frame(
        dev,
        timeout_ms,
        frame_index,
        counter_check,
        expected_source,
        expected_channel_mask,
        transport="legacy",
        burst_bytes=64):
    if transport == "burst":
        return read_one_frame_burst(
            dev,
            timeout_ms,
            frame_index,
            counter_check,
            expected_source,
            expected_channel_mask,
            burst_bytes,
        )
    if transport != "legacy":
        raise ValueError(f"unsupported frame read transport {transport!r}")
    return read_one_frame_legacy(
        dev,
        timeout_ms,
        frame_index,
        counter_check,
        expected_source,
        expected_channel_mask,
    )


def status_snapshot(dev, has_trigger=False):
    snapshot = {
        "status0": f"0x{status0(dev):02x}",
        "frame_status": f"0x{frame_status(dev):02x}",
        "frame_level": stable_frame_level(dev),
        "accepted_word_count": read_u16(dev, REG_FRAME_WR_CNT_L),
        "release_count": read_u16(dev, REG_FRAME_REL_CNT_L),
        "counter_snapshot_atomic": False,
        "capture_ctrl": f"0x{read8(dev, REG_CAPTURE_CTRL0):02x}",
        "input_ctrl": f"0x{read8(dev, REG_INPUT_CTRL):02x}",
        "channel_mask": f"0x{(read8(dev, REG_CH_EN0) | (read8(dev, REG_CH_EN1) << 8)):04x}",
    }
    snapshot["trigger"] = (
        trigger_snapshot(dev) if has_trigger else {"supported": False}
    )
    return snapshot


def enabled_group_count(channel_mask):
    return sum(bool((channel_mask >> (4 * group)) & 0xF) for group in range(4))


def default_frame_count(action, channel_mask, trigger_mode, pre_blocks,
                        post_blocks):
    if action != "capture":
        return 1
    captured_blocks = (
        pre_blocks + 1 + post_blocks if trigger_mode != "off" else 1
    )
    return enabled_group_count(channel_mask) * captured_blocks


def enabled_groups(channel_mask):
    return [
        group for group in range(4)
        if ((channel_mask >> (4 * group)) & 0xF)
    ]


def validate_frame_sequence(frames, channel_mask, require_capture_start=False):
    """Validate frame ordering and report a lossless stream summary.

    A capture starts at block zero and the first enabled group. A standalone
    read may begin in the middle of an existing block, so its first frame is
    used as the sequence anchor. Every following frame must still be exactly
    the next enabled group/block pair.
    """
    groups = enabled_groups(channel_mask)
    if not groups:
        raise ValueError("frame sequence requires at least one enabled group")
    if not frames:
        _fail("frame sequence is empty")

    first_header = frames[0]["header"]
    if require_capture_start:
        expected_group = groups[0]
        expected_block = 0
    else:
        expected_group = first_header["group"]
        expected_block = first_header["block_id"]
        if expected_group not in groups:
            _fail(
                f"frame 0 group {expected_group} is disabled by global mask "
                f"0x{channel_mask:04x}"
            )

    expected_source = bool(first_header["source_synthetic"])
    current_block_id = None
    current_block_groups = []
    complete_blocks = 0
    for index, frame in enumerate(frames):
        header = frame["header"]
        meta = frame["meta"]
        group = header["group"]
        block_id = header["block_id"]

        if group != expected_group:
            _fail(
                f"dropped or out-of-order frame {index}: group {group}, "
                f"expected {expected_group}"
            )
        if block_id != expected_block:
            _fail(
                f"dropped or out-of-order frame {index}: block_id {block_id}, "
                f"expected {expected_block}"
            )

        expected_local_mask = (channel_mask >> (4 * group)) & 0xF
        if header["channel_mask"] != expected_local_mask:
            _fail(
                f"frame {index} group {group} channel mask "
                f"0x{header['channel_mask']:x}, expected 0x{expected_local_mask:x} "
                f"from global mask 0x{channel_mask:04x}"
            )
        expected_slot = block_id & 0x3
        if meta["slot"] != expected_slot:
            _fail(
                f"frame {index} block {block_id} slot {meta['slot']}, "
                f"expected {expected_slot}"
            )
        if bool(header["source_synthetic"]) != expected_source:
            _fail(
                f"frame {index} source changed within stream: synthetic="
                f"{int(bool(header['source_synthetic']))}, expected "
                f"{int(expected_source)}"
            )

        if block_id != current_block_id:
            if current_block_groups == groups:
                complete_blocks += 1
            current_block_id = block_id
            current_block_groups = []
        if group in current_block_groups:
            _fail(f"duplicate frame for block {block_id} group {group}")
        current_block_groups.append(group)

        group_position = groups.index(expected_group)
        if group_position + 1 < len(groups):
            expected_group = groups[group_position + 1]
        else:
            expected_group = groups[0]
            expected_block = (expected_block + 1) & 0xFFFF

    if current_block_groups == groups:
        complete_blocks += 1
    return {
        "frames": len(frames),
        "enabled_groups": groups,
        "first_block_id": frames[0]["header"]["block_id"],
        "last_block_id": frames[-1]["header"]["block_id"],
        "complete_blocks": complete_blocks,
        "observed_frame_gaps": 0,
        "source_synthetic": expected_source,
    }


def validate_capture_sequence(frames, channel_mask):
    return validate_frame_sequence(
        frames, channel_mask, require_capture_start=True
    )


def validate_trigger_capture_sequence(frames, channel_mask, trigger_status,
                                      pre_blocks, post_blocks):
    if not trigger_status["fired"] or not trigger_status["complete"]:
        _fail("trigger capture ended without fired+complete status")
    expected_frames = (
        enabled_group_count(channel_mask) *
        (pre_blocks + 1 + post_blocks)
    )
    if len(frames) != expected_frames:
        _fail(
            f"trigger window has {len(frames)} frames, expected {expected_frames}"
        )

    sequence = validate_frame_sequence(
        frames, channel_mask, require_capture_start=False
    )
    trigger_block = trigger_status["block_id"]
    expected_first = (trigger_block - pre_blocks) & 0xFFFF
    expected_last = (trigger_block + post_blocks) & 0xFFFF
    if sequence["first_block_id"] != expected_first:
        _fail(
            f"trigger window starts at block {sequence['first_block_id']}, "
            f"expected {expected_first}"
        )
    if sequence["last_block_id"] != expected_last:
        _fail(
            f"trigger window ends at block {sequence['last_block_id']}, "
            f"expected {expected_last}"
        )
    expected_blocks = pre_blocks + 1 + post_blocks
    if sequence["complete_blocks"] != expected_blocks:
        _fail(
            f"trigger window has {sequence['complete_blocks']} complete blocks, "
            f"expected {expected_blocks}"
        )
    sequence["trigger_block_id"] = trigger_block
    sequence["trigger_sample_offset"] = trigger_status["sample_offset"]
    sequence["pre_blocks"] = pre_blocks
    sequence["post_blocks"] = post_blocks
    return sequence


def frames_to_sample_blocks(frames, channel_mask):
    """Combine complete 4-channel frames into 1024-sample channel blocks."""
    groups = enabled_groups(channel_mask)
    validate_frame_sequence(frames, channel_mask, require_capture_start=False)
    if frames[0]["header"]["group"] != groups[0]:
        _fail(
            f"waveform starts at group {frames[0]['header']['group']}; "
            f"a complete block must start at group {groups[0]}"
        )
    if len(frames) % len(groups):
        _fail(
            f"waveform has {len(frames)} frames for {len(groups)} enabled groups; "
            "the final block is incomplete"
        )

    blocks = []
    for offset in range(0, len(frames), len(groups)):
        block_frames = frames[offset:offset + len(groups)]
        block_id = block_frames[0]["header"]["block_id"]
        channel_data = {}
        for frame in block_frames:
            if frame["header"]["block_id"] != block_id:
                _fail(f"waveform block {block_id} is incomplete")
            for channel in frame["channels"]:
                if not channel["enabled"]:
                    continue
                decoded = channel["decoded"]
                if len(decoded) != 128:
                    _fail(
                        f"block {block_id} channel {channel['global_channel']} has "
                        f"{len(decoded)} decoded bytes, expected 128"
                    )
                channel_data[channel["global_channel"]] = decoded

        expected_channels = [
            channel for channel in range(16)
            if channel_mask & (1 << channel)
        ]
        if sorted(channel_data) != expected_channels:
            _fail(
                f"block {block_id} decoded channels {sorted(channel_data)}, "
                f"expected {expected_channels}"
            )
        blocks.append({"block_id": block_id, "channels": channel_data})
    return blocks


def sample_from_channel_bytes(data, sample_index):
    """Read one chronological sample; IDES bytes are LSB-first in time."""
    return (data[sample_index >> 3] >> (sample_index & 0x7)) & 0x1


def write_vcd(frames, channel_mask, output_path, sample_rate_hz):
    if not 0 < sample_rate_hz <= 1_000_000_000_000:
        raise ValueError("sample rate must be 1 Hz..1 THz")
    blocks = frames_to_sample_blocks(frames, channel_mask)
    channels = [
        channel for channel in range(16)
        if channel_mask & (1 << channel)
    ]
    sample_count = len(blocks) * 1024
    if not sample_count:
        _fail("cannot write an empty VCD")

    path = Path(output_path)
    path.parent.mkdir(parents=True, exist_ok=True)
    identifiers = {channel: f"v{channel:x}" for channel in channels}

    def timestamp_ps(sample_index):
        return (sample_index * 1_000_000_000_000 + sample_rate_hz // 2) // sample_rate_hz

    with path.open("w", encoding="ascii", newline="\n") as handle:
        handle.write("$version ProbeBridge Stage-A frame decoder $end\n")
        handle.write("$timescale 1ps $end\n")
        handle.write("$scope module logic $end\n")
        for channel in channels:
            handle.write(
                f"$var wire 1 {identifiers[channel]} ch{channel} $end\n"
            )
        handle.write("$upscope $end\n$enddefinitions $end\n")

        first_block = blocks[0]["channels"]
        last_values = {
            channel: sample_from_channel_bytes(first_block[channel], 0)
            for channel in channels
        }
        handle.write("#0\n$dumpvars\n")
        for channel in channels:
            handle.write(f"{last_values[channel]}{identifiers[channel]}\n")
        handle.write("$end\n")

        absolute_sample = 0
        for block in blocks:
            for block_sample in range(1024):
                if absolute_sample == 0:
                    absolute_sample += 1
                    continue
                changes = []
                for channel in channels:
                    value = sample_from_channel_bytes(
                        block["channels"][channel], block_sample
                    )
                    if value != last_values[channel]:
                        last_values[channel] = value
                        changes.append((channel, value))
                if changes:
                    handle.write(f"#{timestamp_ps(absolute_sample)}\n")
                    for channel, value in changes:
                        handle.write(f"{value}{identifiers[channel]}\n")
                absolute_sample += 1
        handle.write(f"#{timestamp_ps(sample_count)}\n")

    return {
        "path": str(path.resolve()),
        "sample_rate_hz": sample_rate_hz,
        "sample_count": sample_count,
        "channel_count": len(channels),
        "first_block_id": blocks[0]["block_id"],
        "last_block_id": blocks[-1]["block_id"],
        "duration_ps": timestamp_ps(sample_count),
        "sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
    }


def validate_status_no_loss(snapshot, context):
    status = int(snapshot["frame_status"], 0)
    failures = []
    if status & FRAME_STATUS_OVERFLOW:
        failures.append("FIFO overflow")
    if status & FRAME_STATUS_UNDERFLOW:
        failures.append("FIFO underflow")
    if status & FRAME_STATUS_ENCODER_ERROR:
        failures.append("encoder error")
    if failures:
        _fail(f"{context}: " + ", ".join(failures))
    return {
        "fifo_full": bool(status & FRAME_STATUS_FULL),
        "capacity_stop": bool(status & FRAME_STATUS_CAPACITY_STOP),
        "overflow": False,
        "underflow": False,
        "encoder_error": False,
    }


def inferred_sample_rate_hz(args):
    if args.sample_rate_hz is not None:
        return args.sample_rate_hz
    if args.profile in PLL_PROFILES:
        return PLL_PROFILES[args.profile]["expected_pclk_hz"] * 8
    raise ValueError(
        "--output-vcd with --profile keep requires --sample-rate-hz"
    )


def run(args):
    if not 0 < args.channel_mask <= 0xFFFF:
        raise ValueError("channel mask must be 0x0001..0xffff")
    channel_mask = args.channel_mask
    synthetic = args.source == "synthetic"
    validate_trigger_config(
        args.trigger_mode,
        args.trigger_mask,
        args.trigger_value,
        args.trigger_pre_blocks,
        args.trigger_post_blocks,
    )
    if args.frames is None:
        frames_to_read = default_frame_count(
            args.action,
            channel_mask,
            args.trigger_mode,
            args.trigger_pre_blocks,
            args.trigger_post_blocks,
        )
    else:
        frames_to_read = args.frames
    if frames_to_read <= 0:
        raise ValueError("frame count must be positive")
    if args.action == "capture" and args.trigger_mode != "off":
        trigger_window_frames = default_frame_count(
            "capture",
            channel_mask,
            args.trigger_mode,
            args.trigger_pre_blocks,
            args.trigger_post_blocks,
        )
        if frames_to_read != trigger_window_frames:
            raise ValueError(
                f"trigger capture must read its complete {trigger_window_frames}-frame "
                f"window; got --frames {frames_to_read}"
            )

    dev = None
    try:
        dev = find_device()
        ctrl_config(dev, args.clock, args.mode)
        read8_once(dev, REG_VERSION)
        version = read8(dev, REG_VERSION)
        build_id = read8(dev, REG_BUILD_ID)
        if not args.skip_identity_check:
            if version != args.expected_version or build_id != args.expected_build_id:
                raise RuntimeError(
                    f"unexpected bitstream VERSION=0x{version:02x} BUILD_ID=0x{build_id:02x}; "
                    f"expected 0x{args.expected_version:02x}/0x{args.expected_build_id:02x}"
                )
        if build_id in EIGHT_CHANNEL_BUILD_IDS and (channel_mask & 0xFF00):
            raise ValueError(
                f"BUILD_ID 0x{build_id:02x} implements channels 0..7 only; "
                f"mask 0x{channel_mask:04x} enables an unavailable channel"
            )
        has_trigger = trigger_capable(version, build_id)
        if (
                args.action in ("capture", "start") and
                args.trigger_mode != "off" and
                not has_trigger):
            raise RuntimeError(
                f"sample trigger requires VERSION=0xa8 "
                f"BUILD_ID>=0x{TRIGGER_MIN_BUILD_ID:02x}; device is "
                f"VERSION=0x{version:02x} BUILD_ID=0x{build_id:02x}"
            )
        valid_trigger_mask = (
            0x00FF if build_id in EIGHT_CHANNEL_BUILD_IDS else 0xFFFF
        )
        trigger_ctrl = validate_trigger_config(
            args.trigger_mode,
            args.trigger_mask,
            args.trigger_value,
            args.trigger_pre_blocks,
            args.trigger_post_blocks,
            valid_trigger_mask,
        )
        frame_read_transport = (
            select_frame_read_transport(args.frame_read, version, build_id)
            if args.action in ("capture", "read") else None
        )

        result = {
            "ok": True,
            "action": args.action,
            "version": f"0x{version:02x}",
            "build_id": f"0x{build_id:02x}",
            "requested_source": args.source,
            "requested_channel_mask": f"0x{channel_mask:04x}",
            "requested_frames": frames_to_read,
            "profile": args.profile,
            "requested_trigger": {
                "applied": args.action in ("capture", "start"),
                "mode": args.trigger_mode,
                "enabled": bool(trigger_ctrl & 0x01),
                "mask": f"0x{args.trigger_mask:04x}",
                "value": f"0x{args.trigger_value:04x}",
                "pre_blocks": args.trigger_pre_blocks,
                "post_blocks": args.trigger_post_blocks,
            },
            "frame_read_transport": frame_read_transport,
            "frame_burst_bytes": (
                args.frame_burst_bytes
                if frame_read_transport == "burst" else None
            ),
            "frames": [],
        }

        if args.action in ("capture", "start"):
            result["pll_status0"] = f"0x{configure_pll_profile(dev, args.profile, args.timeout_ms):02x}"
            result["pll_readback"] = pll_readback(dev)
            clear_capture_and_fifo(dev, args.settle_ms)
            configure_capture(dev, channel_mask, synthetic)
            if has_trigger:
                result["trigger_config"] = configure_trigger(
                    dev,
                    args.trigger_mode,
                    args.trigger_mask,
                    args.trigger_value,
                    args.trigger_pre_blocks,
                    args.trigger_post_blocks,
                    valid_trigger_mask,
                )
            else:
                result["trigger_config"] = {"supported": False}
            start_capture(dev)

        if args.action == "capture":
            if args.trigger_mode == "off":
                time.sleep(args.capture_ms / 1000.0)
                stop_capture(dev)
            else:
                try:
                    result["trigger_completion"] = wait_trigger_complete(
                        dev, args.timeout_ms
                    )
                finally:
                    stop_capture(dev)
            time.sleep(args.settle_ms / 1000.0)
        elif args.action == "stop":
            stop_capture(dev)
            time.sleep(args.settle_ms / 1000.0)
        elif args.action == "clear":
            clear_capture_and_fifo(dev, args.settle_ms)

        result["status_before_read"] = status_snapshot(dev, has_trigger)

        parsed_frames = None
        if args.action in ("capture", "read"):
            result["loss_validation"] = {
                "before_read": validate_status_no_loss(
                    result["status_before_read"], "before frame read"
                )
            }
            expected_source = synthetic if args.action == "capture" else None
            expected_mask = channel_mask if args.action == "capture" else None
            parsed_frames = []
            for frame_index in range(frames_to_read):
                frame = read_one_frame(
                    dev,
                    args.timeout_ms,
                    frame_index,
                    args.counter_check,
                    expected_source,
                    expected_mask,
                    frame_read_transport,
                    args.frame_burst_bytes,
                )
                parsed_frames.append(frame)
            if args.action == "capture" and args.trigger_mode != "off":
                sequence = validate_trigger_capture_sequence(
                    parsed_frames,
                    channel_mask,
                    result["trigger_completion"],
                    args.trigger_pre_blocks,
                    args.trigger_post_blocks,
                )
            elif args.action == "capture":
                sequence = validate_capture_sequence(parsed_frames, channel_mask)
            else:
                sequence = validate_frame_sequence(parsed_frames, channel_mask)
            result["sequence_validation"] = sequence
            result["frames"] = [frame_to_json(frame) for frame in parsed_frames]

        result["status_after_read"] = status_snapshot(dev, has_trigger)
        if args.action in ("capture", "read"):
            result["loss_validation"]["after_read"] = validate_status_no_loss(
                result["status_after_read"], "after frame read"
            )
            if args.output_vcd:
                result["vcd"] = write_vcd(
                    parsed_frames,
                    channel_mask,
                    args.output_vcd,
                    inferred_sample_rate_hz(args),
                )
        return result
    finally:
        close_device(dev)


def emit_json(result, output_path):
    rendered = json.dumps(result, indent=2, sort_keys=True)
    if output_path:
        path = Path(output_path)
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(rendered + "\n", encoding="utf-8")
    print(rendered)


def build_arg_parser():
    parser = argparse.ArgumentParser(
        description="Capture/read and strictly validate Stage-A IDES/statistics frames over SPI"
    )
    parser.add_argument(
        "--action",
        choices=("capture", "start", "stop", "read", "clear", "status"),
        default="capture",
        help=(
            "capture starts/stops then reads; status is read-only; "
            "start/stop/read/clear allow scripted control"
        ),
    )
    parser.add_argument("--source", choices=("synthetic", "ides"), default="synthetic")
    parser.add_argument(
        "--channel-mask",
        type=parse_int,
        default=0x00FF,
        help="global channel mask (default: 0x00ff for active 8-channel build)",
    )
    parser.add_argument(
        "--frames",
        type=int,
        default=None,
        help=(
            "frames to read; capture defaults to one frame per enabled group "
            "and retained trigger block, read defaults to 1"
        ),
    )
    parser.add_argument(
        "--counter-check",
        choices=("auto", "on", "off"),
        default="auto",
        help="auto validates counter16 data only when the frame marks synthetic source",
    )
    parser.add_argument(
        "--trigger-mode",
        choices=("off", "level", "rise", "fall"),
        default="off",
        help="sample trigger mode (default: off)",
    )
    parser.add_argument(
        "--trigger-mask",
        type=parse_int,
        default=0x0001,
        help="trigger channel comparison mask (active 8ch build: 0x0001..0x00ff)",
    )
    parser.add_argument(
        "--trigger-value",
        type=parse_int,
        default=0x0000,
        help="trigger comparison value; only masked channel bits participate",
    )
    parser.add_argument(
        "--trigger-pre-blocks",
        type=int,
        choices=(0, 1, 2),
        default=0,
        help="complete 1024-sample blocks retained before the trigger block",
    )
    parser.add_argument(
        "--trigger-post-blocks",
        type=int,
        choices=(0, 1, 2, 3),
        default=0,
        help="complete 1024-sample blocks retained after the trigger block",
    )
    parser.add_argument(
        "--capture-ms",
        type=float,
        default=0.5,
        help="free-running capture duration; trigger captures wait for completion",
    )
    parser.add_argument("--settle-ms", type=float, default=5.0)
    parser.add_argument("--timeout-ms", type=int, default=1000)
    parser.add_argument(
        "--clock",
        type=int,
        default=DEFAULT_SPI_CLOCK_HZ,
        help=(
            "P4 SPI clock in Hz (default: 15 MHz product target; revalidate "
            "after each bitstream change)"
        ),
    )
    parser.add_argument("--mode", type=int, default=0)
    parser.add_argument(
        "--frame-read",
        choices=("auto", "burst", "legacy"),
        default="auto",
        help=(
            "frame FIFO transport; auto uses opcode 0x0b only on "
            "VERSION=0xa8 BUILD_ID>=0x3d"
        ),
    )
    parser.add_argument(
        "--frame-burst-bytes",
        type=int,
        choices=(32, 64),
        default=64,
        help="maximum 0x0b payload per P4 USB-SPI request (default: 64)",
    )
    parser.add_argument(
        "--profile",
        choices=("direct_800m", "direct_160m", "div_2m", "keep"),
        default="keep",
    )
    parser.add_argument("--expected-version", type=parse_int, default=0xA8)
    parser.add_argument(
        "--expected-build-id", type=parse_int, default=DEFAULT_EXPECTED_BUILD_ID
    )
    parser.add_argument("--skip-identity-check", action="store_true")
    parser.add_argument(
        "--json",
        action="store_true",
        help="accepted for compatibility; output is always JSON",
    )
    parser.add_argument("--output-json", help="also write the JSON result to this path")
    parser.add_argument(
        "--output-vcd",
        help="decode complete frame blocks and write a chronological VCD waveform",
    )
    parser.add_argument(
        "--sample-rate-hz",
        type=parse_int,
        help=(
            "VCD sample rate; inferred from an explicit PLL profile, but required "
            "when --profile keep is used"
        ),
    )
    return parser


def main():
    args = build_arg_parser().parse_args()
    try:
        result = run(args)
    except Exception as exc:
        failure = {
            "ok": False,
            "error_type": type(exc).__name__,
            "error": str(exc),
        }
        emit_json(failure, args.output_json)
        return 1
    emit_json(result, args.output_json)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
