class_name BodyPlacement
extends RefCounted
## Where the player stands in the room, from the image landmarks in a pose packet.
##
## The ratio between a body segment in meters (world landmarks) and in the image gives the
## image scale at the player's distance, so sideways and vertical moves come out in meters
## without knowing the camera. Distance needs the camera's field of view.

const SCALE_SEGMENTS := [[11, 12], [11, 23], [12, 24], [23, 24]]
const HIPS := [23, 24]
const SHOULDERS := [11, 12]
## Ankles, heels and toes: the lowest visible one is the ground contact.
const FEET := [27, 28, 29, 30, 31, 32]
const MIN_VISIBILITY := 0.5
## How quickly the floor estimate rises again after it was pushed down (seconds).
const FLOOR_RISE_TIME := 1.0
const FLOOR_RISE_TIME_AIRBORNE := 4.0
const AIRBORNE_HEIGHT := 0.1
## Packets averaged to find the home distance after a reset.
const HOME_SAMPLES := 30

## Field of view along the long side of the camera frame, in degrees. Typical phone main
## cameras are about 65-70, front cameras about 75-80. Only affects forward/back.
var camera_fov := 65.0

## Sideways (person's left is +x, not mirrored), height off the floor, and forward towards
## the camera from the home distance. Meters.
var offset := Vector3.ZERO
## Distance from the camera in meters, 0 until known.
var distance := 0.0
var home_distance := 0.0
var has_data := false

var _floor := NAN
var _home_sum := 0.0
var _home_count := 0


## Forget the floor and home distance, e.g. when a new player steps in.
func reset() -> void:
	offset = Vector3.ZERO
	distance = 0.0
	home_distance = 0.0
	has_data = false
	_floor = NAN
	_home_sum = 0.0
	_home_count = 0


## dt is the time in seconds since the previous packet. Returns false if the packet has no
## usable image data, leaving the previous offset in place.
func update(packet: PosePacket, dt: float) -> bool:
	var image := packet.image_landmarks
	if image.size() < 33 or packet.image_aspect <= 0.0:
		return false
	var vis := packet.visibility

	var meters := 0.0
	var pixels := 0.0
	for seg in SCALE_SEGMENTS:
		if _visible(vis, seg):
			var world: Vector3 = packet.landmarks[seg[0]] - packet.landmarks[seg[1]]
			meters += Vector2(world.x, world.y).length()
			pixels += image[seg[0]].distance_to(image[seg[1]])
	if pixels < 0.01:
		return false
	# Meters per frame height at the player's distance.
	var scale := meters / pixels

	var anchor := HIPS if _visible(vis, HIPS) else SHOULDERS
	if not _visible(vis, anchor):
		return false
	var center := (image[anchor[0]] + image[anchor[1]]) * 0.5
	offset.x = (center.x - packet.image_aspect * 0.5) * scale

	var long_side := maxf(packet.image_aspect, 1.0)
	distance = scale * long_side / (2.0 * tan(deg_to_rad(camera_fov) * 0.5))
	if _home_count < HOME_SAMPLES:
		_home_sum += distance
		_home_count += 1
		home_distance = _home_sum / _home_count
	offset.z = home_distance - distance

	_update_height(image, vis, scale, dt)
	has_data = true
	return true


func _update_height(image: PackedVector2Array, vis: PackedFloat32Array, scale: float, dt: float) -> void:
	var lowest := -INF
	for i in FEET:
		if vis.size() <= i or vis[i] >= MIN_VISIBILITY:
			lowest = maxf(lowest, image[i].y)
	if lowest == -INF:
		offset.y = 0.0
		return
	# Height relative to the camera's axis. It barely changes with distance, so walking
	# forward or back does not look like a jump.
	var foot := (0.5 - lowest) * scale
	if is_nan(_floor) or foot < _floor or dt <= 0.0:
		_floor = foot if is_nan(_floor) or dt <= 0.0 else lerpf(_floor, foot, 0.5)
	else:
		var rise_time := FLOOR_RISE_TIME_AIRBORNE if foot - _floor > AIRBORNE_HEIGHT else FLOOR_RISE_TIME
		_floor = lerpf(_floor, foot, 1.0 - exp(-dt / rise_time))
	offset.y = maxf(foot - _floor, 0.0)


static func _visible(vis: PackedFloat32Array, indices: Array) -> bool:
	for i in indices:
		if vis.size() > i and vis[i] < MIN_VISIBILITY:
			return false
	return true
