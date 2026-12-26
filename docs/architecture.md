# Architecture

How the two apps fit together, for anyone (or any AI tool) picking up the code. Details live in the files named here; `docs/STATUS.md` says where work stands.

## Data flow

```
Phone camera ─► PoseTracker (MediaPipe Pose, lite) ─┐
             └► HandTracker (crops around wrists) ──┴► UdpSender ──UDP 5005──► TV main.gd ─► current game
TV main.gd ──UDP 5006 broadcast "MPTV" beacon──► phone TvDiscovery (finds the TV's address)
```

Each packet (`docs/pose-protocol.md`) carries 33 pose landmarks in meters (3D, hip-centered), their visibility, and optionally the 33 image landmarks (where each point is in the camera frame, bit 0) and both hands (bit 1). Recordings (`.mpose`) are the same packets back to back.

## Phone (`phone/`, Kotlin)

| File | Role |
|---|---|
| `MainActivity.kt` | CameraX setup, buttons, stats box, placement hints, TV address |
| `PoseTracker.kt` / `HandTracker.kt` | MediaPipe inference (GPU with CPU fallback); hands on wrist crops |
| `HandThrottle.kt` | Skips or pauses hands when pose fps falls behind or the phone is hot |
| `UdpSender.kt` | Builds and sends packets (`PoseFrame`) |
| `TvDiscovery.kt` | Listens for the TV's beacon |
| `PlacementCheck.kt` | Tilt and framing hints on the phone (pure logic, JUnit tested) |

## TV (`tv/`, Godot 4.7, GDScript)

The **stage** `scripts/main.gd` receives packets (`udp_pose_receiver.gd`, falls back to `recordings/sample.mpose` without a phone), filters them (`one_euro_filter.gd`), poses the avatar (`pose_retargeter.gd`, `hand_pose.gd`), places it in the room (`body_placement.gd` → `player_offset`, jump height), shows framing hints (`framing_guide.gd`) and runs one **game** at a time. It also exposes the raw `image_landmarks` / `image_aspect` of the shown packet.

**Games** extend `scripts/motion_game.gd` and live in `games/<name>/` (how-to: `docs/game-template.md`). Each has its own `motion.tres` (`BodyMotionSettings`: which body axes move the avatar).

### The runner "Spring!" (`games/runner/`), the main game

| File | Role |
|---|---|
| `runner.gd` | The game: phases (start, run, over), wiring, keyboard fallback |
| `runner_gestures.gd` | Body → controls. Steps and lanes from the image landmarks (leg swing and cadence set the speed, hips' place in the frame sets the lane, edges are grass), jump from `player_offset.y`, duck from height, punch from arm straightening |
| `runner_controls.gd` | What the player asks for this frame (run, lane, grass, stopped, duck, jump, punch + side) |
| `runner_course.gd` | Rules without nodes: speed, lanes, obstacles (hurdle, bar, bus, crate, brick wall), pickups, lives, score, hit timing |
| `runner_autopilot.gd` | Plays the demo; also the course's test player |
| `runner_view.gd` | 3D world, first-person camera and arms, effects |
| `runner_hud.gd`, `runner_body_figure.gd` | Score, prompts, power-up glow, stick figure over the camera frame and lane zones |
| `runner_sfx.gd` | Sounds, synthesized at start |

Tuning constants sit at the top of `runner_gestures.gd` and `runner_course.gd`, each with a comment on where its value came from (several were measured from recordings of real play).

## Tests and builds

- TV: `tv/tests/run_tests.gd` (headless Godot; `runner_tests.gd` covers course, autopilot and gestures). Phone: JUnit in `phone/app/src/test/`.
- CI (`.github/workflows/`) builds both apps on every push and publishes GitHub releases.
- Fast loop without CI while tuning on the devices: see "Fast test loop" in `AGENT.md`.
- Recording a move to tune from: the TV keeps the last ~10 s of live packets in `user://live.mpose`; pull it with `adb exec-out run-as com.motionplay.tv.dev cat files/live.mpose > take.mpose` and replay it through `RunnerGestures` / `BodyPlacement` in a headless script.
