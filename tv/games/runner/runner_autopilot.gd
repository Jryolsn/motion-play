class_name RunnerAutopilot
extends RefCounted
## Simulated player: reads the course ahead and returns the controls a good player would
## give. Plays the demo when no phone is connected and drives the headless tests.

## How hard the simulated player runs, 0..1.
var run := 0.85
var controls := RunnerControls.new()
var _step_left := 0.0
var _punch_cool := 0.0


func update(course: RunnerCourse, dt: float) -> RunnerControls:
	controls.consume()
	controls.run = run
	_step_left -= dt
	if _step_left <= 0.0:
		controls.step = true
		_step_left = 1.0 / lerpf(1.2, 3.6, run)
	_punch_cool = maxf(_punch_cool - dt, 0.0)

	var horizon := course.speed * 1.6 + 6.0
	var here := course.lane_target
	var threat := _first_obstacle(course, here, horizon)
	var best := here
	if threat != null:
		var best_cost := INF
		for l in [-1, 0, 1]:
			var cost := _lane_cost(course, l, horizon) + absf(l - here) * 0.3
			# Crossing the middle lane while something is right there is not possible.
			if absi(l - here) == 2 and _first_obstacle(course, 0, course.speed * 0.5 + 1.0) != null:
				cost += 50.0
			if cost < best_cost:
				best_cost = cost
				best = l
	else:
		best = _coin_lane(course, horizon, here)
	# Don't wander into the next lane while passing a row (a smashed crate only clears one lane).
	for thing in course.things:
		var z := course.ahead(thing)
		if thing.kind == RunnerCourse.Kind.CRATE and thing.lane == here and thing.smashed \
				and z > -thing.length - RunnerCourse.HIT_DELAY - 0.6 and z < 3.0:
			best = here
	controls.lane = best

	controls.duck = false
	var wall := course.barrier()
	if wall != null and course.ahead(wall) < RunnerCourse.BARRIER_STOP + 1.0 and _punch_cool <= 0.0:
		controls.punch = true
		controls.punch_side = -controls.punch_side
		_punch_cool = 0.25
	for l in [course.lane(), best]:
		var near := _first_obstacle(course, l, horizon)
		if near == null:
			continue
		var z := course.ahead(near)
		match near.kind:
			RunnerCourse.Kind.HURDLE:
				if z < course.speed * 0.35 + 0.4 and not course.jumping():
					controls.jump = true
			RunnerCourse.Kind.BAR:
				controls.duck = controls.duck or z < course.speed * 0.3 + 1.0
			RunnerCourse.Kind.CRATE:
				if z < RunnerCourse.PUNCH_REACH - 1.0 and _punch_cool <= 0.0:
					controls.punch = true
					_punch_cool = 0.3
	return controls


func _first_obstacle(course: RunnerCourse, lane_index: int, horizon: float) -> RunnerCourse.Thing:
	var best: RunnerCourse.Thing = null
	for thing in course.things:
		if thing.done or thing.lane != lane_index or thing.kind > RunnerCourse.Kind.CRATE:
			continue
		var z := course.ahead(thing)
		if z + thing.length < -RunnerCourse.HIT_DELAY - 0.6 or z > horizon:
			continue
		if best == null or z < course.ahead(best):
			best = thing
	return best


func _lane_cost(course: RunnerCourse, lane_index: int, horizon: float) -> float:
	var thing := _first_obstacle(course, lane_index, horizon)
	if thing == null:
		return 0.0
	match thing.kind:
		RunnerCourse.Kind.WALL:
			return 10.0
		RunnerCourse.Kind.CRATE:
			return 0.2
	return 1.0


func _coin_lane(course: RunnerCourse, horizon: float, here: int) -> int:
	var best := here
	var best_z := INF
	for thing in course.things:
		if thing.done or thing.kind < RunnerCourse.Kind.COIN:
			continue
		var z := course.ahead(thing)
		if z < 2.0 or z > horizon or z >= best_z:
			continue
		if absi(thing.lane - here) > 1 or _first_obstacle(course, thing.lane, horizon) != null:
			continue
		best_z = z
		best = thing.lane
	return best
