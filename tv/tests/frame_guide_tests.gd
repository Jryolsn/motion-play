extends RefCounted
## FrameGuide checks, run from run_tests.gd.

const Hint := FrameGuide.Hint


static func run(check: Callable) -> void:
	var recording := PoseRecording.load_file("res://recordings/sample.mpose")
	var base: PosePacket = recording.packets[30]
	var aspect := base.image_aspect
	check.call(FrameGuide.evaluate(base) == Hint.OK, "sample frame fits the camera view (%d)" % FrameGuide.evaluate(base))
	check.call(FrameGuide.evaluate(null) == Hint.NO_PLAYER, "no packet means no player")

	for case in [
		[Vector2(0, 0.3), 1.0, Hint.SHOW_FEET],
		[Vector2(0, -0.3), 1.0, Hint.SHOW_HEAD],
		[Vector2.ZERO, 2.0, Hint.MOVE_BACK],
		[Vector2.ZERO, 0.5, Hint.MOVE_CLOSER],
		[Vector2(-0.4 * aspect, 0), 1.0, Hint.STEP_LEFT],
		[Vector2(0.4 * aspect, 0), 1.0, Hint.STEP_RIGHT],
	]:
		var got := FrameGuide.evaluate(_moved(base, case[0], case[1]))
		check.call(got == case[2], "image moved %s scaled %s: hint %d, expected %d" % [case[0], case[1], got, case[2]])

	var hidden := _moved(base, Vector2.ZERO, 1.0)
	hidden.visibility[23] = 0.0
	check.call(FrameGuide.evaluate(hidden) == Hint.NO_PLAYER, "hidden hip means no player")

	var guide := FrameGuide.new()
	guide.update(base, 0.0)
	check.call(guide.hint == Hint.OK and guide.message() == "", "guide starts with the first packet's hint")
	var far := _moved(base, Vector2.ZERO, 0.5)
	guide.update(far, 0.1)
	check.call(guide.hint == Hint.OK, "a short glitch does not change the hint")
	guide.update(base, 0.1)
	for i in 6:
		guide.update(far, 0.1)
	check.call(guide.hint == Hint.MOVE_CLOSER, "a lasting change shows the new hint")
	check.call(guide.message() != "", "hints have a message")


## A copy of the packet with its image landmarks scaled around the frame center and moved.
static func _moved(packet: PosePacket, move: Vector2, scale: float) -> PosePacket:
	var out := PosePacket.new()
	out.landmarks = packet.landmarks.duplicate()
	out.visibility = packet.visibility.duplicate()
	out.image_aspect = packet.image_aspect
	var center := Vector2(packet.image_aspect * 0.5, 0.5)
	for p in packet.image_landmarks:
		out.image_landmarks.append(center + (p - center) * scale + move)
	return out
