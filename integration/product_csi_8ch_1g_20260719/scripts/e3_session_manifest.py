#!/usr/bin/env python3
"""Fixed 128-byte session manifest for CSI-carried E3 captures."""

from __future__ import annotations

from dataclasses import dataclass
import struct
import zlib


MANIFEST_MAGIC = b"E3SM"
MANIFEST_VERSION = 1
MANIFEST_BYTES = 128
MANIFEST_CRC_OFFSET = 124
CHANNEL_COUNT = 8
SAMPLES_PER_E3_BLOCK = 1024
CSI_TRANSPORT_FRAME_BYTES = 15360

MANIFEST_FLAG_TRIGGER_SEEN = 1 << 0
MANIFEST_FLAG_STOP_TARGET_REACHED = 1 << 1
MANIFEST_FLAG_MISSING_PRE = 1 << 2
MANIFEST_FLAG_INCOMPLETE_POST = 1 << 3
MANIFEST_FLAG_HISTORY_OVERFLOW = 1 << 4
MANIFEST_FLAG_DATA_INVALID = 1 << 5
MANIFEST_KNOWN_FLAGS = (
    MANIFEST_FLAG_TRIGGER_SEEN
    | MANIFEST_FLAG_STOP_TARGET_REACHED
    | MANIFEST_FLAG_MISSING_PRE
    | MANIFEST_FLAG_INCOMPLETE_POST
    | MANIFEST_FLAG_HISTORY_OVERFLOW
    | MANIFEST_FLAG_DATA_INVALID
)

_TRIGGER_MODE_TO_CODE = {"off": 0, "level": 1, "rise": 2, "fall": 3}
_TRIGGER_CODE_TO_MODE = {value: key for key, value in _TRIGGER_MODE_TO_CODE.items()}


class ManifestError(ValueError):
    """A session manifest is malformed or has a bad CRC."""


def _check_unsigned(name: str, value: int, bits: int) -> None:
    if not isinstance(value, int) or not 0 <= value < (1 << bits):
        raise ValueError(f"{name} must be an unsigned {bits}-bit integer")


@dataclass(frozen=True)
class E3SessionManifest:
    session_id: int
    trigger_mode: str
    trigger_mask: int
    trigger_value: int
    channel_enable: int
    sample_rate_hz: int
    manifest_flags: int
    ring_capacity_frames: int
    pre_trigger_frames: int
    prefill_frames: int
    post_trigger_frames: int
    stop_guard_frames: int
    retained_first_generation: int
    retained_frame_count: int
    irq_completed_generation: int
    stop_generation_exclusive: int
    lane_rate_bps: int
    csi_error_count: int
    vdma_error_count: int
    dropped_frame_count: int
    usb_error_count: int
    capture_state_flags: int
    csi_completed_frame_count: int
    first_prlb_sequence: int

    def __post_init__(self) -> None:
        if self.trigger_mode not in _TRIGGER_MODE_TO_CODE:
            raise ValueError(f"unknown trigger mode {self.trigger_mode!r}")
        for name in (
            "session_id",
            "retained_first_generation",
            "irq_completed_generation",
            "stop_generation_exclusive",
            "csi_completed_frame_count",
            "first_prlb_sequence",
        ):
            _check_unsigned(name, getattr(self, name), 64)
        for name in (
            "sample_rate_hz",
            "ring_capacity_frames",
            "pre_trigger_frames",
            "prefill_frames",
            "post_trigger_frames",
            "stop_guard_frames",
            "retained_frame_count",
            "lane_rate_bps",
            "csi_error_count",
            "vdma_error_count",
            "dropped_frame_count",
            "usb_error_count",
            "capture_state_flags",
        ):
            _check_unsigned(name, getattr(self, name), 32)
        for name in (
            "trigger_mask",
            "trigger_value",
            "channel_enable",
            "manifest_flags",
        ):
            _check_unsigned(name, getattr(self, name), 16)

        if self.channel_enable == 0 or self.channel_enable & ~0x00FF:
            raise ValueError("channel_enable must select channels 0..7")
        if self.trigger_mode != "off":
            if self.trigger_mask == 0:
                raise ValueError("enabled trigger mode requires a nonzero mask")
            if self.trigger_mask & ~self.channel_enable:
                raise ValueError("trigger_mask includes a disabled channel")
        if self.sample_rate_hz == 0:
            raise ValueError("sample_rate_hz must be nonzero")
        if self.lane_rate_bps == 0:
            raise ValueError("lane_rate_bps must be nonzero")
        if self.ring_capacity_frames == 0:
            raise ValueError("ring_capacity_frames must be nonzero")
        if self.retained_frame_count > self.ring_capacity_frames:
            raise ValueError("retained_frame_count exceeds ring capacity")
        if self.manifest_flags & ~MANIFEST_KNOWN_FLAGS:
            raise ValueError("manifest_flags contains an unknown bit")

    def pack(self) -> bytes:
        data = bytearray(MANIFEST_BYTES)
        data[0:4] = MANIFEST_MAGIC
        struct.pack_into("<HHQ", data, 4, MANIFEST_VERSION, MANIFEST_BYTES, self.session_id)
        struct.pack_into(
            "<BBHHHHHIHH",
            data,
            16,
            _TRIGGER_MODE_TO_CODE[self.trigger_mode],
            CHANNEL_COUNT,
            self.manifest_flags,
            self.trigger_mask,
            self.trigger_value,
            self.channel_enable,
            0,
            self.sample_rate_hz,
            SAMPLES_PER_E3_BLOCK,
            CSI_TRANSPORT_FRAME_BYTES,
        )
        struct.pack_into(
            "<IIIIIII",
            data,
            36,
            self.ring_capacity_frames,
            self.pre_trigger_frames,
            self.prefill_frames,
            self.post_trigger_frames,
            self.stop_guard_frames,
            self.retained_frame_count,
            self.capture_state_flags,
        )
        struct.pack_into(
            "<QQQI",
            data,
            64,
            self.retained_first_generation,
            self.irq_completed_generation,
            self.stop_generation_exclusive,
            self.lane_rate_bps,
        )
        struct.pack_into(
            "<IIII",
            data,
            92,
            self.csi_error_count,
            self.vdma_error_count,
            self.dropped_frame_count,
            self.usb_error_count,
        )
        struct.pack_into(
            "<QQ",
            data,
            108,
            self.csi_completed_frame_count,
            self.first_prlb_sequence,
        )
        crc = zlib.crc32(data[:MANIFEST_CRC_OFFSET]) & 0xFFFFFFFF
        struct.pack_into("<I", data, MANIFEST_CRC_OFFSET, crc)
        return bytes(data)

    @classmethod
    def unpack(cls, data: bytes) -> "E3SessionManifest":
        data = bytes(data)
        if len(data) != MANIFEST_BYTES:
            raise ManifestError(
                f"session manifest must be {MANIFEST_BYTES} bytes, got {len(data)}"
            )
        if data[:4] != MANIFEST_MAGIC:
            raise ManifestError("bad session manifest magic")
        version, manifest_bytes, session_id = struct.unpack_from("<HHQ", data, 4)
        if version != MANIFEST_VERSION:
            raise ManifestError(f"unsupported session manifest version {version}")
        if manifest_bytes != MANIFEST_BYTES:
            raise ManifestError(f"invalid session manifest size {manifest_bytes}")
        expected_crc = zlib.crc32(data[:MANIFEST_CRC_OFFSET]) & 0xFFFFFFFF
        stored_crc = struct.unpack_from("<I", data, MANIFEST_CRC_OFFSET)[0]
        if stored_crc != expected_crc:
            raise ManifestError(
                f"session manifest CRC mismatch: stored 0x{stored_crc:08x}, "
                f"expected 0x{expected_crc:08x}"
            )

        (
            trigger_code,
            channel_count,
            manifest_flags,
            trigger_mask,
            trigger_value,
            channel_enable,
            reserved_config,
            sample_rate_hz,
            samples_per_block,
            transport_frame_bytes,
        ) = struct.unpack_from("<BBHHHHHIHH", data, 16)
        if trigger_code not in _TRIGGER_CODE_TO_MODE:
            raise ManifestError(f"invalid trigger mode code {trigger_code}")
        if channel_count != CHANNEL_COUNT:
            raise ManifestError(f"unsupported channel count {channel_count}")
        if samples_per_block != SAMPLES_PER_E3_BLOCK:
            raise ManifestError(f"unsupported E3 block size {samples_per_block}")
        if transport_frame_bytes != CSI_TRANSPORT_FRAME_BYTES:
            raise ManifestError(
                f"unsupported CSI transport frame size {transport_frame_bytes}"
            )
        if reserved_config != 0:
            raise ManifestError("session manifest reserved field is nonzero")

        (
            ring_capacity_frames,
            pre_trigger_frames,
            prefill_frames,
            post_trigger_frames,
            stop_guard_frames,
            retained_frame_count,
            capture_state_flags,
        ) = struct.unpack_from("<IIIIIII", data, 36)
        (
            retained_first_generation,
            irq_completed_generation,
            stop_generation_exclusive,
            lane_rate_bps,
        ) = struct.unpack_from("<QQQI", data, 64)
        (
            csi_error_count,
            vdma_error_count,
            dropped_frame_count,
            usb_error_count,
        ) = struct.unpack_from("<IIII", data, 92)
        csi_completed_frame_count, first_prlb_sequence = struct.unpack_from(
            "<QQ", data, 108
        )
        try:
            return cls(
                session_id=session_id,
                trigger_mode=_TRIGGER_CODE_TO_MODE[trigger_code],
                trigger_mask=trigger_mask,
                trigger_value=trigger_value,
                channel_enable=channel_enable,
                sample_rate_hz=sample_rate_hz,
                manifest_flags=manifest_flags,
                ring_capacity_frames=ring_capacity_frames,
                pre_trigger_frames=pre_trigger_frames,
                prefill_frames=prefill_frames,
                post_trigger_frames=post_trigger_frames,
                stop_guard_frames=stop_guard_frames,
                retained_first_generation=retained_first_generation,
                retained_frame_count=retained_frame_count,
                irq_completed_generation=irq_completed_generation,
                stop_generation_exclusive=stop_generation_exclusive,
                lane_rate_bps=lane_rate_bps,
                csi_error_count=csi_error_count,
                vdma_error_count=vdma_error_count,
                dropped_frame_count=dropped_frame_count,
                usb_error_count=usb_error_count,
                capture_state_flags=capture_state_flags,
                csi_completed_frame_count=csi_completed_frame_count,
                first_prlb_sequence=first_prlb_sequence,
            )
        except ValueError as exc:
            raise ManifestError(f"invalid session manifest field: {exc}") from exc
