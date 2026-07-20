#!/usr/bin/env python3
from dataclasses import FrozenInstanceError
import struct
import unittest

import e3_stream_capture as e3
import e3_session_manifest as session_manifest


def _pack_samples(samples):
    assert len(samples) == e3.SAMPLES_PER_BLOCK
    result = bytearray(e3.CHANNEL_BYTES_PER_BLOCK)
    for sample_index, value in enumerate(samples):
        result[sample_index >> 3] |= (value & 1) << (sample_index & 7)
    return bytes(result)


def _rle_encode(data):
    encoded = bytearray()
    value = data[0]
    length = 1
    for next_value in data[1:]:
        if next_value == value:
            length += 1
        else:
            encoded.extend((length - 1, value))
            value = next_value
            length = 1
    encoded.extend((length - 1, value))
    return bytes(encoded)


def _channel_set(channel0):
    raw = bytes(0x55 if index & 1 else 0xAA for index in range(128))
    return (
        channel0,
        raw,
        bytes((0x00,)) * 128,
        raw,
        bytes((0xF0,)) * 128,
        raw,
        bytes((0xCC,)) * 128,
        raw,
    )


def _frame(group, block_id, channels, trigger_block=False, trigger_override=None):
    local_mask = 0xF
    sizes = []
    rle_mask = 0
    payload = bytearray()
    for local_channel in range(4):
        data = channels[group * 4 + local_channel]
        encoded = _rle_encode(data)
        if len(encoded) <= 126:
            stored = encoded
            rle_mask |= 1 << local_channel
        else:
            stored = data
        sizes.append(len(stored))
        payload.extend(stored)
        payload.extend(bytes((-len(stored)) % 4))

    frame_words = 3 + len(payload) // 4
    payload_bytes = sum(sizes)
    flag = trigger_block if trigger_override is None else trigger_override
    word0 = (
        (0xF7 << 24)
        | (int(flag) << 23)
        | (1 << 22)
        | ((group & 3) << 20)
        | (local_mask << 16)
        | (block_id & 0xFFFF)
    )
    word1 = (
        (0xE3 << 24)
        | (rle_mask << 20)
        | ((block_id & 3) << 18)
        | (frame_words << 10)
        | payload_bytes
    )
    word2 = sum(size << (8 * channel) for channel, size in enumerate(sizes))
    return struct.pack("<III", word0, word1, word2) + bytes(payload)


def _block_frames(block_id, channel0, trigger_block=False, group1_trigger=None):
    channels = _channel_set(_pack_samples(channel0))
    return (
        _frame(0, block_id, channels, trigger_block),
        _frame(
            1,
            block_id,
            channels,
            trigger_block,
            trigger_override=group1_trigger,
        ),
    )


def _block(block_id, channel0, trigger_block=False, group1_trigger=None):
    return b"".join(
        _block_frames(block_id, channel0, trigger_block, group1_trigger)
    )


def _capture(mode, sample_offset, previous_id=0x1233):
    if mode == "level":
        previous = [0] * 1024
        current = [0] * 1024
        current[sample_offset] = 1
    elif mode == "rise":
        previous = [0] * 1024
        current = [0] * sample_offset + [1] * (1024 - sample_offset)
    elif mode == "fall":
        previous = [1] * 1024
        current = [1] * sample_offset + [0] * (1024 - sample_offset)
    else:
        raise AssertionError(mode)
    trigger_id = (previous_id + 1) & 0xFFFF
    stream = _block(previous_id, previous) + _block(trigger_id, current, True)
    config = e3.SessionConfig(mode, 0x01, 0x01, 0xFF, 800_000_000)
    return stream, config, trigger_id


def _irregular_chunks(data):
    sizes = (1, 7, 2, 19, 3, 4, 31, 5, 127, 11)
    cursor = 0
    index = 0
    while cursor < len(data):
        size = sizes[index % len(sizes)]
        yield data[cursor : cursor + size]
        cursor += size
        index += 1


class E3StreamCaptureTest(unittest.TestCase):
    def test_c4_single_group_capture_uses_low_four_channels(self):
        previous = [0] * 1024
        current = [0] * 8 + [1] * (1024 - 8)
        previous_channels = _channel_set(_pack_samples(previous))
        current_channels = _channel_set(_pack_samples(current))
        stream = b"".join(
            (
                _frame(0, 10, previous_channels),
                _frame(0, 11, current_channels, trigger_block=True),
            )
        )
        config = e3.SessionConfig("rise", 1, 1, 0x0F, 800_000_000)

        session = e3.decode_capture(_irregular_chunks(stream), config)

        self.assertEqual([block.block_id for block in session.blocks], [10, 11])
        self.assertEqual({frame.header.group for frame in session.frames}, {0})
        self.assertEqual(
            {
                channel
                for channel, data in enumerate(session.blocks[0].channel_bytes)
                if data is not None
            },
            {0, 1, 2, 3},
        )
        self.assertEqual(session.locate_trigger().block_id, 11)
        self.assertEqual(session.locate_trigger().sample_offset, 8)

    def test_level_rise_fall_exact_offsets(self):
        for mode in ("level", "rise", "fall"):
            for sample_offset in (0, 7, 8, 1023):
                with self.subTest(mode=mode, sample_offset=sample_offset):
                    stream, config, trigger_id = _capture(mode, sample_offset)
                    session = e3.decode_capture(_irregular_chunks(stream), config)
                    location = session.locate_trigger()
                    self.assertEqual(location.mode.value, mode)
                    self.assertEqual(location.block_id, trigger_id)
                    self.assertEqual(location.sample_offset, sample_offset)
                    self.assertEqual(
                        location.session_sample_index,
                        e3.SAMPLES_PER_BLOCK + sample_offset,
                    )

    def test_single_byte_chunks_preserve_mixed_raw_and_rle(self):
        stream, config, _ = _capture("rise", 8)
        session = e3.decode_capture((bytes((value,)) for value in stream), config)
        modes = {
            payload.mode
            for frame in session.frames
            for payload in frame.channels
            if payload.enabled
        }
        self.assertEqual(modes, {"raw", "rle"})
        self.assertEqual(len(session.blocks), 2)

    def test_every_two_chunk_split_of_one_frame(self):
        channels = _channel_set(_pack_samples([0] * 1024))
        frame_bytes = _frame(0, 9, channels)
        for split in range(len(frame_bytes) + 1):
            with self.subTest(split=split):
                parser = e3.E3StreamParser()
                frames = list(parser.feed(frame_bytes[:split]))
                frames.extend(parser.feed(frame_bytes[split:]))
                frames.extend(parser.finish())
                self.assertEqual(len(frames), 1)
                self.assertEqual(frames[0].header.block_id, 9)

    def test_resync_skips_noise_and_invalid_candidate(self):
        stream, config, trigger_id = _capture("rise", 7)
        invalid_candidate = struct.pack(
            "<III", 0xF7000000, 0xE3000000, 0x00000000
        )
        decoder = e3.E3CaptureDecoder(config)
        noisy = b"\x10\x20\x30" + invalid_candidate + b"\x99\x88" + stream
        for chunk in _irregular_chunks(noisy):
            decoder.feed(chunk)
        session = decoder.finish()
        self.assertEqual(session.locate_trigger().block_id, trigger_id)
        self.assertTrue(decoder.parser.diagnostics)
        self.assertTrue(
            any("invalid E3 candidate" in item.reason for item in decoder.parser.diagnostics)
        )

    def test_block_id_wrap_and_offset_zero_use_previous_block(self):
        for mode in ("rise", "fall"):
            with self.subTest(mode=mode):
                stream, config, trigger_id = _capture(mode, 0, previous_id=0xFFFF)
                session = e3.decode_capture(_irregular_chunks(stream), config)
                location = session.locate_trigger()
                self.assertEqual([block.block_id for block in session.blocks], [0xFFFF, 0])
                self.assertEqual(trigger_id, 0)
                self.assertEqual(location.sample_offset, 0)

    def test_group_trigger_flag_mismatch_is_rejected(self):
        previous = [0] * 1024
        current = [0] * 8 + [1] * (1024 - 8)
        stream = _block(4, previous) + _block(5, current, True, group1_trigger=False)
        config = e3.SessionConfig("rise", 1, 1, 0xFF, 100_000_000)
        decoder = e3.E3CaptureDecoder(config)
        decoder.feed(stream)
        with self.assertRaises(e3.TriggerFlagMismatch):
            decoder.finish()

    def test_missing_session_config_is_rejected(self):
        stream, _, _ = _capture("level", 7)
        decoder = e3.E3CaptureDecoder()
        decoder.feed(stream)
        with self.assertRaises(e3.MissingSessionConfigError):
            decoder.finish()

    def test_marked_block_without_event_is_rejected(self):
        zero = [0] * 1024
        stream = _block(8, zero) + _block(9, zero, True)
        config = e3.SessionConfig("level", 1, 1, 0xFF, 100_000_000)
        session = e3.decode_capture((stream,), config)
        with self.assertRaises(e3.TriggerEventNotFound):
            session.locate_trigger()

    def test_session_config_is_frozen(self):
        config = e3.SessionConfig("rise", 1, 1, 0xFF, 100_000_000)
        with self.assertRaises(FrozenInstanceError):
            config.sample_rate_hz = 200_000_000
        decoder = e3.E3CaptureDecoder(config)
        with self.assertRaises(RuntimeError):
            decoder.configure(e3.SessionConfig("fall", 1, 1, 0xFF, 100_000_000))

    def test_finish_detects_truncated_frame(self):
        stream, _, _ = _capture("rise", 8)
        parser = e3.E3StreamParser()
        parser.feed(stream[:37])
        with self.assertRaises(e3.TruncatedFrameError):
            parser.finish()

    def test_cut_tolerant_boundaries_keep_middle_trigger_block(self):
        low = [0] * 1024
        rise_at_8 = [0] * 8 + [1] * (1024 - 8)
        high = [1] * 1024
        prefix_group1 = _block_frames(9, low)[1]
        tail_group0 = _block_frames(13, high)[0]
        stream = b"".join(
            (
                prefix_group1,
                _block(10, low),
                _block(11, rise_at_8, True),
                _block(12, high),
                tail_group0[: len(tail_group0) // 2],
            )
        )
        config = e3.SessionConfig("rise", 1, 1, 0xFF, 800_000_000)
        session = e3.decode_capture(
            _irregular_chunks(stream), config, cut_tolerant=True
        )
        self.assertEqual([block.block_id for block in session.blocks], [10, 11, 12])
        self.assertEqual(session.locate_trigger().block_id, 11)
        self.assertEqual(session.locate_trigger().sample_offset, 8)
        codes = {item.code for item in session.diagnostics}
        self.assertIn("leading_partial_group", codes)
        self.assertIn("tail_truncated_frame", codes)

    def test_cut_tolerant_tail_complete_group0_is_diagnostic(self):
        low = [0] * 1024
        group0_only = _block_frames(22, low)[0]
        stream = _block(20, low) + _block(21, low) + group0_only
        config = e3.SessionConfig("level", 1, 1, 0xFF, 100_000_000)
        session = e3.decode_capture((stream,), config, cut_tolerant=True)
        self.assertEqual([block.block_id for block in session.blocks], [20, 21])
        self.assertIn(
            "trailing_partial_group",
            {item.code for item in session.diagnostics},
        )

    def test_cut_tolerant_middle_group_break_is_rejected(self):
        low = [0] * 1024
        stream = b"".join(
            (
                _block_frames(9, low)[1],
                _block(10, low),
                _block_frames(11, low)[0],
                _block_frames(12, low)[0],
            )
        )
        config = e3.SessionConfig("level", 1, 1, 0xFF, 100_000_000)
        with self.assertRaises(e3.FrameSequenceError):
            e3.decode_capture((stream,), config, cut_tolerant=True)

    def test_strict_mode_rejects_cut_group_boundaries(self):
        low = [0] * 1024
        config = e3.SessionConfig("level", 1, 1, 0xFF, 100_000_000)
        starts_at_group1 = _block_frames(9, low)[1] + _block(10, low)
        with self.assertRaises(e3.FrameSequenceError):
            e3.decode_capture((starts_at_group1,), config)

        ends_at_group0 = _block(10, low) + _block_frames(11, low)[0]
        with self.assertRaises(e3.FrameSequenceError):
            e3.decode_capture((ends_at_group0,), config)


class E3SessionManifestTest(unittest.TestCase):
    def _golden_manifest(self):
        return session_manifest.E3SessionManifest(
            session_id=0x0123456789ABCDEF,
            trigger_mode="rise",
            trigger_mask=0x00A5,
            trigger_value=0x0021,
            channel_enable=0x00FF,
            sample_rate_hz=800_000_000,
            manifest_flags=(
                session_manifest.MANIFEST_FLAG_TRIGGER_SEEN
                | session_manifest.MANIFEST_FLAG_STOP_TARGET_REACHED
            ),
            ring_capacity_frames=64,
            pre_trigger_frames=12,
            prefill_frames=4,
            post_trigger_frames=7,
            stop_guard_frames=3,
            retained_first_generation=0x100000002,
            retained_frame_count=20,
            irq_completed_generation=0x10000000E,
            stop_generation_exclusive=0x100000015,
            lane_rate_bps=1_000_000_000,
            csi_error_count=1,
            vdma_error_count=2,
            dropped_frame_count=3,
            usb_error_count=4,
            capture_state_flags=0x55AA00F0,
            csi_completed_frame_count=0x200000003,
            first_prlb_sequence=0x300000004,
        )

    def test_manifest_pack_unpack_and_crc_golden(self):
        manifest = self._golden_manifest()
        packed = manifest.pack()
        self.assertEqual(len(packed), 128)
        self.assertEqual(packed[:4], b"E3SM")
        self.assertEqual(struct.unpack_from("<I", packed, 36)[0], 64)
        self.assertEqual(struct.unpack_from("<Q", packed, 64)[0], 0x100000002)
        self.assertEqual(struct.unpack_from("<I", packed, 88)[0], 1_000_000_000)
        self.assertEqual(struct.unpack_from("<I", packed, 124)[0], 0xFE7829D1)
        self.assertEqual(session_manifest.E3SessionManifest.unpack(packed), manifest)

    def test_manifest_crc_detects_corruption(self):
        packed = bytearray(self._golden_manifest().pack())
        packed[84] ^= 0x01
        with self.assertRaises(session_manifest.ManifestError):
            session_manifest.E3SessionManifest.unpack(packed)


if __name__ == "__main__":
    unittest.main()
