# Status

Last updated: 2026-10-26

## Current state

- Phone app: tracks the pose and sends packets at 30 Hz over UDP (`docs/pose-protocol.md`). Finds the TV from its broadcast beacon, remembers its IP, and can connect manually by IP.
- TV app: receives live poses on port 5005 and broadcasts a discovery beacon on port 5006. Falls back to the recorded pose (`tv/recordings/sample.mpose`) when no live data has arrived for 2 s. Mirrors the avatar by default. Moves the avatar sideways, up (jump) and forward/back with the player, each axis switchable in `BodyMotionSettings`.

## Done

- Phone pose tracking prototype with GPU/CPU fallback and full/lite model switching.
- CI builds and releases for both apps, installable via Obtainium.
- Pose packet format and discovery beacon (`docs/pose-protocol.md`).
- TV avatar playback from a recording, with headless tests.
- Phone to TV live transport, tested end to end on the real devices.
- Quaternius mannequin avatar with knee/elbow twist from the landmark bend.
- Lite pose model is the default: on device the full model's 3D landmarks made the avatar's legs and joints look broken (A/B tested 2026-10-26).
- Phone sends image landmarks too (packet flag bit 0); TV places the avatar in the room from them (sideways, jump, forward/back) with per-axis settings for future games. Sample recording ends with steps and a jump. Tested on the devices 2026-10-26 (TV 0.1.19, phone 0.1.17): feels good with default settings.
- TV saves the last ~10 s of live data to `user://live.mpose` for debugging (`adb exec-out run-as com.motionplay.tv cat files/live.mpose`).

## Next

1. Tune room movement per game (`camera_fov`, gains, smoothing) as games need it.
2. Test that discovery works without entering the IP (broadcast beacon).
3. Performance tuning and launcher visibility on the TV device.
4. QR pairing as a fallback if broadcasts are blocked on some networks.
