extends RefCounted
## Runner checks (course rules, autopilot, body gestures), run from run_tests.gd.

const K := RunnerCourse.Kind
const FakeStage := preload("res://tests/fake_stage.gd")


static func run(check: Callable, known_bug: Callable) -> void:
	_test_autopilot(check, known_bug)
	_test_standing_still(check)
	_test_obstacles(check)
	_test_pickups(check)
	_test_speed(check)
	_test_gestures(check)
	_test_framed_gestures(check)
	_test_barrier(check)
	_test_full_rows(check)


## A course with nothing on it except what the test adds.
static func _empty_course() -> RunnerCourse:
	var course := RunnerCourse.new(1)
	course.things.clear()
	course._next_row_at = 1e9
	return course


static func _run_for(course: RunnerCourse, seconds: float, controls: RunnerControls) -> void:
	for i in int(seconds * 30.0):
		course.update(1.0 / 30.0, controls)
		controls.consume()


static func _test_autopilot(check: Callable, known_bug: Callable) -> void:
	for seed_value in [1, 2, 3, 4]:
		var course := RunnerCourse.new(seed_value)
		var pilot := RunnerAutopilot.new()
		var kinds := {}
		for i in 30 * 150:
			course.update(1.0 / 30.0, pilot.update(course, 1.0 / 30.0))
			for thing in course.things:
				kinds[thing.kind] = true
		check.call(course.hits == 0 and course.state == RunnerCourse.State.PLAYING,
			"autopilot runs 150 s without a hit (seed %d: %d hits, %.0f m, last %d)" % [seed_value, course.hits, course.distance, course.last_hit_kind])
		check.call(course.coins > 30 and course.smashes > 0,
			"autopilot collects coins and smashes crates (%d coins, %d smashed)" % [course.coins, course.smashes])
		check.call(kinds.has(K.WALL) and kinds.has(K.BAR) and kinds.has(K.HURDLE) and kinds.has(K.CRATE),
			"every obstacle kind shows up (seed %d)" % seed_value)
		check.call(course.difficulty > 0.5, "the course gets harder (%.2f)" % course.difficulty)
	# The TV draws at 60 fps, so the autopilot must also hold up with half the step.
	for seed_value in [1, 2]:
		var course := RunnerCourse.new(seed_value)
		var pilot := RunnerAutopilot.new()
		for i in 60 * 150:
			course.update(1.0 / 60.0, pilot.update(course, 1.0 / 60.0))
		# Found while writing this test: crates late in the round get through (seed 1 ~105 s).
		known_bug.call(course.hits == 0 and course.state == RunnerCourse.State.PLAYING, "autopilot-60fps",
			"autopilot runs 150 s at 60 fps without a hit (seed %d: %d hits, %.0f m)" % [seed_value, course.hits, course.distance])


static func _test_standing_still(check: Callable) -> void:
	var course := RunnerCourse.new(5)
	# A barrier would stop the track for good.
	course._next_barrier_at = 1e9
	var still := RunnerControls.new()
	var seconds := 0.0
	while course.state == RunnerCourse.State.PLAYING and seconds < 300.0:
		course.update(0.1, still)
		seconds += 0.1
	check.call(course.state == RunnerCourse.State.OVER and course.lives == 0,
		"standing still ends the game (%.0f s)" % seconds)
	check.call(course.speed >= RunnerCourse.MIN_SPEED.x * RunnerCourse.HIT_SLOWDOWN * 0.9,
		"the track keeps moving when the player stands still")


static func _test_obstacles(check: Callable) -> void:
	var controls := RunnerControls.new()
	var course := _empty_course()
	course._add(K.HURDLE, 0, 5.0, 0.3)
	_run_for(course, 3.0, controls)
	check.call(course.hits == 1 and course.lives == RunnerCourse.LIVES - 1, "running into a hurdle costs a life")
	check.call(course.last_hit_kind == K.HURDLE, "the hit remembers what it was")

	course = _empty_course()
	course._add(K.HURDLE, 0, course.speed * 0.4, 0.3)
	controls.jump = true
	_run_for(course, 3.0, controls)
	check.call(course.hits == 0, "jumping clears a hurdle")

	course = _empty_course()
	course._add(K.BAR, 0, 3.0, 0.3)
	controls.duck = true
	_run_for(course, 3.0, controls)
	controls.duck = false
	check.call(course.hits == 0, "ducking gets under a bar")
	course = _empty_course()
	course._add(K.BAR, 0, 3.0, 0.3)
	controls.jump = true
	_run_for(course, 3.0, controls)
	check.call(course.hits == 1, "jumping does not get under a bar")

	course = _empty_course()
	course._add(K.CRATE, 0, 5.0, 1.0)
	controls.punch = true
	course.update(0.01, controls)
	check.call(course.smashes == 1 and course.events.has("smash"), "a punch smashes the crate ahead")
	_run_for(course, 3.0, controls)
	check.call(course.hits == 0, "a smashed crate does not hit")
	course = _empty_course()
	course._add(K.CRATE, 0, 5.0, 1.0)
	controls.jump = true
	_run_for(course, 3.0, controls)
	check.call(course.hits == 1, "a crate can't be jumped")

	course = _empty_course()
	course._add(K.WALL, 0, 10.0, 8.0)
	controls.lane = 1
	_run_for(course, 4.0, controls)
	check.call(course.hits == 0 and course.lane() == 1, "switching lanes avoids a wall")
	controls.lane = 0
	course = _empty_course()
	course._add(K.WALL, 0, 5.0, 8.0)
	course._add(K.HURDLE, 0, 6.0, 0.3)
	_run_for(course, 4.0, controls)
	check.call(course.hits == 1, "a hit makes the player safe for a moment")


static func _test_pickups(check: Callable) -> void:
	var controls := RunnerControls.new()
	var course := _empty_course()
	course._add(K.COIN, 0, 4.0, 0.0)
	course._add(K.COIN, 1, 4.0, 0.0)
	course._add(K.GEM, 0, 6.0, 0.0)
	_run_for(course, 3.0, controls)
	check.call(course.coins == 1 and course.gems == 1, "only pickups in the player's lane are taken")
	check.call(course.score >= RunnerCourse.COIN_POINTS + RunnerCourse.GEM_POINTS, "pickups score")

	course = _empty_course()
	var high := course._add(K.COIN, 0, 4.0, 0.0)
	high.high = true
	_run_for(course, 3.0, controls)
	check.call(course.coins == 0, "a floating coin needs a jump")

	course = _empty_course()
	course.lives = 1
	course._add(K.HEART, 0, 3.0, 0.0)
	course._add(K.MAGNET, 0, 5.0, 0.0)
	course._add(K.COIN, -1, 12.0, 0.0)
	course._add(K.COIN, 1, 14.0, 0.0)
	_run_for(course, 4.0, controls)
	check.call(course.lives == 2, "a heart gives a life")
	check.call(course.coins == 2 and course.magnet > 0.0, "the magnet pulls in coins from other lanes")

	course = _empty_course()
	course._add(K.STAR, 0, 3.0, 0.0)
	course._add(K.WALL, 0, 12.0, 6.0)
	course._add(K.HURDLE, 0, 22.0, 0.3)
	_run_for(course, 3.0, controls)
	check.call(course.hits == 0 and course.smashes == 2 and course.multiplier == 3,
		"turbo smashes through everything at x3 (%d hits, %d smashed)" % [course.hits, course.smashes])
	_run_for(course, RunnerCourse.TURBO_S, controls)
	check.call(course.turbo == 0.0, "turbo runs out")


static func _test_speed(check: Callable) -> void:
	var controls := RunnerControls.new()
	var slow := _empty_course()
	_run_for(slow, 5.0, controls)
	controls.run = 1.0
	var fast := _empty_course()
	_run_for(fast, 5.0, controls)
	check.call(fast.speed > slow.speed * 2.5 and fast.distance > slow.distance * 2.0,
		"running harder goes faster (%.1f vs %.1f m/s)" % [fast.speed, slow.speed])
	check.call(fast.multiplier > 1 and slow.multiplier == 1, "sprinting raises the multiplier")
	var d := fast.distance
	fast.update(1.0, controls, true)
	check.call(fast.distance == d, "pause stops the track")


## A standing body in the stage's game space: y up, origin between the hips.
static func _standing() -> PackedVector3Array:
	var p := PackedVector3Array()
	p.resize(33)
	p[0] = Vector3(0, 0.62, 0.05)
	p[11] = Vector3(-0.18, 0.45, 0)
	p[12] = Vector3(0.18, 0.45, 0)
	p[13] = Vector3(-0.2, 0.18, 0)
	p[14] = Vector3(0.2, 0.18, 0)
	p[15] = Vector3(-0.2, -0.08, 0.03)
	p[16] = Vector3(0.2, -0.08, 0.03)
	p[23] = Vector3(-0.1, 0, 0)
	p[24] = Vector3(0.1, 0, 0)
	p[25] = Vector3(-0.1, -0.45, 0)
	p[26] = Vector3(0.1, -0.45, 0)
	p[27] = Vector3(-0.1, -0.88, 0)
	p[28] = Vector3(0.1, -0.88, 0)
	return p


static func _lift_knee(points: PackedVector3Array, side: int, amount: float) -> PackedVector3Array:
	var p := points.duplicate()
	p[25 + side] += Vector3(0, amount, amount * 0.6)
	p[27 + side] += Vector3(0, amount, 0)
	return p


static func _test_gestures(check: Callable) -> void:
	var dt := 1.0 / 30.0
	var vis := PackedFloat32Array()
	var stand := _standing()
	var g := RunnerGestures.new()
	for i in 30:
		g.update(stand, vis, Vector3.ZERO, dt)
		g.controls.consume()
	check.call(g.controls.run == 0.0 and g.controls.lane == 0 and not g.controls.duck,
		"standing still is no run, middle lane, no duck")

	# Jogging on the spot: 3 steps per second.
	var steps := 0
	for i in 90:
		var phase := sin(i * dt * PI * 3.0)
		var p := _lift_knee(stand, 0 if phase > 0 else 1, absf(phase) * 0.25)
		g.update(p, vis, Vector3.ZERO, dt)
		steps += int(g.controls.step)
		check.call(not g.controls.jump and not g.controls.punch and not g.controls.duck or i < 0,
			"jogging is not a jump, punch or duck")
		g.controls.consume()
	check.call(steps >= 8 and absf(g.cadence - 3.0) < 0.5,
		"steps are counted while jogging (%d steps, %.2f/s)" % [steps, g.cadence])
	check.call(g.controls.run > 0.6, "jogging fast is a fast run (%.2f)" % g.controls.run)
	for i in 60:
		g.update(stand, vis, Vector3.ZERO, dt)
	check.call(g.controls.run == 0.0, "stopping ends the run")

	g.update(stand, vis, Vector3(0, 0.15, 0), dt)
	check.call(g.controls.jump, "feet off the floor is a jump")
	g.controls.consume()
	g.update(stand, vis, Vector3(0, 0.2, 0), dt)
	check.call(not g.controls.jump, "one jump per leap")
	g.update(stand, vis, Vector3.ZERO, dt)

	var squat := stand.duplicate()
	squat[0].y = 0.4
	for i in [25, 26]:
		squat[i] += Vector3(0, 0.15, 0.25)
	for i in [27, 28]:
		squat[i].y = -0.5
	g.update(squat, vis, Vector3.ZERO, dt)
	check.call(g.controls.duck, "squatting is a duck")
	g.update(stand, vis, Vector3.ZERO, dt)
	check.call(not g.controls.duck, "standing up ends the duck")

	# Stepping sideways: offset x is to the player's left, so -x is screen right.
	g.update(stand, vis, Vector3(-0.3, 0, 0), dt)
	check.call(g.controls.lane == 1, "a step to the right takes the right lane")
	g.update(stand, vis, Vector3(-0.2, 0, 0), dt)
	check.call(g.controls.lane == 1, "the lane holds near the edge")
	g.update(stand, vis, Vector3(0.32, 0, 0), dt)
	check.call(g.controls.lane == -1, "a step to the left takes the left lane")
	g.update(stand, vis, Vector3.ZERO, dt)
	check.call(g.controls.lane == 0, "back home is the middle lane")
	var lean := stand.duplicate()
	for i in [0, 11, 12]:
		lean[i].x -= 0.13
	g.update(lean, vis, Vector3.ZERO, dt)
	check.call(g.controls.lane == -1, "leaning left also changes lane")
	g.update(stand, vis, Vector3.ZERO, dt)

	g.controls.consume()
	var punched := false
	for i in 4:
		var p := stand.duplicate()
		var t := (i + 1) / 4.0
		p[14] = p[14].lerp(Vector3(0.19, 0.45, 0.3), t)
		p[16] = p[16].lerp(Vector3(0.2, 0.45, 0.6), t)
		g.update(p, vis, Vector3.ZERO, dt)
		punched = punched or g.controls.punch
	check.call(punched, "a fast straight arm is a punch")
	g.controls.consume()
	var hold := stand.duplicate()
	hold[14] = Vector3(0.19, 0.45, 0.3)
	hold[16] = Vector3(0.2, 0.45, 0.6)
	for i in 10:
		g.update(hold, vis, Vector3.ZERO, dt)
	check.call(not g.controls.punch, "holding the arm out punches only once")

	# Noisy jogging (2 cm jitter on every point and on the placement) with arms swinging:
	# still counted as running, and no false jump, duck, punch or lane change.
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var noisy := RunnerGestures.new()
	var false_moves := PackedStringArray()
	for i in 300:
		var phase := sin(i * dt * PI * 2.6)
		var p := _lift_knee(stand, 0 if phase > 0 else 1, absf(phase) * 0.2)
		p[15] += Vector3(0, 0.12, 0.15) * phase
		p[16] -= Vector3(0, 0.12, 0.15) * phase
		p[13] += Vector3(0, 0.05, 0.08) * phase
		p[14] -= Vector3(0, 0.05, 0.08) * phase
		for k in p.size():
			p[k] += Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * 0.02
		var offset := Vector3(rng.randf_range(-0.02, 0.02), absf(rng.randf_range(0, 0.03)), 0)
		noisy.update(p, vis, offset, dt)
		if i > 30:
			if noisy.controls.jump:
				false_moves.append("jump")
			if noisy.controls.punch:
				false_moves.append("punch")
			if noisy.controls.duck:
				false_moves.append("duck")
			if noisy.controls.lane != 0:
				false_moves.append("lane")
		noisy.controls.consume()
	check.call(false_moves.is_empty(), "noisy jogging makes no false moves (%s)" % [false_moves])
	check.call(noisy.controls.run > 0.3, "noisy jogging still runs (%.2f, %.1f steps/s)" % [noisy.controls.run, noisy.cadence])


## The whole game on a live fake stage: jogging on the spot starts a round and the body
## drives it.
static func smoke(check: Callable, known_bug: Callable, root: Node) -> void:
	var stage := FakeStage.new()
	stage.live = true
	root.add_child(stage)
	var game := (load("res://games/runner/runner.gd") as GDScript).new() as MotionGame
	game.stage = stage
	stage.add_child(game)
	var vis := PackedFloat32Array()
	var stand := _standing()
	for i in 20:
		stage.pose_updated.emit(stand, vis)
		game._process(1.0 / 30.0)
	check.call(game._phase == game.Phase.READY, "the runner waits for the player")
	for i in 150:
		var phase := sin(i / 30.0 * PI * 3.0)
		stage.pose_updated.emit(_lift_knee(stand, 0 if phase > 0 else 1, absf(phase) * 0.25), vis)
		game._process(1.0 / 30.0)
	check.call(game._phase == game.Phase.RUN and game._course.distance > 20.0,
		"jogging starts the runner and moves it (%.0f m)" % game._course.distance)
	check.call(game._course.speed > RunnerCourse.MIN_SPEED.x + 2.0, "jogging speeds the runner up")
	stage.in_view = false
	var d: float = game._course.distance
	game._process(0.5)
	check.call(game._course.distance == d, "the runner pauses while the player is out of view")
	stage.in_view = true

	# The phone goes silent mid-round: the round should wait, not hand over to the autopilot.
	stage.live = false
	d = game._course.distance
	for i in 30:
		game._process(1.0 / 30.0)
	known_bug.call(game._course.distance == d, "T-041",
		"a body round stands still while the phone is silent (moved %.1f m)" % (game._course.distance - d))
	stage.live = true

	# A long first round moves the buildings far up the road.
	for i in 350:
		game._course.distance += 2.0
		game._view.show_course(game._course, 1.0 / 30.0, true)
	game._game_restart()
	game._process(0.1)
	check.call(game._phase == game.Phase.READY, "OK goes back to the start screen")
	known_bug.call(_buildings_in_range(game) > 0, "T-042",
		"the city is there in the second round (%d buildings in range)" % _buildings_in_range(game))

	# Demo to live: a person arriving during the demo gets a fresh start screen.
	stage.live = false
	for i in 60:
		game._process(1.0 / 30.0)
	check.call(game._phase == game.Phase.RUN, "the autopilot plays a demo without a phone")
	stage.live = true
	for i in 3:
		stage.pose_updated.emit(stand, vis)
		game._process(1.0 / 30.0)
	known_bug.call(game._phase == game.Phase.READY, "T-041",
		"connecting the phone during the demo shows the start screen")
	game.free()
	stage.free()


static func _buildings_in_range(game: Node) -> int:
	var count := 0
	for at: float in game._view._building_at:
		var ahead: float = at - game._course.distance
		if ahead > -12.0 and ahead < 140.0:
			count += 1
	return count


## Image landmarks of a player standing with the hips at u (0 left edge of the frame, not
## mirrored), the right knee raised by lift torso lengths.
static func _image(u: float, lift := 0.0, aspect := 0.75) -> PackedVector2Array:
	var image := PackedVector2Array()
	image.resize(33)
	for i in 33:
		image[i] = Vector2(u * aspect, 0.5)
	for i in [11, 12]:
		image[i].y = 0.3
	for i in [23, 24]:
		image[i].y = 0.5
	image[25].y = 0.65
	image[26].y = 0.65 - lift * 0.2
	image[0].y = 0.2
	return image


static func _test_framed_gestures(check: Callable) -> void:
	var dt := 1.0 / 30.0
	var vis := PackedFloat32Array()
	var stand := _standing()
	var lanes := {0.5: [0, false], 0.3: [1, false], 0.7: [-1, false], 0.05: [1, true], 0.97: [-1, true]}
	for u in lanes:
		var g := RunnerGestures.new()
		for i in 10:
			g.update(stand, vis, Vector3.ZERO, dt, _image(u), 0.75)
		check.call(g.controls.lane == lanes[u][0] and g.controls.grass == lanes[u][1],
			"framed lane at u=%.2f is %d, grass %s" % [u, lanes[u][0], lanes[u][1]])
	# Calm running swings the legs little, fast running a lot, at about the same cadence.
	var calm := RunnerGestures.new()
	for i in 90:
		calm.update(stand, vis, Vector3.ZERO, dt, _image(0.5, 0.3 * sin(i * dt * TAU * 1.35)), 0.75)
		calm.controls.consume()
	check.call(calm.controls.run > 0.05 and calm.controls.run < 0.4, "calm running is a slow run (%.2f)" % calm.controls.run)
	var g := RunnerGestures.new()
	var steps := 0
	for i in 90:
		var lift := 1.0 * sin(i * dt * TAU * 1.35)
		g.update(stand, vis, Vector3.ZERO, dt, _image(0.5, lift), 0.75)
		if g.controls.step:
			steps += 1
		g.controls.consume()
	check.call(steps >= 6 and g.controls.run > 0.8, "fast leg swings in the frame count as sprinting (%d steps)" % steps)
	check.call(not g.controls.stopped, "running is not stopped")
	for i in 20:
		g.update(stand, vis, Vector3.ZERO, dt, _image(0.5), 0.75)
	check.call(not g.controls.stopped, "a short pause still coasts")
	for i in 60:
		g.update(stand, vis, Vector3.ZERO, dt, _image(0.5), 0.75)
	check.call(g.controls.stopped, "standing still for a while stops")
	var course := _empty_course()
	_run_for(course, 8.0, g.controls)
	check.call(course.speed == 0.0, "the course stops when the player stops")
	# Small knee wobble is not a step.
	var still := RunnerGestures.new()
	var wobble := 0
	for i in 90:
		still.update(stand, vis, Vector3.ZERO, dt, _image(0.5, 0.08 * sin(i * 0.7)), 0.75)
		if still.controls.step:
			wobble += 1
		still.controls.consume()
	check.call(wobble == 0, "knee wobble in the frame is not a step")


static func _test_barrier(check: Callable) -> void:
	var course := _empty_course()
	course._next_barrier_at = 1e9
	var wall := course._add(RunnerCourse.Kind.BARRIER, 0, 30.0, 0.6)
	var controls := RunnerControls.new()
	controls.run = 1.0
	_run_for(course, 6.0, controls)
	check.call(course.blocked and course.speed == 0.0 and absf(course.ahead(wall) - RunnerCourse.BARRIER_STOP) < 0.01,
		"a barrier stops the player in front of it")
	for i in RunnerCourse.BARRIER_HITS - 1:
		controls.punch = true
		_run_for(course, 0.1, controls)
	check.call(not wall.done and wall.hits == RunnerCourse.BARRIER_HITS - 1, "a barrier holds until the last punch")
	controls.punch = true
	_run_for(course, 2.0, controls)
	check.call(wall.done and not course.blocked and course.lives == RunnerCourse.LIVES and course.ahead(wall) < 0.0,
		"the last punch breaks the barrier and the player runs on")


static func _test_full_rows(check: Callable) -> void:
	var course := RunnerCourse.new(3)
	var full := 0
	var rows := {}
	while course.distance < 1500.0:
		course.distance += 10.0
		course._spawn_ahead()
	for thing in course.things:
		if thing.kind <= RunnerCourse.Kind.CRATE:
			var key := "%.1f" % thing.at
			rows[key] = rows.get(key, []) + [thing.kind]
	for key in rows:
		var kinds: Array = rows[key]
		if kinds.size() == 3 and kinds[0] == kinds[1] and kinds[1] == kinds[2] and kinds[0] != RunnerCourse.Kind.WALL:
			full += 1
	var barriers := course.things.filter(func(t: RunnerCourse.Thing) -> bool: return t.kind == RunnerCourse.Kind.BARRIER)
	check.call(full >= 3, "some rows have the same obstacle in all lanes (%d)" % full)
	check.call(barriers.size() >= 2, "barriers show up along the course (%d)" % barriers.size())
