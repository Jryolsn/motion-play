extends MotionGame
## "Hoppa över stockarna": logs roll along the floor towards the avatar; jump over them.

const RESTART_DELAY := 6.0
## A jump counts as airborne this long after the jumped signal, in seconds.
const JUMP_GRACE := 0.4
const LOG_RADIUS := 0.12

var _round: JumpRound
var _info: Label
var _logs: Array[MeshInstance3D] = []
var _log_mesh: CylinderMesh
var _jump_left := 0.0
var _restart_in := 0.0
var _record := false
var _flash := 0.0


func _init() -> void:
	title = "Hoppa över stockarna"
	instructions = "Hoppa när stocken kommer fram till dig\nTre missar och det är slut"
	motion = preload("res://games/jump_logs/motion.tres")


func _game_start() -> void:
	begin_round()
	_round = JumpRound.new()
	_restart_in = 0.0
	_record = false
	_clear_logs()
	_log_mesh = CylinderMesh.new()
	_log_mesh.top_radius = LOG_RADIUS
	_log_mesh.bottom_radius = LOG_RADIUS
	_log_mesh.height = 0.9
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.55, 0.35, 0.18)
	_log_mesh.material = wood
	_info = Label.new()
	_info.add_theme_font_size_override("font_size", 44)
	_info.add_theme_constant_override("outline_size", 10)
	_info.add_theme_color_override("font_outline_color", Color.BLACK)
	_info.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_info.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_info.offset_top = 32
	ui.add_child(_info)


func _game_jump() -> void:
	_jump_left = JUMP_GRACE


func _exit_tree() -> void:
	_clear_logs()


func _process(delta: float) -> void:
	if _round == null or _info == null:
		return
	if restart_if_player_arrived():
		return
	if _round.state == JumpRound.State.DONE:
		_restart_in -= delta
		if _restart_in <= 0.0:
			_game_restart()
		return
	_jump_left = maxf(_jump_left - delta, 0.0)
	var airborne: bool = _jump_left > 0.0 or stage.player_offset.y > stage.settings.jump_threshold * 0.5
	var result := _round.update(delta, airborne, waiting_for_player())
	if result == "hit":
		_flash = 0.4
	_flash = maxf(_flash - delta, 0.0)
	_show_logs()
	if _round.state == JumpRound.State.DONE:
		_restart_in = RESTART_DELAY
		_record = save_round_best(_round.score)
		_clear_logs()
		_info.text = "Slut! %d hopp%s" % [
			_round.score, "\nNytt rekord!" if _record else "\nRekord: %d" % best_score()
		]
	else:
		_info.text = "%s · %d hopp" % ["♥".repeat(_round.lives), _round.score]
		_info.modulate = Color(1, 0.4, 0.4) if _flash > 0.0 else Color.WHITE


func _show_logs() -> void:
	while _logs.size() < _round.logs.size():
		var log_node := MeshInstance3D.new()
		log_node.mesh = _log_mesh
		log_node.rotation = Vector3(PI / 2, 0, 0)
		stage.add_child(log_node)
		_logs.append(log_node)
	while _logs.size() > _round.logs.size():
		_logs.pop_front().queue_free()
	for i in _logs.size():
		_logs[i].position = Vector3(_round.logs[i], LOG_RADIUS, 0)


func _clear_logs() -> void:
	for log_node in _logs:
		if is_instance_valid(log_node):
			log_node.queue_free()
	_logs.clear()
