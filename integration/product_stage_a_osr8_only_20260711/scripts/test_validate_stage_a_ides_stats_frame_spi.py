#!/usr/bin/env python3
import copy
from pathlib import Path
import tempfile
import unittest

import validate_stage_a_ides_stats_frame_spi as validator


def word0(group, mask, block_id, synthetic=True):
    return (
        (0xF7 << 24)
        | (int(synthetic) << 22)
        | ((group & 0x3) << 20)
        | ((mask & 0xF) << 16)
        | (block_id & 0xFFFF)
    )


def word1(rle_mask, slot, frame_words, payload_bytes):
    return (
        (0xE3 << 24)
        | ((rle_mask & 0xF) << 20)
        | ((slot & 0x3) << 18)
        | ((frame_words & 0xFF) << 10)
        | (payload_bytes & 0x3FF)
    )


def size_word(sizes):
    return sum((size & 0xFF) << (8 * channel) for channel, size in enumerate(sizes))


def bytes_to_words(data):
    padded = data + bytes((-len(data)) % 4)
    return [
        int.from_bytes(padded[index:index + 4], "little")
        for index in range(0, len(padded), 4)
    ]


def rle_bytes(data):
    encoded = bytearray()
    run_value = data[0]
    run_length = 1
    for value in data[1:]:
        if value == run_value:
            run_length += 1
        else:
            encoded.extend((run_length - 1, run_value))
            run_value = value
            run_length = 1
    encoded.extend((run_length - 1, run_value))
    return bytes(encoded)


def parsed_synthetic_frame(group, block_id, global_mask=0x00FF):
    local_mask = (global_mask >> (4 * group)) & 0xF
    sizes = [0, 0, 0, 0]
    rle_mask = 0
    payload_words = []
    payload_bytes = 0
    for local_channel in range(4):
        if not (local_mask & (1 << local_channel)):
            continue
        global_channel = group * 4 + local_channel
        raw = validator.expected_counter16_channel(block_id, global_channel)
        encoded = rle_bytes(raw)
        if len(encoded) <= 126:
            stored = encoded
            rle_mask |= 1 << local_channel
        else:
            stored = raw
        sizes[local_channel] = len(stored)
        payload_bytes += len(stored)
        payload_words.extend(bytes_to_words(stored))

    words = [
        word0(group, local_mask, block_id),
        word1(
            rle_mask,
            block_id & 0x3,
            3 + len(payload_words),
            payload_bytes,
        ),
        size_word(sizes),
        *payload_words,
    ]
    return validator.parse_frame_words(
        words,
        counter_check="on",
        expected_source=True,
        expected_channel_mask=global_mask,
    )


class ProductFrameParserTest(unittest.TestCase):
    def test_active_hardware_defaults(self):
        args = validator.build_arg_parser().parse_args([])
        self.assertEqual(args.clock, 15_000_000)
        self.assertEqual(args.expected_build_id, 0x40)
        self.assertEqual(args.channel_mask, 0x00FF)
        self.assertEqual(args.frame_read, "auto")
        self.assertEqual(args.frame_burst_bytes, 64)
        self.assertEqual(args.trigger_mode, "off")
        self.assertEqual(args.trigger_mask, 0x0001)
        self.assertEqual(args.trigger_value, 0x0000)
        self.assertEqual(args.trigger_pre_blocks, 0)
        self.assertEqual(args.trigger_post_blocks, 0)
        self.assertEqual(
            validator.build_arg_parser().parse_args(
                ["--action", "status"]
            ).action,
            "status",
        )

    def test_trigger_control_encoding_and_ranges(self):
        self.assertEqual(validator.encode_trigger_ctrl("off", 2, 3), 0x00)
        self.assertEqual(validator.encode_trigger_ctrl("level", 2, 1), 0x31)
        self.assertEqual(validator.encode_trigger_ctrl("rise", 0, 0), 0x03)
        self.assertEqual(validator.encode_trigger_ctrl("fall", 0, 3), 0x65)
        self.assertEqual(validator.decode_trigger_ctrl(0x00)["mode"], "off")
        self.assertFalse(validator.decode_trigger_ctrl(0x00)["enabled"])
        self.assertEqual(validator.decode_trigger_ctrl(0x03)["mode"], "rise")
        with self.assertRaisesRegex(ValueError, "mask must be nonzero"):
            validator.validate_trigger_config("level", 0, 0, 0, 0, 0x00FF)
        with self.assertRaisesRegex(ValueError, "unavailable channels"):
            validator.validate_trigger_config(
                "rise", 0x0100, 0, 0, 0, 0x00FF
            )
        with self.assertRaisesRegex(ValueError, "pre-block"):
            validator.encode_trigger_ctrl("level", 3, 0)
        with self.assertRaisesRegex(ValueError, "post-block"):
            validator.encode_trigger_ctrl("level", 0, 4)

    def test_trigger_default_frame_count_covers_retained_window(self):
        self.assertEqual(
            validator.default_frame_count("capture", 0x00FF, "off", 2, 3),
            2,
        )
        self.assertEqual(
            validator.default_frame_count("capture", 0x00FF, "level", 2, 1),
            8,
        )
        self.assertEqual(
            validator.default_frame_count("capture", 0x0001, "rise", 1, 3),
            5,
        )

    def test_trigger_configuration_write_order_and_readback(self):
        registers = {}
        writes = []
        original_write = validator.write8
        original_read = validator.read8

        def fake_write(dev, addr, value):
            registers[addr] = value & 0xFF
            writes.append((addr, value & 0xFF))

        def fake_read(dev, addr):
            return registers.get(addr, 0)

        validator.write8 = fake_write
        validator.read8 = fake_read
        try:
            result = validator.configure_trigger(
                object(), "rise", 0x00A5, 0x005A, 2, 3, 0x00FF
            )
        finally:
            validator.write8 = original_write
            validator.read8 = original_read

        self.assertEqual(result["raw"], "0x73")
        self.assertEqual(result["mode"], "rise")
        self.assertEqual(result["mask"], "0x00a5")
        self.assertEqual(result["value"], "0x005a")
        self.assertEqual(writes[0], (validator.REG_TRIGGER_CTRL, 0x00))
        self.assertEqual(writes[-1], (validator.REG_TRIGGER_CTRL, 0x73))

    def test_trigger_status_decodes_block_and_ten_bit_offset(self):
        registers = {
            validator.REG_TRIGGER_STATUS: 0x06,
            validator.REG_TRIGGER_BLOCK0: 0x34,
            validator.REG_TRIGGER_BLOCK1: 0x12,
            validator.REG_TRIGGER_OFFSET0: 0xAB,
            validator.REG_TRIGGER_OFFSET1: 0x02,
        }
        original_read = validator.read8
        validator.read8 = lambda dev, addr: registers.get(addr, 0)
        try:
            result = validator.trigger_status_snapshot(object())
        finally:
            validator.read8 = original_read
        self.assertFalse(result["armed"])
        self.assertTrue(result["fired"])
        self.assertTrue(result["complete"])
        self.assertEqual(result["block_id"], 0x1234)
        self.assertEqual(result["sample_offset"], 0x2AB)
        self.assertTrue(result["coherent"])

    def test_trigger_window_is_anchored_to_late_trigger_block(self):
        frames = [
            parsed_synthetic_frame(group, block_id)
            for block_id in range(3, 7)
            for group in range(2)
        ]
        status = {
            "fired": True,
            "complete": True,
            "block_id": 5,
            "sample_offset": 513,
        }
        summary = validator.validate_trigger_capture_sequence(
            frames, 0x00FF, status, 2, 1
        )
        self.assertEqual(summary["first_block_id"], 3)
        self.assertEqual(summary["trigger_block_id"], 5)
        self.assertEqual(summary["last_block_id"], 6)
        self.assertEqual(summary["complete_blocks"], 4)

        with self.assertRaisesRegex(
            validator.FrameValidationError, "starts at block"):
            validator.validate_trigger_capture_sequence(
                frames[2:], 0x00FF, status, 2, 0
            )

    def test_trigger_capability_starts_at_build_3e(self):
        self.assertFalse(validator.trigger_capable(0xA8, 0x3D))
        self.assertTrue(validator.trigger_capable(0xA8, 0x3E))
        self.assertFalse(validator.trigger_capable(0xA7, 0x3E))

    def test_synthetic_single_rle_channel(self):
        # Counter bit 0 is 0xaa in every channel-major byte for an aligned block.
        words = [
            word0(0, 0x1, 0),
            word1(0x1, 0, 4, 2),
            size_word([2, 0, 0, 0]),
            0x0000AA7F,
        ]
        frame = validator.parse_frame_words(
            words,
            counter_check="on",
            expected_source=True,
            expected_channel_mask=0x0001,
        )
        self.assertTrue(frame["counter_checked"])
        self.assertEqual(frame["channels"][0]["mode"], "rle")
        self.assertEqual(frame["channels"][0]["decoded"], bytes((0xAA,)) * 128)

    def test_synthetic_single_raw_channel(self):
        raw = validator.expected_counter16_channel(0, 3)
        payload = bytes_to_words(raw)
        words = [
            word0(0, 0x8, 0),
            word1(0x0, 0, 3 + len(payload), 128),
            size_word([0, 0, 0, 128]),
            *payload,
        ]
        frame = validator.parse_frame_words(words, counter_check="auto")
        self.assertEqual(frame["channels"][3]["mode"], "raw")
        self.assertEqual(frame["channels"][3]["decoded"], raw)

    def test_group_channel_mapping_and_counter_wrap(self):
        block_id = 65
        raw = validator.expected_counter16_channel(block_id, 8)
        encoded = rle_bytes(raw)
        payload = bytes_to_words(encoded)
        words = [
            word0(2, 0x1, block_id),
            word1(0x1, 1, 3 + len(payload), len(encoded)),
            size_word([len(encoded), 0, 0, 0]),
            *payload,
        ]
        frame = validator.parse_frame_words(
            words, counter_check="on", expected_channel_mask=0x0100
        )
        self.assertEqual(frame["channels"][0]["global_channel"], 8)

    def test_truncated_frame_is_rejected(self):
        words = [
            word0(0, 0x1, 0),
            word1(0x1, 0, 4, 2),
            size_word([2, 0, 0, 0]),
        ]
        with self.assertRaisesRegex(validator.FrameValidationError, "truncated frame"):
            validator.parse_frame_words(words)

    def test_trailing_word_is_rejected(self):
        words = [
            word0(0, 0x1, 0),
            word1(0x1, 0, 4, 2),
            size_word([2, 0, 0, 0]),
            0x0000AA7F,
            0xDEADBEEF,
        ]
        with self.assertRaisesRegex(validator.FrameValidationError, "trailing words"):
            validator.parse_frame_words(words)

    def test_payload_byte_count_is_rejected(self):
        words = [
            word0(0, 0x1, 0),
            word1(0x1, 0, 4, 4),
            size_word([2, 0, 0, 0]),
            0x0000AA7F,
        ]
        with self.assertRaisesRegex(validator.FrameValidationError, "payload byte count"):
            validator.parse_frame_words(words)

    def test_nonzero_odd_token_padding_is_rejected(self):
        words = [
            word0(0, 0x1, 0, synthetic=False),
            word1(0x1, 0, 4, 2),
            size_word([2, 0, 0, 0]),
            0x1234AA7F,
        ]
        with self.assertRaisesRegex(validator.FrameValidationError, "nonzero word padding"):
            validator.parse_frame_words(words, counter_check="off")

    def test_bad_rle_expansion_is_rejected(self):
        words = [
            word0(0, 0x1, 0, synthetic=False),
            word1(0x1, 0, 4, 2),
            size_word([2, 0, 0, 0]),
            0x0000AA3F,
        ]
        with self.assertRaisesRegex(validator.FrameValidationError, "expands to 64 bytes"):
            validator.parse_frame_words(words, counter_check="off")

    def test_synthetic_mismatch_is_rejected(self):
        words = [
            word0(0, 0x1, 0),
            word1(0x1, 0, 4, 2),
            size_word([2, 0, 0, 0]),
            0x0000557F,
        ]
        with self.assertRaisesRegex(validator.FrameValidationError, "counter mismatch"):
            validator.parse_frame_words(words, counter_check="auto")

    def test_raw_when_rle_is_required_is_rejected(self):
        payload = bytes_to_words(bytes((0x5A,)) * 128)
        words = [
            word0(0, 0x1, 0, synthetic=False),
            word1(0x0, 0, 35, 128),
            size_word([128, 0, 0, 0]),
            *payload,
        ]
        with self.assertRaisesRegex(validator.FrameValidationError, "policy requires RLE"):
            validator.parse_frame_words(words, counter_check="off")

    def test_sixty_three_runs_use_126_byte_rle(self):
        raw = b"".join(bytes((run & 1,)) * (4 if run == 62 else 2)
                       for run in range(63))
        encoded = rle_bytes(raw)
        payload = bytes_to_words(encoded)
        words = [
            word0(0, 0x1, 0, synthetic=False),
            word1(0x1, 0, 3 + len(payload), 126),
            size_word([126, 0, 0, 0]),
            *payload,
        ]
        frame = validator.parse_frame_words(words, counter_check="off")
        self.assertEqual(frame["channels"][0]["run_count"], 63)
        self.assertEqual(frame["channels"][0]["size_bytes"], 126)

    def test_capture_sequence_checks_group_and_block(self):
        frame0 = parsed_synthetic_frame(0, 0, 0x0F0F)
        frame1 = parsed_synthetic_frame(2, 0, 0x0F0F)
        frame2 = parsed_synthetic_frame(0, 1, 0x0F0F)
        summary = validator.validate_capture_sequence(
            [frame0, frame1, frame2], 0x0F0F
        )
        self.assertEqual(summary["observed_frame_gaps"], 0)
        with self.assertRaisesRegex(validator.FrameValidationError, "expected 2"):
            validator.validate_capture_sequence([frame0, frame0], 0x0F0F)

    def test_sequence_rejects_drop_slot_and_channel_mask(self):
        frames = [
            parsed_synthetic_frame(group, block_id)
            for block_id in range(2)
            for group in range(2)
        ]
        with self.assertRaisesRegex(
                validator.FrameValidationError, "dropped or out-of-order"):
            validator.validate_capture_sequence(
                [frames[0], frames[2], frames[3]], 0x00FF
            )

        bad_slot = copy.deepcopy(frames)
        bad_slot[2]["meta"]["slot"] = 3
        with self.assertRaisesRegex(validator.FrameValidationError, "slot 3"):
            validator.validate_capture_sequence(bad_slot, 0x00FF)

        bad_mask = copy.deepcopy(frames)
        bad_mask[1]["header"]["channel_mask"] = 0x7
        with self.assertRaisesRegex(validator.FrameValidationError, "channel mask"):
            validator.validate_capture_sequence(bad_mask, 0x00FF)

    def test_sequence_accepts_block_id_and_slot_wrap(self):
        frames = [
            parsed_synthetic_frame(0, 0xFFFF),
            parsed_synthetic_frame(1, 0xFFFF),
            parsed_synthetic_frame(0, 0x0000),
            parsed_synthetic_frame(1, 0x0000),
        ]
        summary = validator.validate_frame_sequence(frames, 0x00FF)
        self.assertEqual(summary["complete_blocks"], 2)
        self.assertEqual(summary["first_block_id"], 0xFFFF)
        self.assertEqual(summary["last_block_id"], 0)

    def test_standalone_read_may_start_mid_block(self):
        frames = [
            parsed_synthetic_frame(1, 5),
            parsed_synthetic_frame(0, 6),
            parsed_synthetic_frame(1, 6),
        ]
        summary = validator.validate_frame_sequence(frames, 0x00FF)
        self.assertEqual(summary["complete_blocks"], 1)

    def test_counter16_reconstruction_covers_channel_and_byte_order(self):
        frames = [
            parsed_synthetic_frame(group, block_id)
            for block_id in range(2)
            for group in range(2)
        ]
        summary = validator.validate_capture_sequence(frames, 0x00FF)
        self.assertEqual(summary["complete_blocks"], 2)
        blocks = validator.frames_to_sample_blocks(frames, 0x00FF)
        self.assertEqual(len(blocks), 2)
        for block in blocks:
            for sample_index in (0, 1, 2, 7, 8, 255, 511, 1023):
                reconstructed = sum(
                    validator.sample_from_channel_bytes(
                        block["channels"][channel], sample_index
                    ) << channel
                    for channel in range(8)
                )
                expected = (block["block_id"] * 1024 + sample_index) & 0xFF
                self.assertEqual(reconstructed, expected)

    def test_vcd_export_is_lsb_first_and_uses_requested_rate(self):
        frames = [
            parsed_synthetic_frame(group, 0)
            for group in range(2)
        ]
        with tempfile.TemporaryDirectory() as temp_dir:
            output = Path(temp_dir) / "counter16.vcd"
            summary = validator.write_vcd(
                frames, 0x00FF, output, 800_000_000
            )
            rendered = output.read_text(encoding="ascii")
        self.assertEqual(summary["sample_count"], 1024)
        self.assertEqual(summary["duration_ps"], 1_280_000)
        self.assertIn("$timescale 1ps $end", rendered)
        self.assertIn("$var wire 1 v0 ch0 $end", rendered)
        self.assertIn("#0\n$dumpvars\n0v0", rendered)
        self.assertIn("#1250\n1v0", rendered)

    def test_vcd_rejects_incomplete_group_set(self):
        frame = parsed_synthetic_frame(0, 0)
        with tempfile.TemporaryDirectory() as temp_dir:
            with self.assertRaisesRegex(
                    validator.FrameValidationError, "final block is incomplete"):
                validator.write_vcd(
                    [frame], 0x00FF, Path(temp_dir) / "bad.vcd", 1_000_000
                )

    def test_capacity_stop_is_reported_but_not_a_drop(self):
        snapshot = {"frame_status": "0x32"}
        status = validator.validate_status_no_loss(snapshot, "capture")
        self.assertTrue(status["fifo_full"])
        self.assertTrue(status["capacity_stop"])
        with self.assertRaisesRegex(validator.FrameValidationError, "FIFO overflow"):
            validator.validate_status_no_loss({"frame_status": "0x04"}, "capture")

    def test_frame_read_transport_is_selected_by_build_id(self):
        self.assertEqual(
            validator.select_frame_read_transport("auto", 0xA8, 0x3C),
            "legacy",
        )
        self.assertEqual(
            validator.select_frame_read_transport("auto", 0xA8, 0x3D),
            "legacy",
        )
        self.assertEqual(
            validator.select_frame_read_transport("auto", 0xA8, 0x3E),
            "legacy",
        )
        self.assertEqual(
            validator.select_frame_read_transport("auto", 0xA8, 0x3F),
            "burst",
        )
        self.assertEqual(
            validator.select_frame_read_transport("burst", 0xA8, 0x3D),
            "burst",
        )
        with self.assertRaisesRegex(RuntimeError, "requires VERSION"):
            validator.select_frame_read_transport("burst", 0xA8, 0x3C)

    def test_burst_header_carries_exact_payload_length(self):
        calls = []
        original = validator.ctrl_xfer

        def fake_xfer(dev, tx, rx_len, flags):
            calls.append((tx, rx_len, flags))
            return {"data": bytes(range(rx_len))}

        validator.ctrl_xfer = fake_xfer
        try:
            words = validator.burst_read_words(object(), 8)
        finally:
            validator.ctrl_xfer = original
        self.assertEqual(len(words), 8)
        self.assertEqual(words[0], 0x03020100)
        self.assertEqual(calls[0][0], validator.spi_header(0x0B, 32))
        self.assertEqual(calls[0][1], 32)

    def test_burst_reader_splits_large_frame_without_overread(self):
        expected_frame = parsed_synthetic_frame(0, 0, 0x000F)
        source_words = list(expected_frame["words"])
        requests = []
        original_wait = validator.wait_for_fifo_words
        original_burst = validator.burst_read_words

        def fake_wait(dev, minimum, timeout_ms, context):
            return 0, len(source_words)

        def fake_burst(dev, word_count):
            requests.append(word_count)
            result = source_words[:word_count]
            del source_words[:word_count]
            return result

        validator.wait_for_fifo_words = fake_wait
        validator.burst_read_words = fake_burst
        try:
            decoded = validator.read_one_frame_burst(
                object(), 100, 0, "on", True, 0x000F, 32
            )
        finally:
            validator.wait_for_fifo_words = original_wait
            validator.burst_read_words = original_burst
        self.assertEqual(requests[0], 2)
        self.assertTrue(all(request <= 8 for request in requests[1:]))
        self.assertEqual(source_words, [])
        self.assertEqual(decoded["words"], expected_frame["words"])


if __name__ == "__main__":
    unittest.main()
