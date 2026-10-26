# Pose protocol

The phone sends one UDP datagram per pose to the TV on port 5005. Recordings (`tv/recordings/*.mpose`) are the same packets back to back.

All numbers are little-endian.

| Offset | Size | Field |
|---|---|---|
| 0 | 4 | Magic `MPOS` (ASCII) |
| 4 | 1 | Version, `1` |
| 5 | 1 | Flags: bit 0 = image landmarks follow (other bits `0`) |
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

A 33-landmark packet is 544 bytes without image landmarks and 812 bytes with them. Older recordings without image landmarks still play; the avatar then stays in place.

## Discovery beacon

The TV broadcasts a 7-byte datagram to `255.255.255.255:5006` once per second. The phone listens on that port and sends poses to the sender's address and the port in the beacon.

| Offset | Size | Field |
|---|---|---|
| 0 | 4 | Magic `MPTV` (ASCII) |
| 4 | 1 | Version, `1` |
| 5 | 2 | Pose port (u16) |

If broadcasts are blocked on the network, the phone can connect by IP instead.
