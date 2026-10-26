class_name JumpRound
extends RefCounted
## Rules for "Hoppa över stockarna": logs roll towards the avatar along the floor and the
## player jumps over them. Three misses end the round. Positions are meters along x.

const START_X := 3.5
## A log hits unless the player is in the air while it is this close to the avatar.
const HIT_ZONE := 0.25
const START_SPEED := 1.6
const SPEED_STEP := 0.1
const MAX_SPEED := 3.5
const MIN_GAP := 1.6
const MAX_GAP := 3.2
const LIVES := 3

enum State { PLAYING, DONE }

var state := State.PLAYING
var score := 0
var lives := LIVES
var speed := START_SPEED
## x of each rolling log; they move towards -x.
var logs := PackedFloat32Array()
var _next_in := 1.0
var _rng := RandomNumberGenerator.new()
## Logs already judged while passing the avatar, by index offset.
var _judged := {}
var _spawned := 0
var _ids := PackedInt32Array()


func _init(seed_value := -1) -> void:
	if seed_value >= 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()


## Advances by dt. airborne is whether the player's feet are off the floor. paused freezes the
## round. Returns "cleared", "hit" or "".
func update(dt: float, airborne: bool, paused := false) -> String:
	if state == State.DONE or paused:
		return ""
	_next_in -= dt
	if _next_in <= 0.0:
		_next_in = _rng.randf_range(MIN_GAP, MAX_GAP) / speed * START_SPEED
		logs.append(START_X)
		_ids.append(_spawned)
		_spawned += 1
	var result := ""
	var kept_logs := PackedFloat32Array()
	var kept_ids := PackedInt32Array()
	for i in logs.size():
		var x := logs[i] - speed * dt
		var id := _ids[i]
		if absf(x) < HIT_ZONE and not airborne and not _judged.has(id):
			_judged[id] = true
			lives -= 1
			result = "hit"
		elif x < -HIT_ZONE and not _judged.has(id):
			_judged[id] = true
			score += 1
			speed = minf(speed + SPEED_STEP, MAX_SPEED)
			result = "cleared"
		if x > -START_X:
			kept_logs.append(x)
			kept_ids.append(id)
		else:
			_judged.erase(id)
	logs = kept_logs
	_ids = kept_ids
	if lives <= 0:
		state = State.DONE
	return result
