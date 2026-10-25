# AGENT.md

Context for AI coding tools. Read `docs/STATUS.md` first to see where work stands, and update it when you finish a step.

## Project

Motion Play: control a character on Android TV with your body. A phone camera tracks the pose and streams it to the TV.

| Path | What | Stack |
|---|---|---|
| `phone/` | Pose tracking app | Kotlin, CameraX, MediaPipe Pose Landmarker |
| `tv/` | Avatar app for Android TV | Godot 4.7, godot-vrm, GDScript |
| `docs/` | Specs (`pose-protocol.md` is the packet format shared by UDP and recordings) and status | Markdown |

## Build and test

- Builds run in GitHub Actions on every push: `.github/workflows/phone.yml` and `.github/workflows/tv.yml`.
- The TV workflow runs headless tests (`tv/tests/run_tests.gd`) before exporting the APK. Keep CI green.
- Each build is published as a GitHub release: `phone-v0.1.<run>` and `tv-v0.1.<run>`. Versions must be unique so Obtainium detects updates.
- Both apps release from one repo, so Obtainium uses title filters `^Phone app` and `^TV app`. Keep release titles starting with those prefixes.
- Local Android/Godot builds may not work in cloud sandboxes. For a quick GDScript syntax check: `pip install gdtoolkit` then `gdparse <file>`.

## Conventions

- Commits, PR descriptions and code comments in English.
- Comments short, only where something important needs noting.
- No AI attribution in commits, PRs or code (no `Co-authored-by`, "Generated with" or similar).
- No personal data in code, commits, comments or PRs.
- Don't commit, push or open PRs unless the owner asks.
