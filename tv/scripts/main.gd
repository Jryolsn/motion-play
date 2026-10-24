extends Node3D
## Shows the avatar and drives it from a pose source (a recorded file for now).

const AVATAR_PATH := "res://avatars/avatar.vrm"
const RECORDING_PATH := "res://recordings/sample.mpose"

## Move like a mirror image: raise your right hand and the avatar's hand on that side goes up.
@export var mirror := true

var _retargeter: PoseRetargeter
var _recording: PoseRecording
var _filter := OneEuroFilter.new()
var _last_packet: PosePacket
var _status := ""
var _hud: Label


func _ready() -> void:
	_build_stage()
	_recording = PoseRecording.load_file(RECORDING_PATH)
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
	if _retargeter != null and _retargeter.is_valid() and _recording != null:
		_show(_recording.advance(delta))
	_hud.text = "Inspelning · %d fps%s" % [
		Engine.get_frames_per_second(), "\n" + _status if _status else ""
	]


func _show(packet: PosePacket) -> void:
	if packet == _last_packet:
		return
	var dt := 0.0
	if _last_packet != null and packet.timestamp_ms > _last_packet.timestamp_ms:
		dt = (packet.timestamp_ms - _last_packet.timestamp_ms) / 1000.0
	_last_packet = packet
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
