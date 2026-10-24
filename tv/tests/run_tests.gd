extends SceneTree
## Headless checks run in CI: godot --headless --path tv --script res://tests/run_tests.gd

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
	var scene := load("res://avatars/avatar.vrm") as PackedScene
	_check(scene != null, "avatar imports as a scene")
	if scene == null:
		return
	var avatar := scene.instantiate()
	root.add_child(avatar)
	var skeleton := preload("res://scripts/main.gd").find_skeleton(avatar)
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
	var arm := _bone(skeleton, "LeftUpperArm")
	var probe: PosePacket = recording.packets[30]
	print("Skeleton children: ", skeleton.get_children())
	print("Arm pose before: ", skeleton.get_bone_pose_rotation(arm))
	retargeter.apply(probe.landmarks, probe.visibility)
	print("Arm pose after: ", skeleton.get_bone_pose_rotation(arm))
	print("Arm rest: ", skeleton.get_bone_rest(arm).basis.get_rotation_quaternion())
	# Frame 30 has the arms raised, 165 is a deep squat, 300 a twist with a reach.
	for frame in [30, 165, 300]:
		var p: PosePacket = recording.packets[frame]
		retargeter.apply(p.landmarks, p.visibility)
		skeleton.force_update_all_bone_transforms()
		for limb in PoseRetargeter.LIMBS:
			_check_aim(skeleton, retargeter, p.landmarks, limb, frame)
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
		skeleton.get_bone_global_pose(child).origin - skeleton.get_bone_global_pose(bone).origin
	).normalized()
	_check(
		actual.dot(expected) > 0.995,
		"frame %d: %s points at its landmark (dot %.3f)" % [frame, limb[0], actual.dot(expected)]
	)


func _bone(skeleton: Skeleton3D, bone_name: String) -> int:
	var idx := skeleton.find_bone(bone_name)
	return idx if idx >= 0 else skeleton.find_bone(PoseRetargeter.BONE_ALIASES[bone_name])
