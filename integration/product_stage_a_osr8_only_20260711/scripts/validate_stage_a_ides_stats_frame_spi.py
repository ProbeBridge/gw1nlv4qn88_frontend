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
DEFAULT_EXPECTED_BUILD_ID = 0x3C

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


def read_one_frame(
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


def status_snapshot(dev):
    return {
        "status0": f"0x{status0(dev):02x}",
        "frame_status": f"0x{frame_status(dev):02x}",
        "frame_level": frame_level(dev),
        "accepted_word_count": read_u16(dev, REG_FRAME_WR_CNT_L),
        "release_count": read_u16(dev, REG_FRAME_REL_CNT_L),
        "capture_ctrl": f"0x{read8(dev, REG_CAPTURE_CTRL0):02x}",
        "input_ctrl": f"0x{read8(dev, REG_INPUT_CTRL):02x}",
        "channel_mask": f"0x{(read8(dev, REG_CH_EN0) | (read8(dev, REG_CH_EN1) << 8)):04x}",
    }


def enabled_group_count(channel_mask):
    return sum(bool((channel_mask >> (4 * group)) & 0xF) for group in range(4))


def validate_capture_sequence(frames, channel_mask):
    groups = [
        group for group in range(4)
        if ((channel_mask >> (4 * group)) & 0xF)
    ]
    if not groups:
        raise ValueError("capture sequence requires at least one enabled group")
    for index, frame in enumerate(frames):
        expected_group = groups[index % len(groups)]
        expected_block = index // len(groups)
        header = frame["header"]
        if header["group"] != expected_group:
            _fail(
                f"frame {index} group {header['group']}, expected {expected_group} "
                f"for ascending enabled-group order"
            )
        if header["block_id"] != expected_block:
            _fail(
                f"frame {index} block_id {header['block_id']}, expected {expected_block}"
            )
        expected_slot = expected_block & 0x3
        if frame["meta"]["slot"] != expected_slot:
            _fail(
                f"frame {index} slot {frame['meta']['slot']}, expected {expected_slot}"
            )


def run(args):
    if not 0 < args.channel_mask <= 0xFFFF:
        raise ValueError("channel mask must be 0x0001..0xffff")
    channel_mask = args.channel_mask
    synthetic = args.source == "synthetic"
    if args.frames is None:
        frames_to_read = enabled_group_count(channel_mask) if args.action == "capture" else 1
    else:
        frames_to_read = args.frames
    if frames_to_read <= 0:
        raise ValueError("frame count must be positive")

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

        result = {
            "ok": True,
            "action": args.action,
            "version": f"0x{version:02x}",
            "build_id": f"0x{build_id:02x}",
            "requested_source": args.source,
            "requested_channel_mask": f"0x{channel_mask:04x}",
            "requested_frames": frames_to_read,
            "profile": args.profile,
            "frames": [],
        }

        if args.action in ("capture", "start"):
            result["pll_status0"] = f"0x{configure_pll_profile(dev, args.profile, args.timeout_ms):02x}"
            result["pll_readback"] = pll_readback(dev)
            clear_capture_and_fifo(dev, args.settle_ms)
            configure_capture(dev, channel_mask, synthetic)
            start_capture(dev)

        if args.action == "capture":
            time.sleep(args.capture_ms / 1000.0)
            stop_capture(dev)
            time.sleep(args.settle_ms / 1000.0)
        elif args.action == "stop":
            stop_capture(dev)
            time.sleep(args.settle_ms / 1000.0)
        elif args.action == "clear":
            clear_capture_and_fifo(dev, args.settle_ms)

        result["status_before_read"] = status_snapshot(dev)

        if args.action in ("capture", "read"):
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
                )
                parsed_frames.append(frame)
            if args.action == "capture":
                validate_capture_sequence(parsed_frames, channel_mask)
            result["frames"] = [frame_to_json(frame) for frame in parsed_frames]

        result["status_after_read"] = status_snapshot(dev)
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
        choices=("capture", "start", "stop", "read", "clear"),
        default="capture",
        help="capture starts/stops then reads; start/stop/read/clear allow scripted control",
    )
    parser.add_argument("--source", choices=("synthetic", "ides"), default="synthetic")
    parser.add_argument("--channel-mask", type=parse_int, default=0xFFFF)
    parser.add_argument(
        "--frames",
        type=int,
        default=None,
        help="frames to read (capture default: one per enabled group; read default: 1)",
    )
    parser.add_argument(
        "--counter-check",
        choices=("auto", "on", "off"),
        default="auto",
        help="auto validates counter16 data only when the frame marks synthetic source",
    )
    parser.add_argument("--capture-ms", type=float, default=0.5)
    parser.add_argument("--settle-ms", type=float, default=5.0)
    parser.add_argument("--timeout-ms", type=int, default=1000)
    parser.add_argument(
        "--clock",
        type=int,
        default=DEFAULT_SPI_CLOCK_HZ,
        help="P4 SPI clock in Hz (default: validated 15 MHz maximum for BUILD_ID 0x3c)",
    )
    parser.add_argument("--mode", type=int, default=0)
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
