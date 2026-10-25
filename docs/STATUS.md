# Status

Last updated: 2026-10-25

## Current state

- Phone app: draws the detected skeleton over the camera preview and shows camera/pose/send rates. Poses are sampled at 30 Hz but not sent anywhere yet.
- TV app: plays a recorded pose (`tv/recordings/sample.mpose`) on a VRM avatar with its own retargeter and One Euro filter. Not yet tested on the target device (Chromecast with Google TV).

## Done

- Phone pose tracking prototype with GPU/CPU fallback and full/lite model switching.
- CI builds and releases for both apps, installable via Obtainium.
- Pose packet format (`docs/pose-protocol.md`).
- TV avatar playback from a recording, with headless tests.

## Next

1. Phone sends pose packets over UDP to the TV.
2. TV listens for packets and pairs with the phone (mDNS or QR code).
3. Test performance and launcher visibility on the TV device.
