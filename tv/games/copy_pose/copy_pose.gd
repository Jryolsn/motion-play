extends MotionGame
## "Härma posen": copy the stick figure with your arms before the time runs out.

const PoseFigure := preload("res://games/copy_pose/pose_figure.gd")
const RESTART_DELAY := 6.0

var _round: CopyPoseRound
var _error := 180.0
var _segment_errors := PackedFloat32Array()
var _figure
var _title: Label
var _info: Label
var _meter: ProgressBar
var _flash := 0.0
var _restart_in := 0.0
var _record := false
## Seconds since the last pose; an old match must not keep scoring.
var _pose_age := 0.0
const STALE_POSE_S := 0.5


func _init() -> void:
	title = "Härma posen"
	instructions = "Gör samma pose som gubben med armarna\noch håll kvar tills den blir grön"
	motion = preload("res://games/copy_pose/motion.tres")


func _game_start() -> void:
	begin_round()
	_round = CopyPoseRound.new()
	_error = 180.0
	_restart_in = 0.0

	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0.45)
	style.set_corner_radius_all(16)
	style.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", style)
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.offset_right = -48
	panel.offset_top = 48
	ui.add_child(panel)

	var box := VBoxContainer.new()
	panel.add_child(box)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 44)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_title)
	_figure = PoseFigure.new()
	_figure.custom_minimum_size = Vector2(380, 420)
	box.add_child(_figure)
	_meter = ProgressBar.new()
	_meter.max_value = 1.0
	_meter.show_percentage = false
	_meter.custom_minimum_size = Vector2(0, 24)
	box.add_child(_meter)
	_info = Label.new()
	_info.add_theme_font_size_override("font_size", 32)
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_info)
	_show()


func _game_pose(points: PackedVector3Array, visibility: PackedFloat32Array) -> void:
	_pose_age = 0.0
	_error = PoseMatcher.error(points, visibility, _round.target())
	_segment_errors = PoseMatcher.segment_errors(points, visibility, _round.target())


func _process(delta: float) -> void:
	if _round == null or _figure == null:
		return
	if restart_if_player_arrived():
		return
	if _round.state == CopyPoseRound.State.DONE:
		_restart_in -= delta
		if _restart_in <= 0.0:
			_game_restart()
		return
	_pose_age += delta
	if _pose_age > STALE_POSE_S:
		_error = 180.0
	var result := _round.update(_error, delta, waiting_for_player())
	if result == "scored":
		_flash = 0.5
	if result != "":
		# The match was against the old target; wait for a pose against the new one.
		_error = 180.0
		_segment_errors = PackedFloat32Array()
	if _round.state == CopyPoseRound.State.DONE:
		_restart_in = RESTART_DELAY
		_record = save_round_best(_round.score)
	_flash = maxf(_flash - delta, 0.0)
	_show()


func _show() -> void:
	if _round.state == CopyPoseRound.State.DONE:
		_title.text = "Klart!"
		_info.text = "%d av %d poäng\n%s\nNy runda strax..." % [
			_round.score, CopyPoseRound.ROUND_POSES,
			"Nytt rekord!" if _record else "Rekord: %d" % best_score()
		]
		_meter.value = 0.0
		return
	_title.text = _round.pose_name()
	_figure.target = _round.target()
	var wrong: Array[bool] = []
	for i in PoseMatcher.SEGMENTS.size():
		wrong.append(i < _segment_errors.size() and _segment_errors[i] > CopyPoseRound.MAX_ERROR)
	_figure.wrong = wrong
	_figure.color = Color(0.4, 1.0, 0.5) if _flash > 0.0 or _round.hold > 0.0 else Color.WHITE
	_meter.value = _round.hold
	_info.text = "Pose %d/%d · %d poäng · %d s" % [
		_round.count, CopyPoseRound.ROUND_POSES, _round.score, ceili(_round.time_left)
	]
