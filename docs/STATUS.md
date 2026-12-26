# Status

Last updated: 2026-12-26

## Current state

- Phone app: tracks the pose and sends packets at 30 Hz over UDP (`docs/pose-protocol.md`). Finds the TV from its broadcast beacon, remembers its IP, and can connect manually by IP.
- TV app: receives live poses on port 5005 and broadcasts a discovery beacon on port 5006. Falls back to the recorded pose (`tv/recordings/sample.mpose`) when no live data has arrived for 2 s. Starts in the first-person runner "Spring!" (`tv/games/runner/`); left/right on the remote switches to the avatar games. Mirrors the avatar by default. Moves the avatar sideways, up (jump) and forward/back with the player, each axis switchable in `BodyMotionSettings`.

## Phone: start, errors and finding the TV (review tickets T-071 to T-077, untested on devices)

Built and unit-tested in the cloud (33 JUnit tests, debug APK builds); not run on the phone yet.

- Camera permission (T-071): a denied permission shows a lasting message and an "Allow camera" button (dialog, or the app's settings page once Android stops asking). Granting in settings starts the camera on return.
- Errors (T-072): camera and pose errors are kept apart (`ErrorState`) and clear when that part works again. A CameraX start failure shows "Could not open the camera." instead of crashing; a failed lens switch goes back to the lens that worked; "Switch camera" is hidden on one-lens phones.
- MediaPipe (T-073): a `StallDetector` notices when frames go in but no results come out for 3 s (MediaPipe does not report runtime graph errors), then GPU falls back to CPU, CPU is rebuilt once, then an error is shown (hands: "off (failed)"). `close()` no longer throws, and late results from a closed landmarker are ignored.
- IP address (T-074): `parseIpv4` instead of a regex and `getByName`, so `192.168.1.256` no longer crashes. The dialog stays open with an error on bad input and has a digit keyboard.
- Connection state (T-075): "Ready to play" only once the TV's beacon has been heard in the last 5 s, or for an address typed in the dialog. A saved address without beacons shows "Start Motion Play on the TV". "Send" counts only packets that left, and a failing send logs once and shows "Can't reach the TV".
- Discovery (T-076): `TvSelector` keeps the current TV while it is heard and moves only after 5 s of silence; a typed or picked TV wins until "Find automatically" or a restart. Several TVs are listed in "Connect to TV". Discovery retries after errors, stops at once, and runs only while the app is visible (onStart/onStop), so no multicast lock in the background.
- Wi-Fi (T-077): the pose socket is bound to the Wi-Fi network (`WifiNetwork`), so poses don't leave over mobile data or a VPN; a new socket is made when the Wi-Fi network changes. Falls back to the default network (phone as hotspot).

To test on the phone: deny the camera at first start, then allow it; start the phone app with the TV app closed; Wi-Fi off and on during play.

## Tuning session 2026-11-07 (paused, not committed until the owner says so)

Playtesting "Spring!" on the living-room TV with the fast dev loop (AGENT.md, "Fast test loop"): a dev APK is installed on the TV and each tweak is sent as a small dev pack over adb, without CI releases. The dev loop changes (`dev_pack.gd` autoload, `tools/dev.sh`, `tools/dev_build.sh`) and the tweaks are not committed yet; they get pushed for a CI build once the game feels right.

Dev builds include PR #41 (lighter runner for the TV GPU, not merged yet), merged locally into the branch.

Phone: the Mac can build the phone app locally (`./gradlew assembleDebug` in a clean copy under `phone/build/dev-src`), so phone tweaks skip CI too.

Tweaks so far:
1. Players can stand further away: "Kom lite närmare" only below 25 % of the frame height (was 40 %), TV `FramingGuide` and phone `PlacementCheck` (phone part not built yet).
2. Every punch pops up big on the TV ("PANG!", "KRASCH!" when a crate breaks).
3. Start screen says how to run (on the spot with high knees) and that you step sideways and stay to change lane.
4. Lanes come from where the hips are in the camera frame (`RunnerGestures.LANE_ZONE` 0.22, `GRASS_ZONE` 0.6 of the half width): middle, sides, and grass at the edges, which slows to 55 % (`RunnerCourse.GRASS_SLOWDOWN`). The stick figure is drawn as the phone sees you, over the zones.
6. Stopping: after 1.5 s without steps (jumps and ducks count as moving) the course slows to a stop (`RunnerControls.stopped`, `RunnerGestures.COAST_S`).
7. Speed comes from how high the legs swing, not the cadence (`SWING_JOG` 0.15, `SWING_SPRINT` 1.0 torso lengths). Recorded on the TV: calm and fast running both ~2.7 steps/s, swing ~0.33 vs ~1.0 (the player kicks the heels back rather than lifting the knees). Replayed: calm gives run ~0.2, fast ~1.0.
8. Speed: 65 % leg swing, 35 % cadence (1.5-4 steps/s), `SWING_SHARE`.
9. No jumps from running bounce: while running a jump needs 0.18 m (`JUMP_ON_RUNNING`; running bounced up to 0.13 m in the recording).
10. First-person arms that swing with the steps; the punching arm (left/right from the body) shoots forward.
11. 22 % of rows have the same hurdle, crate or bar in all three lanes; one punch clears crates in both lanes while switching.
12. The blue dodge obstacle is now a parked bus.
13. Brick wall over the whole road every ~380 m (first at 220 m): the player stops 3 m in front of it and needs 8 punches; cracks appear per punch, the wall shakes, "SLÅ SÖNDER MUREN! n/8", +150 when it breaks. Turbo smashes through.
14. Punch side un-mirrored (tested). More time to react: obstacles hit 0.8 m behind the eye (`HIT_DELAY`), the old lane is safe once a switch is under way, jump 0.95 s, duck at least 0.6 s, punch reach 9 m.
15. Magnet: coins within 14 m fly in towards the player. Stars about twice as often, turbo 7 s.
16. Punches from a punch recording: the lite model's wrist speed often stays under 2 m/s, so a punch is the arm straightening by 0.1 from the recent guard to over 0.82 of its length, with the wrist in front of the shoulder (z +0.25) and near it in the image (< 0.5 torso); running arm swings fail that. Punch take: 15 found; running takes: 0-3 false.
17. Jumps: all 4 real jumps in a jump recording found (0.3-0.56 m); running threshold now 0.15 m.
18. Power-ups glow on the screen edges (gold turbo, purple magnet) with a countdown; the stick figure sits bottom center between the arms.
5. Steps are counted from the image: a knee raised above the other by 16 % of the torso (`STEP_IMAGE_THRESHOLD`), so kicking the legs sideways no longer counts better than high knees. The 3D paths stay as fallback when a packet has no image landmarks.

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
- Game template (untested on devices): games extend `MotionGame` in `tv/games/<name>/` with their own motion settings (`docs/game-template.md`). Left/right on the remote switches game (name shown big for 2.5 s), OK restarts, up/down hides the info text. Three example games: Härma posen (copy an arm pose, wrong arm segments turn red), Fånga stjärnorna (catch falling stars with the hands), Hoppa över stockarna (jump over rolling logs). Best score per game in `user://prefs.cfg`. Games pause while the framing hints show.
- Phone placement guide (untested on devices): the phone shows one hint at a time (tilt from the gravity sensor, then framing) and a "Where to put the phone" help dialog that opens on first start.
- CI: the TV test step fails unless the summary reports 0 failures and the log has no script or parse errors; every game is smoke-tested on a fake stage. The phone runs JUnit tests.
- TV saves the last ~10 s of live data to `user://live.mpose` for debugging (`adb exec-out run-as com.motionplay.tv cat files/live.mpose`).

## Night 2026-11-02/03: the runner game "Spring!" (untested on devices)

A first-person endless runner, now the default game on the TV (`tv/games/runner/`, see `docs/game-template.md`). Built without devices: headless tests pass and screenshots were rendered in the cloud, but nothing has run on the TV or with the phone yet.

What to test on the devices (TV app plus phone app as before):

1. The TV starts in "Spring!" and plays a demo by itself until the phone connects.
2. Stand at playing distance with the whole body in view. Run on the spot: the round starts after ~1 s and the speed bar grows with faster steps. Stop: the speed falls to the slowest pace.
3. Jump: the view jumps (over red/white hurdles). Squat or bend down: the view ducks (under yellow/black bars). The HOPP/DUCKA/SLÅ labels light up when a move is seen.
4. Step or lean left/right: the lane dots and the view move one lane. Check that left/right match your own sides.
5. Punch towards the TV with a straight arm: the crate in your lane breaks.
6. Game over after three hits; the record is saved; run on the spot or jump to play again. OK on the remote restarts.
7. Performance: fps on the TV is at the end of the debug line (see 8). Sound and music play.

8. While the phone is live, the bottom right shows a stick figure of you and a debug line: steps per second, sideways offset from home (lane change at ±0.23 m) and height in % of standing (duck below 82 %). Use it to tune the values below.

| PR | What |
|---|---|
| #28 | The game: course, gestures, autopilot demo, 3D view, HUD, sounds |
| #29 | Obstacle call-outs ("HOPPA!" etc.) for the first three of each kind, no clipping into walls after a hit |
| #30 | Milestones, multiplier pop-ups, day-to-evening sky, top five, lane home follows slow drift |
| #31 | Player stick figure, avatar not posed while hidden, sounds synthesized once |
| #32 | Start on a jump too, gesture debug line, noisy jogging test |
| #33 | Star pickup: 5 s turbo (top speed, x3, smash through obstacles) |
| #34 | fps in the debug line |
| #35 | Eased lane switches, landing dip, coin counter pulse |
| #36 | "FART" label on the speed bar, "NYTT REKORD!" when you pass your best mid-run |
| #37 | Dim panel behind "Paus", the view tips forward a little while ducking |
| #38 | After a hit the pop-up says what would have worked ("AJ! Hoppa!") |
| #39 | On the start screen the speed bar shows how hard you run, so you see the steps count before the round starts |

Tuning guesses to check: step threshold (`RunnerGestures.STEP_THRESHOLD`), cadence range (1.2-3.6 steps/s), jump height (0.1 m), duck ratio (0.82), lane step (0.35 m), punch speed (1.6 m/s), course speeds (3.5-16 m/s).

## Overnight 2026-10-26/27: what to test on the devices

Built without any device testing; everything below has only passed CI. All merged to `main`, each PR can be reverted on its own.

| PR | What | How to test |
|---|---|---|
| #14 | Game template + Härma posen | Press right on the remote to reach "Härma posen". Copy the stick figure with your arms; holding it ~0.6 s scores. OK restarts. Without the phone the TV says "Starta Motion Play på telefonen för att spela". |
| #15 | Phone placement guide | Fresh install shows the placement dialog once. Tilt the phone more than ~12° back/forward and the top hint says so; lay it flat for "Stand the phone up". Step out of view, too close, too far, sideways. Check the hint doesn't cover the stats box. |
| #16 | Fånga stjärnorna + best scores | Touching a falling star with the avatar's hand catches it. Check reach (stars within ±30 % of the screen width) and the catch radius. The record shows after a round. |
| #17 | Hoppa över stockarna | Logs roll in from the right; a real jump should clear them and standing still costs a life. Tune speed and hit zone if needed. |
| #19 | Game name banner, hide info | Left/right shows the game name big for ~2.5 s. Up/down hides/shows the corner info, remembered after a restart. |
| #20 | Smoke test of all games | CI only. |
| #22 | Arm feedback in Härma posen | Arm segments you don't match yet turn red on the stick figure. |
| #24 | "Spelet väntar på dig" | During a game, step out of view: the hint gets a second line and the timer stops. |
| #26 | Phone waits for the TV | The phone says "Looking for the TV…" until the TV app connects, and only then "Ready to play". |
| #27 | Game instructions | Switching to a game shows a short how-to-play text under the name for ~4 s. |

## Next

0. Resume tuning "Spring!" on the TV with the dev loop (AGENT.md). Then commit and push the session's changes (branch `claude/project-thread-oo7evn`, includes PR #41) for a CI build. The phone's `PlacementCheck` change (stand further away) is not on the phone yet.
1. Play "Spring!" on the devices and tune the gestures from the debug line (see the runner section). If steps aren't picked up, lower `RunnerGestures.STEP_THRESHOLD`; if lanes switch by themselves, raise `LANE_STEP`; if punches misfire, raise `PUNCH_SPEED`.
2. Device test of finger tracking and the overnight PRs (see above).
3. Tune room movement per game (`camera_fov`, gains, smoothing) as games need it.
4. Test that discovery works without entering the IP (broadcast beacon).
5. Performance tuning and launcher visibility on the TV device.
6. QR pairing as a fallback if broadcasts are blocked on some networks.
