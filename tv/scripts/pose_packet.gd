class_name PosePacket
extends RefCounted
## One pose from the phone. Wire format: docs/pose-protocol.md.

const MAGIC := "MPOS"
const VERSION := 1
const HEADER_SIZE := 16
const LANDMARK_SIZE := 16

var sequence := 0
var timestamp_ms := 0
## Godot axes: y up, +z towards the camera, the person's left side at +x.
var landmarks := PackedVector3Array()
var visibility := PackedFloat32Array()


static func size_for(count: int) -> int:
	return HEADER_SIZE + count * LANDMARK_SIZE


## Returns null if the bytes at offset are not a complete packet.
static func decode(bytes: PackedByteArray, offset := 0) -> PosePacket:
	if bytes.size() < offset + HEADER_SIZE:
		return null
	if bytes.slice(offset, offset + 4).get_string_from_ascii() != MAGIC:
		return null
	if bytes[offset + 4] != VERSION:
		return null
	var count := bytes.decode_u16(offset + 6)
	if bytes.size() < offset + size_for(count):
		return null

	var packet := PosePacket.new()
	packet.sequence = bytes.decode_u32(offset + 8)
	packet.timestamp_ms = bytes.decode_u32(offset + 12)
	packet.landmarks.resize(count)
	packet.visibility.resize(count)
	var p := offset + HEADER_SIZE
	for i in count:
		# MediaPipe world space has y down and -z towards the camera.
		packet.landmarks[i] = Vector3(
			bytes.decode_float(p), -bytes.decode_float(p + 4), -bytes.decode_float(p + 8)
		)
		packet.visibility[i] = bytes.decode_float(p + 12)
		p += LANDMARK_SIZE
	return packet
