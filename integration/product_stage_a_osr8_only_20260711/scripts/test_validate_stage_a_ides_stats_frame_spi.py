#!/usr/bin/env python3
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


class ProductFrameParserTest(unittest.TestCase):
    def test_active_hardware_defaults(self):
        args = validator.build_arg_parser().parse_args([])
        self.assertEqual(args.clock, 15_000_000)
        self.assertEqual(args.expected_build_id, 0x3C)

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
        frame0 = {"header": {"group": 0, "block_id": 0}, "meta": {"slot": 0}}
        frame1 = {"header": {"group": 2, "block_id": 0}, "meta": {"slot": 0}}
        frame2 = {"header": {"group": 0, "block_id": 1}, "meta": {"slot": 1}}
        validator.validate_capture_sequence([frame0, frame1, frame2], 0x0F0F)
        with self.assertRaisesRegex(validator.FrameValidationError, "expected 2"):
            validator.validate_capture_sequence([frame0, frame0], 0x0F0F)


if __name__ == "__main__":
    unittest.main()
