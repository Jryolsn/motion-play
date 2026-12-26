extends Node3D
## Shows the avatar and drives it from a live UDP pose stream or a recorded file.

const AVATAR_PATH := "res://avatars/avatar.glb"
const RECORDING_PATH := "res://recordings/sample.mpose"
## No packet for this long: the phone sees nobody (it sends nothing then) or Wi-Fi hiccups.
## Kept above 500 ms so _take() treats the gap as a restart and the hint updates at once.
const PLAYER_GONE_MS := 700
## Give up on the phone and show the recording after this long. Lower it (to ~3000) once
## the phone sends a heartbeat while it sees nobody (T-070).
const LIVE_TIMEOUT_MS := 15000
## The last ~10 s of live data, saved for offline debugging (pull with adb run-as).
const CAPTURE_PATH := "user://live.mpose"
const CAPTURE_INTERVAL_MS := 5000
## Games picked with left/right on the remote. "" is free play with just the avatar.
const GAMES := [
	"", "res://games/copy_pose/copy_pose.gd", "res://games/catch_stars/catch_stars.gd",
	"res://games/jump_logs/jump_logs.gd", "res://games/runner/runner.gd",
]
## Started on the first run, before a game has been picked.
const DEFAULT_GAME := "res://games/runner/runner.gd"
const PREFS_PATH := MotionGame.PREFS_PATH
const BANNER_S := 2.5
const BANNER_FADE_S := 0.5

## Emitted once each time the player's feet leave the floor by settings.jump_threshold.
signal jumped
## Emitted for each new pose, in avatar space as shown on the TV (see MotionGame._game_pose).
signal pose_updated(points: PackedVector3Array, visibility: PackedFloat32Array)
## Emitted when the player closes or opens a hand. side is the player's own "Left"/"Right".
signal grip_changed(side: String, closed: bool)

## Keep showing a lost hand's fingers this long before relaxing them.
const HAND_HOLD_MS := 400
## Seconds for the fingers to ease to and from the rest pose.
const HAND_FADE_S := 0.25

## Which movements this game uses. Swap in a saved .tres to change them per game.
@export var settings: BodyMotionSettings = BodyMotionSettings.new()

## Where the avatar stands relative to the stage center (after settings), in meters.
var body_offset := Vector3.ZERO
## Where the player stands, before settings: x to their left, y off the floor, z towards the camera.
var player_offset := Vector3.ZERO
## How closed the player's left and right hands are: 0 open, 1 fist. Holds the last value
## while a hand is not seen.
var left_grip := 0.0
var right_grip := 0.0
## Whether the player's left/right hand is closed (with hysteresis, see settings).
var hand_closed := [false, false]
## How the player should move so the phone sees the whole body (FramingGuide.Hint).
var framing_hint := FramingGuide.Hint.NO_BODY

var _retargeter: PoseRetargeter
var _recording: PoseRecording
var _receiver: UdpPoseReceiver
var _filter := OneEuroFilter.new()
var _placement := BodyPlacement.new()
var _offset_filter := OneEuroFilter.new()
var _from_offset := Vector3.ZERO
var _to_offset := Vector3.ZERO
var _in_jump := false
var _avatar: Node3D
## The shown packet's image landmarks (x in frame heights, not mirrored) and frame aspect,
## for games that care where the player is in the camera's frame.
var image_landmarks := PackedVector2Array()
var image_aspect := 0.0
## Newest packet from the phone, not yet shown.
var _live_packet: PosePacket
## Packet most recently applied to the avatar.
var _shown_packet: PosePacket
# Poses arrive at ~30 Hz but the TV draws at 60 fps, so each frame blends from the pose on
# screen when the newest packet came in towards that packet. Costs about one packet of delay.
var _from_points := PackedVector3Array()
var _to_points := PackedVector3Array()
var _visibility := PackedFloat32Array()
var _blend_start_ms := 0
var _blend_ms := 33.0
# Packet timing over the last second, shown in the HUD to spot Wi-Fi jitter.
var _packet_times: Array[int] = []
var _status := ""
var _using_live := false
var _hud: Label
var _framing := FramingGuide.new()
var _framing_label: Label
var _last_live_time := -LIVE_TIMEOUT_MS
var _next_capture_ms := 0
var _game: MotionGame
## The TV view, for games that place things on screen.
var camera: Camera3D
## The stage's environment; games may swap world.environment, start_game puts it back.
var world: WorldEnvironment
var _default_environment: Environment
var _floor: MeshInstance3D
var _skeleton: Skeleton3D
var _game_index := 0
## Big game name in the middle of the screen after switching, and how long it stays.
var _banner: Label
var _banner_left := 0.0
var _show_hud := true
var _default_settings: BodyMotionSettings
# Per player hand (left, right): smoothed finger bends blended like the body points.
var _finger_filters := [OneEuroFilter.new(4.0, 1.0), OneEuroFilter.new(4.0, 1.0)]
var _from_fingers: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
var _to_fingers: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
var _hand_seen_ms := [-HAND_HOLD_MS, -HAND_HOLD_MS]
var _hand_weight := [0.0, 0.0]


func _ready() -> void:
	MotionGame.clear_old_records()
	_build_stage()
	_default_settings = settings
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
	_avatar = avatar
	add_child(avatar)
	var skeleton := find_skeleton(avatar)
	if skeleton == null:
		_status = "Avataren har inget skelett"
		return
	_skeleton = skeleton
	_retargeter = PoseRetargeter.new(skeleton)
	if not _retargeter.is_valid():
		_status = "Ben saknas: %s" % ", ".join(_retargeter.missing_bones())
		return
	var forward := skeleton.global_basis * _retargeter.rest_forward()
	avatar.rotate_y(-atan2(forward.x, forward.z))
	var prefs := ConfigFile.new()
	prefs.load(PREFS_PATH)
	_show_hud = prefs.get_value("game", "hud", true)
	var saved: String = prefs.get_value("game", "path", DEFAULT_GAME)
	start_game(maxi(GAMES.find(saved), 0) if saved in GAMES else prefs.get_value("game", "index", 0))


func _process(delta: float) -> void:
	if _receiver != null:
		_receiver.poll()

	var silent_ms := Time.get_ticks_msec() - _last_live_time
	var live := silent_ms < LIVE_TIMEOUT_MS
	if silent_ms < PLAYER_GONE_MS and Time.get_ticks_msec() >= _next_capture_ms:
		_next_capture_ms = Time.get_ticks_msec() + CAPTURE_INTERVAL_MS
		_receiver.save_recent(CAPTURE_PATH)
	if live != _using_live:
		_using_live = live
		_status = "Live från telefon" if live else "Ingen live-data, visar inspelning"
		_filter.reset()
		recenter()

	if _retargeter != null and _retargeter.is_valid():
		var packet: PosePacket = null
		if _using_live:
			packet = _live_packet
		elif _recording != null:
			packet = _recording.advance(delta)
		if packet != null and packet != _shown_packet:
			_take(packet)
		_show_blended()
		# Games that hide the stage don't need the avatar posed.
		if _avatar.visible:
			_show_fingers(delta)

	if _using_live and silent_ms > PLAYER_GONE_MS:
		_framing.set_no_body()
	framing_hint = _framing.hint if _using_live else FramingGuide.Hint.NONE
	_framing_label.text = "" if not settings.show_framing_hints \
		else _framing.text() if _using_live else "Starta Motion Play på telefonen för att spela"
	if _game != null and _using_live and framing_hint != FramingGuide.Hint.NONE \
			and settings.show_framing_hints:
		_framing_label.text += "\nSpelet väntar på dig"

	var source := "Live" if _using_live else "Inspelning"
	_hud.visible = _show_hud and (_game == null or _game.show_debug_hud)
	_banner_left = maxf(_banner_left - delta, 0.0)
	_banner.modulate.a = clampf(_banner_left / BANNER_FADE_S, 0.0, 1.0)
	_hud.text = "%s · %d fps%s%s%s\n%s (◀ ▶ byter spel, OK startar om, ▲ ▼ döljer info)" % [
		source, Engine.get_frames_per_second(), _packet_stats(), _placement_stats(),
		"\n" + _status if _status else "", _game.title if _game != null else "Fri lek"
	]


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_right"):
		start_game(_game_index + 1)
	elif event.is_action_pressed("ui_left"):
		start_game(_game_index - 1)
	elif event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down"):
		_show_hud = not _show_hud
		_save_pref("hud", _show_hud)
	elif event.is_action_pressed("ui_accept"):
		recenter()
		if _game != null:
			_game._game_restart()


## Switch to GAMES[index] (wrapping around) and remember it for the next start.
func start_game(index: int) -> void:
	if _game != null:
		_game.queue_free()
		_game = null
	_game_index = posmod(index, GAMES.size())
	settings = _default_settings
	world.environment = _default_environment
	camera.make_current()
	var path: String = GAMES[_game_index]
	if path != "":
		_game = (load(path) as GDScript).new() as MotionGame
		if _game.motion != null:
			settings = _game.motion
		_game.stage = self
		add_child(_game)
	_floor.visible = _game == null or not _game.hide_stage
	if _avatar != null:
		_avatar.visible = _floor.visible
	recenter()
	_banner.text = "◀  %s  ▶" % (_game.title if _game != null else "Fri lek")
	_banner_left = BANNER_S
	_save_pref("index", _game_index)
	_save_pref("path", path)


func _save_pref(key: String, value: Variant) -> void:
	var prefs := ConfigFile.new()
	prefs.load(PREFS_PATH)
	prefs.set_value("game", key, value)
	prefs.save(PREFS_PATH)


## Where the avatar's left and right hands are on screen, as a share of the viewport size
## (0..1, y down). Empty without an avatar.
func hand_screen_positions() -> PackedVector2Array:
	var out := PackedVector2Array()
	if _skeleton == null:
		return out
	var size := get_viewport().get_visible_rect().size
	for bone_name in ["LeftHand", "RightHand"]:
		var bone := PoseRetargeter.find_bone(_skeleton, bone_name)
		if bone < 0:
			continue
		var world := _skeleton.global_transform * _skeleton.get_bone_global_pose(bone).origin
		out.append(camera.unproject_position(world) / size)
	return out


## True while poses come from the phone, false while the recording plays.
func is_live() -> bool:
	return _using_live


## False while the framing hints ask the player to move. True while the recording plays.
func player_in_view() -> bool:
	return framing_hint == FramingGuide.Hint.NONE or not settings.show_framing_hints


## Forget the floor height and take the player's current distance as the new home.
func recenter() -> void:
	_placement.reset()
	_offset_filter.reset()
	_from_offset = Vector3.ZERO
	_to_offset = Vector3.ZERO
	_in_jump = false


func _placement_stats() -> String:
	if not _placement.has_data:
		return ""
	return "\nSida %+.2f m · höjd %.2f m · fram %+.2f m (avstånd %.1f m)" % [
		player_offset.x, player_offset.y, player_offset.z, _placement.distance
	]


## Packets per second and the longest gap between packets during the last second.
func _packet_stats() -> String:
	var now := Time.get_ticks_msec()
	while not _packet_times.is_empty() and now - _packet_times[0] > 1000:
		_packet_times.pop_front()
	if _packet_times.size() < 2:
		return ""
	var gap := 0
	for i in range(1, _packet_times.size()):
		gap = maxi(gap, _packet_times[i] - _packet_times[i - 1])
	return " · %d paket/s, max lucka %d ms" % [_packet_times.size(), gap]


func _on_packet_received(packet: PosePacket) -> void:
	# Drop late (reordered) packets. A big jump back means the phone app restarted.
	if _live_packet != null and packet.sequence <= _live_packet.sequence \
			and _live_packet.sequence - packet.sequence < 30:
		return
	_last_live_time = Time.get_ticks_msec()
	_packet_times.append(_last_live_time)
	_live_packet = packet


func _take(packet: PosePacket) -> void:
	var dt := 0.0
	if _shown_packet != null and packet.timestamp_ms > _shown_packet.timestamp_ms:
		dt = (packet.timestamp_ms - _shown_packet.timestamp_ms) / 1000.0
		if dt > 0.5:
			dt = 0.0
	_shown_packet = packet
	image_landmarks = packet.image_landmarks
	image_aspect = packet.image_aspect
	var points := _filter.filter(packet.landmarks, dt)
	_visibility = packet.visibility
	if not settings.allow_turning:
		points = PoseRetargeter.facing_camera(points)
	if settings.mirror:
		points = PoseRetargeter.mirrored(points)
		_visibility = PoseRetargeter.mirrored_visibility(_visibility)
	pose_updated.emit(points, _visibility)
	_from_points = _blended_points() if _to_points.size() == points.size() else points
	_to_points = points
	_blend_start_ms = Time.get_ticks_msec()
	_blend_ms = clampf(dt * 1000.0, 15.0, 100.0) if dt > 0.0 else 33.0
	_take_placement(packet, dt)
	_take_hands(packet, dt)
	if _using_live:
		_framing.update(packet, dt)


func _take_hands(packet: PosePacket, dt: float) -> void:
	for side in 2:
		var points: PackedVector3Array = packet.hands[side] if side < packet.hands.size() \
			else PackedVector3Array()
		var target := HandPose.bends(points, side == 0)
		if target.is_empty():
			_finger_filters[side].reset()
			continue
		_hand_seen_ms[side] = Time.get_ticks_msec()
		var grip := HandPose.grip(target)
		if side == 0:
			left_grip = grip
		else:
			right_grip = grip
		var closed: bool = hand_closed[side]
		if grip > settings.grip_closed and not closed or grip < settings.grip_open and closed:
			hand_closed[side] = not closed
			grip_changed.emit("Left" if side == 0 else "Right", not closed)
		target = _finger_filters[side].filter(target, dt)
		_from_fingers[side] = _blended_fingers(side) if _to_fingers[side].size() == target.size() \
			else target
		_to_fingers[side] = target


func _show_fingers(delta: float) -> void:
	for side in 2:
		var seen: bool = Time.get_ticks_msec() - _hand_seen_ms[side] < HAND_HOLD_MS
		var target := 1.0 if seen and settings.track_fingers else 0.0
		_hand_weight[side] = move_toward(_hand_weight[side], target, delta / HAND_FADE_S)
		# Mirrored, the player's left hand drives the avatar's right.
		var avatar_side := "Left" if (side == 0) != settings.mirror else "Right"
		_retargeter.apply_fingers(avatar_side, _blended_fingers(side), _hand_weight[side])


func _blended_fingers(side: int) -> PackedVector3Array:
	var t := clampf((Time.get_ticks_msec() - _blend_start_ms) / _blend_ms, 0.0, 1.0)
	var from: PackedVector3Array = _from_fingers[side]
	var to: PackedVector3Array = _to_fingers[side]
	if t >= 1.0 or from.size() != to.size():
		return to
	var out := PackedVector3Array()
	out.resize(to.size())
	for i in out.size():
		out[i] = from[i].lerp(to[i], t)
	return out


func _take_placement(packet: PosePacket, dt: float) -> void:
	_placement.camera_fov = settings.camera_fov
	if not _placement.update(packet, dt):
		return
	player_offset = _placement.offset
	if not _in_jump and player_offset.y > settings.jump_threshold:
		_in_jump = true
		jumped.emit()
	elif _in_jump and player_offset.y < settings.jump_threshold * 0.5:
		_in_jump = false
	_offset_filter.min_cutoff = settings.smoothing_min_cutoff
	_offset_filter.beta = settings.smoothing_beta
	var target := settings.stage_offset(player_offset)
	_from_offset = body_offset
	_to_offset = _offset_filter.filter(PackedVector3Array([target]), dt)[0]


func _show_blended() -> void:
	if not _to_points.is_empty() and _avatar.visible:
		_retargeter.apply(_blended_points(), _visibility)
	body_offset = _blended_offset()
	_avatar.position = body_offset


func _blended_offset() -> Vector3:
	var t := clampf((Time.get_ticks_msec() - _blend_start_ms) / _blend_ms, 0.0, 1.0)
	return _from_offset.lerp(_to_offset, t)


func _blended_points() -> PackedVector3Array:
	var t := clampf((Time.get_ticks_msec() - _blend_start_ms) / _blend_ms, 0.0, 1.0)
	if t >= 1.0:
		return _to_points
	var out := PackedVector3Array()
	out.resize(_to_points.size())
	for i in out.size():
		out[i] = _from_points[i].lerp(_to_points[i], t)
	return out


func _build_stage() -> void:
	camera = Camera3D.new()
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
	world = WorldEnvironment.new()
	world.environment = env
	_default_environment = env
	add_child(world)

	_floor = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(4, 4)
	_floor.mesh = plane
	add_child(_floor)

	var layer := CanvasLayer.new()
	_hud = Label.new()
	_hud.position = Vector2(48, 32)
	_hud.add_theme_font_size_override("font_size", 28)
	layer.add_child(_hud)
	_framing_label = Label.new()
	_framing_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_framing_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_framing_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_framing_label.offset_bottom = -64
	_framing_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_framing_label.add_theme_font_size_override("font_size", 56)
	_framing_label.add_theme_constant_override("outline_size", 12)
	_framing_label.add_theme_color_override("font_outline_color", Color.BLACK)
	layer.add_child(_framing_label)
	_banner = Label.new()
	_banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner.grow_vertical = Control.GROW_DIRECTION_BOTH
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.add_theme_font_size_override("font_size", 80)
	_banner.add_theme_constant_override("outline_size", 16)
	_banner.add_theme_color_override("font_outline_color", Color.BLACK)
	_banner.modulate.a = 0.0
	layer.add_child(_banner)
	add_child(layer)


static func find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for child in node.get_children():
		var found := find_skeleton(child)
		if found != null:
			return found
	return null
