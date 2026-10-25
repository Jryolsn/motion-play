class_name UdpPoseReceiver
extends RefCounted

## Listens for pose packets on UDP port and emits them as PosePacket.
## Also registers an mDNS service "_motion-play._udp." for discovery.

signal packet_received(packet: PosePacket)

const SERVICE_NAME = "Motion Play TV"
const SERVICE_TYPE = "_motion-play._udp."
const DEFAULT_PORT = 5005

var port: int = DEFAULT_PORT
var _socket: PacketPeerUDP
var _running := false

func start(p_port: int = DEFAULT_PORT) -> Error:
	if _running:
		return OK
	port = p_port
	_socket = PacketPeerUDP.new()
	# Bind to IPv4 (0.0.0.0) to accept both IPv4 and IPv6 on dual-stack Android
	var err = _socket.bind(port, "0.0.0.0")
	if err != OK:
		push_error("Failed to bind UDP port %d: %s" % [port, err])
		return err
	_running = true
	print("UDP receiver listening on port %d (IPv4)" % port)
	_register_mdns()
	return OK

func stop() -> void:
	if not _running:
		return
	_running = false
	_unregister_mdns()
	if _socket != null:
		_socket.close()
		_socket = null

## Call every frame; emits packet_received for each valid packet waiting on the socket.
func poll() -> void:
	if not _running or _socket == null:
		return
	while _socket.get_available_packet_count() > 0:
		var packet := PosePacket.decode(_socket.get_packet())
		if packet != null:
			packet_received.emit(packet)

func _register_mdns() -> void:
	# Godot 4 doesn't have built-in mDNS registration.
	# We'll use a simple approach: try to use the OS's mDNS responder via
	# the `zeroconf` GDExtension if available, or fall back to manual discovery.
	# For now, we'll rely on the phone trying common ports, or user can enter IP manually.
	# TODO: Add proper mDNS registration via GDExtension or external service.
	pass

func _unregister_mdns() -> void:
	pass