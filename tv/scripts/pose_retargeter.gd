class_name PoseRetargeter
extends RefCounted
## Poses a humanoid Skeleton3D from MediaPipe world landmarks.
## Torso and head get a full orientation; limbs are aimed at the next joint (swing only).
## All math is in skeleton space, so it works whatever way the model faces.

const MIN_VISIBILITY := 0.5

const NOSE := 0
const LEFT_EAR := 7
const RIGHT_EAR := 8
const LEFT_SHOULDER := 11
const RIGHT_SHOULDER := 12
const LEFT_ELBOW := 13
const RIGHT_ELBOW := 14
const LEFT_WRIST := 15
const RIGHT_WRIST := 16
const LEFT_PINKY := 17
const RIGHT_PINKY := 18
const LEFT_INDEX := 19
const RIGHT_INDEX := 20
const LEFT_HIP := 23
const RIGHT_HIP := 24
const LEFT_KNEE := 25
const RIGHT_KNEE := 26
const LEFT_ANKLE := 27
const RIGHT_ANKLE := 28
const LEFT_FOOT_INDEX := 31
const RIGHT_FOOT_INDEX := 32

const MIRROR_PAIRS := [
	[1, 4], [2, 5], [3, 6], [7, 8], [9, 10], [11, 12], [13, 14], [15, 16],
	[17, 18], [19, 20], [21, 22], [23, 24], [25, 26], [27, 28], [29, 30], [31, 32],
]

## Bone, child bone that defines its aim axis, landmarks it starts at, landmarks it points to.
## Parents come before children.
const LIMBS := [
	["LeftUpperArm", "LeftLowerArm", [LEFT_SHOULDER], [LEFT_ELBOW]],
	["LeftLowerArm", "LeftHand", [LEFT_ELBOW], [LEFT_WRIST]],
	["LeftHand", "LeftMiddleProximal", [LEFT_WRIST], [LEFT_INDEX, LEFT_PINKY]],
	["RightUpperArm", "RightLowerArm", [RIGHT_SHOULDER], [RIGHT_ELBOW]],
	["RightLowerArm", "RightHand", [RIGHT_ELBOW], [RIGHT_WRIST]],
	["RightHand", "RightMiddleProximal", [RIGHT_WRIST], [RIGHT_INDEX, RIGHT_PINKY]],
	["LeftUpperLeg", "LeftLowerLeg", [LEFT_HIP], [LEFT_KNEE]],
	["LeftLowerLeg", "LeftFoot", [LEFT_KNEE], [LEFT_ANKLE]],
	["LeftFoot", "LeftToes", [LEFT_ANKLE], [LEFT_FOOT_INDEX]],
	["RightUpperLeg", "RightLowerLeg", [RIGHT_HIP], [RIGHT_KNEE]],
	["RightLowerLeg", "RightFoot", [RIGHT_KNEE], [RIGHT_ANKLE]],
	["RightFoot", "RightToes", [RIGHT_ANKLE], [RIGHT_FOOT_INDEX]],
]

## Godot humanoid profile names, then VRoid and Rigify (Quaternius) names as fallbacks.
const BONE_ALIASES := {
	"Hips": ["J_Bip_C_Hips", "DEF-hips"],
	"Spine": ["J_Bip_C_Spine", "DEF-spine.001"],
	"Chest": ["J_Bip_C_Chest", "DEF-spine.002"],
	"UpperChest": ["J_Bip_C_UpperChest", "DEF-spine.003"],
	"Neck": ["J_Bip_C_Neck", "DEF-neck"],
	"Head": ["J_Bip_C_Head", "DEF-head"],
	"LeftUpperArm": ["J_Bip_L_UpperArm", "DEF-upper_arm.L"],
	"LeftLowerArm": ["J_Bip_L_LowerArm", "DEF-forearm.L"],
	"LeftHand": ["J_Bip_L_Hand", "DEF-hand.L"],
	"LeftMiddleProximal": ["J_Bip_L_Middle1", "DEF-f_middle.01.L"],
	"LeftIndexProximal": ["J_Bip_L_Index1", "DEF-f_index.01.L"],
	"LeftLittleProximal": ["J_Bip_L_Little1", "DEF-f_pinky.01.L"],
	"RightUpperArm": ["J_Bip_R_UpperArm", "DEF-upper_arm.R"],
	"RightLowerArm": ["J_Bip_R_LowerArm", "DEF-forearm.R"],
	"RightHand": ["J_Bip_R_Hand", "DEF-hand.R"],
	"RightMiddleProximal": ["J_Bip_R_Middle1", "DEF-f_middle.01.R"],
	"RightIndexProximal": ["J_Bip_R_Index1", "DEF-f_index.01.R"],
	"RightLittleProximal": ["J_Bip_R_Little1", "DEF-f_pinky.01.R"],
	"LeftUpperLeg": ["J_Bip_L_UpperLeg", "DEF-thigh.L"],
	"LeftLowerLeg": ["J_Bip_L_LowerLeg", "DEF-shin.L"],
	"LeftFoot": ["J_Bip_L_Foot", "DEF-foot.L"],
	"LeftToes": ["J_Bip_L_ToeBase", "DEF-toe.L"],
	"RightUpperLeg": ["J_Bip_R_UpperLeg", "DEF-thigh.R"],
	"RightLowerLeg": ["J_Bip_R_LowerLeg", "DEF-shin.R"],
	"RightFoot": ["J_Bip_R_Foot", "DEF-foot.R"],
	"RightToes": ["J_Bip_R_ToeBase", "DEF-toe.R"],
}

## Upper limbs whose twist follows the bend of the joint below: bone, the landmarks at the
## start, middle and end of the limb, and the way the middle joint points at rest
## (knees forward, elbows back). Without this the twist is arbitrary and knees can fold inward.
const POLES := [
	["LeftUpperLeg", LEFT_HIP, LEFT_KNEE, LEFT_ANKLE, 1.0],
	["RightUpperLeg", RIGHT_HIP, RIGHT_KNEE, RIGHT_ANKLE, 1.0],
	["LeftUpperArm", LEFT_SHOULDER, LEFT_ELBOW, LEFT_WRIST, -1.0],
	["RightUpperArm", RIGHT_SHOULDER, RIGHT_ELBOW, RIGHT_WRIST, -1.0],
]
## Bend (joint offset from the straight line, relative to upper limb length) below which the
## landmarks cannot tell the twist, and above which they are trusted fully.
const MIN_BEND := 0.08
const FULL_BEND := 0.25
const LEG_BONES := [
	"LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot"
]

## Finger bones per finger (thumb first), three each from the knuckle out, as Godot humanoid,
## VRoid and Rigify names. "%s" is Left/Right in the first, L/R in the others.
const FINGER_BONES := [
	[["%sThumbMetacarpal", "%sThumbProximal", "%sThumbDistal"],
		["J_Bip_%s_Thumb1", "J_Bip_%s_Thumb2", "J_Bip_%s_Thumb3"],
		["DEF-thumb.01.%s", "DEF-thumb.02.%s", "DEF-thumb.03.%s"]],
	[["%sIndexProximal", "%sIndexIntermediate", "%sIndexDistal"],
		["J_Bip_%s_Index1", "J_Bip_%s_Index2", "J_Bip_%s_Index3"],
		["DEF-f_index.01.%s", "DEF-f_index.02.%s", "DEF-f_index.03.%s"]],
	[["%sMiddleProximal", "%sMiddleIntermediate", "%sMiddleDistal"],
		["J_Bip_%s_Middle1", "J_Bip_%s_Middle2", "J_Bip_%s_Middle3"],
		["DEF-f_middle.01.%s", "DEF-f_middle.02.%s", "DEF-f_middle.03.%s"]],
	[["%sRingProximal", "%sRingIntermediate", "%sRingDistal"],
		["J_Bip_%s_Ring1", "J_Bip_%s_Ring2", "J_Bip_%s_Ring3"],
		["DEF-f_ring.01.%s", "DEF-f_ring.02.%s", "DEF-f_ring.03.%s"]],
	[["%sLittleProximal", "%sLittleIntermediate", "%sLittleDistal"],
		["J_Bip_%s_Little1", "J_Bip_%s_Little2", "J_Bip_%s_Little3"],
		["DEF-f_pinky.01.%s", "DEF-f_pinky.02.%s", "DEF-f_pinky.03.%s"]],
]

const REQUIRED_BONES := ["Hips", "LeftUpperArm", "RightUpperArm", "LeftUpperLeg", "RightUpperLeg"]

var skeleton: Skeleton3D
var _bones := {}
## Columns: the avatar's left, up and forward in skeleton space at rest.
var _body_rest := Basis.IDENTITY
var _rest_foot_height := 0.0
## Bone name -> the joint's pointing direction at rest, in that bone's local space.
var _pole_local := {}
## "Left"/"Right" -> per finger and bone: [bone index, curl axis in the bone's local space,
## bend at rest]. Missing if the avatar lacks any finger bone on that side.
var _fingers := {}


func _init(p_skeleton: Skeleton3D) -> void:
	skeleton = p_skeleton
	for bone_name in BONE_ALIASES:
		var idx := find_bone(skeleton, bone_name)
		if idx >= 0:
			_bones[bone_name] = idx
	for side in ["Left", "Right"]:
		_setup_fingers(side)
	if not is_valid():
		return
	_body_rest = _frame(
		_rest_position("LeftUpperLeg") - _rest_position("RightUpperLeg"),
		(_rest_position("LeftUpperArm") + _rest_position("RightUpperArm")) * 0.5
			- _rest_position("Hips")
	)
	_rest_foot_height = _foot_height()
	for pole in POLES:
		if _bones.has(pole[0]):
			var rest := skeleton.get_bone_global_rest(_bones[pole[0]]).basis.get_rotation_quaternion()
			_pole_local[pole[0]] = rest.inverse() * (_body_rest.z * pole[4])


static func find_bone(p_skeleton: Skeleton3D, bone_name: String) -> int:
	var idx := p_skeleton.find_bone(bone_name)
	for alias in BONE_ALIASES.get(bone_name, []):
		if idx >= 0:
			break
		idx = p_skeleton.find_bone(alias)
	return idx


func is_valid() -> bool:
	for bone_name in REQUIRED_BONES:
		if not _bones.has(bone_name):
			return false
	return true


func missing_bones() -> PackedStringArray:
	var missing := PackedStringArray()
	for bone_name in BONE_ALIASES:
		if not _bones.has(bone_name):
			missing.append(bone_name)
	return missing


## The avatar's forward direction at rest, in skeleton space.
func rest_forward() -> Vector3:
	return _body_rest.z


func rest_left() -> Vector3:
	return _body_rest.x


## Swaps left and right and flips x, so the avatar moves like a mirror image.
static func mirrored(points: PackedVector3Array) -> PackedVector3Array:
	var out := points.duplicate()
	for i in out.size():
		out[i].x = -out[i].x
	for pair in MIRROR_PAIRS:
		if pair[1] < out.size():
			var a: Vector3 = out[pair[0]]
			out[pair[0]] = out[pair[1]]
			out[pair[1]] = a
	return out


static func mirrored_visibility(visibility: PackedFloat32Array) -> PackedFloat32Array:
	var out := visibility.duplicate()
	for pair in MIRROR_PAIRS:
		if pair[1] < out.size():
			var a: float = out[pair[0]]
			out[pair[0]] = out[pair[1]]
			out[pair[1]] = a
	return out


## Turns the whole pose about the vertical axis so the body faces the camera.
static func facing_camera(points: PackedVector3Array) -> PackedVector3Array:
	if points.size() < 33:
		return points
	var across := points[LEFT_HIP] - points[RIGHT_HIP] + points[LEFT_SHOULDER] - points[RIGHT_SHOULDER]
	var turn := Basis(Vector3.UP, atan2(across.z, across.x))
	var out := PackedVector3Array()
	out.resize(points.size())
	for i in points.size():
		out[i] = turn * points[i]
	return out


## Landmarks in Godot axes (see PosePacket), converted here to skeleton space.
func apply(landmarks: PackedVector3Array, visibility: PackedFloat32Array) -> void:
	if not is_valid() or landmarks.size() < 33:
		return
	var lm := PackedVector3Array()
	lm.resize(landmarks.size())
	for i in landmarks.size():
		lm[i] = _body_rest * landmarks[i]

	# Without shoulders there is nothing to anchor the body to: keep the last pose.
	if not _visible(visibility, [LEFT_SHOULDER, RIGHT_SHOULDER]):
		return
	var hips_mid := (lm[LEFT_HIP] + lm[RIGHT_HIP]) * 0.5
	var shoulders_mid := (lm[LEFT_SHOULDER] + lm[RIGHT_SHOULDER]) * 0.5
	var torso_up := shoulders_mid - hips_mid
	# Hips out of view, or a torso tipped past ~60 degrees (bad landmarks while walking into
	# the frame): stand the body upright instead of tipping the avatar over.
	var hips_ok := _visible(visibility, [LEFT_HIP, RIGHT_HIP]) \
		and torso_up.normalized().dot(_body_rest.y) > 0.5
	if not hips_ok:
		torso_up = _body_rest.y
	var rest_inverse := _body_rest.inverse()
	var hips_turn := Quaternion.IDENTITY
	if hips_ok:
		hips_turn = Quaternion(_frame(lm[LEFT_HIP] - lm[RIGHT_HIP], torso_up) * rest_inverse)
	var chest_turn := Quaternion(
		_frame(lm[LEFT_SHOULDER] - lm[RIGHT_SHOULDER], torso_up) * rest_inverse
	)
	var head_turn := chest_turn
	if _visible(visibility, [NOSE, LEFT_EAR, RIGHT_EAR]):
		var ear_line := lm[LEFT_EAR] - lm[RIGHT_EAR]
		var face_forward := lm[NOSE] - (lm[LEFT_EAR] + lm[RIGHT_EAR]) * 0.5
		head_turn = Quaternion(_frame(ear_line, face_forward.cross(ear_line)) * rest_inverse)

	_turn("Hips", hips_turn)
	_turn("Spine", hips_turn.slerp(chest_turn, 0.5))
	_turn("Chest", chest_turn)
	_turn("UpperChest", chest_turn)
	_turn("Neck", chest_turn.slerp(head_turn, 0.5))
	_turn("Head", head_turn)

	# Legs out of view: stand straight rather than keep a stale or guessed pose.
	for side in [[LEFT_HIP, LEFT_KNEE, LEFT_ANKLE], [RIGHT_HIP, RIGHT_KNEE, RIGHT_ANKLE]]:
		if not _visible(visibility, side):
			for bone_name in LEG_BONES.slice(0, 3) if side[0] == LEFT_HIP else LEG_BONES.slice(3):
				_rest_rotation(bone_name)

	for limb in LIMBS:
		if _visible(visibility, limb[2]) and _visible(visibility, limb[3]):
			_aim(limb[0], limb[1], _average(lm, limb[2]), _average(lm, limb[3]))
			for pole in POLES:
				if pole[0] == limb[0] and _visible(visibility, pole.slice(1, 4)):
					var turn := hips_turn if pole[4] > 0.0 else chest_turn
					_twist_to_pole(
						pole[0], lm[pole[1]], lm[pole[2]], lm[pole[3]], turn * _body_rest.z * pole[4]
					)

	for side in [
		["Left", LEFT_WRIST, LEFT_INDEX, LEFT_PINKY], ["Right", RIGHT_WRIST, RIGHT_INDEX, RIGHT_PINKY]
	]:
		if _visible(visibility, side.slice(1)):
			_twist_hand(side[0], lm[side[2]] - lm[side[3]])

	_ground_feet()


func has_fingers(side: String) -> bool:
	return _fingers.has(side)


## Bends the avatar's fingers on `side` ("Left"/"Right", the avatar's own) to HandPose.bends,
## blended from rest by `weight` (0 = rest pose).
func apply_fingers(side: String, finger_bends: PackedVector3Array, weight := 1.0) -> void:
	if not _fingers.has(side):
		return
	var fingers: Array = _fingers[side]
	for f in fingers.size():
		for k in 3:
			var bone: Array = fingers[f][k]
			var idx: int = bone[0]
			var delta := 0.0
			if f < finger_bends.size():
				delta = (finger_bends[f][k] - bone[2]) * weight
			var rest := skeleton.get_bone_rest(idx).basis.get_rotation_quaternion()
			skeleton.set_bone_pose_rotation(idx, (rest * Quaternion(bone[1], delta)).normalized())


## Finds the finger bones and measures, in the rest pose, the same bends HandPose measures on
## the landmarks, so the avatar's own rest curl is not added on top.
func _setup_fingers(side: String) -> void:
	var hand := find_bone(skeleton, side + "Hand")
	if hand < 0:
		return
	var letter := side.substr(0, 1)
	var found := []
	for names in FINGER_BONES:
		var bones := PackedInt32Array()
		for k in 3:
			var idx := -1
			for i in names.size():
				if idx < 0:
					idx = skeleton.find_bone(names[i][k] % (side if i == 0 else letter))
			if idx < 0:
				return
			bones.append(idx)
		found.append(bones)
	var head := func(idx: int) -> Vector3: return skeleton.get_bone_global_rest(idx).origin
	var wrist: Vector3 = head.call(hand)
	var normal := HandPose.palm_normal(
		wrist, head.call(found[1][0]), head.call(found[4][0]), side == "Left"
	)
	var fingers := []
	for f in found.size():
		var h0: Vector3 = head.call(found[f][0])
		var h1: Vector3 = head.call(found[f][1])
		var h2: Vector3 = head.call(found[f][2])
		var axis := HandPose.curl_axis(h1 - h0, normal)
		var inner := HandPose.bend(h1 - h0, h2 - h1, axis)
		var rest_bends := Vector3(0.0, inner, 0.0) if f == 0 \
			else Vector3(HandPose.bend(h0 - wrist, h1 - h0, axis), inner, 0.0)
		var bones := []
		for k in 3:
			var idx: int = found[f][k]
			var rest := skeleton.get_bone_global_rest(idx).basis.get_rotation_quaternion()
			bones.append([idx, (rest.inverse() * axis).normalized(), rest_bends[k]])
		fingers.append(bones)
	_fingers[side] = fingers


## Rotates a bone by turn (skeleton space) relative to its rest orientation.
func _turn(bone_name: String, turn: Quaternion) -> void:
	var idx: int = _bones.get(bone_name, -1)
	if idx < 0:
		return
	var rest := skeleton.get_bone_global_rest(idx).basis.get_rotation_quaternion()
	skeleton.set_bone_pose_rotation(idx, (_parent_rotation(idx).inverse() * turn * rest).normalized())


## Swings a bone so the direction to its child bone points from `from` to `to`.
func _aim(bone_name: String, child_name: String, from: Vector3, to: Vector3) -> void:
	var idx: int = _bones.get(bone_name, -1)
	var child: int = _bones.get(child_name, -1)
	if idx < 0 or child < 0:
		return
	var target := (to - from).normalized()
	var axis_local := skeleton.get_bone_rest(child).origin.normalized()
	if target.is_zero_approx() or axis_local.is_zero_approx():
		return
	var parent := _parent_rotation(idx)
	var at_rest := parent * skeleton.get_bone_rest(idx).basis.get_rotation_quaternion()
	var swing := Quaternion((at_rest * axis_local).normalized(), target)
	skeleton.set_bone_pose_rotation(idx, (parent.inverse() * swing * at_rest).normalized())


## Turns an upper limb around its own axis so the joint below bends the way the landmarks do.
## Nearly straight limbs fall back to `fallback` (knees forward, elbows back), since noise
## would otherwise spin them.
func _twist_to_pole(
	bone_name: String, start: Vector3, middle: Vector3, end: Vector3, fallback: Vector3
) -> void:
	var idx: int = _bones.get(bone_name, -1)
	if idx < 0 or not _pole_local.has(bone_name):
		return
	var axis := (middle - start).normalized()
	var bend := middle - (start + end) * 0.5
	bend -= axis * bend.dot(axis)
	var weight := bend_weight(start, middle, end)
	var target := fallback - axis * fallback.dot(axis)
	target = target.normalized() * (1.0 - weight)
	if weight > 0.0:
		target += bend.normalized() * weight
	if target.is_zero_approx():
		return
	var parent := _parent_rotation(idx)
	var rotation := parent * skeleton.get_bone_pose_rotation(idx)
	var current: Vector3 = rotation * _pole_local[bone_name]
	current -= axis * current.dot(axis)
	if current.is_zero_approx():
		return
	var twist := Quaternion(axis, current.signed_angle_to(target.normalized(), axis))
	skeleton.set_bone_pose_rotation(idx, (parent.inverse() * twist * rotation).normalized())


## How much to trust the landmark bend for the twist: 0 when straight, 1 when clearly bent.
static func bend_weight(start: Vector3, middle: Vector3, end: Vector3) -> float:
	var length := (middle - start).length()
	if length <= 0.0:
		return 0.0
	var axis := (middle - start) / length
	var bend := middle - (start + end) * 0.5
	bend -= axis * bend.dot(axis)
	return clampf((bend.length() / length - MIN_BEND) / (FULL_BEND - MIN_BEND), 0.0, 1.0)


## The joint's current pointing direction (knee forward, elbow back) in skeleton space.
func pole_direction(bone_name: String) -> Vector3:
	var idx: int = _bones.get(bone_name, -1)
	if idx < 0 or not _pole_local.has(bone_name):
		return Vector3.ZERO
	return _global_pose(idx).basis.get_rotation_quaternion() * _pole_local[bone_name]


func _rest_rotation(bone_name: String) -> void:
	var idx: int = _bones.get(bone_name, -1)
	if idx >= 0:
		skeleton.set_bone_pose_rotation(idx, skeleton.get_bone_rest(idx).basis.get_rotation_quaternion())


## Turns the hand around its aim axis so the knuckle line (pinky to index) matches the landmarks.
func _twist_hand(side: String, target_knuckles: Vector3) -> void:
	var hand: int = _bones.get(side + "Hand", -1)
	var middle: int = _bones.get(side + "MiddleProximal", -1)
	var index: int = _bones.get(side + "IndexProximal", -1)
	var little: int = _bones.get(side + "LittleProximal", -1)
	if hand < 0 or middle < 0 or index < 0 or little < 0:
		return
	var origin := _global_pose(hand).origin
	var axis := (_global_pose(middle).origin - origin).normalized()
	var current := _global_pose(index).origin - _global_pose(little).origin
	current = (current - axis * current.dot(axis)).normalized()
	var target := (target_knuckles - axis * target_knuckles.dot(axis)).normalized()
	if current.is_zero_approx() or target.is_zero_approx():
		return
	var twist := Quaternion(axis, current.signed_angle_to(target, axis))
	var parent := _parent_rotation(hand)
	var hand_rotation := parent * skeleton.get_bone_pose_rotation(hand)
	skeleton.set_bone_pose_rotation(hand, (parent.inverse() * twist * hand_rotation).normalized())


## Moves the hips up or down so the lower foot stays at its rest height (squats, jumps later).
func _ground_feet() -> void:
	var idx: int = _bones["Hips"]
	skeleton.set_bone_pose_position(idx, skeleton.get_bone_rest(idx).origin)
	var lift := _rest_foot_height - _foot_height()
	var parent := _parent_rotation(idx)
	skeleton.set_bone_pose_position(
		idx, skeleton.get_bone_rest(idx).origin + parent.inverse() * (_body_rest.y * lift)
	)


func _foot_height() -> float:
	var lowest := INF
	for bone_name in ["LeftFoot", "RightFoot"]:
		if _bones.has(bone_name):
			var pos := _global_pose(_bones[bone_name]).origin
			lowest = minf(lowest, pos.dot(_body_rest.y))
	return lowest if lowest != INF else 0.0


func _parent_rotation(idx: int) -> Quaternion:
	var parent := skeleton.get_bone_parent(idx)
	if parent < 0:
		return Quaternion.IDENTITY
	return _global_pose(parent).basis.get_rotation_quaternion()


## Built from local poses because the skeleton's cached global poses may lag behind.
func _global_pose(idx: int) -> Transform3D:
	var pose := skeleton.get_bone_pose(idx)
	var parent := skeleton.get_bone_parent(idx)
	while parent >= 0:
		pose = skeleton.get_bone_pose(parent) * pose
		parent = skeleton.get_bone_parent(parent)
	return pose


func _rest_position(bone_name: String) -> Vector3:
	return skeleton.get_bone_global_rest(_bones[bone_name]).origin


static func _visible(visibility: PackedFloat32Array, indices: Array) -> bool:
	for i in indices:
		if i < visibility.size() and visibility[i] < MIN_VISIBILITY:
			return false
	return true


static func _average(points: PackedVector3Array, indices: Array) -> Vector3:
	var sum := Vector3.ZERO
	for i in indices:
		sum += points[i]
	return sum / indices.size()


## Right-handed basis from a left-pointing and a roughly up-pointing vector.
static func _frame(left: Vector3, up: Vector3) -> Basis:
	var x := left.normalized()
	var z := x.cross(up).normalized()
	return Basis(x, z.cross(x), z)
