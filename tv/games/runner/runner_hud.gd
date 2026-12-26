extends Control
## The runner's on-screen info: score, lives, coins, speed, which moves the body made, and
## the start and game over screens.

const GOLD := Color(1.0, 0.82, 0.2)
const RED := Color(1.0, 0.3, 0.35)

var _score: Label
var _mult: Label
var _dist: Label
var _lives: Label
var _coins: Label
var _magnet: Label
var _center: Label
var _sub: Label
var _flash: Label
var _hint: Label
var _prompt: Label
## Obstacles prompted so far, by id, and how many of each kind.
var _prompted := {}
var _prompt_count := {}
var _source: Label
var _lanes: Label
var _moves := {}
var _speed_back: ColorRect
var _speed_fill: ColorRect
var _red: ColorRect
## Glowing screen edges and a countdown while a power-up (star, magnet) is on.
var _aura: Aura
var _power: Label
var _panel: ColorRect
var _figure: Control
var _debug: Label
var _flash_left := 0.0
## Big pop-up for every punch, so the player sees that it was picked up.
var _pow: Label
var _pow_left := 0.0
var _red_left := 0.0
var _move_left := {}
var _last_ms := 0
var _coin_pulse := 0.0
## Whether this round already passed the old record.
var _passed_record := false


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_red = ColorRect.new()
	_red.set_anchors_preset(Control.PRESET_FULL_RECT)
	_red.color = Color(1, 0, 0, 0)
	_red.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_red)
	_aura = Aura.new()
	_aura.set_anchors_preset(Control.PRESET_FULL_RECT)
	_aura.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_aura)
	_score = _label(84, Vector2(56, 32))
	_mult = _label(48, Vector2(60, 130))
	_dist = _label(44, Vector2(0, 40), Control.PRESET_CENTER_TOP)
	_source = _label(32, Vector2(0, 96), Control.PRESET_CENTER_TOP)
	_lives = _label(72, Vector2(-56, 28), Control.PRESET_TOP_RIGHT)
	_lives.add_theme_color_override("font_color", RED)
	_coins = _label(52, Vector2(-56, 118), Control.PRESET_TOP_RIGHT)
	_coins.add_theme_color_override("font_color", GOLD)
	_magnet = _label(40, Vector2(-56, 186), Control.PRESET_TOP_RIGHT)
	_magnet.add_theme_color_override("font_color", Color(0.85, 0.55, 1.0))
	_panel = ColorRect.new()
	_panel.color = Color(0, 0, 0, 0.45)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_panel.offset_left = -620
	_panel.offset_right = 620
	_panel.offset_top = -230
	_panel.offset_bottom = 230
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_panel)
	_center = _label(120, Vector2(0, -120), Control.PRESET_CENTER)
	_sub = _label(48, Vector2(0, 80), Control.PRESET_CENTER)
	_flash = _label(110, Vector2(0, -260), Control.PRESET_CENTER)
	_pow = _label(150, Vector2(0, 60), Control.PRESET_CENTER)
	_pow.add_theme_constant_override("outline_size", 18)
	_pow.modulate.a = 0.0
	_prompt = _label(76, Vector2(0, -300), Control.PRESET_CENTER)
	_prompt.add_theme_color_override("font_color", Color(1, 1, 0.5))
	_hint = _label(46, Vector2(0, -400), Control.PRESET_CENTER_BOTTOM)
	_power = _label(64, Vector2(0, 150), Control.PRESET_CENTER_TOP)
	_lanes = _label(48, Vector2(56, -150), Control.PRESET_BOTTOM_LEFT)
	var x := 56.0
	for move in ["HOPP", "DUCKA", "SLÅ"]:
		var l := _label(36, Vector2(x, -84), Control.PRESET_BOTTOM_LEFT)
		l.text = move
		_moves[move] = l
		_move_left[move] = 0.0
		x += 150.0
	_figure = preload("res://games/runner/runner_body_figure.gd").new()
	# Bottom center between the arms, so the player's place in the frame is easy to follow.
	_figure.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_figure.offset_left = -130
	_figure.offset_top = -380
	_figure.offset_right = 130
	_figure.offset_bottom = -80
	_figure.modulate.a = 0.85
	_figure.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_figure)
	_debug = _label(24, Vector2(-40, -70), Control.PRESET_BOTTOM_RIGHT)
	_debug.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_debug.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_debug.modulate.a = 0.7
	_speed_back = ColorRect.new()
	_speed_back.color = Color(0, 0, 0, 0.45)
	_speed_back.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_speed_back.offset_left = -320
	_speed_back.offset_right = 320
	_speed_back.offset_top = -70
	_speed_back.offset_bottom = -44
	add_child(_speed_back)
	_speed_fill = ColorRect.new()
	_speed_fill.position = Vector2(4, 4)
	_speed_fill.size = Vector2(0, 18)
	_speed_back.add_child(_speed_fill)
	var speed_label := Label.new()
	speed_label.text = "FART"
	speed_label.add_theme_font_size_override("font_size", 28)
	speed_label.add_theme_constant_override("outline_size", 6)
	speed_label.add_theme_color_override("font_outline_color", Color.BLACK)
	speed_label.position = Vector2(-90, -8)
	_speed_back.add_child(speed_label)


func _label(size: int, at: Vector2, preset := Control.PRESET_TOP_LEFT) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_constant_override("outline_size", maxi(size / 6, 6))
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.set_anchors_and_offsets_preset(preset)
	if preset in [Control.PRESET_CENTER_TOP, Control.PRESET_CENTER, Control.PRESET_CENTER_BOTTOM]:
		l.grow_horizontal = Control.GROW_DIRECTION_BOTH
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if preset in [Control.PRESET_CENTER, Control.PRESET_CENTER_BOTTOM, Control.PRESET_BOTTOM_LEFT]:
		l.grow_vertical = Control.GROW_DIRECTION_BOTH
	if preset == Control.PRESET_TOP_RIGHT:
		l.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.offset_left += at.x
	l.offset_right += at.x
	l.offset_top += at.y
	l.offset_bottom += at.y
	add_child(l)
	return l


## The player's latest pose for the stick figure.
func set_pose(points: PackedVector3Array, image := PackedVector2Array(), aspect := 0.0) -> void:
	_figure.set_pose(points, image, aspect)


## A big word that pops up and fades.
func flash_message(text: String, color := Color.WHITE) -> void:
	_flash.text = text
	_flash.add_theme_color_override("font_color", color)
	_flash_left = 1.0


func _show_pow(text: String, color: Color) -> void:
	_pow.text = text
	_pow.add_theme_color_override("font_color", color)
	_pow_left = 1.0


func on_event(event: String, course: RunnerCourse) -> void:
	match event:
		"coin":
			_coin_pulse = 1.0
		"hit":
			_red_left = 0.5
			var tip: String = {
				RunnerCourse.Kind.HURDLE: "Hoppa!",
				RunnerCourse.Kind.BAR: "Ducka!",
				RunnerCourse.Kind.WALL: "Byt fil!",
				RunnerCourse.Kind.CRATE: "Slå!",
			}.get(course.last_hit_kind, "")
			flash_message("AJ! " + tip if course.lives > 0 else "", RED)
		"smash":
			flash_message("+%d" % (RunnerCourse.SMASH_POINTS * course.multiplier), GOLD)
			_move_left["SLÅ"] = 0.6
			_show_pow("KRASCH!", GOLD)
		"punch":
			_move_left["SLÅ"] = 0.6
			_show_pow("PANG!", Color.WHITE)
		"barrier_hit":
			_move_left["SLÅ"] = 0.6
			_show_pow("PANG!", Color.WHITE)
		"barrier_break":
			_move_left["SLÅ"] = 0.6
			_show_pow("KRASCH!", GOLD)
			flash_message("+%d" % (RunnerCourse.BARRIER_POINTS * course.multiplier), GOLD)
		"jump":
			_move_left["HOPP"] = 0.6
		"duck":
			_move_left["DUCKA"] = 0.6
		"gem":
			flash_message("+%d" % (RunnerCourse.GEM_POINTS * course.multiplier), Color(0.4, 1.0, 0.7))
		"heart":
			flash_message("+1 ♥", RED)
		"magnet":
			flash_message("MAGNET!", Color(0.85, 0.55, 1.0))
		"turbo":
			flash_message("TURBO!", GOLD)
		"faster":
			flash_message("x%d!" % course.multiplier, GOLD if course.multiplier == 2 else RED)
		"milestone":
			flash_message("%d m!" % (int(course.distance / RunnerCourse.MILESTONE) * int(RunnerCourse.MILESTONE)))


func show_state(course: RunnerCourse, phase: int, phase_time: float, source: String,
		gestures: RunnerGestures, record: bool, top: Array[int], paused: bool,
		resume_in := 0.0) -> void:
	var now := Time.get_ticks_msec()
	var delta := clampf((now - _last_ms) / 1000.0, 0.0, 0.1) if _last_ms > 0 else 0.016
	_last_ms = now
	var running := phase == 1
	if not running:
		_passed_record = false
	elif not _passed_record and source != "demo" and not top.is_empty() and course.score > top[0]:
		_passed_record = true
		flash_message("NYTT REKORD!", GOLD)
	var over := phase == 2

	_score.text = "%d" % course.score
	_mult.text = "x%d" % course.multiplier if course.multiplier > 1 else ""
	_mult.add_theme_color_override("font_color", GOLD if course.multiplier == 2 else RED)
	_dist.text = "%d m" % int(course.distance)
	var blink := course.invulnerable > 0.0 and int(course.invulnerable * 8.0) % 2 == 0
	_lives.text = "♥".repeat(maxi(course.lives, 0))
	_lives.modulate.a = 0.3 if blink else 1.0
	_coins.text = "● %d" % course.coins
	_coin_pulse = maxf(_coin_pulse - delta * 4.0, 0.0)
	_coins.scale = Vector2.ONE * (1.0 + _coin_pulse * 0.25)
	_coins.pivot_offset = _coins.size * Vector2(1.0, 0.5)
	_magnet.text = "Magnet %d s" % ceili(course.magnet) if course.magnet > 0.0 else ""
	if course.turbo > 0.0:
		_magnet.text = "Turbo %d s" % ceili(course.turbo)
	_source.text = {
		"demo": "DEMO",
		"keys": "Tangentbord: A/D byt fil, W hoppa, S ducka, E slå, Shift spring",
	}.get(source, "")

	var sf := course.speed_factor()
	# On the start screen the bar shows how hard the body runs, so the player sees it counts.
	var waiting_body := phase == 0 and source == "body"
	if waiting_body:
		sf = gestures.controls.run
	_speed_fill.size.x = 632.0 * sf
	_speed_fill.color = Color(0.3, 0.9, 0.4).lerp(GOLD, sf * 2.0) if sf < 0.5 else GOLD.lerp(RED, sf * 2.0 - 1.0)
	_speed_back.visible = running or waiting_body

	var body := source == "body"
	_figure.visible = body
	_debug.visible = body
	_debug.text = "%.1f steg/s · sving %.2f · %s %+.2f · höjd %d %% · %d fps" % [
		gestures.cadence, gestures.swing, "läge" if gestures.framed else "sida m", gestures.lateral,
		roundi(gestures.height_ratio * 100.0), Engine.get_frames_per_second()]
	_figure.color = Color(1, 1, 0.4) if course.ducking or gestures.in_air else Color(0.5, 1.0, 0.6)
	_lanes.visible = body or source == "keys"
	_lanes.text = ["◀ ●   ▶", "◀  ●  ▶", "◀   ● ▶"][course.lane_target + 1]
	for move in _moves:
		_move_left[move] = maxf(_move_left[move] - delta, 0.0)
		var lit: bool = _move_left[move] > 0.0 or move == "DUCKA" and course.ducking
		_moves[move].modulate = Color(1, 1, 0.4) if lit else Color(1, 1, 1, 0.35)
		_moves[move].visible = running

	_show_prompt(course, running and not paused, phase_time)
	_hint.text = ""
	if running and body and gestures.controls.run < 0.15 and not paused and not course.blocked:
		_hint.text = "Spring på stället! Ju högre fötterna går, desto fortare"
		_hint.modulate.a = 0.6 + 0.4 * sin(phase_time * 6.0)
	if running and body and gestures.controls.grass and not paused:
		_hint.text = "På gräset går det trögt! Gå in mot mitten"
		_hint.modulate.a = 0.6 + 0.4 * sin(phase_time * 6.0)

	if phase == 0:
		_center.text = "SPRING!"
		_sub.text = "Spring på stället (eller hoppa) för att starta, högre fötter ger mer fart\nKliv åt sidan och stå kvar för att byta fil\nHoppa över hinder, ducka under bommar, slå sönder lådor\n%s" % _top_text(top)
	elif over:
		_center.text = "Slut!"
		var line := "Nytt rekord!" if record else _top_text(top)
		_sub.text = "%d poäng · %d m · %d mynt\n%s" % [course.score, int(course.distance), course.coins, line]
		if phase_time > 2.5 and source != "demo":
			_sub.text += "\nSpring på stället eller hoppa för att köra igen"
	else:
		_center.text = "%d" % ceili(resume_in) if resume_in > 0.0 else "Paus" if paused else ""
		_sub.text = ""

	_panel.visible = phase != 1 or paused
	_flash_left = maxf(_flash_left - delta * 1.4, 0.0)
	_flash.modulate.a = clampf(_flash_left * 2.0, 0.0, 1.0)
	_flash.scale = Vector2.ONE * (1.0 + (1.0 - _flash_left) * 0.15)
	_pow_left = maxf(_pow_left - delta * 2.5, 0.0)
	_pow.modulate.a = clampf(_pow_left * 3.0, 0.0, 1.0)
	_pow.pivot_offset = _pow.size * 0.5
	_pow.scale = Vector2.ONE * (0.7 + 0.6 * sqrt(1.0 - _pow_left))
	var power_color := Color(0, 0, 0, 0)
	_power.text = ""
	if course.turbo > 0.0:
		power_color = Color(1.0, 0.8, 0.15)
		_power.text = "TURBO %d" % ceili(course.turbo)
	elif course.magnet > 0.0:
		power_color = Color(0.75, 0.3, 1.0)
		_power.text = "MAGNET %d" % ceili(course.magnet)
	_power.add_theme_color_override("font_color", power_color)
	_aura.set_glow(power_color, 0.55 + 0.25 * sin(phase_time * 8.0))
	_red_left = maxf(_red_left - delta, 0.0)
	_red.color.a = _red_left * 0.7


const PROMPTS := {
	RunnerCourse.Kind.HURDLE: "HOPPA!",
	RunnerCourse.Kind.BAR: "DUCKA!",
	RunnerCourse.Kind.WALL: "BYT FIL!",
	RunnerCourse.Kind.CRATE: "SLÅ!",
}
## Each obstacle kind is called out this many times per round.
const PROMPTS_PER_KIND := 3


## Calls out what to do about the next obstacle in the player's lane, for the first few of
## each kind.
func _show_prompt(course: RunnerCourse, running: bool, phase_time: float) -> void:
	_prompt.text = ""
	if not running:
		return
	var wall := course.barrier()
	if wall != null and course.ahead(wall) < course.speed * 1.4 + RunnerCourse.BARRIER_STOP + 4.0:
		_prompt.text = "SLÅ SÖNDER MUREN!  %d/%d" % [wall.hits, RunnerCourse.BARRIER_HITS]
		_prompt.modulate.a = 0.75 + 0.25 * sin(phase_time * 10.0)
		return
	var next: RunnerCourse.Thing = null
	for thing in course.things:
		var z := course.ahead(thing)
		if thing.done or thing.kind > RunnerCourse.Kind.CRATE or thing.lane != course.lane_target:
			continue
		if z > 0.0 and z < course.speed * 1.4 + 3.0 and (next == null or z < course.ahead(next)):
			next = thing
	if next == null:
		return
	if not _prompted.has(next.id):
		var count: int = _prompt_count.get(next.kind, 0)
		if count >= PROMPTS_PER_KIND:
			return
		_prompt_count[next.kind] = count + 1
		_prompted[next.id] = true
	_prompt.text = PROMPTS[next.kind]
	_prompt.modulate.a = 0.75 + 0.25 * sin(phase_time * 10.0)


static func _top_text(top: Array[int]) -> String:
	if top.is_empty():
		return "Inget rekord än"
	var parts := PackedStringArray()
	for v in top:
		parts.append(str(v))
	return "Topplista: " + " · ".join(parts)


## Colored glow along the screen edges.
class Aura:
	extends Control
	const WIDTH := 140.0
	var _color := Color(0, 0, 0, 0)

	func set_glow(color: Color, strength: float) -> void:
		var c := Color(color.r, color.g, color.b, color.a * strength)
		if c != _color:
			_color = c
			queue_redraw()

	func _draw() -> void:
		if _color.a <= 0.0:
			return
		var clear := Color(_color.r, _color.g, _color.b, 0.0)
		var w := size.x
		var h := size.y
		var d := WIDTH
		var edges := [
			[Vector2(0, 0), Vector2(w, 0), Vector2(w - d, d), Vector2(d, d)],
			[Vector2(w, 0), Vector2(w, h), Vector2(w - d, h - d), Vector2(w - d, d)],
			[Vector2(w, h), Vector2(0, h), Vector2(d, h - d), Vector2(w - d, h - d)],
			[Vector2(0, h), Vector2(0, 0), Vector2(d, d), Vector2(d, h - d)],
		]
		for e in edges:
			draw_polygon(PackedVector2Array(e), PackedColorArray([_color, _color, clear, clear]))
