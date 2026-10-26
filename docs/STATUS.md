# Status

Last updated: 2026-10-26

## Current state

- Phone app: tracks the pose and sends packets at 30 Hz over UDP (`docs/pose-protocol.md`). Finds the TV from its broadcast beacon, remembers its IP, and can connect manually by IP.
- TV app: receives live poses on port 5005 and broadcasts a discovery beacon on port 5006. Falls back to the recorded pose (`tv/recordings/sample.mpose`) when no live data has arrived for 2 s. Mirrors the avatar by default. Moves the avatar sideways, up (jump) and forward/back with the player, each axis switchable in `BodyMotionSettings`.

## Untested on devices

Built while the devices were unplugged (2026-10-26 night). CI and headless tests pass, but nothing below has run on the phone or TV yet.

- **Finger tracking** (phone and TV). Test:
  1. Phone stats show `Hands  N fps, 2 found` with both hands up at 2-3 m; the grey/green squares in the preview sit on the hands (green = hand found), and the green hand skeleton drawn inside follows your fingers.
  2. Camera and pose fps stay near 30 with hands on. Compare with the `Hands: off` button. Note phone heat after ~10 min.
  3. On the TV, fists, open hands and pointing show on the avatar's fingers, on the right side when mirrored.
  4. If hands are rarely found at playing distance, try closer (1.5 m) to see whether it is distance or the crop.
  5. If it is too slow or too poor: keep only the grip (open/closed) value.
  6. Hands throttle themselves: if the pose fps falls behind the camera for 3 s, hands run every 2nd (then 3rd) frame, and they pause when Android reports the phone as hot (stats show `every N frames` / `paused, phone is hot`). Check that this kicks in rather than the pose dropping.

- **Framing hints** (TV). Test: stand with feet out of view, far away and at each side edge; the TV should say "Backa lite…", "Kom lite närmare" and "Ta ett steg åt vänster/höger" (the side must match the player's own left/right).

- **Launcher icon** (TV). Test: the app shows a stick-figure icon in the TV's app list instead of the Godot logo. Google TV may still show it in "Your apps" only, since Godot cannot add a TV banner without a Gradle build.

## Done

- Phone pose tracking prototype with GPU/CPU fallback and full/lite model switching.
- CI builds and releases for both apps, installable via Obtainium.
- Pose packet format and discovery beacon (`docs/pose-protocol.md`).
- TV avatar playback from a recording, with headless tests.
- Phone to TV live transport, tested end to end on the real devices.
- Quaternius mannequin avatar with knee/elbow twist from the landmark bend.
- Lite pose model is the default: on device the full model's 3D landmarks made the avatar's legs and joints look broken (A/B tested 2026-10-26).
- Phone sends image landmarks too (packet flag bit 0); TV places the avatar in the room from them (sideways, jump, forward/back) with per-axis settings for future games. Sample recording ends with steps and a jump. Tested on the devices 2026-10-26 (TV 0.1.19, phone 0.1.17): feels good with default settings.
- Finger tracking (untested on devices): phone runs MediaPipe Hand Landmarker on crops around the wrists and sends both hands (packet flag bit 1). TV bends the avatar's finger joints from them (`track_fingers` setting) and gives games a grip value (0 open, 1 fist) and a `grip_changed` signal.
- Framing hints (untested on devices): TV tells the player to back up, come closer or step sideways when the phone cannot see the whole body (`FramingGuide`, `show_framing_hints`).
- The sample recording's hands open and close into fists (the right hand points during the twist), so the TV shows finger motion without a phone.
- TV saves the last ~10 s of live data to `user://live.mpose` for debugging (`adb exec-out run-as com.motionplay.tv cat files/live.mpose`).

## Next

1. Device test of finger tracking (see above).
2. Tune room movement per game (`camera_fov`, gains, smoothing) as games need it.
3. Test that discovery works without entering the IP (broadcast beacon).
4. Performance tuning and launcher visibility on the TV device.
5. QR pairing as a fallback if broadcasts are blocked on some networks.
