class_name UdpPoseReceiver
extends RefCounted
## Receives pose packets over UDP and broadcasts a beacon so the phone can find the TV.
## Both formats: docs/pose-protocol.md.

signal packet_received(packet: PosePacket)

const DEFAULT_PORT := 5005
const BEACON_PORT := 5006
const BEACON_INTERVAL_MS := 1000
## About 10 s of live packets kept for save_recent().
const RECENT_COUNT := 300

var port := DEFAULT_PORT
var _socket: PacketPeerUDP
var _beacon: PacketPeerUDP
var _beacon_bytes := PackedByteArray()
var _next_beacon_ms := 0
var _recent: Array[PackedByteArray] = []


func start(p_port := DEFAULT_PORT) -> Error:
	port = p_port
	_socket = PacketPeerUDP.new()
	var err := _socket.bind(port)
	if err != OK:
		_socket = null
		return err

	_beacon = PacketPeerUDP.new()
	_beacon.set_broadcast_enabled(true)
	_beacon.set_dest_address("255.255.255.255", BEACON_PORT)
	_beacon_bytes = "MPTV".to_ascii_buffer()
	_beacon_bytes.resize(7)
	_beacon_bytes[4] = 1
	_beacon_bytes.encode_u16(5, port)
	return OK


func stop() -> void:
	if _socket != null:
		_socket.close()
		_socket = null
	if _beacon != null:
		_beacon.close()
		_beacon = null


## Call every frame: sends the beacon when due and emits each valid packet waiting on the socket.
func poll() -> void:
	if _socket == null:
		return
	var now := Time.get_ticks_msec()
	if now >= _next_beacon_ms:
		_next_beacon_ms = now + BEACON_INTERVAL_MS
		_beacon.put_packet(_beacon_bytes)
	while _socket.get_available_packet_count() > 0:
		var bytes := _socket.get_packet()
		var packet := PosePacket.decode(bytes)
		if packet != null:
			_recent.append(bytes)
			if _recent.size() > RECENT_COUNT:
				_recent.pop_front()
			packet_received.emit(packet)


## Writes the most recent packets as a recording file (same format as res://recordings).
func save_recent(path: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return
	for bytes in _recent:
		file.store_buffer(bytes)
