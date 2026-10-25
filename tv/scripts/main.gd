extends Node3D
## Shows the avatar and drives it from a live UDP pose stream or a recorded file.

const AVATAR_PATH := "res://avatars/avatar.vrm"
const RECORDING_PATH := "res://recordings/sample.mpose"
## Fall back to the recording when no live packet has arrived for this long.
const LIVE_TIMEOUT_MS := 2000

## Move like a mirror image: raise your right hand and the avatar's hand on that side goes up.
@export var mirror := true

var _retargeter: PoseRetargeter
var _recording: PoseRecording
var _receiver: UdpPoseReceiver
var _filter := OneEuroFilter.new()
## Newest packet from the phone, not yet shown.
var _live_packet: PosePacket
## Packet most recently applied to the avatar.
var _shown_packet: PosePacket
var _status := ""
var _using_live := false
var _hud: Label
var _last_live_time := -LIVE_TIMEOUT_MS


func _ready() -> void:
	_build_stage()
	_recording = PoseRecording.load_file(RECORDING_PATH)

	_receiver = UdpPoseReceiver.new()
	_receiver.packet_received.connect(_on_packet_received)
	var err := _receiver.start()
	if err != OK:
		_status = "UDP-lyssnare misslyckades: %s" % err
	else:
		_status = "Väntar på telefon (port %d)..." % _receiver.port

	var avatar_scene := load(AVATAR_PATH) as PackedScene
	if avatar_scene == null:
		_status = "Avatar saknas: %s" % AVATAR_PATH
		return
	var avatar := avatar_scene.instantiate() as Node3D
	add_child(avatar)
	var skeleton := find_skeleton(avatar)
	if skeleton == null:
		_status = "Avataren har inget skelett"
		return
	_retargeter = PoseRetargeter.new(skeleton)
	if not _retargeter.is_valid():
		_status = "Ben saknas: %s" % ", ".join(_retargeter.missing_bones())
		return
	var forward := skeleton.global_basis * _retargeter.rest_forward()
	avatar.rotate_y(-atan2(forward.x, forward.z))


func _process(delta: float) -> void:
	if _receiver != null:
		_receiver.poll()

	var live := Time.get_ticks_msec() - _last_live_time < LIVE_TIMEOUT_MS
	if live != _using_live:
		_using_live = live
		_status = "Live från telefon" if live else "Ingen live-data, visar inspelning"
		_filter.reset()

	if _retargeter != null and _retargeter.is_valid():
		var packet: PosePacket = null
		if _using_live:
			packet = _live_packet
		elif _recording != null:
			packet = _recording.advance(delta)
		if packet != null and packet != _shown_packet:
			_show(packet)

	var source := "Live" if _using_live else "Inspelning"
	_hud.text = "%s · %d fps%s" % [
		source, Engine.get_frames_per_second(), "\n" + _status if _status else ""
	]


func _on_packet_received(packet: PosePacket) -> void:
	# UDP can reorder packets; ignore anything older than what we already have.
	if _live_packet != null and _using_live and packet.sequence <= _live_packet.sequence \
			and _live_packet.sequence - packet.sequence < 1000:
		return
	_last_live_time = Time.get_ticks_msec()
	_live_packet = packet


func _show(packet: PosePacket) -> void:
	var dt := 0.0
	if _shown_packet != null and packet.timestamp_ms > _shown_packet.timestamp_ms:
		dt = (packet.timestamp_ms - _shown_packet.timestamp_ms) / 1000.0
		if dt > 0.5:
			dt = 0.0
	_shown_packet = packet
	var points := _filter.filter(packet.landmarks, dt)
	var visibility := packet.visibility
	if mirror:
		points = PoseRetargeter.mirrored(points)
		visibility = PoseRetargeter.mirrored_visibility(visibility)
	_retargeter.apply(points, visibility)


func _build_stage() -> void:
	var camera := Camera3D.new()
	camera.fov = 40.0
	add_child(camera)
	camera.look_at_from_position(Vector3(0, 1.0, 3.6), Vector3(0, 0.85, 0))

	var light := DirectionalLight3D.new()
	add_child(light)
	light.look_at_from_position(Vector3(1, 2, 2), Vector3.ZERO)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.13, 0.15, 0.2)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 0.6
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)

	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(4, 4)
	floor_mesh.mesh = plane
	add_child(floor_mesh)

	var layer := CanvasLayer.new()
	_hud = Label.new()
	_hud.position = Vector2(48, 32)
	_hud.add_theme_font_size_override("font_size", 28)
	layer.add_child(_hud)
	add_child(layer)


static func find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for child in node.get_children():
		var found := find_skeleton(child)
		if found != null:
			return found
	return null
