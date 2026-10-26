class_name CopyPoseRound
extends RefCounted
## Rules for "Härma posen", without any nodes so they can be tested headless: show a pose,
## the player holds it for HOLD_TIME to score, or the pose times out.

const POSES := [
	{"name": "Armarna rakt upp", "angles": [90, 90, 90, 90]},
	{"name": "Armarna rakt ut", "angles": [180, 180, 0, 0]},
	{"name": "Armarna ner", "angles": [-90, -90, -90, -90]},
	{"name": "Gör ett V", "angles": [135, 135, 45, 45]},
	{"name": "Vänster arm upp", "angles": [90, 90, -90, -90]},
	{"name": "Höger arm upp", "angles": [-90, -90, 90, 90]},
	{"name": "Muskler!", "angles": [180, 90, 0, 90]},
	{"name": "En upp, en ut", "angles": [90, 90, 0, 0]},
	{"name": "Snett ner", "angles": [-135, -135, -45, -45]},
]

## Largest angle error per arm segment that still counts as a match, in degrees.
const MAX_ERROR := 30.0
const HOLD_TIME := 0.6
const POSE_TIME := 6.0
const ROUND_POSES := 8

enum State { PLAYING, DONE }

var state := State.PLAYING
var score := 0
## Index into POSES of the current pose.
var pose := 0
## Poses shown so far this round, including the current one.
var count := 1
var time_left := POSE_TIME
## 0..1 progress of holding the current pose.
var hold := 0.0
var _rng := RandomNumberGenerator.new()


func _init(seed_value := -1) -> void:
	if seed_value >= 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()
	pose = _rng.randi_range(0, POSES.size() - 1)


func target() -> Array:
	return POSES[pose]["angles"]


func pose_name() -> String:
	return POSES[pose]["name"]


## Advances time by dt with the current pose error in degrees. paused stops the clock, e.g.
## while the player is out of view. Returns "scored", "missed" or "". The round is over
## when state is DONE.
func update(error: float, dt: float, paused := false) -> String:
	if state == State.DONE or paused:
		return ""
	if error <= MAX_ERROR:
		hold += dt / HOLD_TIME
	else:
		hold = maxf(hold - dt / HOLD_TIME, 0.0)
	if hold >= 1.0:
		score += 1
		return _next("scored")
	time_left -= dt
	if time_left <= 0.0:
		return _next("missed")
	return ""


func _next(result: String) -> String:
	if count >= ROUND_POSES:
		state = State.DONE
		return result
	count += 1
	hold = 0.0
	time_left = POSE_TIME
	var previous := pose
	while pose == previous:
		pose = _rng.randi_range(0, POSES.size() - 1)
	return result
