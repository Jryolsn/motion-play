# AGENT.md

Context for AI coding tools. Read `docs/STATUS.md` first to see where work stands, and update it when you finish a step. `docs/architecture.md` explains how the apps are built.

## Project

Motion Play: control a character on Android TV with your body. A phone camera tracks the pose and streams it to the TV.

| Path | What | Stack |
|---|---|---|
| `phone/` | Pose and hand tracking app | Kotlin, CameraX, MediaPipe Pose and Hand Landmarker |
| `tv/` | Avatar app for Android TV | Godot 4.7, GDScript |
| `docs/` | Specs (`pose-protocol.md` is the packet format shared by UDP and recordings) and status | Markdown |

## Game template

The TV app is meant as a template for future games. `tv/scripts/body_motion_settings.gd` (a Resource, exported as `settings` on `main.gd`) decides which body movements a game uses:

- `mirror`, `allow_turning` (off keeps the avatar facing the camera).
- Per axis: `move_sideways`, `move_vertical` (jump), `move_depth` (forward/back), each with a gain and a limit. Turning an axis off locks it.
- `camera_fov` (only affects forward/back), smoothing (`smoothing_min_cutoff`, `smoothing_beta`).

- Framing: `show_framing_hints` (on-screen "back up / come closer / step left" hints; games can read `framing_hint` either way).
- Hands: `track_fingers` (bend the avatar's fingers), `grip_closed` / `grip_open` (thresholds for a closed hand).

Games extend `MotionGame` and live in `tv/games/<name>/`; see `docs/game-template.md`. The example game is `tv/games/copy_pose/` ("Härma posen"). The main game is the first-person runner `tv/games/runner/` ("Spring!", started by default), which hides the stage with `hide_stage` and has its own world and camera. Games can read `main.gd`'s `left_grip` / `right_grip` (0 open hand, 1 fist) and `hand_closed`, and listen to `grip_changed(side, closed)`; these work even with `track_fingers` off. Games can also read `main.gd`'s `body_offset` (avatar, after settings) and `player_offset` (player, raw meters), listen to `jumped`, and call `recenter()` to take the current distance as home. `BodyPlacement` turns the image landmarks into those meters. `HandPose` turns hand landmarks into finger bends.

## Hand tracking

At 2-3 m a hand is only ~60-70 px tall even in a 1280x960 frame, so the phone does not run the hand model on the whole frame. `HandTracker` cuts a square around each wrist (placed from the previous pose) out of the full-resolution frame and puts both side by side in one 448x224 image, so one inference covers both hands. The pose model still gets a 640 px frame. Hands can be switched off on the phone (button, or `--es hands off`), which also drops the camera back to 640x480. `HandThrottle` runs hands only every Nth frame when the pose falls behind, and pauses them when the phone reports thermal status MODERATE (every 2nd frame) or SEVERE (off).

## Build and test

- Builds run in GitHub Actions on every push: `.github/workflows/phone.yml` and `.github/workflows/tv.yml`.
- The TV workflow runs headless tests (`tv/tests/run_tests.gd`) before exporting the APK. Keep CI green.
- TV tests run after the first frame, inside the scene tree, so nodes get `_ready()` as in the app. The test step also fails on engine `ERROR:` lines (except the avatar import) and after 300 s. `run_tests.gd` saves and restores `user://prefs.cfg` and `user://live.mpose`, so tests never touch a computer's records.
- `tv/tests/stage_tests.gd` runs the real `main.tscn` with a small built-in avatar (`tests/test_avatar.gd`), a fixed clock (`main.now_ms`) and its own UDP port. `fake_stage.gd` must only offer what `main.gd` has; a test checks that.
- A check that fails until a ticket is fixed goes through `known_bug(ok, "T-xxx", message)`: it prints `KNOWN` and is not counted. When the fix lands it prints `FIXED?`; turn it into a plain check in the same change.
- The packet format has golden files in `docs/fixtures/` (see `docs/pose-protocol.md`), tested by both apps. Encoding lives in `PosePacket.kt` without Android types.
- The TV test step fails on any "SCRIPT ERROR"/"Parse Error" in the log, since Godot otherwise skips tests whose scripts fail to compile. Give `:=` variables an explicit type when the value comes from an untyped Array or Dictionary.
- The phone workflow runs JUnit tests (`phone/app/src/test/`) with `testDebugUnitTest`; keep pure logic (like `PlacementCheck`) out of Android classes so it can be tested there.
- Each build is published as a GitHub release: `phone-v0.1.<run>` and `tv-v0.1.<run>`. Versions must be unique so Obtainium detects updates.
- Both apps release from one repo, so Obtainium uses title filters `^Phone app` and `^TV app`. Keep release titles starting with those prefixes.
- In a cloud sandbox, the Godot 4.7.2 Linux editor can be downloaded from github.com/godotengine/godot-builds and runs the headless tests (only the avatar test fails there, since the avatar download is blocked). With `xvfb-run` and `--rendering-driver opengl3` it can also render screenshots (`tv/tools/capture_runner.gd`).
- Local Android/Godot builds may not work in cloud sandboxes. For a quick GDScript syntax check: `pip install gdtoolkit` then `gdparse <file>`.

## Fast test loop on the TV (no release per tweak)

For tuning sessions, skip CI: a dev APK loads `user://dev.pck` over its own files at startup (`tv/scripts/dev_pack.gd`, only in APKs with the `dev` feature, so CI builds ignore it). A pack is the whole project, ~2 MB, built in seconds; the TV shows "DEV <time> <note>" top left when one is loaded.

1. Once: `tv/tools/dev_build.sh --apk` builds `tv/build/dev-base.apk`; `TV=<tv-ip> tv/tools/dev.sh install` installs it (keeps app data, same debug key as CI).
2. Per tweak: `tv/tools/dev_build.sh "note"` builds `tv/build/dev.pck`; `tv/tools/dev.sh push` sends it and restarts the app. `tv/tools/dev.sh watch` on the computer next to the TV does push/install by itself whenever those files change.
3. `dev.sh log` shows the TV's Godot log (also saved to `tv/build/tv.log` after each push), `dev.sh reset` removes the pack.

Phone side: `phone/tools/dev.sh watch` (wireless adb, address in `phone/build/phone_ip`, found again over mDNS if the port changes) starts the app, saves its log and a screenshot to `phone/build/phone.log` / `phone.png` every 10 s, and installs `phone/build/dev.apk` when it changes. Phone APKs can be built on the computer with `./gradlew assembleDebug`.

New `class_name` scripts need a new dev APK (the class list is read at startup). When the tweaks are done, commit and push for a proper CI build.

In a cloud sandbox: the avatar download is blocked, but `avatars/avatar.glb` can be rebuilt from a CI APK's imported scene with `GLTFDocument` (glTF export turns `.` in bone names into `_`, so rename them back). Export needs an Android SDK path with `platform-tools/adb` and `build-tools/<v>/apksigner`; a stand-in `apksigner` that calls uber-apk-signer works.

## Conventions

- Commits, PR descriptions and code comments in English.
- Comments short, only where something important needs noting.
- No AI attribution in commits, PRs or code (no `Co-authored-by`, "Generated with" or similar).
- No personal data in code, commits, comments or PRs.
- Don't commit, push or open PRs unless the owner asks.
