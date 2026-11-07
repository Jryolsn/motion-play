extends MotionGame
## "Spring!": a first-person endless runner. Run on the spot to go faster, jump over
## hurdles, duck under bars, step or lean sideways to change lane and punch crates.
## Without a phone the autopilot plays a demo; on a computer the keyboard works too.

enum Phase { READY, RUN, OVER }

const RunnerView := preload("res://games/runner/runner_view.gd")
const RunnerHud := preload("res://games/runner/runner_hud.gd")

## Running this hard for this long starts a round.
const START_RUN := 0.25
const START_HOLD_S := 0.8
## The game over screen stays at least this long before a new start.
const OVER_HOLD_S := 2.5
const DEMO_RESTART_S := 5.0
## Keyboard input counts for this long after the last key.
const KEYS_TIMEOUT_MS := 10000

var _course: RunnerCourse
var _gestures := RunnerGestures.new()
var _pilot := RunnerAutopilot.new()
var _keys := RunnerControls.new()
var _keys_used_ms := -KEYS_TIMEOUT_MS
var _phase := Phase.READY
var _phase_time := 0.0
var _start_hold := 0.0
var _record := false
var _view: Node3D
var _hud: Control
var _sfx: RunnerSfx
## Best scores, highest first (read once, not every frame).
var _top: Array[int] = []
const TOP_SIZE := 5


func _init() -> void:
	title = "Spring!"
	motion = preload("res://games/runner/motion.tres")
	show_debug_hud = false
	hide_stage = true


func _game_start() -> void:
	if _view == null:
		_view = RunnerView.new()
		add_child(_view)
		if "world" in stage and stage.world != null:
			stage.world.environment = _view.environment
		_sfx = RunnerSfx.new()
		add_child(_sfx)
	_hud = RunnerHud.new()
	ui.add_child(_hud)
	_top = _load_top()
	_new_course()
	_set_phase(Phase.READY)


func _exit_tree() -> void:
	if _sfx != null:
		_sfx.set_running(false, 0.0)


func _new_course() -> void:
	_course = RunnerCourse.new()
	_gestures.recenter()
	_view.reset(_course)


func _set_phase(phase: Phase) -> void:
	_phase = phase
	_phase_time = 0.0
	_start_hold = 0.0


func _game_pose(points: PackedVector3Array, visibility: PackedFloat32Array) -> void:
	if _is_live():
		_gestures.update(points, visibility, stage.player_offset, _pose_dt(),
			stage.image_landmarks, stage.image_aspect)
		if _hud != null:
			_hud.set_pose(points, stage.image_landmarks, stage.image_aspect)
		if _gestures.controls.step and _phase == Phase.RUN:
			_sfx.play("step", -14.0)


## Game time in seconds (frame deltas), so pose timing also works in tests.
var _clock := 0.0
var _last_pose_at := -1.0


func _pose_dt() -> float:
	var dt := clampf(_clock - _last_pose_at, 0.0, 0.2) if _last_pose_at >= 0.0 else 0.0
	_last_pose_at = _clock
	return dt


func _is_live() -> bool:
	return stage.has_method("is_live") and stage.is_live()


func _using_keys() -> bool:
	return Time.get_ticks_msec() - _keys_used_ms < KEYS_TIMEOUT_MS


## Who plays: the body when the phone is live, else the keyboard if used lately, else the
## autopilot (demo).
func _source() -> String:
	if _using_keys():
		return "keys"
	return "body" if _is_live() else "demo"


func _controls(delta: float) -> RunnerControls:
	match _source():
		"keys":
			return _read_keys()
		"body":
			return _gestures.controls
	return _pilot.update(_course, delta)


func _read_keys() -> RunnerControls:
	_keys.run = 1.0 if Input.is_physical_key_pressed(KEY_SHIFT) else 0.55
	_keys.duck = Input.is_physical_key_pressed(KEY_S)
	return _keys


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.physical_keycode:
		KEY_A:
			_keys.lane = maxi(_keys.lane - 1, -1)
		KEY_D:
			_keys.lane = mini(_keys.lane + 1, 1)
		KEY_W, KEY_SPACE:
			_keys.jump = true
		KEY_E, KEY_F:
			_keys.punch = true
		KEY_S, KEY_SHIFT:
			pass
		_:
			return
	_keys_used_ms = Time.get_ticks_msec()


func _process(delta: float) -> void:
	if _course == null or _hud == null:
		return
	_phase_time += delta
	_clock += delta
	var source := _source()
	var controls := _controls(delta)
	var paused := source == "body" and not player_in_view()
	match _phase:
		Phase.READY:
			_course.update(0.0, controls, true)
			if source == "demo" or _wants_start(controls, delta):
				_start_round()
		Phase.RUN:
			_course.update(delta, controls, paused)
			_react(_course.events)
			if _course.state == RunnerCourse.State.OVER:
				_record = save_best(_course.score)
				_save_top(_course.score)
				_sfx.play("record" if _record else "over")
				_set_phase(Phase.OVER)
		Phase.OVER:
			var hold := _phase_time > OVER_HOLD_S
			if source == "demo" and _phase_time > DEMO_RESTART_S \
					or source != "demo" and hold and (_wants_start(controls, delta) or controls.jump):
				_new_course()
				_start_round()
	controls.consume()
	_sfx.set_running(_phase == Phase.RUN and not paused, _course.speed_factor())
	_view.show_course(_course, delta, _phase == Phase.RUN and not paused)
	_hud.show_state(_course, _phase, _phase_time, source, _gestures, _record, _top, paused)


func _wants_start(controls: RunnerControls, delta: float) -> bool:
	_start_hold = _start_hold + delta if controls.run >= START_RUN else maxf(_start_hold - delta, 0.0)
	return _start_hold >= START_HOLD_S or controls.punch or controls.jump


func _start_round() -> void:
	_gestures.recenter()
	_keys.lane = 0
	_set_phase(Phase.RUN)
	_sfx.play("go")
	_hud.flash_message("KÖR!")


func _react(events: PackedStringArray) -> void:
	for e in events:
		_sfx.play(e)
		_view.on_event(e, _course)
		_hud.on_event(e, _course)


func _game_restart() -> void:
	for child in ui.get_children():
		child.queue_free()
	_hud = null
	_game_start()


func _load_top() -> Array[int]:
	var prefs := ConfigFile.new()
	prefs.load(PREFS_PATH)
	var out: Array[int] = []
	for v in prefs.get_value("top", title, []):
		out.append(int(v))
	if out.is_empty() and best_score() > 0:
		out.append(best_score())
	return out


func _save_top(score: int) -> void:
	if score <= 0:
		return
	_top.append(score)
	_top.sort()
	_top.reverse()
	_top = _top.slice(0, TOP_SIZE)
	var prefs := ConfigFile.new()
	prefs.load(PREFS_PATH)
	prefs.set_value("top", title, _top)
	prefs.save(PREFS_PATH)
