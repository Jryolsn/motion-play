extends RefCounted
## Decodes the golden packets in docs/fixtures (shared with the phone's PosePacketEncoderTest,
## values from make_fixtures.py), so the two apps cannot drift apart.

const ASPECT := 0.5625


static func run(check: Callable) -> void:
	var dir := ProjectSettings.globalize_path("res://").path_join("../docs/fixtures")
	var with_hands := _read(check, dir, "pose_with_hands.bin")
	var one_hand := _read(check, dir, "pose_left_hand_only.bin")
	var no_hands := _read(check, dir, "pose_without_hands.bin")
	var beacon := _read(check, dir, "beacon.bin")
	if with_hands.is_empty() or one_hand.is_empty() or no_hands.is_empty() or beacon.is_empty():
		return
	check.call(with_hands.size() == 1324 and one_hand.size() == 1324 and no_hands.size() == 812,
		"fixture sizes match the protocol")

	var p := PosePacket.decode(with_hands)
	check.call(p != null, "fixture with hands decodes")
	if p == null:
		return
	check.call(p.sequence == 0x01020304 and p.timestamp_ms == 123456789, "sequence and timestamp")
	check.call(p.landmarks.size() == 33 and p.visibility.size() == 33, "33 landmarks")
	var bad := PackedStringArray()
	for i in 33:
		# On the wire y = -(i + 0.5) and z = i + 0.75; the TV flips y and z.
		if p.landmarks[i] != Vector3(i + 0.25, i + 0.5, -(i + 0.75)):
			bad.append("world %d %s" % [i, p.landmarks[i]])
		if p.visibility[i] != i / 64.0:
			bad.append("visibility %d" % i)
		if not p.image_landmarks[i].is_equal_approx(Vector2(i / 32.0 * ASPECT, 1.0 - i / 64.0)):
			bad.append("image %d %s" % [i, p.image_landmarks[i]])
	check.call(p.image_aspect == ASPECT, "frame aspect")
	check.call(p.hands.size() == 2, "two hands")
	if p.hands.size() == 2:
		for side in 2:
			var base := 100.0 if side == 0 else 200.0
			for j in 21:
				var v := Vector3(base + j * 1.5, -(base + j * 1.5 + 0.5), -(base + j * 1.5 + 1.0))
				if p.hands[side].size() != 21 or p.hands[side][j] != v:
					bad.append("hand %d point %d" % [side, j])
					break
	check.call(bad.is_empty(), "fixture fields decode in place (%s)" % ", ".join(bad.slice(0, 5)))

	var q := PosePacket.decode(one_hand)
	check.call(q != null and q.hands.size() == 2 and q.hands[0].size() == 21 and q.hands[1].is_empty(),
		"a missing right hand decodes as empty, the left stays first")
	var r := PosePacket.decode(no_hands)
	check.call(r != null and r.hands.is_empty() and r.image_landmarks.size() == 33
		and r.byte_size() == 812, "fixture without hands decodes")

	# The TV writes the beacon; it must be byte for byte the fixture the phone parses.
	var receiver := UdpPoseReceiver.new()
	check.call(receiver.start(47307) == OK, "receiver starts for the beacon check")
	check.call(receiver._beacon_bytes == beacon.slice(0, 5) + _port_bytes(47307),
		"the TV's beacon matches the fixture layout")
	receiver.stop()


static func _port_bytes(port: int) -> PackedByteArray:
	var out := PackedByteArray([0, 0])
	out.encode_u16(0, port)
	return out


static func _read(check: Callable, dir: String, name: String) -> PackedByteArray:
	var bytes := FileAccess.get_file_as_bytes(dir.path_join(name))
	check.call(not bytes.is_empty(), "fixture %s found in docs/fixtures" % name)
	return bytes
