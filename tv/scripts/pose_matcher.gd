class_name PoseMatcher
extends RefCounted
## Compares the arms of a pose with a target pose, seen from the front as on the TV.
##
## A target is four angles in degrees, one per arm segment in SEGMENTS order: 0 points to
## the right of the screen, 90 up, -90 down, 180 to the left.

## Upper arm and forearm of the arm on the screen's left, then the screen's right.
const SEGMENTS := [[12, 14], [14, 16], [11, 13], [13, 15]]
const MIN_VISIBILITY := 0.5
## Segments shorter than this share of their length (seen from the front) point mostly at
## the camera, so their angle says little and they are skipped.
const MIN_FRONT_SHARE := 0.35


## Angle of each segment in degrees, NAN where it can't be seen.
static func segment_angles(points: PackedVector3Array, visibility := PackedFloat32Array()) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for seg in SEGMENTS:
		var from: Vector3 = points[seg[0]]
		var to: Vector3 = points[seg[1]]
		var d := to - from
		var flat := Vector2(d.x, d.y)
		var hidden: bool = visibility.size() > seg[1] and (
			visibility[seg[0]] < MIN_VISIBILITY or visibility[seg[1]] < MIN_VISIBILITY
		)
		if hidden or d.length() < 0.001 or flat.length() < d.length() * MIN_FRONT_SHARE:
			out.append(NAN)
		else:
			out.append(rad_to_deg(atan2(flat.y, flat.x)))
	return out


## Largest angle between a segment and its target, in degrees. 180 if nothing is visible
## or if one arm can't be judged at all.
static func error(points: PackedVector3Array, visibility: PackedFloat32Array, target: Array) -> float:
	var errors := segment_errors(points, visibility, target)
	for arm in 2:
		if is_nan(errors[arm * 2]) and is_nan(errors[arm * 2 + 1]):
			return 180.0
	var worst := -1.0
	for e in errors:
		if not is_nan(e):
			worst = maxf(worst, e)
	return 180.0 if worst < 0.0 else worst


## Angle between each segment and its target in degrees, NAN where it can't be seen.
static func segment_errors(points: PackedVector3Array, visibility: PackedFloat32Array, target: Array) -> PackedFloat32Array:
	var angles := segment_angles(points, visibility)
	var out := PackedFloat32Array()
	for i in angles.size():
		if is_nan(angles[i]):
			out.append(NAN)
		else:
			out.append(rad_to_deg(absf(angle_difference(deg_to_rad(angles[i]), deg_to_rad(target[i])))))
	return out


## Points for a pose with the given segment angles, for tests and the target figure.
static func points_for(target: Array, upper := 0.3, fore := 0.25) -> PackedVector3Array:
	var points := PackedVector3Array()
	points.resize(33)
	points[12] = Vector3(-0.18, 1.4, 0)
	points[11] = Vector3(0.18, 1.4, 0)
	points[24] = Vector3(-0.1, 0.9, 0)
	points[23] = Vector3(0.1, 0.9, 0)
	points[0] = Vector3(0, 1.6, 0)
	for side in 2:
		var shoulder := 12 if side == 0 else 11
		var elbow := 14 if side == 0 else 13
		var wrist := 16 if side == 0 else 15
		points[elbow] = points[shoulder] + _dir(target[side * 2]) * upper
		points[wrist] = points[elbow] + _dir(target[side * 2 + 1]) * fore
	return points


static func _dir(degrees: float) -> Vector3:
	var r := deg_to_rad(degrees)
	return Vector3(cos(r), sin(r), 0)
