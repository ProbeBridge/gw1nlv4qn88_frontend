from __future__ import annotations

import importlib.util
from pathlib import Path
import unittest


SCRIPT_PATH = Path(__file__).with_name("program_gowin_gw1n_ram_openocd.py")
SPEC = importlib.util.spec_from_file_location("gowin_openocd_wrapper", SCRIPT_PATH)
assert SPEC is not None and SPEC.loader is not None
WRAPPER = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(WRAPPER)


def successful_output(device_id: int, final_status: int) -> str:
    return "\n".join(
        [
            f"Info : JTAG tap: gw1n.tap tap/device found: 0x{device_id:08x}",
            "Info : loaded file image.fs to pld device gw1n.pld in 0.8s",
            f"Info : gowin: final SRAM status 0x{final_status:08x} [done=1]",
        ]
    )


class ValidateOutputTests(unittest.TestCase):
    def test_accepts_lv4_pair(self) -> None:
        detected = WRAPPER.validate_output(
            0, successful_output(0x1100381B, 0x0001F020), "gw1n.pld"
        )
        self.assertEqual(detected, 0x1100381B)

    def test_accepts_lv9_pair(self) -> None:
        detected = WRAPPER.validate_output(
            0, successful_output(0x1100481B, 0x0003F020), "gw1n.pld"
        )
        self.assertEqual(detected, 0x1100481B)

    def test_rejects_unknown_device_even_with_success_status(self) -> None:
        with self.assertRaisesRegex(SystemExit, "unsupported JTAG ID"):
            WRAPPER.validate_output(
                0, successful_output(0x1100581B, 0x0003F020), "gw1n.pld"
            )

    def test_rejects_status_from_other_supported_device(self) -> None:
        with self.assertRaisesRegex(SystemExit, "GW1N-9 final SRAM status"):
            WRAPPER.validate_output(
                0, successful_output(0x1100481B, 0x0001F020), "gw1n.pld"
            )

    def test_expected_id_can_further_restrict_allowlist(self) -> None:
        with self.assertRaisesRegex(SystemExit, "unsupported JTAG ID"):
            WRAPPER.validate_output(
                0,
                successful_output(0x1100481B, 0x0003F020),
                "gw1n.pld",
                expected_id=0x1100381B,
            )

    def test_rejects_multiple_device_ids(self) -> None:
        output = successful_output(0x1100381B, 0x0001F020)
        output += "\nInfo : JTAG tap: other.tap tap/device found: 0x1100481b"
        with self.assertRaisesRegex(SystemExit, "multiple JTAG IDs"):
            WRAPPER.validate_output(0, output, "gw1n.pld")


if __name__ == "__main__":
    unittest.main()
