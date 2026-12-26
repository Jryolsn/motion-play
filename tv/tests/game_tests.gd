extends RefCounted
## Game template checks, run from run_tests.gd.

const Main := preload("res://scripts/main.gd")
const FakeStage := preload("res://tests/fake_stage.gd")


static func run(check: Callable) -> void:
	for path in Main.GAMES:
		if path == "":
			continue
		var game := (load(path) as GDScript).new() as MotionGame
		check.call(game != null and game.title != "", "%s is a MotionGame with a title" % path)
		if game != null:
			game.free()

	for pose in CopyPoseRound.POSES:
		var target: Array = pose["angles"]
		var points := PoseMatcher.points_for(target)
		var err := PoseMatcher.error(points, PackedFloat32Array(), target)
		check.call(err < 1.0, "%s matches itself (%.1f)" % [pose["name"], err])
	var up := PoseMatcher.points_for([90, 90, 90, 90])
	var errors := PoseMatcher.segment_errors(up, PackedFloat32Array(), [90, 90, 0, 0])
	check.call(errors[0] < 1.0 and errors[1] < 1.0 and errors[2] > 80.0, "segment errors point at the wrong arm (%s)" % [errors])
	check.call(
		PoseMatcher.error(up, PackedFloat32Array(), [180, 180, 0, 0]) > 80.0,
		"arms up does not match arms out"
	)
	# Arms pointing at the camera can't be judged and are skipped.
	var forward := up.duplicate()
	for i in [13, 14, 15, 16]:
		forward[i] = forward[11 if i % 2 == 1 else 12] + Vector3(0, 0, 0.3 * (1 + int(i > 14)))
	check.call(
		PoseMatcher.error(forward, PackedFloat32Array(), [90, 90, 90, 90]) == 180.0,
		"no visible segment gives the worst error"
	)

	var game_round := CopyPoseRound.new(1)
	var first := game_round.pose
	check.call(game_round.update(0.0, 0.3) == "", "holding starts")
	check.call(game_round.update(0.0, 0.4) == "scored", "holding long enough scores")
	check.call(game_round.score == 1 and game_round.pose != first and game_round.count == 2, "next pose after a score")
	check.call(game_round.update(90.0, 1.0, true) == "" and game_round.time_left == CopyPoseRound.POSE_TIME, "paused keeps the clock")
	check.call(game_round.update(90.0, CopyPoseRound.POSE_TIME + 0.1) == "missed", "time out misses the pose")
	for i in CopyPoseRound.ROUND_POSES:
		game_round.update(90.0, CopyPoseRound.POSE_TIME + 0.1)
	check.call(game_round.state == CopyPoseRound.State.DONE and game_round.score == 1, "round ends after its poses")

	var stars := StarRound.new(2)
	stars.update(0.01, PackedVector2Array())
	check.call(stars.stars.size() == 1, "a star appears at the start")
	var star := stars.stars[0]
	check.call(absf(star.x - 0.5) <= StarRound.SPREAD, "stars start within reach")
	check.call(stars.update(0.01, PackedVector2Array([star])) == 1 and stars.score == 1, "a hand on a star catches it")
	stars.update(1.5, PackedVector2Array([Vector2(-1, -1)]))
	var falling := stars.stars.size()
	check.call(falling == 1 and stars.stars[0].y > 0.2, "stars fall")
	var y := stars.stars[0].y
	stars.update(1.0, PackedVector2Array(), true)
	check.call(stars.stars[0].y == y, "paused stars stay")
	for i in 70:
		stars.update(1.0, PackedVector2Array())
	check.call(stars.state == StarRound.State.DONE and stars.stars.is_empty(), "the round ends after a minute")

	var jumps := JumpRound.new(3)
	var results := []
	# Standing still: every log hits until the lives run out.
	for i in 400:
		var r := jumps.update(0.05, false)
		if r != "":
			results.append(r)
		if jumps.state == JumpRound.State.DONE:
			break
	check.call(jumps.state == JumpRound.State.DONE and jumps.score == 0, "standing still loses all lives")
	check.call(results.count("hit") == JumpRound.LIVES, "one hit per log (%s)" % [results])
	jumps = JumpRound.new(3)
	for i in 400:
		jumps.update(0.05, true)
	check.call(jumps.lives == JumpRound.LIVES and jumps.score > 3, "jumping clears the logs (%d)" % jumps.score)
	check.call(jumps.speed > JumpRound.START_SPEED, "logs speed up")


## Runs each game for a few simulated seconds on a fake stage, through a restart, to catch
## runtime errors in the UI code.
static func smoke(check: Callable, known_bug: Callable, root: Node) -> void:
	var stage := FakeStage.new()
	root.add_child(stage)
	var points := PoseMatcher.points_for([90, 90, 90, 90])
	var visibility := PackedFloat32Array()
	visibility.resize(33)
	visibility.fill(1.0)
	for path in Main.GAMES:
		if path == "":
			continue
		var game := (load(path) as GDScript).new() as MotionGame
		game.stage = stage
		stage.add_child(game)
		check.call(game.ui != null and game.ui.get_child_count() > 0, "%s builds its UI" % path)
		for i in 200:
			stage.pose_updated.emit(points, visibility)
			if i % 20 == 0:
				stage.jumped.emit()
			stage.in_view = i % 50 < 40
			game._process(0.1)
		game._game_restart()
		game._process(0.1)
		check.call(game.ui.get_child_count() > 0, "%s rebuilds its UI after a restart" % path)
		game.free()
	stage.in_view = true
	_smoke_catch_stars(check, known_bug, stage)
	stage.free()


## The real catch_stars game: a hand on a star catches it, and a silent phone mid-round
## freezes the timer.
static func _smoke_catch_stars(check: Callable, known_bug: Callable, stage: FakeStage) -> void:
	var game := (load("res://games/catch_stars/catch_stars.gd") as GDScript).new() as MotionGame
	game.stage = stage
	stage.live = true
	stage.hands = PackedVector2Array([Vector2(-1, -1), Vector2(-1, -1)])
	stage.add_child(game)
	var round: StarRound = game._round
	check.call(is_finite(round.aspect) and round.aspect > 1.0, "catch_stars reads the screen aspect")
	for i in 30:
		game._process(0.1)
		if not round.stars.is_empty():
			break
	check.call(not round.stars.is_empty(), "catch_stars drops a star")
	if not round.stars.is_empty():
		stage.hands = PackedVector2Array([round.stars[0], Vector2(-1, -1)])
		game._process(1.0 / 60.0)
	check.call(round.score == 1, "a hand on a star catches it (score %d)" % round.score)
	stage.hands = PackedVector2Array([Vector2(-1, -1), Vector2(-1, -1)])

	var left := round.time_left
	stage.live = false
	for i in 10:
		game._process(0.1)
	known_bug.call(is_equal_approx(round.time_left, left), "T-041",
		"catch_stars timer stands still while the phone is silent (%.1f -> %.1f s)" % [left, round.time_left])
	stage.live = true
	game._process(0.1)
	known_bug.call(game._round != round, "T-041",
		"catch_stars restarts the round when the phone comes back")
	game.free()
	stage.live = false
