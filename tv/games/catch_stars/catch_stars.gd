extends MotionGame
## "Fånga stjärnorna": catch the falling stars with your hands before the minute is up.

const RESTART_DELAY := 6.0
const STAR_SIZE := 36.0

var _round: StarRound
var _info: Label
var _sky: Control
var _restart_in := 0.0
var _record := false


func _init() -> void:
	title = "Fånga stjärnorna"
	instructions = "Fånga stjärnorna med händerna\ninnan minuten är slut"
	motion = preload("res://games/catch_stars/motion.tres")


func _game_start() -> void:
	begin_round()
	_round = StarRound.new()
	_restart_in = 0.0
	_record = false
	_sky = Control.new()
	_sky.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sky.draw.connect(_draw_stars)
	ui.add_child(_sky)
	_info = Label.new()
	_info.add_theme_font_size_override("font_size", 44)
	_info.add_theme_constant_override("outline_size", 10)
	_info.add_theme_color_override("font_outline_color", Color.BLACK)
	_info.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_info.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_info.offset_top = 32
	ui.add_child(_info)


func _process(delta: float) -> void:
	if _round == null or _info == null:
		return
	if restart_if_player_arrived():
		return
	if _round.state == StarRound.State.DONE:
		_restart_in -= delta
		if _restart_in <= 0.0:
			_game_restart()
		return
	var size := ui.get_viewport_rect().size
	_round.aspect = size.x / size.y
	_round.update(delta, stage.hand_screen_positions(), waiting_for_player())
	if _round.state == StarRound.State.DONE:
		_restart_in = RESTART_DELAY
		_record = save_round_best(_round.score)
		_info.text = "Tiden är ute! %d stjärnor%s" % [
			_round.score, "\nNytt rekord!" if _record else "\nRekord: %d" % best_score()
		]
	else:
		_info.text = "★ %d · %d s" % [_round.score, ceili(_round.time_left)]
	_sky.queue_redraw()


func _draw_stars() -> void:
	var size := _sky.size
	for star in _round.stars:
		var center := Vector2(star.x * size.x, star.y * size.y)
		var points := PackedVector2Array()
		for i in 10:
			var r := STAR_SIZE if i % 2 == 0 else STAR_SIZE * 0.45
			var a := -PI / 2 + i * PI / 5
			points.append(center + Vector2(cos(a), sin(a)) * r)
		_sky.draw_colored_polygon(points, Color(1.0, 0.85, 0.2))
