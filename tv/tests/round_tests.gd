extends RefCounted
## Who owns a round, pauses while the player is gone, and which rounds save records.
## Run from run_tests.gd. Backs up and restores user://prefs.cfg.

const FakeStage := preload("res://tests/fake_stage.gd")
const RunnerTests := preload("res://tests/runner_tests.gd")
const DT := 1.0 / 30.0


static func run(check: Callable, root: Node) -> void:
	var backup := _backup()
	_test_clear_old_records(check)
	_test_buildings_after_restart(check, root)
	_test_demo_saves_nothing(check, root)
	_test_body_round_waits(check, root)
	_test_phone_arrives_during_demo(check, root)
	_test_lost_player(check, root)
	_test_record_kept_on_restart(check, root)
	_test_keyboard_round(check, root)
	_test_avatar_games(check, root)
	_test_copy_pose_stale(check, root)
	_restore(backup)


static func _backup() -> PackedByteArray:
	if FileAccess.file_exists(MotionGame.PREFS_PATH):
		return FileAccess.get_file_as_bytes(MotionGame.PREFS_PATH)
	return PackedByteArray()


static func _restore(data: PackedByteArray) -> void:
	if data.is_empty():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(MotionGame.PREFS_PATH))
		return
	var f := FileAccess.open(MotionGame.PREFS_PATH, FileAccess.WRITE)
	f.store_buffer(data)
	f.close()


static func _set_records(best: int, top: Array) -> void:
	var prefs := ConfigFile.new()
	prefs.load(MotionGame.PREFS_PATH)
	for section in ["best", "top"]:
		if prefs.has_section(section):
			prefs.erase_section(section)
	if best > 0:
		prefs.set_value("best", "Spring!", best)
	if not top.is_empty():
		prefs.set_value("top", "Spring!", top)
	prefs.save(MotionGame.PREFS_PATH)


static func _top_size() -> int:
	var prefs := ConfigFile.new()
	prefs.load(MotionGame.PREFS_PATH)
	return (prefs.get_value("top", "Spring!", []) as Array).size()


static func _runner(root: Node, live: bool) -> Array:
	var stage := FakeStage.new()
	stage.live = live
	root.add_child(stage)
	var game := (load("res://games/runner/runner.gd") as GDScript).new() as MotionGame
	game.stage = stage
	stage.add_child(game)
	if game.ui == null:
		game._ready()
	return [stage, game]


## Stands, then jogs on the spot until the round runs.
static func _jog(stage, game, frames := 150) -> void:
	var vis := PackedFloat32Array()
	var stand := RunnerTests._standing()
	for i in 20:
		stage.pose_updated.emit(stand, vis)
		game._process(DT)
	for i in frames:
		var phase := sin(i / 30.0 * PI * 3.0)
		stage.pose_updated.emit(RunnerTests._lift_knee(stand, 0 if phase > 0 else 1, absf(phase) * 0.25), vis)
		game._process(DT)


static func _tick(game, seconds: float) -> void:
	for i in int(seconds / DT):
		game._process(DT)


static func _test_clear_old_records(check: Callable) -> void:
	var prefs := ConfigFile.new()
	prefs.set_value("best", "Spring!", 52000)
	prefs.set_value("top", "Spring!", [52000])
	prefs.set_value("game", "path", "x")
	prefs.save(MotionGame.PREFS_PATH)
	MotionGame.clear_old_records()
	prefs = ConfigFile.new()
	prefs.load(MotionGame.PREFS_PATH)
	check.call(not prefs.has_section("best") and not prefs.has_section("top")
		and prefs.get_value("game", "path", "") == "x", "old records are cleared, other prefs kept")
	prefs.set_value("best", "Spring!", 100)
	prefs.save(MotionGame.PREFS_PATH)
	MotionGame.clear_old_records()
	prefs.load(MotionGame.PREFS_PATH)
	check.call(prefs.get_value("best", "Spring!", 0) == 100, "records are cleared only once")


static func _test_buildings_after_restart(check: Callable, root: Node) -> void:
	var pair := _runner(root, true)
	var stage = pair[0]
	var game = pair[1]
	_jog(stage, game)
	game._course.distance = 700.0
	game._process(DT)
	game._game_restart()
	game._process(DT)
	var near := 0
	for b in game._view._buildings:
		if b.position.z > -140.0:
			near += 1
	check.call(near >= 20, "buildings are back at the start after a restart (%d near)" % near)
	game.free()
	stage.free()


static func _test_demo_saves_nothing(check: Callable, root: Node) -> void:
	_set_records(1000, [1000])
	var pair := _runner(root, false)
	var stage = pair[0]
	var game = pair[1]
	game._process(DT)
	game._process(DT)
	check.call(game._phase == game.Phase.RUN and game._round_source == "demo", "the demo starts without a phone")
	game._course._points = 5000.0
	game._course.lives = 0
	_tick(game, 0.2)
	check.call(game._phase == game.Phase.OVER and not game._record and game.best_score() == 1000
		and _top_size() == 1, "a demo round saves no record (best %d)" % game.best_score())
	game.free()
	stage.free()
	_set_records(1000, [1000])
	pair = _runner(root, true)
	stage = pair[0]
	game = pair[1]
	_jog(stage, game)
	game._course._points = 5000.0
	game._course.lives = 0
	_tick(game, 0.2)
	check.call(game._phase == game.Phase.OVER and game._record and game.best_score() >= 5000,
		"a body round saves its record")
	game.free()
	stage.free()


static func _test_body_round_waits(check: Callable, root: Node) -> void:
	var pair := _runner(root, true)
	var stage = pair[0]
	var game = pair[1]
	_jog(stage, game)
	check.call(game._phase == game.Phase.RUN, "jogging starts a round")
	# Poses stop, the phone still counts as live.
	var d: float = game._course.distance
	var speed: float = game._course.speed
	_tick(game, 1.0)
	check.call(game._course.distance - d < speed * 0.6,
		"the round stops soon after the last pose (%.1f m)" % (game._course.distance - d))
	stage.live = false
	d = game._course.distance
	var score: int = game._course.score
	var lives: int = game._course.lives
	_tick(game, 10.0)
	check.call(game._course.distance == d and game._course.score == score and game._course.lives == lives
		and game._round_source == "body", "the autopilot doesn't play a body round")
	stage.live = true
	_jog(stage, game, 120)
	check.call(game._phase == game.Phase.RUN and game._course.distance > d,
		"the round goes on when the player is back")
	game.free()
	stage.free()


static func _test_phone_arrives_during_demo(check: Callable, root: Node) -> void:
	var pair := _runner(root, false)
	var stage = pair[0]
	var game = pair[1]
	_tick(game, 5.0)
	check.call(game._phase == game.Phase.RUN and game._course.distance > 0.0, "the demo runs")
	stage.live = true
	game._process(DT)
	check.call(game._phase == game.Phase.READY and game._course.distance == 0.0,
		"a phone during the demo gets the start screen and a fresh course")
	game.free()
	stage.free()


static func _test_lost_player(check: Callable, root: Node) -> void:
	_set_records(10, [10])
	var pair := _runner(root, true)
	var stage = pair[0]
	var game = pair[1]
	_jog(stage, game)
	game._course._points = 900.0
	stage.live = false
	_tick(game, game.LOST_PLAYER_S + 1.0)
	check.call(game._phase != game.Phase.RUN or game._round_source == "demo",
		"a round left without a player ends after a while")
	check.call(game.best_score() >= 900, "the lost player's round is saved (%d)" % game.best_score())
	game.free()
	stage.free()


static func _test_record_kept_on_restart(check: Callable, root: Node) -> void:
	_set_records(100, [100])
	var pair := _runner(root, true)
	var stage = pair[0]
	var game = pair[1]
	_jog(stage, game)
	game._course._points = 9000.0
	game._game_restart()
	check.call(game.best_score() >= 9000 and _top_size() == 2, "OK keeps the record (best %d, top %d)"
		% [game.best_score(), _top_size()])
	game._process(DT)
	game._game_restart()
	check.call(_top_size() == 2, "a restart on the start screen saves nothing")
	_jog(stage, game)
	game._course._points = 12000.0
	# A game switch frees the game in the tree; tests run outside it, so call the exit hook.
	game._exit_tree()
	game.free()
	var prefs := ConfigFile.new()
	prefs.load(MotionGame.PREFS_PATH)
	check.call(prefs.get_value("best", "Spring!", 0) >= 12000 and _top_size() == 3,
		"switching game keeps the record (top %d)" % _top_size())
	stage.free()


static func _test_keyboard_round(check: Callable, root: Node) -> void:
	var pair := _runner(root, false)
	var stage = pair[0]
	var game = pair[1]
	var space := InputEventKey.new()
	space.physical_keycode = KEY_SPACE
	space.pressed = true
	game._unhandled_input(space)
	game._process(DT)
	check.call(game._phase == game.Phase.RUN and game._round_source == "keys", "Space starts a keyboard round")
	game._keys_used_ms = -1000000
	_tick(game, 1.0)
	check.call(game._source() == "keys", "a quiet keyboard round stays on the keyboard")
	game.free()
	stage.free()


static func _test_avatar_games(check: Callable, root: Node) -> void:
	var stage := FakeStage.new()
	root.add_child(stage)
	var vis := PackedFloat32Array()
	vis.resize(33)
	vis.fill(1.0)
	var game := (load("res://games/copy_pose/copy_pose.gd") as GDScript).new() as MotionGame
	game.stage = stage
	stage.add_child(game)
	if game.ui == null:
		game._ready()
	_set_records(0, [])
	# The recording plays a whole round: nothing is saved.
	for i in 2000:
		stage.pose_updated.emit(PoseMatcher.points_for(game._round.target()), vis)
		game._process(0.1)
		if game._round.state == CopyPoseRound.State.DONE:
			break
	check.call(game._round.state == CopyPoseRound.State.DONE and game._round.score > 0
		and game.best_score() == 0, "a recording round saves no record")
	game._game_restart()
	_tick(game, 1.0)
	stage.live = true
	game._process(0.1)
	check.call(game._round.count == 1 and game._round.score == 0 and game._round_live,
		"a phone arriving starts a fresh round")
	stage.pose_updated.emit(PoseMatcher.points_for(game._round.target()), vis)
	game._process(0.1)
	stage.live = false
	var time_left: float = game._round.time_left
	_tick(game, 3.0)
	check.call(game._round.time_left == time_left, "the timer stands still while the phone is silent")
	game.free()
	stage.free()


static func _test_copy_pose_stale(check: Callable, root: Node) -> void:
	var stage := FakeStage.new()
	stage.live = true
	root.add_child(stage)
	var vis := PackedFloat32Array()
	vis.resize(33)
	vis.fill(1.0)
	var game := (load("res://games/copy_pose/copy_pose.gd") as GDScript).new() as MotionGame
	game.stage = stage
	stage.add_child(game)
	if game.ui == null:
		game._ready()
	stage.pose_updated.emit(PoseMatcher.points_for(game._round.target()), vis)
	_tick(game, 2.0)
	check.call(game._round.score <= 1, "one matching pose then silence scores at most once (%d)" % game._round.score)
	game.free()
	stage.free()
	# One arm up, the other pointed at the camera.
	var points := PoseMatcher.points_for([-90, -90, 90, 90])
	points[14] = points[12] + Vector3(0, 0, 0.3)
	points[16] = points[14] + Vector3(0, 0, 0.25)
	check.call(PoseMatcher.error(points, PackedFloat32Array(), [90, 90, 90, 90]) == 180.0,
		"one arm alone does not match a pose")
	points = PoseMatcher.points_for([90, 90, 90, 90])
	points[16] = points[14] + Vector3(0, 0, 0.25)
	check.call(PoseMatcher.error(points, PackedFloat32Array(), [90, 90, 90, 90]) < 10.0,
		"a hidden forearm with a visible upper arm still matches")
