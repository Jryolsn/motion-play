# Making a game

The TV app is a stage (`tv/scripts/main.gd`) that owns tracking, the avatar, the framing hints and the debug HUD. Games sit on top of it.

## Add a game

1. Create `tv/games/<name>/<name>.gd` that `extends MotionGame`.
2. Set `title` (and optionally `instructions`, `motion`, `show_debug_hud`) in `_init()`. `instructions` shows big for 4 s when the game starts.
3. Add the script path to `GAMES` in `main.gd`.
4. Put rules that don't need nodes in their own `RefCounted` class and test them in `tv/tests/` (see `game_tests.gd`).

On the TV, left/right on the remote switches game and OK restarts it. The choice is saved in `user://prefs.cfg`.

## What a game gets

| Hook | When |
|---|---|
| `_game_start()` | Once the game's `ui` layer exists, and again after a restart. |
| `_game_pose(points, visibility)` | Each new pose. Points are as shown on the TV: x to the screen's right, y up, +z towards the viewer, after mirroring. |
| `_game_jump()` | When the player jumps (`BodyMotionSettings.jump_threshold`). |
| `_game_restart()` | OK on the remote. Clears `ui` and calls `_game_start()` by default. |
| `player_in_view()` | False while the framing hints ask the player to move. |
| `waiting_for_player()` | True while the player is out of view, or the phone went silent during a round a person started. Pause timers on it. |
| `begin_round()` | Call when a round starts; remembers whether a person (not the recording) plays it. |
| `restart_if_player_arrived()` | Call each frame; restarts the round when the phone connects during a recording round. |
| `stage.body_offset`, `stage.player_offset` | Avatar and player position in meters (see AGENT.md). |
| `stage.hand_screen_positions()` | The avatar's hands on screen, 0..1. |
| `stage.left_grip`, `stage.hand_closed`, `grip_changed` | Hand closing, from the finger tracking. |

## Per-game settings

`motion` is a `BodyMotionSettings` resource. Save one as `tv/games/<name>/motion.tres` and turn off what the game should not use, e.g. `move_depth = false`. Leaving `motion` null keeps the stage defaults.

Turn off the framing hints with `show_framing_hints = false` in `motion`, and the debug HUD with `show_debug_hud = false`.

## Example: Härma posen

`tv/games/copy_pose/`: a stick figure shows a pose, the player copies it with the arms and holds it for 0.6 s to score. Eight poses per round, six seconds each, then a new round. `PoseMatcher` compares arm segment angles seen from the front; `CopyPoseRound` holds the rules.

## Example: Fånga stjärnorna

`tv/games/catch_stars/`: stars fall from the top and the player catches them with the avatar's hands for one minute. Shows how to use `stage.hand_screen_positions()` and sideways movement. Rules in `StarRound`.

## Best scores

`best_score()` and `save_best(score)` keep one record per game title in `user://prefs.cfg`. Use `save_round_best(score)` at the end of a round: it saves only when a person played the round, never for the recording or a demo.

## Example: Hoppa över stockarna

`tv/games/jump_logs/`: logs roll along the floor towards the avatar and the player jumps over them. Three misses end the round and the logs speed up as you go. Shows `_game_jump()`, `stage.player_offset.y` and 3D objects added to the stage. Rules in `JumpRound`.

## Example: Spring! (first-person runner)

`tv/games/runner/`: an endless runner seen through the player's eyes, in the style of classic lane runners. Run on the spot to go faster (step cadence), jump over hurdles, duck under bars, step or lean sideways to change lane and punch crates. Coins, gems, hearts (extra life), magnets and stars (5 s turbo: top speed, x3, smash through everything); three lives; top five saved. Shows `hide_stage` (own world and camera, avatar and floor hidden) and `stage.world` (own environment).

- `RunnerCourse`: rules (lanes, obstacles, pickups, speed, difficulty ramp, score). No nodes.
- `RunnerGestures`: body to controls. Steps are knees passing each other; jump is `player_offset.y`; duck is nose-to-ankle height under 82 % of standing; lane is sideways step plus shoulder lean; punch is a nearly straight arm with a fast wrist.
- `RunnerAutopilot`: simulated player. Plays the demo when no phone is live and drives the tests (it must finish 150 s without a hit, which also checks that every row can be passed).
- `runner_view.gd` (3D, camera, effects), `runner_hud.gd`, `RunnerSfx` (synthesized sounds and music).
- Keyboard on a computer: A/D lane, W/Space jump, S duck, E punch, Shift sprint.
- `tools/capture_runner.gd` saves screenshots of the demo (see the file for the command).
