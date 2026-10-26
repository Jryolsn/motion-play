class_name HandPose
extends RefCounted
## Finger bends from MediaPipe hand landmarks (21 points, Godot axes, see PosePacket).
## Only the bend of each joint is used, not the full 3D finger direction: at playing distance
## the landmarks are too rough for more, and bends alone carry fists, pointing and open hands.

const WRIST := 0
const LANDMARKS := 21
## Thumb, index, middle, ring, little: first landmark of each finger.
const FINGER_BASE := [1, 5, 9, 13, 17]
const MIN_BEND := -0.5
const MAX_BEND := 1.9
## Bend of a fully closed fist, summed over the two inner joints of a finger.
const FIST_BEND := 2.6


## Palm normal pointing out of the palm. `left` is the hand's own side.
static func palm_normal(
	wrist: Vector3, index_base: Vector3, little_base: Vector3, left: bool
) -> Vector3:
	var to_index := index_base - wrist
	var to_little := little_base - wrist
	return (to_little.cross(to_index) if left else to_index.cross(to_little)).normalized()


## Axis a finger curls around: positive angles turn it towards the palm.
static func curl_axis(finger: Vector3, normal: Vector3) -> Vector3:
	return finger.cross(normal).normalized()


## One Vector3 per finger (thumb first): bend in radians at its three bones, from the knuckle
## out. For the thumb that is (0, MCP, IP), for the others (MCP, PIP, DIP). Positive curls in.
static func bends(points: PackedVector3Array, left: bool) -> PackedVector3Array:
	var out := PackedVector3Array()
	if points.size() < LANDMARKS:
		return out
	var wrist := points[WRIST]
	var normal := palm_normal(wrist, points[5], points[17], left)
	for f in FINGER_BASE.size():
		var b: int = FINGER_BASE[f]
		if f == 0:
			var s0 := points[b + 1] - points[b]
			var s1 := points[b + 2] - points[b + 1]
			var s2 := points[b + 3] - points[b + 2]
			var axis := curl_axis(s0, normal)
			out.append(Vector3(0.0, bend(s0, s1, axis), bend(s1, s2, axis)))
		else:
			var s0 := points[b] - wrist
			var s1 := points[b + 1] - points[b]
			var s2 := points[b + 2] - points[b + 1]
			var s3 := points[b + 3] - points[b + 2]
			var axis := curl_axis(s1, normal)
			out.append(Vector3(bend(s0, s1, axis), bend(s1, s2, axis), bend(s2, s3, axis)))
	return out


## How closed the hand is, 0 open to 1 fist, from the four fingers (not the thumb).
static func grip(finger_bends: PackedVector3Array) -> float:
	if finger_bends.size() < 5:
		return 0.0
	var sum := 0.0
	for f in range(1, 5):
		sum += finger_bends[f].x + finger_bends[f].y
	return clampf(sum / (4.0 * FIST_BEND), 0.0, 1.0)


## Bend from one segment to the next around axis. Sideways spread is left out.
static func bend(from: Vector3, to: Vector3, axis: Vector3) -> float:
	from -= axis * from.dot(axis)
	to -= axis * to.dot(axis)
	if from.is_zero_approx() or to.is_zero_approx() or axis.is_zero_approx():
		return 0.0
	return clampf(from.signed_angle_to(to, axis), MIN_BEND, MAX_BEND)
