class_name RunnerGestures
extends RefCounted
## Turns the player's body into runner controls: running in place (step cadence), jumping,
## ducking, stepping or leaning sideways for lanes, and punching.
##
## Points are as the stage passes them to games (MotionGame._game_pose): meters, origin
## between the hips, x to the screen's right, y up, +z towards the viewer, mirrored.
## offset is the stage's player_offset (x to the player's left, y feet off the floor).

const NOSE := 0
const SHOULDERS := [11, 12]
const ELBOWS := [13, 14]
const WRISTS := [15, 16]
const HIPS := [23, 24]
const KNEES := [25, 26]
const ANKLES := [27, 28]
const MIN_VISIBILITY := 0.5

## A step is a knee rising above the other by this share of the thigh length.
const STEP_THRESHOLD := 0.14
## Steps per second for run 0 (walking on the spot) and run 1 (sprinting).
const CADENCE_WALK := 1.2
const CADENCE_SPRINT := 3.6
## Steps used for the cadence, and how soon the cadence starts falling without steps.
const STEP_WINDOW := 5
const STEP_TIMEOUT := 0.6
## Feet off the floor in meters to start and end a jump.
const JUMP_ON := 0.1
const JUMP_OFF := 0.04
## Nose to lowest ankle below this share of the standing height is a duck.
const DUCK_ON := 0.82
const DUCK_OFF := 0.88
## Meters sideways (step plus lean) from home to the next lane, and the lane hysteresis.
const LANE_STEP := 0.35
const LANE_HYSTERESIS := 0.05
## Shoulders leaning over the hips count this many times a step.
const LEAN_GAIN := 2.0
## Seconds for home to follow the player while in the middle lane.
const HOME_DRIFT_S := 8.0
## A punch: the arm nearly straight and the wrist moving fast.
const PUNCH_EXTENSION := 0.8
const PUNCH_RELEASE := 0.7
const PUNCH_SPEED := 1.6
const PUNCH_COOLDOWN := 0.35

var controls := RunnerControls.new()
## Steps per second.
var cadence := 0.0
## Sideways from home in meters, screen right positive.
var lateral := 0.0
## Which gestures fired lately, for the HUD.
var ducking := false
var in_air := false
## Current height over standing height (duck below DUCK_ON), for the HUD's debug line.
var height_ratio := 1.0

var _time := 0.0
var _step_side := 0
var _step_times: Array[float] = []
var _home_x := NAN
var _stand_height := 0.0
var _arm_len: Array[float] = [0.0, 0.0]
var _prev_wrist: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _has_prev := false
var _extended: Array[bool] = [false, false]
var _punch_cool := 0.0


## Take the player's current place as home (middle lane) and relearn the standing height.
func recenter() -> void:
	_home_x = NAN
	_stand_height = 0.0
	controls.lane = 0


## Call for each pose. Returns the controls; one-frame flags stay set until consume().
func update(points: PackedVector3Array, vis: PackedFloat32Array, offset: Vector3, dt: float) -> RunnerControls:
	if points.size() < 33:
		return controls
	_time += dt
	_update_steps(points, vis, dt)
	_update_jump(offset)
	_update_duck(points, vis, dt)
	_update_lane(points, offset, dt)
	_update_punch(points, vis, dt)
	return controls


func _update_steps(points: PackedVector3Array, vis: PackedFloat32Array, _dt: float) -> void:
	if not _visible(vis, KNEES) or not _visible(vis, HIPS):
		_decay_cadence()
		return
	var thigh := (points[HIPS[0]].distance_to(points[KNEES[0]])
		+ points[HIPS[1]].distance_to(points[KNEES[1]])) * 0.5
	if thigh < 0.05:
		return
	var lift := (points[KNEES[0]].y - points[KNEES[1]].y) / thigh
	var side := 1 if lift > STEP_THRESHOLD else -1 if lift < -STEP_THRESHOLD else 0
	if side != 0 and side != _step_side:
		_step_side = side
		controls.step = true
		_step_times.append(_time)
		if _step_times.size() > STEP_WINDOW:
			_step_times.pop_front()
		if _step_times.size() >= 2:
			var span := _step_times[-1] - _step_times[0]
			if span > 0.0:
				cadence = (_step_times.size() - 1) / span
	_decay_cadence()


func _decay_cadence() -> void:
	if _step_times.is_empty():
		cadence = 0.0
	else:
		var since := _time - _step_times[-1]
		if since > STEP_TIMEOUT:
			# Slow down as if the next step were just about to come.
			cadence = minf(cadence, 1.0 / since)
			if since > 1.5:
				cadence = 0.0
				_step_times.clear()
	controls.run = clampf((cadence - CADENCE_WALK) / (CADENCE_SPRINT - CADENCE_WALK), 0.0, 1.0)


func _update_jump(offset: Vector3) -> void:
	if not in_air and offset.y > JUMP_ON:
		in_air = true
		controls.jump = true
	elif in_air and offset.y < JUMP_OFF:
		in_air = false


func _update_duck(points: PackedVector3Array, vis: PackedFloat32Array, dt: float) -> void:
	var visible_ankles := ANKLES.filter(func(i: int) -> bool: return vis.size() <= i or vis[i] >= MIN_VISIBILITY)
	if visible_ankles.is_empty():
		return
	var lowest := INF
	for i in visible_ankles:
		lowest = minf(lowest, points[i].y)
	var height := points[NOSE].y - lowest
	if height <= 0.1:
		return
	if _stand_height <= 0.0 or height > _stand_height:
		_stand_height = height if _stand_height <= 0.0 else lerpf(_stand_height, height, 0.3)
	elif not ducking:
		_stand_height = lerpf(_stand_height, height, 1.0 - exp(-dt / 20.0))
	var ratio := height / _stand_height
	height_ratio = ratio
	if not ducking and ratio < DUCK_ON:
		ducking = true
	elif ducking and ratio > DUCK_OFF:
		ducking = false
	controls.duck = ducking


func _update_lane(points: PackedVector3Array, offset: Vector3, dt: float) -> void:
	var x := -offset.x
	if is_nan(_home_x):
		_home_x = x
	# In the middle lane home follows the player slowly, so drifting in the room
	# doesn't end up in a side lane.
	if controls.lane == 0:
		_home_x = lerpf(_home_x, x, 1.0 - exp(-dt / HOME_DRIFT_S))
	var lean := (points[SHOULDERS[0]].x + points[SHOULDERS[1]].x
		- points[HIPS[0]].x - points[HIPS[1]].x) * 0.5
	lateral = x - _home_x + lean * LEAN_GAIN
	var lane := controls.lane
	for i in 2:
		var center := lane * LANE_STEP
		if lateral > center + LANE_STEP * 0.5 + LANE_HYSTERESIS:
			lane = mini(lane + 1, 1)
		elif lateral < center - LANE_STEP * 0.5 - LANE_HYSTERESIS:
			lane = maxi(lane - 1, -1)
	controls.lane = lane


func _update_punch(points: PackedVector3Array, vis: PackedFloat32Array, dt: float) -> void:
	_punch_cool = maxf(_punch_cool - dt, 0.0)
	var hip_y := (points[HIPS[0]].y + points[HIPS[1]].y) * 0.5
	for s in 2:
		var shoulder := points[SHOULDERS[s]]
		var elbow := points[ELBOWS[s]]
		var wrist := points[WRISTS[s]]
		var arm := shoulder.distance_to(elbow) + elbow.distance_to(wrist)
		_arm_len[s] = maxf(_arm_len[s] * 0.999, arm)
		var speed := 0.0
		if _has_prev and dt > 0.0:
			speed = wrist.distance_to(_prev_wrist[s]) / dt
		_prev_wrist[s] = wrist
		if not _visible(vis, [SHOULDERS[s], ELBOWS[s], WRISTS[s]]) or _arm_len[s] < 0.1:
			continue
		var extension: float = shoulder.distance_to(wrist) / _arm_len[s]
		if extension < PUNCH_RELEASE:
			_extended[s] = false
		var at_chest := wrist.y > hip_y + 0.1 and wrist.y < points[NOSE].y + 0.15
		if not _extended[s] and extension > PUNCH_EXTENSION and speed > PUNCH_SPEED and at_chest:
			_extended[s] = true
			if _punch_cool <= 0.0:
				controls.punch = true
				_punch_cool = PUNCH_COOLDOWN
	_has_prev = true


static func _visible(vis: PackedFloat32Array, indices: Array) -> bool:
	for i in indices:
		if vis.size() > i and vis[i] < MIN_VISIBILITY:
			return false
	return true
