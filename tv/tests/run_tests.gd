extends SceneTree
## Headless checks run in CI: godot --headless --path tv --script res://tests/run_tests.gd

const Main := preload("res://scripts/main.gd")

var _failures := 0


func _initialize() -> void:
	_test_recording()
	_test_filter_holds_still_input()
	_test_retargeting()
	print("Tests done, %d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL: " + message)


func _test_recording() -> void:
	var recording := PoseRecording.load_file("res://recordings/sample.mpose")
	_check(recording != null, "sample recording loads")
	if recording == null:
		return
	_check(recording.packets.size() == 360, "sample has 360 frames")
	_check(recording.packets[0].landmarks.size() == 33, "33 landmarks per frame")
	var p := recording.packets[0]
	_check(
		p.landmarks[PoseRetargeter.LEFT_SHOULDER].y > p.landmarks[PoseRetargeter.LEFT_HIP].y,
		"shoulders above hips after axis conversion"
	)
	_check(recording.advance(0.5).timestamp_ms >= 466, "playback advances in time")


func _test_filter_holds_still_input() -> void:
	var filter := OneEuroFilter.new()
	var points := PackedVector3Array([Vector3(1, 2, 3)])
	filter.filter(points, 0.0)
	var out := filter.filter(points, 1.0 / 30.0)
	_check(out[0].is_equal_approx(points[0]), "filter keeps a still point in place")


func _test_retargeting() -> void:
	var scene := load(Main.AVATAR_PATH) as PackedScene
	_check(scene != null, "avatar imports as a scene")
	if scene == null:
		return
	var avatar := scene.instantiate()
	root.add_child(avatar)
	var skeleton := Main.find_skeleton(avatar)
	_check(skeleton != null, "avatar has a skeleton")
	if skeleton == null:
		return
	print("Skeleton bones: ", skeleton.get_bone_count())
	var retargeter := PoseRetargeter.new(skeleton)
	_check(retargeter.is_valid(), "humanoid bones found")
	print("Missing optional bones: ", retargeter.missing_bones())
	if not retargeter.is_valid():
		var names := PackedStringArray()
		for i in skeleton.get_bone_count():
			names.append(skeleton.get_bone_name(i))
		print("Bone names: ", ", ".join(names))
		return

	var recording := PoseRecording.load_file("res://recordings/sample.mpose")
	# Frame 30 has the arms raised, 165 is a deep squat, 300 a twist with a reach.
	for frame in [30, 165, 300]:
		var p: PosePacket = recording.packets[frame]
		retargeter.apply(p.landmarks, p.visibility)
		for limb in PoseRetargeter.LIMBS:
			_check_aim(skeleton, retargeter, p.landmarks, limb, frame)
		_check_knuckles(skeleton, retargeter, p.landmarks, frame)
		_check_poles(retargeter, p.landmarks, frame)
	avatar.free()


## The bone's direction to its child should match the landmark direction.
func _check_aim(
	skeleton: Skeleton3D, retargeter: PoseRetargeter, lm: PackedVector3Array, limb: Array, frame: int
) -> void:
	var bone := _bone(skeleton, limb[0])
	var child := _bone(skeleton, limb[1])
	if bone < 0 or child < 0:
		return
	var from: Vector3 = lm[limb[2][0]]
	var to := Vector3.ZERO
	for i in limb[3]:
		to += lm[i]
	to /= limb[3].size()
	var rest := Basis(
		retargeter.rest_left(), retargeter.rest_forward().cross(retargeter.rest_left()),
		retargeter.rest_forward()
	)
	var expected := (rest * (to - from)).normalized()
	var actual := (
		_global_position(skeleton, child) - _global_position(skeleton, bone)
	).normalized()
	_check(
		actual.dot(expected) > 0.995,
		"frame %d: %s points at its landmark (dot %.3f)" % [frame, limb[0], actual.dot(expected)]
	)


func _bone(skeleton: Skeleton3D, bone_name: String) -> int:
	return PoseRetargeter.find_bone(skeleton, bone_name)


## The skeleton's cached global poses are not refreshed in this headless run.
func _global_position(skeleton: Skeleton3D, bone: int) -> Vector3:
	var pose := skeleton.get_bone_pose(bone)
	var parent := skeleton.get_bone_parent(bone)
	while parent >= 0:
		pose = skeleton.get_bone_pose(parent) * pose
		parent = skeleton.get_bone_parent(parent)
	return pose.origin


## After the hand twist, the index-to-little knuckle line should follow the landmarks.
func _check_knuckles(
	skeleton: Skeleton3D, retargeter: PoseRetargeter, lm: PackedVector3Array, frame: int
) -> void:
	var index := _bone(skeleton, "LeftIndexProximal")
	var little := _bone(skeleton, "LeftLittleProximal")
	var hand := _bone(skeleton, "LeftHand")
	var middle := _bone(skeleton, "LeftMiddleProximal")
	if index < 0 or little < 0 or hand < 0 or middle < 0:
		return
	var rest := Basis(
		retargeter.rest_left(), retargeter.rest_forward().cross(retargeter.rest_left()),
		retargeter.rest_forward()
	)
	var axis := (_global_position(skeleton, middle) - _global_position(skeleton, hand)).normalized()
	var target := rest * (lm[PoseRetargeter.LEFT_INDEX] - lm[PoseRetargeter.LEFT_PINKY])
	var actual := _global_position(skeleton, index) - _global_position(skeleton, little)
	target = (target - axis * target.dot(axis)).normalized()
	actual = (actual - axis * actual.dot(axis)).normalized()
	var dot := actual.dot(target)
	_check(dot > 0.99, "frame %d: left knuckles follow (dot %.3f)" % [frame, dot])


## Bent knees and elbows should point the way the landmarks bend them.
func _check_poles(retargeter: PoseRetargeter, lm: PackedVector3Array, frame: int) -> void:
	var rest := Basis(
		retargeter.rest_left(), retargeter.rest_forward().cross(retargeter.rest_left()),
		retargeter.rest_forward()
	)
	for pole in PoseRetargeter.POLES:
		var start: Vector3 = rest * lm[pole[1]]
		var middle: Vector3 = rest * lm[pole[2]]
		var end: Vector3 = rest * lm[pole[3]]
		var axis := (middle - start).normalized()
		var expected := middle - (start + end) * 0.5
		expected -= axis * expected.dot(axis)
		if PoseRetargeter.bend_weight(start, middle, end) < 1.0:
			continue
		var actual := retargeter.pole_direction(pole[0])
		actual = (actual - axis * actual.dot(axis)).normalized()
		var dot := actual.dot(expected.normalized())
		_check(dot > 0.99, "frame %d: %s bends the right way (dot %.3f)" % [frame, pole[0], dot])
