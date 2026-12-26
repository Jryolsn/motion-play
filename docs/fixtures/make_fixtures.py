#!/usr/bin/env python3
"""Writes the golden packets in this folder (format: docs/pose-protocol.md).

Every field gets a different, easily computed value, so a swapped or misplaced field shows
up in both the phone (PosePacketEncoderTest) and the TV (protocol_tests.gd) tests. All values
are exact in float32. Run from anywhere: python3 docs/fixtures/make_fixtures.py
"""
import os
import struct

COUNT = 33
HAND = 21
SEQUENCE = 0x01020304
TIMESTAMP_MS = 123456789
ASPECT = 0.5625
PORT = 5005


def world(i):
    return (i + 0.25, -(i + 0.5), i + 0.75, i / 64)  # x, y, z, visibility


def image(i):
    return (i / 32, 1 - i / 64)


def hand(side, j):
    # side 0 is the person's left hand. j runs over the 63 floats x0, y0, z0, x1, ...
    return (100 if side == 0 else 200) + j * 0.5


def pose(hands):
    flags = 1 | (2 if hands is not None else 0)
    out = b"MPOS" + struct.pack("<BBHII", 1, flags, COUNT, SEQUENCE, TIMESTAMP_MS)
    for i in range(COUNT):
        out += struct.pack("<4f", *world(i))
    out += struct.pack("<f", ASPECT)
    for i in range(COUNT):
        out += struct.pack("<2f", *image(i))
    if hands is not None:
        for side in (0, 1):
            found = side in hands
            out += struct.pack("<f", 1.0 if found else 0.0)
            out += struct.pack("<63f", *[hand(side, j) if found else 0.0 for j in range(HAND * 3)])
    return out


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    files = {
        "pose_with_hands.bin": pose((0, 1)),
        "pose_left_hand_only.bin": pose((0,)),
        "pose_without_hands.bin": pose(None),
        "beacon.bin": b"MPTV" + struct.pack("<BH", 1, PORT),
    }
    for name, data in files.items():
        with open(os.path.join(here, name), "wb") as f:
            f.write(data)
        print(name, len(data))


if __name__ == "__main__":
    main()
