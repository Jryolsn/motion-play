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
## Seconds without a step (or a jump or duck) before the player counts as stopped.
const COAST_S := 1.5
## Feet off the floor in meters to start and end a jump.
const JUMP_ON := 0.1
const JUMP_OFF := 0.04
## While running the body bounces up to ~0.13 m and real jumps reach 0.3-0.56 m (recorded).
const JUMP_ON_RUNNING := 0.15
## Nose to lowest ankle below this share of the standing height is a duck.
const DUCK_ON := 0.82
const DUCK_OFF := 0.88
## Meters sideways (step plus lean) from home to the next lane, and the lane hysteresis.
const LANE_STEP := 0.35
const LANE_HYSTERESIS := 0.05
## Shoulders leaning over the hips count this many times a step.
const LEAN_GAIN := 2.0
## With the camera frame, steps come from one leg (knee plus foot) rising above the other, in
## torso lengths (shoulders to hips) in the image. A step is a swing past this.
const STEP_IMAGE_THRESHOLD := 0.15
## How high the legs swing sets the speed, not the cadence: recorded on the TV 2026-11-07,
## calm and fast running both had ~2.7 steps/s, but the swing was ~0.33 vs ~1.0 torso lengths
## (fast running kicks the heels up). Swing for run 0 and run 1:
const SWING_JOG := 0.15
const SWING_SPRINT := 1.0
const SWING_STEPS := 4
## Share of the speed from the swing; the rest from the cadence (CADENCE_SLOW..CADENCE_FAST).
const SWING_SHARE := 0.65
const CADENCE_SLOW := 1.5
const CADENCE_FAST := 4.0
## With the camera frame the lane is where the hips are: -1 at the frame's left edge, 1 at the
## right (as the player sees it). Middle lane inside LANE_ZONE, grass beyond GRASS_ZONE.
const LANE_ZONE := 0.22
const GRASS_ZONE := 0.6
const ZONE_HYSTERESIS := 0.04
## Seconds for home to follow the player while in the middle lane.
const HOME_DRIFT_S := 8.0
## A punch: the arm nearly straight and the wrist moving fast.
## Recorded on the TV (lite model, 3D points): the guard is ~0.67 of the arm, a straight
## punch at the camera 0.85-0.95, but the wrist speed often stays under 2 m/s. So a punch is
## the arm straightening by PUNCH_RISE from the recent guard, not speed.
const PUNCH_EXTENSION := 0.82
const PUNCH_RISE := 0.1
const PUNCH_WINDOW_S := 0.3
const PUNCH_RELEASE := 0.75
const PUNCH_COOLDOWN := 0.25
## A punch at the camera keeps the wrist in front of the shoulder (z) and, in the image, close
## to it; arms swinging while running reach far from the shoulder in the image.
const PUNCH_FORWARD := 0.25
const PUNCH_IMAGE_REACH := 0.5

var controls := RunnerControls.new()
## Steps per second.
var cadence := 0.0
## Sideways from home in meters, screen right positive; with the camera frame, the hips'
## place in it from -1 (left edge) to 1 (right edge).
var lateral := 0.0
## True when lanes come from the place in the camera frame.
var framed := false
## Average leg swing of the last steps, in torso lengths (camera frame only).
var swing := 0.0
## Which gestures fired lately, for the HUD.
var ducking := false
var in_air := false
## Current height over standing height (duck below DUCK_ON), for the HUD's debug line.
var height_ratio := 1.0

var _time := 0.0
var _step_side := 0
var _step_times: Array[float] = []
var _active_at := -INF
var _swing_peak := 0.0
var _swings: Array[float] = []
var _home_x := NAN
var _stand_height := 0.0
var _arm_len: Array[float] = [0.0, 0.0]
var _extended: Array[bool] = [false, false]
var _ext_low: Array[float] = [1.0, 1.0]
var _punch_cool := 0.0


## Take the player's current place as home (middle lane) and relearn the standing height.
func recenter() -> void:
	_home_x = NAN
	_stand_height = 0.0
	controls.lane = 0


## Call for each pose. Returns the controls; one-frame flags stay set until consume().
## image and aspect are the packet's image landmarks (x in frame heights, not mirrored);
## without them steps and lanes fall back to the 3D points.
func update(points: PackedVector3Array, vis: PackedFloat32Array, offset: Vector3, dt: float,
		image := PackedVector2Array(), aspect := 0.0) -> RunnerControls:
	if points.size() < 33:
		return controls
	_time += dt
	framed = image.size() >= 33 and aspect > 0.0
	if framed:
		_update_image_steps(image, vis)
	else:
		_update_steps(points, vis, dt)
	_update_jump(offset)
	_update_duck(points, vis, dt)
	if framed:
		_update_zone(image, aspect)
	else:
		controls.grass = false
		_update_lane(points, offset, dt)
	_update_punch(points, vis, dt, image if framed else PackedVector2Array())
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
	_count_step(1 if lift > STEP_THRESHOLD else -1 if lift < -STEP_THRESHOLD else 0)


func _update_image_steps(image: PackedVector2Array, vis: PackedFloat32Array) -> void:
	if not _visible(vis, KNEES) or not _visible(vis, HIPS) or not _visible(vis, SHOULDERS):
		_decay_cadence()
		return
	var torso := ((image[SHOULDERS[0]] + image[SHOULDERS[1]]) - (image[HIPS[0]] + image[HIPS[1]])).length() * 0.5
	if torso < 0.02:
		return
	# Image y grows downwards, so the raised leg has the smaller y.
	var lift := image[KNEES[1]].y - image[KNEES[0]].y
	if _visible(vis, ANKLES):
		lift += image[ANKLES[1]].y - image[ANKLES[0]].y
	lift /= torso
	_swing_peak = maxf(_swing_peak, absf(lift))
	var side := 1 if lift > STEP_IMAGE_THRESHOLD else -1 if lift < -STEP_IMAGE_THRESHOLD else 0
	if side != 0 and side != _step_side:
		_swings.append(_swing_peak)
		_swing_peak = 0.0
		if _swings.size() > SWING_STEPS:
			_swings.pop_front()
		var total := 0.0
		for v in _swings:
			total += v
		swing = total / _swings.size()
	_count_step(side)


func _count_step(side: int) -> void:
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


func _update_zone(image: PackedVector2Array, aspect: float) -> void:
	# The frame is not mirrored: its left edge is the player's right.
	var u := (image[HIPS[0]].x + image[HIPS[1]].x) * 0.5 / aspect
	lateral = (0.5 - u) * 2.0
	var side := 1 if lateral > 0.0 else -1
	var dist := absf(lateral)
	var lane := controls.lane
	var h := ZONE_HYSTERESIS if lane != 0 else -ZONE_HYSTERESIS
	controls.lane = side if dist > LANE_ZONE - h else 0
	var gh := ZONE_HYSTERESIS if controls.grass else -ZONE_HYSTERESIS
	controls.grass = dist > GRASS_ZONE - gh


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
	if framed:
		if _step_times.is_empty():
			swing = 0.0
			_swings.clear()
		# Fades with the cadence when the steps stop.
		var swing_part := clampf((swing - SWING_JOG) / (SWING_SPRINT - SWING_JOG), 0.0, 1.0)
		var cadence_part := clampf((cadence - CADENCE_SLOW) / (CADENCE_FAST - CADENCE_SLOW), 0.0, 1.0)
		controls.run = (SWING_SHARE * swing_part + (1.0 - SWING_SHARE) * cadence_part) \
			* clampf(cadence / CADENCE_WALK, 0.0, 1.0)
	if not _step_times.is_empty():
		_active_at = maxf(_active_at, _step_times[-1])
	if in_air or ducking:
		_active_at = _time
	controls.stopped = _time - _active_at > COAST_S


func _update_jump(offset: Vector3) -> void:
	var running := not _step_times.is_empty() and _time - _step_times[-1] < STEP_TIMEOUT
	if not in_air and offset.y > (JUMP_ON_RUNNING if running else JUMP_ON):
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


func _update_punch(points: PackedVector3Array, vis: PackedFloat32Array, dt: float,
		image := PackedVector2Array()) -> void:
	var torso := 0.0
	if image.size() >= 33:
		torso = ((image[SHOULDERS[0]] + image[SHOULDERS[1]]) - (image[HIPS[0]] + image[HIPS[1]])).length() * 0.5
	_punch_cool = maxf(_punch_cool - dt, 0.0)
	var hip_y := (points[HIPS[0]].y + points[HIPS[1]].y) * 0.5
	var best_side := -1
	var best_rise := 0.0
	for s in 2:
		var shoulder := points[SHOULDERS[s]]
		var elbow := points[ELBOWS[s]]
		var wrist := points[WRISTS[s]]
		var arm := shoulder.distance_to(elbow) + elbow.distance_to(wrist)
		_arm_len[s] = maxf(_arm_len[s] * 0.999, arm)
		if not _visible(vis, [SHOULDERS[s], ELBOWS[s], WRISTS[s]]) or _arm_len[s] < 0.1:
			continue
		var extension: float = shoulder.distance_to(wrist) / _arm_len[s]
		# The guard (bent arm) recently seen: follows drops at once, rises slowly.
		if extension < _ext_low[s]:
			_ext_low[s] = extension
		else:
			_ext_low[s] = lerpf(_ext_low[s], extension, 1.0 - exp(-dt / PUNCH_WINDOW_S))
		if extension < PUNCH_RELEASE:
			_extended[s] = false
		var at_chest := wrist.y > hip_y + 0.1 and wrist.y < points[NOSE].y + 0.15
		var rise: float = extension - _ext_low[s]
		var forward := wrist.z - shoulder.z > PUNCH_FORWARD
		if torso > 0.02:
			forward = forward and (image[WRISTS[s]] - image[SHOULDERS[s]]).length() / torso < PUNCH_IMAGE_REACH
		if not _extended[s] and extension > PUNCH_EXTENSION and rise > PUNCH_RISE and at_chest and forward:
			_extended[s] = true
			if rise > best_rise:
				best_rise = rise
				best_side = s
	if best_side >= 0 and _punch_cool <= 0.0:
		controls.punch = true
		# Tested on the TV: index 0 shows on the right in first person.
		controls.punch_side = 1 if best_side == 0 else -1
		_punch_cool = PUNCH_COOLDOWN


static func _visible(vis: PackedFloat32Array, indices: Array) -> bool:
	for i in indices:
		if vis.size() > i and vis[i] < MIN_VISIBILITY:
			return false
	return true
