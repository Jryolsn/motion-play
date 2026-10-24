# Pose protocol

The phone sends one UDP datagram per pose. Recordings (`tv/recordings/*.mpose`) are the same packets back to back.

All numbers are little-endian.

| Offset | Size | Field |
|---|---|---|
| 0 | 4 | Magic `MPOS` (ASCII) |
| 4 | 1 | Version, `1` |
| 5 | 1 | Flags, reserved (`0`) |
| 6 | 2 | Landmark count `n` (u16), 33 for MediaPipe Pose |
| 8 | 4 | Sequence number (u32), increases by one per packet |
| 12 | 4 | Timestamp in milliseconds (u32), phone clock |
| 16 | 16 × n | Landmarks: `x`, `y`, `z`, `visibility` as float32 |

Landmarks are MediaPipe **world** landmarks in the MediaPipe order: meters, origin between the hips, `y` down, smaller `z` closer to the camera. Indices are listed in the [MediaPipe pose guide](https://ai.google.dev/edge/mediapipe/solutions/vision/pose_landmarker).

A 33-landmark packet is 544 bytes.
