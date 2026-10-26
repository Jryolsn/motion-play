class_name PosePacket
extends RefCounted
## One pose from the phone. Wire format: docs/pose-protocol.md.

const MAGIC := "MPOS"
const VERSION := 1
const HEADER_SIZE := 16
const LANDMARK_SIZE := 16
## Flag bit: image landmarks follow the world landmarks.
const FLAG_IMAGE_LANDMARKS := 1
const IMAGE_LANDMARK_SIZE := 8

var sequence := 0
var timestamp_ms := 0
## Godot axes: y up, +z towards the camera, the person's left side at +x.
var landmarks := PackedVector3Array()
var visibility := PackedFloat32Array()
## Landmarks in the upright, unmirrored camera frame: x right, y down, both in units of the
## frame height (so x runs 0..aspect). Empty if the sender did not include them.
var image_landmarks := PackedVector2Array()
## Camera frame width / height.
var image_aspect := 0.0


static func size_for(count: int, flags := 0) -> int:
	var size := HEADER_SIZE + count * LANDMARK_SIZE
	if flags & FLAG_IMAGE_LANDMARKS:
		size += 4 + count * IMAGE_LANDMARK_SIZE
	return size


## Bytes this packet takes on the wire.
func byte_size() -> int:
	return size_for(landmarks.size(), FLAG_IMAGE_LANDMARKS if not image_landmarks.is_empty() else 0)


## Returns null if the bytes at offset are not a complete packet.
static func decode(bytes: PackedByteArray, offset := 0) -> PosePacket:
	if bytes.size() < offset + HEADER_SIZE:
		return null
	if bytes.slice(offset, offset + 4).get_string_from_ascii() != MAGIC:
		return null
	if bytes[offset + 4] != VERSION:
		return null
	var flags := bytes[offset + 5]
	var count := bytes.decode_u16(offset + 6)
	if bytes.size() < offset + size_for(count, flags):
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
	if flags & FLAG_IMAGE_LANDMARKS:
		packet.image_aspect = bytes.decode_float(p)
		p += 4
		packet.image_landmarks.resize(count)
		for i in count:
			packet.image_landmarks[i] = Vector2(
				bytes.decode_float(p) * packet.image_aspect, bytes.decode_float(p + 4)
			)
			p += IMAGE_LANDMARK_SIZE
	return packet
