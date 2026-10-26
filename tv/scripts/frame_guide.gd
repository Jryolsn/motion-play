class_name FrameGuide
extends RefCounted
## Tells the player how to step into the phone camera's view: whole body in frame, not too
## close or far, roughly centered. Works on the image landmarks of a pose packet.

enum Hint { OK, NO_PLAYER, MOVE_BACK, SHOW_FEET, SHOW_HEAD, MOVE_CLOSER, STEP_LEFT, STEP_RIGHT }

const MESSAGES := {
	Hint.OK: "",
	Hint.NO_PLAYER: "Kliv in framför mobilen",
	Hint.MOVE_BACK: "Backa lite, du är för nära",
	Hint.SHOW_FEET: "Backa lite så att fötterna syns",
	Hint.SHOW_HEAD: "Backa lite så att huvudet syns",
	Hint.MOVE_CLOSER: "Gå lite närmare",
	Hint.STEP_LEFT: "Ta ett steg åt vänster",
	Hint.STEP_RIGHT: "Ta ett steg åt höger",
}

const MIN_VISIBILITY := 0.5
const HEAD := [0, 1, 2, 3, 4, 5, 6, 7, 8]
const TORSO := [11, 12, 23, 24]
const HIPS := [23, 24]
const FEET := [27, 28, 29, 30, 31, 32]
## Share of the frame kept free at the top and bottom edge.
const EDGE_MARGIN := 0.02
## Head to feet as a share of the frame height.
const MAX_BODY_HEIGHT := 0.92
const MIN_BODY_HEIGHT := 0.4
## Hips further from the center than this share of the frame width count as off-center.
const MAX_CENTER_OFFSET := 0.25
## A new hint shows after it has held this long, so short glitches don't flicker.
const HOLD_TIME := 0.5

## The hint currently shown.
var hint := Hint.NO_PLAYER
var _pending := Hint.NO_PLAYER
var _pending_time := 0.0


func reset() -> void:
	hint = Hint.NO_PLAYER
	_pending = Hint.NO_PLAYER
	_pending_time = 0.0


## dt is the time in seconds since the previous packet; 0 shows the new hint at once.
func update(packet: PosePacket, dt: float) -> Hint:
	var now := evaluate(packet)
	if now == hint:
		_pending = now
		_pending_time = 0.0
		return hint
	if now != _pending:
		_pending = now
		_pending_time = 0.0
	_pending_time += dt
	if dt <= 0.0 or _pending_time >= HOLD_TIME:
		hint = now
		_pending_time = 0.0
	return hint


func message() -> String:
	return MESSAGES[hint]


## The hint for one packet, without holding.
static func evaluate(packet: PosePacket) -> Hint:
	if packet == null:
		return Hint.NO_PLAYER
	var vis := packet.visibility
	if not _all_visible(vis, TORSO):
		return Hint.NO_PLAYER
	var image := packet.image_landmarks
	if image.size() < 33 or packet.image_aspect <= 0.0:
		# Old phone app without image landmarks: only the feet can be checked.
		return Hint.OK if _any_visible(vis, FEET) else Hint.SHOW_FEET

	var top := _min_y(image, vis, HEAD)
	var bottom := _max_y(image, vis, FEET)
	var head_ok := not is_nan(top) and top > EDGE_MARGIN
	var feet_ok := not is_nan(bottom) and bottom < 1.0 - EDGE_MARGIN
	if not head_ok and not feet_ok:
		return Hint.MOVE_BACK
	if not feet_ok:
		return Hint.SHOW_FEET
	if not head_ok:
		return Hint.SHOW_HEAD
	var height := bottom - top
	if height > MAX_BODY_HEIGHT:
		return Hint.MOVE_BACK
	if height < MIN_BODY_HEIGHT:
		return Hint.MOVE_CLOSER
	# The camera faces the player, so the left of the image is the player's right.
	var center := (image[HIPS[0]].x + image[HIPS[1]].x) * 0.5 / packet.image_aspect
	if center < 0.5 - MAX_CENTER_OFFSET:
		return Hint.STEP_LEFT
	if center > 0.5 + MAX_CENTER_OFFSET:
		return Hint.STEP_RIGHT
	return Hint.OK


static func _all_visible(vis: PackedFloat32Array, indices: Array) -> bool:
	for i in indices:
		if i >= vis.size() or vis[i] < MIN_VISIBILITY:
			return false
	return true


static func _any_visible(vis: PackedFloat32Array, indices: Array) -> bool:
	for i in indices:
		if i < vis.size() and vis[i] >= MIN_VISIBILITY:
			return true
	return false


static func _min_y(image: PackedVector2Array, vis: PackedFloat32Array, indices: Array) -> float:
	var out := NAN
	for i in indices:
		if vis[i] >= MIN_VISIBILITY and (is_nan(out) or image[i].y < out):
			out = image[i].y
	return out


static func _max_y(image: PackedVector2Array, vis: PackedFloat32Array, indices: Array) -> float:
	var out := NAN
	for i in indices:
		if vis[i] >= MIN_VISIBILITY and (is_nan(out) or image[i].y > out):
			out = image[i].y
	return out
