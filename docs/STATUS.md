# Status
 
Last updated: 2026-10-25
 
## Current state
 
- Phone app: draws the detected skeleton over the camera preview and shows camera/pose/send rates. **UDP sender + mDNS discovery (NSD) implemented**, sends pose packets at 30 Hz per `docs/pose-protocol.md`.
- TV app: **UDP receiver implemented**, falls back to recorded pose when no live data. mDNS registration pending (Godot 4 lacks built-in API). Not yet tested on the target device (Chromecast with Google TV).
 
## Done
 
- Phone pose tracking prototype with GPU/CPU fallback and full/lite model switching.
- CI builds and releases for both apps, installable via Obtainium.
- Pose packet format (`docs/pose-protocol.md`).
- TV avatar playback from a recording, with headless tests.
- Phone→TV UDP transport (phone: NSD discovery + UDP send; TV: UDP receive + live/recording fallback).
 
## Next
 
1. TV app: proper mDNS service registration (GDExtension or external `zeroconf` service).
2. Test end-to-end on real devices (phone + Chromecast with Google TV).
3. Performance tuning and launcher visibility on the TV device.
