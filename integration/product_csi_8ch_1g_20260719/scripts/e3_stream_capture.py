#!/usr/bin/env python3
"""Streaming decoder for the 8-channel ProbeBridge E3 capture format."""

from __future__ import annotations

from dataclasses import dataclass
from enum import Enum
import struct
from typing import Iterable, Optional, Sequence, Tuple, Union


SAMPLES_PER_BLOCK = 1024
CHANNEL_BYTES_PER_BLOCK = SAMPLES_PER_BLOCK // 8
CHANNEL_COUNT = 8
GROUP_COUNT = CHANNEL_COUNT // 4


class E3DecodeError(ValueError):
    """Base error for E3 framing, sequence, and trigger failures."""


class FrameFormatError(E3DecodeError):
    """A complete E3 frame violates its declared format."""


class TruncatedFrameError(FrameFormatError):
    """The byte stream ended in a recognizable but incomplete E3 frame."""


class FrameSequenceError(E3DecodeError):
    """Frames cannot be reassembled into chronological 8-channel blocks."""


class TriggerFlagMismatch(FrameSequenceError):
    """The two group frames disagree about the block trigger flag."""


class MissingSessionConfigError(E3DecodeError):
    """Waveform interpretation was requested without a frozen config."""


class TriggerEventNotFound(E3DecodeError):
    """No trigger event matching the frozen session config was found."""


class TriggerMode(str, Enum):
    OFF = "off"
    LEVEL = "level"
    RISE = "rise"
    FALL = "fall"


@dataclass(frozen=True)
class SessionConfig:
    """Register values that must remain fixed for one decoded capture."""

    trigger_mode: Union[TriggerMode, str]
    trigger_mask: int
    trigger_value: int
    channel_enable: int
    sample_rate_hz: int

    def __post_init__(self) -> None:
        try:
            mode = (
                self.trigger_mode
                if isinstance(self.trigger_mode, TriggerMode)
                else TriggerMode(self.trigger_mode)
            )
        except ValueError as exc:
            raise ValueError(f"unknown trigger mode {self.trigger_mode!r}") from exc
        object.__setattr__(self, "trigger_mode", mode)

        if not 0 < self.channel_enable < (1 << CHANNEL_COUNT):
            raise ValueError("channel_enable must select at least one of channels 0..7")
        if not 0 <= self.trigger_mask <= 0xFFFF:
            raise ValueError("trigger_mask must be 0x0000..0xffff")
        if not 0 <= self.trigger_value <= 0xFFFF:
            raise ValueError("trigger_value must be 0x0000..0xffff")
        if not 0 < self.sample_rate_hz <= 1_000_000_000_000:
            raise ValueError("sample_rate_hz must be 1 Hz..1 THz")
        if mode != TriggerMode.OFF:
            if self.trigger_mask == 0:
                raise ValueError("enabled trigger mode requires a nonzero mask")
            if self.trigger_mask & ~self.channel_enable:
                raise ValueError("trigger_mask includes a disabled or unavailable channel")


@dataclass(frozen=True)
class FrameHeader:
    trigger_block: bool
    source_synthetic: bool
    group: int
    channel_mask: int
    block_id: int


@dataclass(frozen=True)
class FrameMeta:
    rle_mask: int
    slot: int
    frame_words: int
    payload_bytes: int


@dataclass(frozen=True)
class RleToken:
    value: int
    run_length: int


@dataclass(frozen=True)
class ChannelPayload:
    global_channel: int
    enabled: bool
    mode: str
    size_bytes: int
    run_count: int
    tokens: Tuple[RleToken, ...]
    decoded: bytes


@dataclass(frozen=True)
class E3Frame:
    header: FrameHeader
    meta: FrameMeta
    sizes: Tuple[int, int, int, int]
    channels: Tuple[ChannelPayload, ...]
    raw_bytes: bytes


@dataclass(frozen=True)
class ResyncEvent:
    stream_offset: int
    skipped_bytes: int
    reason: str


@dataclass(frozen=True)
class CaptureDiagnostic:
    code: str
    message: str
    stream_offset: Optional[int] = None
    frame_index: Optional[int] = None


@dataclass(frozen=True)
class E3Block:
    block_id: int
    trigger_block: bool
    source_synthetic: bool
    channel_bytes: Tuple[Optional[bytes], ...]

    def sample_word(self, sample_offset: int) -> int:
        if not 0 <= sample_offset < SAMPLES_PER_BLOCK:
            raise IndexError("sample offset must be 0..1023")
        byte_index = sample_offset >> 3
        bit_index = sample_offset & 0x7
        value = 0
        for channel, data in enumerate(self.channel_bytes):
            if data is not None:
                value |= ((data[byte_index] >> bit_index) & 0x1) << channel
        return value


@dataclass(frozen=True)
class TriggerLocation:
    mode: TriggerMode
    block_id: int
    sample_offset: int
    session_sample_index: int
    sample_word: int
    time_seconds: float


@dataclass(frozen=True)
class CapturedSession:
    config: SessionConfig
    frames: Tuple[E3Frame, ...]
    blocks: Tuple[E3Block, ...]
    diagnostics: Tuple[CaptureDiagnostic, ...] = ()

    def locate_trigger(self) -> TriggerLocation:
        mode = self.config.trigger_mode
        if mode == TriggerMode.OFF:
            raise TriggerEventNotFound("trigger mode is off")

        flagged = [index for index, block in enumerate(self.blocks) if block.trigger_block]
        if not flagged:
            raise TriggerEventNotFound("no block carries W0[23] trigger_block")
        if len(flagged) != 1:
            ids = ", ".join(f"0x{self.blocks[index].block_id:04x}" for index in flagged)
            raise FrameSequenceError(f"multiple trigger blocks are marked: {ids}")

        block_index = flagged[0]
        block = self.blocks[block_index]
        mask = self.config.trigger_mask & 0xFF
        expected = self.config.trigger_value & mask

        def matches(sample_word: int) -> bool:
            return (sample_word & mask) == expected

        previous_match: Optional[bool] = None
        if mode in (TriggerMode.RISE, TriggerMode.FALL):
            if block_index == 0:
                raise TriggerEventNotFound(
                    "edge trigger block has no retained previous block for sample offset 0"
                )
            previous = self.blocks[block_index - 1]
            if ((previous.block_id + 1) & 0xFFFF) != block.block_id:
                raise FrameSequenceError("trigger block is not contiguous with its predecessor")
            previous_match = matches(previous.sample_word(SAMPLES_PER_BLOCK - 1))

        for sample_offset in range(SAMPLES_PER_BLOCK):
            sample_word = block.sample_word(sample_offset)
            current_match = matches(sample_word)
            if mode == TriggerMode.LEVEL:
                event = current_match
            elif mode == TriggerMode.RISE:
                event = current_match and not bool(previous_match)
            else:
                event = not current_match and bool(previous_match)

            if event:
                session_sample_index = block_index * SAMPLES_PER_BLOCK + sample_offset
                return TriggerLocation(
                    mode=mode,
                    block_id=block.block_id,
                    sample_offset=sample_offset,
                    session_sample_index=session_sample_index,
                    sample_word=sample_word,
                    time_seconds=session_sample_index / self.config.sample_rate_hz,
                )
            previous_match = current_match

        raise TriggerEventNotFound(
            f"marked block 0x{block.block_id:04x} has no {mode.value} event"
        )


def _decode_declarations(
    word0: int, word1: int, word2: int
) -> Tuple[FrameHeader, FrameMeta, Tuple[int, int, int, int], int]:
    if (word0 >> 24) != 0xF7:
        raise FrameFormatError("bad W0 tag")
    if (word1 >> 24) != 0xE3:
        raise FrameFormatError("bad W1 tag")

    header = FrameHeader(
        trigger_block=bool((word0 >> 23) & 0x1),
        source_synthetic=bool((word0 >> 22) & 0x1),
        group=(word0 >> 20) & 0x3,
        channel_mask=(word0 >> 16) & 0xF,
        block_id=word0 & 0xFFFF,
    )
    meta = FrameMeta(
        rle_mask=(word1 >> 20) & 0xF,
        slot=(word1 >> 18) & 0x3,
        frame_words=(word1 >> 10) & 0xFF,
        payload_bytes=word1 & 0x3FF,
    )
    sizes = tuple((word2 >> (8 * channel)) & 0xFF for channel in range(4))

    if header.channel_mask == 0:
        raise FrameFormatError("frame has no enabled channels")
    if meta.rle_mask & ~header.channel_mask:
        raise FrameFormatError("RLE mask includes a disabled channel")

    payload_bytes = 0
    frame_words = 3
    for channel, size in enumerate(sizes):
        enabled = bool(header.channel_mask & (1 << channel))
        rle = bool(meta.rle_mask & (1 << channel))
        if not enabled:
            if size:
                raise FrameFormatError(
                    f"disabled local channel {channel} has nonzero size {size}"
                )
            continue
        if rle:
            if size < 2 or size > 126 or (size & 1):
                raise FrameFormatError(
                    f"local channel {channel} has invalid RLE size {size}"
                )
        elif size != CHANNEL_BYTES_PER_BLOCK:
            raise FrameFormatError(
                f"local channel {channel} has invalid RAW size {size}"
            )
        payload_bytes += size
        frame_words += (size + 3) // 4

    if meta.payload_bytes != payload_bytes:
        raise FrameFormatError(
            f"payload byte count {meta.payload_bytes} does not match sizes {payload_bytes}"
        )
    if meta.frame_words != frame_words:
        raise FrameFormatError(
            f"frame word count {meta.frame_words} does not match sizes {frame_words}"
        )
    return header, meta, sizes, frame_words * 4


def parse_e3_frame(frame_bytes: bytes) -> E3Frame:
    """Parse exactly one complete little-endian E3 frame."""
    frame_bytes = bytes(frame_bytes)
    if len(frame_bytes) < 12:
        raise TruncatedFrameError("E3 frame header needs 12 bytes")
    word0, word1, word2 = struct.unpack_from("<III", frame_bytes)
    header, meta, sizes, expected_bytes = _decode_declarations(word0, word1, word2)
    if len(frame_bytes) < expected_bytes:
        raise TruncatedFrameError(
            f"declared frame needs {expected_bytes} bytes, got {len(frame_bytes)}"
        )
    if len(frame_bytes) != expected_bytes:
        raise FrameFormatError(
            f"declared frame needs {expected_bytes} bytes, got {len(frame_bytes)}"
        )

    cursor = 12
    channels = []
    for local_channel, size in enumerate(sizes):
        global_channel = header.group * 4 + local_channel
        enabled = bool(header.channel_mask & (1 << local_channel))
        if not enabled:
            channels.append(
                ChannelPayload(global_channel, False, "disabled", 0, 0, (), b"")
            )
            continue

        stored_size = (size + 3) & ~0x3
        stored = frame_bytes[cursor : cursor + stored_size]
        cursor += stored_size
        encoded = stored[:size]
        padding = stored[size:]
        if any(padding):
            raise FrameFormatError(
                f"local channel {local_channel} has nonzero word padding"
            )

        tokens = []
        if meta.rle_mask & (1 << local_channel):
            decoded = bytearray()
            for offset in range(0, size, 2):
                len_minus1, value = encoded[offset : offset + 2]
                if tokens and tokens[-1].value == value:
                    raise FrameFormatError(
                        f"local channel {local_channel} has adjacent equal RLE tokens"
                    )
                token = RleToken(value=value, run_length=len_minus1 + 1)
                tokens.append(token)
                decoded.extend(bytes((value,)) * token.run_length)
            if len(decoded) != CHANNEL_BYTES_PER_BLOCK:
                raise FrameFormatError(
                    f"local channel {local_channel} RLE expands to {len(decoded)} bytes"
                )
            decoded_bytes = bytes(decoded)
            mode = "rle"
        else:
            decoded_bytes = encoded
            mode = "raw"

        run_count = 1 + sum(
            decoded_bytes[index] != decoded_bytes[index - 1]
            for index in range(1, len(decoded_bytes))
        )
        if mode == "rle" and run_count > 63:
            raise FrameFormatError(
                f"local channel {local_channel} uses RLE for {run_count} runs"
            )
        if mode == "raw" and run_count < 64:
            raise FrameFormatError(
                f"local channel {local_channel} uses RAW for only {run_count} runs"
            )
        if mode == "rle" and len(tokens) != run_count:
            raise FrameFormatError(
                f"local channel {local_channel} token count does not match runs"
            )
        channels.append(
            ChannelPayload(
                global_channel=global_channel,
                enabled=True,
                mode=mode,
                size_bytes=size,
                run_count=run_count,
                tokens=tuple(tokens),
                decoded=decoded_bytes,
            )
        )

    if cursor != expected_bytes:
        raise FrameFormatError("payload cursor does not end at the frame boundary")
    return E3Frame(
        header=header,
        meta=meta,
        sizes=sizes,
        channels=tuple(channels),
        raw_bytes=frame_bytes,
    )


class E3StreamParser:
    """Carry and resynchronize E3 frames across arbitrary byte chunks."""

    def __init__(self) -> None:
        self._buffer = bytearray()
        self._buffer_offset = 0
        self._closed = False
        self._diagnostics = []

    @property
    def diagnostics(self) -> Tuple[ResyncEvent, ...]:
        return tuple(self._diagnostics)

    @property
    def buffered_bytes(self) -> int:
        return len(self._buffer)

    def _discard(self, count: int) -> None:
        del self._buffer[:count]
        self._buffer_offset += count

    def _find_signature(self) -> int:
        for offset in range(max(0, len(self._buffer) - 7)):
            if self._buffer[offset + 3] == 0xF7 and self._buffer[offset + 7] == 0xE3:
                return offset
        return -1

    def feed(self, chunk: Union[bytes, bytearray, memoryview]) -> Tuple[E3Frame, ...]:
        if self._closed:
            raise RuntimeError("cannot feed a closed E3 stream parser")
        if not isinstance(chunk, (bytes, bytearray, memoryview)):
            raise TypeError("chunk must be bytes-like")
        self._buffer.extend(chunk)
        frames = []

        while len(self._buffer) >= 8:
            candidate = self._find_signature()
            if candidate < 0:
                discard = len(self._buffer) - 7
                self._diagnostics.append(
                    ResyncEvent(self._buffer_offset, discard, "no E3 signature")
                )
                self._discard(discard)
                break
            if candidate:
                self._diagnostics.append(
                    ResyncEvent(self._buffer_offset, candidate, "bytes before E3 signature")
                )
                self._discard(candidate)
            if len(self._buffer) < 12:
                break

            word0, word1, word2 = struct.unpack_from("<III", self._buffer)
            try:
                _, _, _, frame_size = _decode_declarations(word0, word1, word2)
            except FrameFormatError as exc:
                self._diagnostics.append(
                    ResyncEvent(self._buffer_offset, 1, f"invalid E3 candidate: {exc}")
                )
                self._discard(1)
                continue
            if len(self._buffer) < frame_size:
                break

            candidate_bytes = bytes(self._buffer[:frame_size])
            try:
                frame = parse_e3_frame(candidate_bytes)
            except FrameFormatError as exc:
                self._diagnostics.append(
                    ResyncEvent(self._buffer_offset, 1, f"invalid E3 frame: {exc}")
                )
                self._discard(1)
                continue
            frames.append(frame)
            self._discard(frame_size)
        return tuple(frames)

    def finish(self, allow_truncated: bool = False) -> Tuple[E3Frame, ...]:
        frames = self.feed(b"")
        truncated = (
            len(self._buffer) >= 8
            and self._buffer[3] == 0xF7
            and self._buffer[7] == 0xE3
        ) or (len(self._buffer) >= 4 and self._buffer[3] == 0xF7)
        if truncated and not allow_truncated:
            raise TruncatedFrameError(
                f"stream ended with {len(self._buffer)} bytes of an E3 frame"
            )
        if truncated:
            self._diagnostics.append(
                ResyncEvent(
                    self._buffer_offset,
                    len(self._buffer),
                    "truncated E3 frame at capture tail",
                )
            )
            self._discard(len(self._buffer))
        elif self._buffer:
            self._diagnostics.append(
                ResyncEvent(self._buffer_offset, len(self._buffer), "trailing non-frame bytes")
            )
            self._discard(len(self._buffer))
        self._closed = True
        return frames


def assemble_blocks(
    frames: Sequence[E3Frame],
    config: SessionConfig,
    *,
    cut_tolerant: bool = False,
    diagnostics: Optional[list] = None,
) -> Tuple[E3Block, ...]:
    """Validate frame order and combine group 0/1 into 1024-sample blocks."""
    if diagnostics is None:
        diagnostics = []
    if not frames:
        if cut_tolerant:
            diagnostics.append(
                CaptureDiagnostic("no_complete_frame", "capture contains no complete E3 frame")
            )
            return ()
        raise FrameSequenceError("capture contains no frames")
    groups = tuple(
        group
        for group in range(GROUP_COUNT)
        if (config.channel_enable >> (4 * group)) & 0xF
    )
    start_index = 0
    if cut_tolerant:
        while (
            start_index < len(frames)
            and frames[start_index].header.group != groups[0]
        ):
            header = frames[start_index].header
            if header.group not in groups:
                raise FrameSequenceError(
                    f"cut-prefix frame {start_index} carries disabled group {header.group}"
                )
            local_mask = (config.channel_enable >> (4 * header.group)) & 0xF
            if header.channel_mask != local_mask:
                raise FrameSequenceError(
                    f"cut-prefix frame {start_index} channel mask "
                    f"0x{header.channel_mask:x}, expected 0x{local_mask:x}"
                )
            if frames[start_index].meta.slot != (header.block_id & 0x3):
                raise FrameSequenceError(
                    f"cut-prefix frame {start_index} slot does not match block id"
                )
            start_index += 1

        if start_index >= len(groups):
            raise FrameSequenceError("cut prefix exceeds one incomplete enabled-group set")
        if start_index == len(frames):
            diagnostics.append(
                CaptureDiagnostic(
                    "leading_partial_group",
                    f"discarded {start_index} leading frame(s); no group {groups[0]} followed",
                    frame_index=0,
                )
            )
            return ()
        if start_index:
            prefix_groups = tuple(
                frame.header.group for frame in frames[:start_index]
            )
            if prefix_groups != groups[-start_index:]:
                raise FrameSequenceError(
                    f"invalid cut-prefix groups {prefix_groups}, expected {groups[-start_index:]}"
                )
            prefix_block = frames[start_index - 1].header.block_id
            first_block = frames[start_index].header.block_id
            if ((prefix_block + 1) & 0xFFFF) != first_block:
                raise FrameSequenceError(
                    "cut-prefix block is not contiguous with the first complete group set"
                )
            first_source = frames[start_index].header.source_synthetic
            if any(
                frame.header.source_synthetic != first_source
                for frame in frames[:start_index]
            ):
                raise FrameSequenceError("source_synthetic changes across the cut prefix")
            diagnostics.append(
                CaptureDiagnostic(
                    "leading_partial_group",
                    f"discarded {start_index} leading frame(s) before group {groups[0]}",
                    frame_index=0,
                )
            )

    expected_group = groups[0]
    expected_block = frames[start_index].header.block_id
    if frames[start_index].header.group != expected_group:
        raise FrameSequenceError(
            f"capture starts at group {frames[start_index].header.group}, "
            f"expected {expected_group}"
        )

    source_synthetic = frames[start_index].header.source_synthetic
    current = []
    blocks = []
    for index in range(start_index, len(frames)):
        frame = frames[index]
        header = frame.header
        if header.group not in groups:
            raise FrameSequenceError(f"frame {index} carries disabled group {header.group}")
        if header.group != expected_group or header.block_id != expected_block:
            raise FrameSequenceError(
                f"frame {index} is block 0x{header.block_id:04x}/group {header.group}, "
                f"expected block 0x{expected_block:04x}/group {expected_group}"
            )
        local_mask = (config.channel_enable >> (4 * header.group)) & 0xF
        if header.channel_mask != local_mask:
            raise FrameSequenceError(
                f"frame {index} channel mask 0x{header.channel_mask:x}, "
                f"expected 0x{local_mask:x}"
            )
        if frame.meta.slot != (header.block_id & 0x3):
            raise FrameSequenceError(
                f"frame {index} slot {frame.meta.slot} does not match block id"
            )
        if header.source_synthetic != source_synthetic:
            raise FrameSequenceError("source_synthetic changes within one session")
        current.append(frame)

        group_position = groups.index(expected_group)
        if group_position + 1 < len(groups):
            expected_group = groups[group_position + 1]
            continue

        trigger_flags = {item.header.trigger_block for item in current}
        if len(trigger_flags) != 1:
            raise TriggerFlagMismatch(
                f"block 0x{header.block_id:04x} group trigger_block flags disagree"
            )
        channel_bytes = [None] * CHANNEL_COUNT
        for group_frame in current:
            for payload in group_frame.channels:
                if payload.enabled:
                    if payload.global_channel >= CHANNEL_COUNT:
                        raise FrameSequenceError("frame contains a channel above channel 7")
                    channel_bytes[payload.global_channel] = payload.decoded
        enabled_channels = {
            channel for channel in range(CHANNEL_COUNT)
            if config.channel_enable & (1 << channel)
        }
        decoded_channels = {
            channel for channel, data in enumerate(channel_bytes) if data is not None
        }
        if decoded_channels != enabled_channels:
            raise FrameSequenceError(
                f"block 0x{header.block_id:04x} decoded channels "
                f"{sorted(decoded_channels)}, expected {sorted(enabled_channels)}"
            )
        blocks.append(
            E3Block(
                block_id=header.block_id,
                trigger_block=trigger_flags.pop(),
                source_synthetic=header.source_synthetic,
                channel_bytes=tuple(channel_bytes),
            )
        )
        current = []
        expected_group = groups[0]
        expected_block = (expected_block + 1) & 0xFFFF

    if current and cut_tolerant:
        diagnostics.append(
            CaptureDiagnostic(
                "trailing_partial_group",
                f"discarded {len(current)} trailing frame(s) from incomplete block "
                f"0x{current[0].header.block_id:04x}",
                frame_index=len(frames) - len(current),
            )
        )
    elif current:
        raise FrameSequenceError("capture ends with an incomplete group set")
    return tuple(blocks)


class E3CaptureDecoder:
    """Collect a byte stream under one immutable session configuration."""

    def __init__(
        self,
        config: Optional[SessionConfig] = None,
        *,
        cut_tolerant: bool = False,
    ) -> None:
        self._config = config
        self._cut_tolerant = bool(cut_tolerant)
        self._parser = E3StreamParser()
        self._frames = []
        self._finished = False

    @property
    def parser(self) -> E3StreamParser:
        return self._parser

    def configure(self, config: SessionConfig) -> None:
        if self._frames or self._parser.buffered_bytes:
            raise RuntimeError("session config must be frozen before feeding capture bytes")
        if self._config is not None and self._config != config:
            raise RuntimeError("session config is already frozen")
        self._config = config

    def feed(self, chunk: Union[bytes, bytearray, memoryview]) -> Tuple[E3Frame, ...]:
        if self._finished:
            raise RuntimeError("capture decoder is already finished")
        frames = self._parser.feed(chunk)
        self._frames.extend(frames)
        return frames

    def finish(self) -> CapturedSession:
        if self._finished:
            raise RuntimeError("capture decoder is already finished")
        self._frames.extend(
            self._parser.finish(allow_truncated=self._cut_tolerant)
        )
        self._finished = True
        if self._config is None:
            raise MissingSessionConfigError(
                "session needs trigger mode/mask/value, channel_enable, and sample_rate_hz"
            )
        diagnostics = [
            CaptureDiagnostic(
                "tail_truncated_frame"
                if item.reason == "truncated E3 frame at capture tail"
                else "stream_resync",
                item.reason,
                stream_offset=item.stream_offset,
            )
            for item in self._parser.diagnostics
        ]
        blocks = assemble_blocks(
            self._frames,
            self._config,
            cut_tolerant=self._cut_tolerant,
            diagnostics=diagnostics,
        )
        return CapturedSession(
            self._config,
            tuple(self._frames),
            blocks,
            tuple(diagnostics),
        )


def decode_capture(
    chunks: Iterable[Union[bytes, bytearray, memoryview]],
    config: SessionConfig,
    *,
    cut_tolerant: bool = False,
) -> CapturedSession:
    decoder = E3CaptureDecoder(config, cut_tolerant=cut_tolerant)
    for chunk in chunks:
        decoder.feed(chunk)
    return decoder.finish()
