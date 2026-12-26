# Pose protocol

The phone sends one UDP datagram per pose to the TV on port 5005. Recordings (`tv/recordings/*.mpose`) are the same packets back to back.

All numbers are little-endian.

| Offset | Size | Field |
|---|---|---|
| 0 | 4 | Magic `MPOS` (ASCII) |
| 4 | 1 | Version, `1` |
| 5 | 1 | Flags: bit 0 = image landmarks follow, bit 1 = hands follow (other bits `0`) |
| 6 | 2 | Landmark count `n` (u16), 33 for MediaPipe Pose |
| 8 | 4 | Sequence number (u32), increases by one per packet |
| 12 | 4 | Timestamp in milliseconds (u32), phone clock |
| 16 | 16 × n | Landmarks: `x`, `y`, `z`, `visibility` as float32 |

Landmarks are MediaPipe **world** landmarks in the MediaPipe order: meters, origin between the hips, `y` down, smaller `z` closer to the camera. Indices are listed in the [MediaPipe pose guide](https://ai.google.dev/edge/mediapipe/solutions/vision/pose_landmarker).

If flag bit 0 is set, the image landmarks follow the world landmarks:

| Offset | Size | Field |
|---|---|---|
| 16 + 16n | 4 | Frame aspect ratio, width / height (float32) |
| 20 + 16n | 8 × n | Image landmarks: `x`, `y` as float32 |

Image landmarks are MediaPipe's normalized landmarks: `x` and `y` from 0 to 1 across the upright, unmirrored camera frame, `y` down. The TV uses them to place the avatar in the room (sideways, jump, forward/back).

If flag bit 1 is set, two hands follow (after the image landmarks if bit 0 is set): the person's left hand, then their right.

| Offset in hand | Size | Field |
|---|---|---|
| 0 | 4 | Found: `1` if the hand was tracked, `0` if not (float32) |
| 4 | 12 × 21 | Hand world landmarks: `x`, `y`, `z` as float32, zeros if not found |

Hand landmarks are MediaPipe Hand Landmarker **world** landmarks in its [21-point order](https://ai.google.dev/edge/mediapipe/solutions/vision/hand_landmarker): meters, origin near the hand's center, same axes as the pose world landmarks. Each hand block is 256 bytes. The TV uses only the bend of each finger joint from them.

A 33-landmark packet is 544 bytes without image landmarks, 812 bytes with them and 1324 bytes with hands too. Older recordings without image landmarks still play; the avatar then stays in place.

## Discovery beacon

The TV broadcasts a 7-byte datagram to `255.255.255.255:5006` once per second. The phone listens on that port and sends poses to the sender's address and the port in the beacon.

| Offset | Size | Field |
|---|---|---|
| 0 | 4 | Magic `MPTV` (ASCII) |
| 4 | 1 | Version, `1` |
| 5 | 2 | Pose port (u16) |

If broadcasts are blocked on the network, the phone can connect by IP instead.

## Golden packets

`docs/fixtures/` holds packets with a known value in every field, written by `make_fixtures.py`. The phone test `PosePacketEncoderTest` encodes the same pose and compares bytes, and the TV test `tv/tests/protocol_tests.gd` decodes them. A format change must update the script, the fixtures and both apps in one change.
