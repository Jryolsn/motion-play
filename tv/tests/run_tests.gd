extends SceneTree
## Headless checks run in CI: godot --headless --path tv --script res://tests/run_tests.gd

const Main := preload("res://scripts/main.gd")
const GameTests := preload("res://tests/game_tests.gd")
const RunnerTests := preload("res://tests/runner_tests.gd")
const StageTests := preload("res://tests/stage_tests.gd")
const ProtocolTests := preload("res://tests/protocol_tests.gd")
## Files the app writes on a computer. Saved before the tests and put back afterwards, so a
## test run neither changes the owner's records nor depends on earlier runs.
const PROTECTED_FILES := ["user://prefs.cfg", "user://live.mpose"]

var _failures := 0
var _pending := 0


func _initialize() -> void:
	_run.call_deferred()


# Runs after the first frame, so nodes get _ready, _exit_tree and a viewport as in the app.
func _run() -> void:
	await process_frame
	var saved := _save_user_files()
	_check(root.is_inside_tree(), "tests run inside the tree")
	_test_recording()
	_test_filter_holds_still_input()
	_test_retargeting()
	_test_placement()
	_test_settings()
	_test_facing_camera()
	_test_hand_bends()
	_test_hand_packet()
	_test_fingers_reach_landmarks()
	_test_framing()
	GameTests.run(_check)
	RunnerTests.run(_check, _known_bug)
	GameTests.smoke(_check, _known_bug, root)
	RunnerTests.smoke(_check, _known_bug, root)
	ProtocolTests.run(_check)
	await StageTests.run(_check, _known_bug, self)
	_restore_user_files(saved)
	if _pending > 0:
		print("%d known bug(s) still open, see KNOWN lines" % _pending)
	print("Tests done, %d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL: " + message)


## For a check that fails until the named ticket is fixed. Not counted as a failure; once it
## passes, the ticket's fix should turn it into a plain check.
func _known_bug(ok: bool, ticket: String, message: String) -> void:
	if ok:
		print("FIXED? %s now passes: %s (make it a plain check)" % [ticket, message])
	else:
		_pending += 1
		print("KNOWN %s: %s" % [ticket, message])


func _save_user_files() -> Dictionary:
	var saved := {}
	for path in PROTECTED_FILES:
		if FileAccess.file_exists(path):
			saved[path] = FileAccess.get_file_as_bytes(path)
			DirAccess.remove_absolute(path)
	return saved


func _restore_user_files(saved: Dictionary) -> void:
	for path in PROTECTED_FILES:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
		if saved.has(path):
			var file := FileAccess.open(path, FileAccess.WRITE)
			file.store_buffer(saved[path])
			file.close()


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
	_check(p.hands.size() == 2 and p.hands[0].size() == 21, "sample has both hands")
	# Hands open at t = 0 and close into fists at t = 1.5 s.
	var open_grip := HandPose.grip(HandPose.bends(p.hands[0], true))
	var fist: PosePacket = recording.packets[45]
	var fist_grip := HandPose.grip(HandPose.bends(fist.hands[1], false))
	_check(open_grip < 0.1 and fist_grip > 0.85, "sample hands open and close (%.2f, %.2f)" % [open_grip, fist_grip])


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
	_check_avatar_fingers(skeleton, retargeter)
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


const HAND_CURLS := [
	Vector3(0, 0.4, 0.3), Vector3(0.3, 0.8, 0.5), Vector3(1.2, 1.5, 0.9), Vector3(0.1, 0.2, 0.1),
	Vector3(0.6, 1.0, 0.4),
]


## A person's hand in Godot axes, palm towards the camera, fingers up, each joint bent by
## `curls` (HandPose.bends order). The right hand is the left one mirrored.
static func _make_hand(left: bool, curls: Array) -> PackedVector3Array:
	var normal := Vector3(0, 0, 1)
	var bases := [
		Vector3(-0.03, 0.02, 0.01), Vector3(-0.025, 0.09, 0), Vector3(-0.008, 0.095, 0),
		Vector3(0.008, 0.09, 0), Vector3(0.022, 0.08, 0),
	]
	var points := PackedVector3Array()
	points.resize(21)
	for f in 5:
		var dir := Vector3(-1, 1, 0).normalized() if f == 0 else Vector3.UP
		var axis := HandPose.curl_axis(dir, normal)
		var lengths := [0.035, 0.03, 0.025] if f == 0 else [0.04, 0.025, 0.02]
		var c: Vector3 = curls[f]
		# The thumb's first segment (CMC to MCP) is not bent.
		var angles := [0.0, c.y, c.z] if f == 0 else [c.x, c.y, c.z]
		var point: Vector3 = bases[f]
		var b: int = HandPose.FINGER_BASE[f]
		points[b] = point
		for k in 3:
			dir = Quaternion(axis, angles[k]) * dir
			point += dir * lengths[k]
			points[b + k + 1] = point
	if not left:
		for i in points.size():
			points[i].x = -points[i].x
	return points


func _test_hand_bends() -> void:
	var straight := []
	straight.resize(5)
	straight.fill(Vector3.ZERO)
	for left in [true, false]:
		var flat := HandPose.bends(_make_hand(left, straight), left)
		var curled := HandPose.bends(_make_hand(left, HAND_CURLS), left)
		for f in 5:
			_check(flat[f].length() < 0.01, "straight finger %d has no bend (%s)" % [f, flat[f]])
			_check(
				curled[f].distance_to(HAND_CURLS[f]) < 0.01,
				"finger %d bends %s, expected %s" % [f, curled[f], HAND_CURLS[f]]
			)
		_check(HandPose.grip(flat) < 0.05, "open hand has no grip")
	var fist := []
	fist.resize(5)
	fist.fill(Vector3(1.4, 1.6, 0.8))
	_check(HandPose.grip(HandPose.bends(_make_hand(true, fist), true)) > 0.95, "fist grips")
	var backwards := []
	backwards.resize(5)
	backwards.fill(Vector3(-0.3, 0, 0))
	_check(
		HandPose.bends(_make_hand(true, backwards), true)[1].x < -0.2,
		"a finger bent back has a negative bend"
	)


func _test_hand_packet() -> void:
	var hand := _make_hand(true, HAND_CURLS)
	var bytes := PackedByteArray()
	bytes.resize(PosePacket.size_for(33, PosePacket.FLAG_HANDS))
	bytes.encode_u32(0, 0x534F504D)
	bytes[4] = PosePacket.VERSION
	bytes[5] = PosePacket.FLAG_HANDS
	bytes.encode_u16(6, 33)
	var p := PosePacket.HEADER_SIZE + 33 * PosePacket.LANDMARK_SIZE
	bytes.encode_float(p, 1.0)
	for i in 21:
		# The phone sends MediaPipe axes: y down, z away from the camera.
		bytes.encode_float(p + 4 + i * 12, hand[i].x)
		bytes.encode_float(p + 8 + i * 12, -hand[i].y)
		bytes.encode_float(p + 12 + i * 12, -hand[i].z)
	var packet := PosePacket.decode(bytes)
	_check(packet != null and packet.hands.size() == 2, "packet with hands decodes")
	if packet == null or packet.hands.size() != 2:
		return
	_check(
		packet.hands[0].size() == 21 and packet.hands[0][8].is_equal_approx(hand[8]),
		"left hand round-trips"
	)
	_check(packet.hands[1].is_empty(), "missing right hand is empty")
	_check(packet.byte_size() == bytes.size(), "byte size counts the hands")


## On a skeleton built from the straight landmark hand, the bends should put the joints where
## the bent landmarks are.
func _test_fingers_reach_landmarks() -> void:
	var straight := []
	straight.resize(5)
	straight.fill(Vector3.ZERO)
	var rest := _make_hand(true, straight)
	var bent := _make_hand(true, HAND_CURLS)
	var skeleton := Skeleton3D.new()
	skeleton.add_bone("LeftHand")
	var names := ["Thumb", "Index", "Middle", "Ring", "Little"]
	for f in 5:
		var b: int = HandPose.FINGER_BASE[f]
		var parent := 0
		var parts: Array = ["Metacarpal", "Proximal", "Distal"] if f == 0 \
			else ["Proximal", "Intermediate", "Distal"]
		for k in 3:
			var idx := skeleton.add_bone("Left%s%s" % [names[f], parts[k]])
			skeleton.set_bone_parent(idx, parent)
			var from := Vector3.ZERO if k == 0 else rest[b + k - 1]
			skeleton.set_bone_rest(idx, Transform3D(Basis.IDENTITY, rest[b + k] - from))
			parent = idx
	skeleton.reset_bone_poses()
	var retargeter := PoseRetargeter.new(skeleton)
	_check(retargeter.has_fingers("Left"), "synthetic hand has finger bones")
	retargeter.apply_fingers("Left", HandPose.bends(bent, true))
	for f in 5:
		var b: int = HandPose.FINGER_BASE[f]
		var last := skeleton.find_bone("Left%sDistal" % names[f])
		var got := _global_position(skeleton, last)
		_check(
			got.distance_to(bent[b + 2]) < 0.002,
			"finger %d joint at %s, expected %s" % [f, got, bent[b + 2]]
		)
	retargeter.apply_fingers("Left", HandPose.bends(bent, true), 0.0)
	var index_end := skeleton.find_bone("LeftIndexDistal")
	_check(
		_global_position(skeleton, index_end).distance_to(rest[7]) < 0.001,
		"weight 0 is the rest pose"
	)
	skeleton.free()


## The avatar's own fingers should bend towards its palm by the requested amount.
func _check_avatar_fingers(skeleton: Skeleton3D, retargeter: PoseRetargeter) -> void:
	for side in ["Left", "Right"]:
		_check(retargeter.has_fingers(side), "avatar has %s finger bones" % side)
		if not retargeter.has_fingers(side):
			var names := PackedStringArray()
			for i in skeleton.get_bone_count():
				names.append(skeleton.get_bone_name(i))
			print("Bone names: ", ", ".join(names))
			continue
		var bends := PackedVector3Array(HAND_CURLS)
		retargeter.apply_fingers(side, bends)
		var hand := _global_position(skeleton, _bone(skeleton, side + "Hand"))
		var heads := []
		for f in 5:
			var joints := []
			for k in 3:
				joints.append(_global_position(skeleton, _finger_bone(skeleton, side, f, k)))
			heads.append(joints)
		var normal := HandPose.palm_normal(hand, heads[1][0], heads[4][0], side == "Left")
		for f in range(1, 5):
			var axis := HandPose.curl_axis(heads[f][1] - heads[f][0], normal)
			var pip := HandPose.bend(heads[f][1] - heads[f][0], heads[f][2] - heads[f][1], axis)
			var mcp := HandPose.bend(heads[f][0] - hand, heads[f][1] - heads[f][0], axis)
			var want: Vector3 = HAND_CURLS[f]
			_check(
				absf(mcp - want.x) < 0.05 and absf(pip - want.y) < 0.05,
				"%s finger %d bends (%.2f, %.2f), expected (%.2f, %.2f)" % [side, f, mcp, pip, want.x, want.y]
			)
		retargeter.apply_fingers(side, bends, 0.0)


func _finger_bone(skeleton: Skeleton3D, side: String, f: int, k: int) -> int:
	for i in PoseRetargeter.FINGER_BONES[f].size():
		var pattern: String = PoseRetargeter.FINGER_BONES[f][i][k]
		var idx := skeleton.find_bone(pattern % (side if i == 0 else side.substr(0, 1)))
		if idx >= 0:
			return idx
	return -1


func _test_framing() -> void:
	var recording := PoseRecording.load_file("res://recordings/sample.mpose")
	var p: PosePacket = recording.packets[30]
	_check(FramingGuide.evaluate(p) == FramingGuide.Hint.NONE, "sample stands well in frame")
	var cases := {
		"feet below the frame": [Vector2(0, 0.3), 1.0, FramingGuide.Hint.BACK_UP],
		"far away": [Vector2(0, 0.3), 0.3, FramingGuide.Hint.COME_CLOSER],
		"at the image's left edge": [Vector2(-0.4, 0), 1.0, FramingGuide.Hint.STEP_LEFT],
		"at the image's right edge": [Vector2(0.4, 0), 1.0, FramingGuide.Hint.STEP_RIGHT],
	}
	for name in cases:
		var shift: Vector2 = cases[name][0]
		var scale: float = cases[name][1]
		var moved := PosePacket.new()
		moved.visibility = p.visibility
		moved.image_aspect = p.image_aspect
		moved.image_landmarks = p.image_landmarks.duplicate()
		var center := Vector2(p.image_aspect * 0.5, 0.5)
		for i in moved.image_landmarks.size():
			var point := (p.image_landmarks[i] - center) * scale + center
			moved.image_landmarks[i] = point + shift * Vector2(p.image_aspect, 1.0)
		var got := FramingGuide.evaluate(moved)
		_check(got == cases[name][2], "framing %s: hint %d, expected %d" % [name, got, cases[name][2]])
	var guide := FramingGuide.new()
	guide.update(p, 0.0)
	_check(guide.hint == FramingGuide.Hint.NONE, "first packet sets the hint at once")
	var empty := PosePacket.new()
	guide.update(empty, 0.3)
	_check(guide.hint == FramingGuide.Hint.NONE, "a short change does not flicker the hint")
	guide.update(empty, 0.4)
	_check(guide.hint == FramingGuide.Hint.NO_BODY, "a lasting change shows")
