#!/usr/bin/env python3
import csv
import sys
from pathlib import Path


PAYLOAD_BYTES = 64
DATA_TYPE = 0x30
VC = 0


def ecc24(data_id, data0, data1):
    d = []
    value = data_id | (data0 << 8) | (data1 << 16)
    for bit in range(24):
        d.append((value >> bit) & 1)
    e = 0
    masks = [
        [0, 1, 2, 4, 5, 7, 10, 11, 13, 16, 20, 21, 22, 23],
        [0, 1, 3, 4, 6, 8, 10, 12, 14, 17, 20, 21, 22, 23],
        [0, 2, 3, 5, 6, 9, 11, 12, 15, 18, 20, 21, 22],
        [1, 2, 3, 7, 8, 9, 13, 14, 15, 19, 20, 21, 23],
        [4, 5, 6, 7, 8, 9, 16, 17, 18, 19, 20, 22, 23],
        [10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 21, 22, 23],
    ]
    for idx, mask in enumerate(masks):
        parity = 0
        for bit in mask:
            parity ^= d[bit]
        e |= parity << idx
    return e


def crc16_byte(crc, byte):
    for bit in range(8):
        if (crc ^ (byte >> bit)) & 1:
            crc = ((crc >> 1) ^ 0x8408) & 0xFFFF
        else:
            crc = (crc >> 1) & 0xFFFF
    return crc


def crc16(payload):
    crc = 0xFFFF
    for byte in payload:
        crc = crc16_byte(crc, byte)
    return crc


def short_packet(dt, frame_number):
    di = (VC << 6) | dt
    d0 = frame_number & 0xFF
    d1 = (frame_number >> 8) & 0xFF
    return [di, d0, d1, ecc24(di, d0, d1)]


def long_packet(payload):
    di = (VC << 6) | DATA_TYPE
    wc0 = PAYLOAD_BYTES & 0xFF
    wc1 = (PAYLOAD_BYTES >> 8) & 0xFF
    crc = crc16(payload)
    return [di, wc0, wc1, ecc24(di, wc0, wc1)] + payload + [crc & 0xFF, crc >> 8]


def expected_bytes():
    payload = []
    for idx in range(PAYLOAD_BYTES // 2):
        byte = idx & 0xFF
        payload += [byte, byte]
    return short_packet(0x00, 0) + long_packet(payload) + short_packet(0x01, 0)


def captured_bytes(csv_path):
    got = []
    with Path(csv_path).open(newline="") as fh:
        for row in csv.DictReader(fh):
            got.append(int(row["lane0_hex"], 16))
            got.append(int(row["lane1_hex"], 16))
    return got


def main(argv):
    if len(argv) != 2:
        raise SystemExit("usage: check_csi2_la_packet.py <csi2_la_packetizer_words.csv>")
    csv_path = Path(argv[1])
    got = captured_bytes(csv_path)
    exp = expected_bytes()
    if got != exp:
        limit = min(len(got), len(exp))
        for idx in range(limit):
            if got[idx] != exp[idx]:
                raise SystemExit(
                    f"mismatch byte {idx}: got 0x{got[idx]:02x}, expected 0x{exp[idx]:02x}"
                )
        raise SystemExit(f"length mismatch: got {len(got)}, expected {len(exp)}")
    print(f"PASS {csv_path}: {len(got)} CSI-2 bytes match expected packet")


if __name__ == "__main__":
    main(sys.argv)
