extends RefCounted
## Tests of the real stage (main.tscn) and the UDP receiver, run from run_tests.gd after the
## first frame. Uses the test avatar and a fixed clock, so no download or real time is needed.

const FakeStage := preload("res://tests/fake_stage.gd")
const TestAvatar := preload("res://tests/test_avatar.gd")
const MAIN_SCENE := "res://main.tscn"
const TEST_PORT := 47305
const LOOPBACK_PORT := 47306
## Properties on fake_stage.gd that only drive the tests.
const FAKE_ONLY := ["in_view", "live", "hands", "recenter_count"]

static var _recording: PoseRecording


static func run(check: Callable, known_bug: Callable, tree: SceneTree) -> void:
	_recording = PoseRecording.load_file("res://recordings/sample.mpose")
	_test_fake_matches_main(check)
	_test_damaged_packets(check)
	await _test_loopback(check, tree)
	_test_live_switching(check, tree)
	_test_sequence(check, tree)
	_test_blending(check, known_bug, tree)
	_test_games(check, tree)
	_test_jump_and_grip(check, tree)


## The real stage, with the test avatar and its own clock. Free play, not processed by the
## engine, so each test steps it by hand.
static func _stage(tree: SceneTree) -> Node3D:
	var main := (load(MAIN_SCENE) as PackedScene).instantiate() as Node3D
	main.avatar_scene = TestAvatar.scene()
	main.udp_port = TEST_PORT
	main.now_ms = 100000
	tree.root.add_child(main)
	main.set_process(false)
	main.start_game(0)
	return main


static func _free(main: Node3D) -> void:
	main._receiver.stop()
	main.free()


## A copy of a recorded frame as if the phone had just sent it.
static func _packet(frame: int, sequence: int) -> PosePacket:
	var src: PosePacket = _recording.packets[frame]
	var p := PosePacket.new()
	p.sequence = sequence
	p.timestamp_ms = src.timestamp_ms
	p.landmarks = src.landmarks
	p.visibility = src.visibility
	p.image_landmarks = src.image_landmarks
	p.image_aspect = src.image_aspect
	p.hands = src.hands
	return p


## Advance the stage's clock by ms and run one frame.
static func _step(main: Node3D, ms: int) -> void:
	main.now_ms += ms
	main._process(ms / 1000.0)


static func _test_fake_matches_main(check: Callable) -> void:
	var fake := FakeStage.new()
	var main := (load(MAIN_SCENE) as PackedScene).instantiate()
	var missing := PackedStringArray()
	for sig in fake.get_signal_list():
		if fake.get_script().has_script_signal(sig.name) and not main.has_signal(sig.name):
			missing.append(sig.name)
	for prop in fake.get_script().get_script_property_list():
		if prop.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and prop.name not in FAKE_ONLY \
				and not prop.name in main:
			missing.append(prop.name)
	for method in fake.get_script().get_script_method_list():
		if not method.name.begins_with("_") and not main.has_method(method.name):
			missing.append(method.name + "()")
	check.call(missing.is_empty(), "fake stage only offers what main.gd has (missing: %s)" % ", ".join(missing))
	fake.free()
	main.free()


static func _test_damaged_packets(check: Callable) -> void:
	var good := _encode(_recording.packets[0])
	check.call(PosePacket.decode(good) != null, "an encoded recording frame decodes")
	var cases := {
		"empty": PackedByteArray(),
		"header only": good.slice(0, PosePacket.HEADER_SIZE),
		"one byte short": good.slice(0, good.size() - 1),
	}
	var bad_magic := good.duplicate()
	bad_magic[0] = 0
	cases["bad magic"] = bad_magic
	var bad_version := good.duplicate()
	bad_version[4] = PosePacket.VERSION + 1
	cases["bad version"] = bad_version
	var too_many := good.duplicate()
	too_many.encode_u16(6, 200)
	cases["count beyond the data"] = too_many
	for name in cases:
		check.call(PosePacket.decode(cases[name]) == null, "damaged packet is dropped (%s)" % name)


## Real datagrams over loopback to a UdpPoseReceiver.
static func _test_loopback(check: Callable, tree: SceneTree) -> void:
	var receiver := UdpPoseReceiver.new()
	check.call(receiver.start(LOOPBACK_PORT) == OK, "receiver binds port %d" % LOOPBACK_PORT)
	var got: Array[PosePacket] = []
	receiver.packet_received.connect(func(p: PosePacket) -> void: got.append(p))
	var sender := PacketPeerUDP.new()
	sender.set_dest_address("127.0.0.1", LOOPBACK_PORT)
	var packet := _packet(45, 7)
	sender.put_packet(_encode(packet))
	sender.put_packet("garbage".to_ascii_buffer())
	for i in 20:
		await tree.process_frame
		receiver.poll()
		if not got.is_empty():
			break
	check.call(got.size() == 1, "one valid datagram arrives over loopback (%d)" % got.size())
	if got.size() == 1:
		var p := got[0]
		check.call(p.sequence == 7 and p.landmarks.size() == 33 and p.hands.size() == 2
			and p.landmarks[0].is_equal_approx(packet.landmarks[0])
			and p.hands[1][8].is_equal_approx(packet.hands[1][8]),
			"loopback packet keeps its fields")
	sender.close()
	receiver.stop()


static func _test_live_switching(check: Callable, tree: SceneTree) -> void:
	var main := _stage(tree)
	_step(main, 16)
	check.call(not main.is_live(), "the stage starts on the recording")
	check.call(main._shown_packet != null, "the recording drives the avatar")
	main._on_packet_received(_packet(10, 1))
	_step(main, 16)
	check.call(main.is_live(), "the first packet switches to live")
	check.call(main._shown_packet == main._live_packet, "the live packet is shown")
	_step(main, main.LIVE_TIMEOUT_MS - 100)
	check.call(main.is_live(), "live holds just inside the timeout")
	_step(main, 200)
	check.call(not main.is_live(), "back to the recording after the timeout")
	_free(main)


static func _test_sequence(check: Callable, tree: SceneTree) -> void:
	var main := _stage(tree)
	var first := _packet(10, 100)
	main._on_packet_received(first)
	main._on_packet_received(_packet(11, 100))
	check.call(main._live_packet == first, "a duplicate sequence is ignored")
	main._on_packet_received(_packet(11, 98))
	check.call(main._live_packet == first, "a slightly older packet is ignored")
	var newer := _packet(12, 101)
	main._on_packet_received(newer)
	check.call(main._live_packet == newer, "the next sequence is taken")
	var restart := _packet(13, 0)
	main._on_packet_received(restart)
	check.call(main._live_packet == restart, "a restart from sequence 0 is accepted")
	_free(main)


static func _test_blending(check: Callable, known_bug: Callable, tree: SceneTree) -> void:
	var main := _stage(tree)
	var skeleton: Skeleton3D = main._skeleton
	check.call(main._retargeter != null and main._retargeter.is_valid()
		and main._retargeter.has_fingers("Left") and main._retargeter.has_fingers("Right"),
		"the test avatar is a valid humanoid with fingers")
	if main._retargeter == null or not main._retargeter.is_valid():
		_free(main)
		return
	# Open hands (frame 0), then fists (frame 45), 33 ms apart like the phone.
	var open := _packet(0, 1)
	main._on_packet_received(open)
	_step(main, 33)
	var fist := _packet(45, 2)
	fist.timestamp_ms = open.timestamp_ms + 33
	main._on_packet_received(fist)
	_step(main, 1)
	# Past the 250 ms finger fade but inside the 400 ms a lost hand is held.
	for i in 18:
		_step(main, 16)
	var points: PackedVector3Array = main._blended_points()
	check.call(points == main._to_points, "body points reach the target after a blend")
	var arm := PoseRetargeter.find_bone(skeleton, "LeftLowerArm")
	check.call(not skeleton.get_bone_pose_rotation(arm).is_equal_approx(Quaternion.IDENTITY),
		"the avatar is posed")
	for side in 2:
		var shown: PackedVector3Array = main._blended_fingers(side)
		check.call(shown.size() == 5 and shown == main._to_fingers[side],
			"fingers reach the target after a blend (side %d)" % side)
		check.call(is_equal_approx(main._hand_weight[side], 1.0), "finger weight fades in (side %d)" % side)
	var target: PackedVector3Array = main._to_fingers[0]
	check.call(HandPose.grip(target) > 0.5, "the shown left hand is closed (%.2f)" % HandPose.grip(target))

	# A new packet mid-blend must continue from what is on screen (T-001).
	main._on_packet_received(_packet(0, 3))
	_step(main, 33)
	main._on_packet_received(_packet(45, 4))
	_step(main, 1)
	_step(main, 16)
	var on_screen: PackedVector3Array = main._blended_fingers(0)
	main._on_packet_received(_packet(0, 5))
	_step(main, 0)
	var from: PackedVector3Array = main._from_fingers[0]
	var same := from.size() == on_screen.size()
	for i in mini(from.size(), on_screen.size()):
		same = same and from[i].is_equal_approx(on_screen[i])
	known_bug.call(same, "T-001", "a new hand pose blends from the fingers on screen")
	_free(main)


static func _test_games(check: Callable, tree: SceneTree) -> void:
	var main := _stage(tree)
	var env: Environment = main.world.environment
	var default_settings: BodyMotionSettings = main.settings
	var games: Array = main.GAMES
	for i in games.size() + 1:
		main.start_game(i)
		var path: String = games[i % games.size()]
		var game: MotionGame = main._game
		check.call((game == null) == (path == ""), "start_game(%d) starts %s" % [i, path])
		if game != null:
			check.call(main.settings == (game.motion if game.motion != null else default_settings),
				"%s gets its motion settings" % path)
			check.call(main._floor.visible == not game.hide_stage
				and main._avatar.visible == not game.hide_stage, "%s shows the stage as asked" % path)
			# Simulate a game that swaps the environment and camera.
			main.world.environment = Environment.new()
			var other := Camera3D.new()
			main.add_child(other)
			other.make_current()
			main._process(0.016)
			other.queue_free()
		else:
			check.call(main.settings == default_settings and main.world.environment == env
				and main.camera.current and main._floor.visible and main._avatar.visible,
				"free play restores settings, environment, camera, floor and avatar")
	main.start_game(-1)
	check.call(main._game != null and main._game_index == games.size() - 1, "left from free play wraps to the last game")
	main.start_game(0)
	_free(main)


## The sample jumps once (around frame 507) and closes its hands into fists at 1.5 s.
static func _test_jump_and_grip(check: Callable, tree: SceneTree) -> void:
	var main := _stage(tree)
	var jumps := [0]
	var jump_frames: Array[int] = []
	var grips: Array[String] = []
	main.jumped.connect(func() -> void: jumps[0] += 1)
	main.grip_changed.connect(func(side: String, closed: bool) -> void:
		grips.append("%s %s" % [side, "closed" if closed else "open"]))
	var frame := [0]
	main.jumped.connect(func() -> void: jump_frames.append(frame[0]))
	var previous := 0
	for i in _recording.packets.size():
		frame[0] = i
		var p := _packet(i, i + 1)
		var dt: int = p.timestamp_ms - previous if i > 0 else 33
		previous = p.timestamp_ms
		main._on_packet_received(p)
		_step(main, maxi(dt, 1))
	check.call(jumps[0] == 1 and jump_frames[0] > 480 and jump_frames[0] < 530,
		"jumped fires once for the sample's jump (%d times, frames %s)" % [jumps[0], jump_frames])
	check.call("Left closed" in grips and "Right closed" in grips,
		"grip_changed fires as the hands close (%s)" % [grips.slice(0, 4)])
	_free(main)


## Writes a packet as the phone does (MediaPipe axes: y down, z away from the camera).
static func _encode(packet: PosePacket) -> PackedByteArray:
	var count := packet.landmarks.size()
	var flags := 0
	if not packet.image_landmarks.is_empty():
		flags |= PosePacket.FLAG_IMAGE_LANDMARKS
	if not packet.hands.is_empty():
		flags |= PosePacket.FLAG_HANDS
	var bytes := PackedByteArray()
	bytes.resize(PosePacket.size_for(count, flags))
	bytes.encode_u32(0, 0x534F504D)
	bytes[4] = PosePacket.VERSION
	bytes[5] = flags
	bytes.encode_u16(6, count)
	bytes.encode_u32(8, packet.sequence)
	bytes.encode_u32(12, packet.timestamp_ms)
	var p := PosePacket.HEADER_SIZE
	for i in count:
		var v := packet.landmarks[i]
		bytes.encode_float(p, v.x)
		bytes.encode_float(p + 4, -v.y)
		bytes.encode_float(p + 8, -v.z)
		bytes.encode_float(p + 12, packet.visibility[i])
		p += PosePacket.LANDMARK_SIZE
	if flags & PosePacket.FLAG_IMAGE_LANDMARKS:
		bytes.encode_float(p, packet.image_aspect)
		p += 4
		for i in count:
			var u := packet.image_landmarks[i]
			bytes.encode_float(p, u.x / packet.image_aspect)
			bytes.encode_float(p + 4, u.y)
			p += PosePacket.IMAGE_LANDMARK_SIZE
	if flags & PosePacket.FLAG_HANDS:
		for hand in packet.hands:
			bytes.encode_float(p, 1.0 if not hand.is_empty() else 0.0)
			for i in hand.size():
				var q := p + 4 + i * 12
				bytes.encode_float(q, hand[i].x)
				bytes.encode_float(q + 4, -hand[i].y)
				bytes.encode_float(q + 8, -hand[i].z)
			p += PosePacket.HAND_SIZE
	return bytes
