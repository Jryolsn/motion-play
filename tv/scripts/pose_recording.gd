class_name PoseRecording
extends RefCounted
## Plays back a file of concatenated pose packets in real time, looping.

var packets: Array[PosePacket] = []
var _time_ms := 0.0
var _index := 0


static func load_file(path: String) -> PoseRecording:
	var bytes := FileAccess.get_file_as_bytes(path)
	var recording := PoseRecording.new()
	var offset := 0
	while true:
		var packet := PosePacket.decode(bytes, offset)
		if packet == null:
			break
		recording.packets.append(packet)
		offset += PosePacket.size_for(packet.landmarks.size())
	return recording if not recording.packets.is_empty() else null


## Moves playback forward and returns the packet for the current time.
func advance(delta: float) -> PosePacket:
	var start := packets[0].timestamp_ms
	var duration := packets[-1].timestamp_ms - start
	_time_ms += delta * 1000.0
	if _time_ms > duration:
		_time_ms = 0.0
		_index = 0
	while _index + 1 < packets.size() and packets[_index + 1].timestamp_ms - start <= _time_ms:
		_index += 1
	return packets[_index]
