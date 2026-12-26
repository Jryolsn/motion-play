class_name FramingGuide
extends RefCounted
## Tells the player how to stand so the phone sees the whole body: back up, step closer or
## step sideways. Works from the image landmarks in a pose packet.

enum Hint { NONE, NO_BODY, BACK_UP, COME_CLOSER, STEP_LEFT, STEP_RIGHT }

const TEXTS := {
	Hint.NONE: "",
	Hint.NO_BODY: "Ställ dig framför telefonen",
	Hint.BACK_UP: "Backa lite så hela kroppen syns",
	Hint.COME_CLOSER: "Kom lite närmare",
	Hint.STEP_LEFT: "Ta ett steg åt vänster",
	Hint.STEP_RIGHT: "Ta ett steg åt höger",
}

const NOSE := 0
const SHOULDERS := [11, 12]
const HIPS := [23, 24]
const ANKLES := [27, 28]
const MIN_VISIBILITY := 0.5
## Margin to the frame edges, in frame heights.
const EDGE := 0.03
## Hips closer than this to a side edge, as a share of the frame width.
const SIDE_EDGE := 0.15
## Nose to ankles shorter than this share of the frame height means the player is far away.
const MIN_BODY_HEIGHT := 0.25
## A hint must hold this long before it shows or goes, so it does not flicker.
const HOLD_S := 0.6

## The hint currently shown.
var hint := Hint.NO_BODY
var _pending := Hint.NO_BODY
var _pending_s := 0.0


func text() -> String:
	return TEXTS[hint]


## dt is the time in seconds since the previous call.
func update(packet: PosePacket, dt: float) -> void:
	var now := evaluate(packet)
	if now != _pending:
		_pending = now
		_pending_s = 0.0
	_pending_s += dt
	if _pending_s >= HOLD_S or dt <= 0.0:
		hint = _pending


## No packets: the phone sends nothing while it sees nobody.
func set_no_body() -> void:
	hint = Hint.NO_BODY
	_pending = Hint.NO_BODY
	_pending_s = HOLD_S


## The hint for one packet, without the hold time.
static func evaluate(packet: PosePacket) -> Hint:
	if packet == null or packet.image_landmarks.size() < 33 or packet.image_aspect <= 0.0:
		return Hint.NO_BODY
	var image := packet.image_landmarks
	var vis := packet.visibility
	if not _visible(vis, SHOULDERS) or not _visible(vis, HIPS):
		return Hint.NO_BODY
	var head_out := not _visible(vis, [NOSE]) or image[NOSE].y < EDGE
	var feet_out := not _visible(vis, ANKLES) \
		or maxf(image[ANKLES[0]].y, image[ANKLES[1]].y) > 1.0 - EDGE
	if head_out or feet_out:
		return Hint.BACK_UP
	var feet_y := maxf(image[ANKLES[0]].y, image[ANKLES[1]].y)
	if feet_y - image[NOSE].y < MIN_BODY_HEIGHT:
		return Hint.COME_CLOSER
	# The frame is not mirrored: the image's left edge is the player's right.
	var hips_x := (image[HIPS[0]].x + image[HIPS[1]].x) * 0.5 / packet.image_aspect
	if hips_x < SIDE_EDGE:
		return Hint.STEP_LEFT
	if hips_x > 1.0 - SIDE_EDGE:
		return Hint.STEP_RIGHT
	return Hint.NONE


static func _visible(visibility: PackedFloat32Array, indices: Array) -> bool:
	for i in indices:
		if i >= visibility.size() or visibility[i] < MIN_VISIBILITY:
			return false
	return true
