extends SceneTree
## Headless checks run in CI: godot --headless --path tv --script res://tests/run_tests.gd

const Main := preload("res://scripts/main.gd")
const FrameGuideTests := preload("res://tests/frame_guide_tests.gd")

var _failures := 0


func _initialize() -> void:
	_test_recording()
	_test_filter_holds_still_input()
	_test_retargeting()
	_test_placement()
	FrameGuideTests.run(_check)
	_test_settings()
	_test_facing_camera()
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
	_check(recording.packets.size() == 540, "sample has 540 frames")
	_check(recording.packets[0].landmarks.size() == 33, "33 landmarks per frame")
	var p := recording.packets[0]
	_check(
		p.landmarks[PoseRetargeter.LEFT_SHOULDER].y > p.landmarks[PoseRetargeter.LEFT_HIP].y,
		"shoulders above hips after axis conversion"
	)
	_check(recording.advance(0.5).timestamp_ms >= 466, "playback advances in time")


## The sample steps 0.5 m left (t 12.75 s), 0.5 m right (14.25 s), 0.6 m forward (15.75 s)
## and jumps 0.25 m (16.9 s), seen by a 65 degree portrait camera.
func _test_placement() -> void:
	var recording := PoseRecording.load_file("res://recordings/sample.mpose")
	_check(not recording.packets[0].image_landmarks.is_empty(), "sample has image landmarks")
	var placement := BodyPlacement.new()
	var at := {}
	for i in recording.packets.size():
		placement.update(recording.packets[i], 1.0 / 30.0 if i > 0 else 0.0)
		at[i] = placement.offset
	_check(absf(placement.home_distance - 2.5) < 0.15, "home distance ~2.5 m (%.2f)" % placement.home_distance)
	for case in [
		[30, Vector3.ZERO], [165, Vector3.ZERO], [382, Vector3(0.5, 0, 0)],
		[427, Vector3(-0.5, 0, 0)], [472, Vector3(0, 0, 0.6)], [507, Vector3(0, 0.25, 0)],
	]:
		var got: Vector3 = at[case[0]]
		var want: Vector3 = case[1]
		_check(
			got.distance_to(want) < 0.08,
			"frame %d: placement %s, expected %s" % [case[0], got, want]
		)


func _test_settings() -> void:
	var settings := BodyMotionSettings.new()
	var raw := Vector3(0.5, 0.23, 3.0)
	_check(
		settings.stage_offset(raw).is_equal_approx(Vector3(-0.5, 0.2, settings.depth_limit)),
		"mirrored sideways, jump past the deadzone, depth clamped"
	)
	settings.move_depth = false
	settings.move_vertical = false
	settings.mirror = false
	settings.sideways_gain = 2.0
	_check(
		settings.stage_offset(raw).is_equal_approx(Vector3(1.0, 0, 0)),
		"locked axes stay at zero"
	)


func _test_facing_camera() -> void:
	var points := PackedVector3Array()
	points.resize(33)
	var turn := Basis(Vector3.UP, 0.7)
	points[PoseRetargeter.LEFT_HIP] = turn * Vector3(0.1, 0, 0)
	points[PoseRetargeter.RIGHT_HIP] = turn * Vector3(-0.1, 0, 0)
	points[PoseRetargeter.LEFT_SHOULDER] = turn * Vector3(0.18, 0.5, 0)
	points[PoseRetargeter.RIGHT_SHOULDER] = turn * Vector3(-0.18, 0.5, 0)
	var out := PoseRetargeter.facing_camera(points)
	_check(
		out[PoseRetargeter.LEFT_HIP].is_equal_approx(Vector3(0.1, 0, 0)),
		"facing_camera undoes a turn (%s)" % out[PoseRetargeter.LEFT_HIP]
	)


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
