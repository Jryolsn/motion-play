class_name RunnerCourse
extends RefCounted
## Rules for the runner: three lanes, obstacles and pickups placed ahead of the player,
## speed from how hard the player runs, lives and score. No nodes, so it runs in tests.
##
## Distances are meters along the track. A thing sits at `at`; `ahead(thing)` is how far in
## front of the player it is. Lanes are -1 (left), 0, 1 (right) as seen on the TV.

## WALL is a parked bus to dodge; BARRIER a brick wall over the whole road that takes many punches.
enum Kind { HURDLE, BAR, WALL, CRATE, COIN, GEM, HEART, MAGNET, STAR, BARRIER }
enum State { PLAYING, OVER }


class Thing:
	extends RefCounted
	var id := 0
	var kind := Kind.COIN
	var lane := 0
	var at := 0.0
	## Length along the track (walls are long).
	var length := 0.0
	## Coins floating over a hurdle; only caught in the air.
	var high := false
	## Collected, smashed or already judged.
	var done := false
	## Broken by a punch or knocked over by a hit; no longer shown.
	var smashed := false
	## Punches taken (barriers).
	var hits := 0


const LANE_WIDTH := 1.6
const SPAWN_AHEAD := 80.0
const DESPAWN_BEHIND := 10.0
const LIVES := 3
const MAX_LIVES := 5
## Track speed in m/s, standing still and sprinting, at the start and at full difficulty.
const MIN_SPEED := Vector2(3.5, 6.0)
const MAX_SPEED := Vector2(12.0, 16.0)
const ACCEL := 5.0
const DECEL := 3.0
## Distance in meters until the course is at its hardest.
const DIFFICULTY_DISTANCE := 2500.0
const JUMP_S := 0.95
const JUMP_HEIGHT := 1.3
## Feet must be this high to clear a hurdle.
const CLEAR_HEIGHT := 0.45
## A duck lasts at least this long, so a short dip still gets under a bar.
const DUCK_MIN_S := 0.6
const LANE_SWITCH_S := 0.22
const INVULNERABLE_S := 1.6
const HIT_SLOWDOWN := 0.5
## How far ahead a punch reaches a crate, in meters.
const PUNCH_REACH := 9.0
const MAGNET_S := 10.0
## Speed share left while running on the grass beside the road.
const GRASS_SLOWDOWN := 0.55
## A star gives turbo: top speed, x3 and smashing through everything.
const TURBO_S := 7.0
const TURBO_EXTRA_SPEED := 3.0
const MAGNET_REACH := 8.0
const HIT_MARGIN := 0.35
## Obstacles hit this far behind the eye, which gives the body (and the phone's delay) a bit
## more time to jump, duck or leave the lane.
const HIT_DELAY := 0.8
const PICK_MARGIN := 0.9
const COIN_POINTS := 10
const GEM_POINTS := 100
const SMASH_POINTS := 25
const FIRST_ROW := 35.0
## A brick wall over the whole road: the player stops in front of it and punches it down.
const BARRIER_HITS := 8
const BARRIER_STOP := 3.0
const FIRST_BARRIER := 220.0
const BARRIER_EVERY := 380.0
const BARRIER_POINTS := 150
## Share of rows with the same obstacle in all three lanes (hurdle, bar or crate).
const FULL_ROW_SHARE := 0.22
## A "milestone" event every this many meters.
const MILESTONE := 500.0

var state := State.PLAYING
var lives := LIVES
var speed := MIN_SPEED.x
var distance := 0.0
var coins := 0
var gems := 0
var smashes := 0
var hits := 0
## 1 to 3, from how fast the player runs. Multiplies all points.
var multiplier := 1
## 0 at the start, 1 at DIFFICULTY_DISTANCE.
var difficulty := 0.0
## Things on the track, in spawn order.
var things: Array[Thing] = []
## Player position across the track in lanes (-1..1, between lanes while switching).
var player_x := 0.0
var lane_target := 0
## Feet off the ground, in meters.
var height := 0.0
var ducking := false
var invulnerable := 0.0
var magnet := 0.0
var turbo := 0.0
## Hand of the last punch: -1 left, 1 right.
var last_punch_side := 1
## True while a barrier stops the player.
var blocked := false
## Kind of the obstacle in the last hit, so the HUD can say what would have worked.
var last_hit_kind := -1
## What happened in the last update: "coin", "gem", "heart", "magnet", "smash", "punch",
## "hit", "jump", "duck", "lane", "faster", "milestone", "turbo", "over".
var events := PackedStringArray()

var _points := 0.0
var _jump_t := -1.0
var _duck_left := 0.0
var _was_ducking := false
var _next_row_at := FIRST_ROW
var _next_barrier_at := FIRST_BARRIER
var _next_id := 0
var _rng := RandomNumberGenerator.new()


func _init(seed_value := -1) -> void:
	if seed_value >= 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()
	_spawn_ahead()


var score: int:
	get:
		return int(_points)


func ahead(thing: Thing) -> float:
	return thing.at - distance


func lane() -> int:
	return clampi(roundi(player_x), -1, 1)


func jumping() -> bool:
	return _jump_t >= 0.0


## 0 at the slowest speed, 1 at the fastest the course allows.
func speed_factor() -> float:
	return clampf((speed - MIN_SPEED.x) / (MAX_SPEED.y - MIN_SPEED.x), 0.0, 1.0)


## Advances by dt with the player's controls. paused freezes everything.
func update(dt: float, controls: RunnerControls, paused := false) -> void:
	events = PackedStringArray()
	if state == State.OVER or paused:
		return
	invulnerable = maxf(invulnerable - dt, 0.0)
	magnet = maxf(magnet - dt, 0.0)
	turbo = maxf(turbo - dt, 0.0)
	difficulty = clampf(distance / DIFFICULTY_DISTANCE, 0.0, 1.0)
	_move_player(dt, controls)
	var target := lerpf(_min_speed(), _max_speed(), clampf(controls.run, 0.0, 1.0))
	if controls.grass:
		target *= GRASS_SLOWDOWN
	if controls.stopped:
		target = 0.0
	if turbo > 0.0:
		target = _max_speed() + TURBO_EXTRA_SPEED
	speed = move_toward(speed, target, (ACCEL if target > speed else DECEL) * dt)
	var f := speed_factor()
	var was := multiplier
	multiplier = 3 if turbo > 0.0 else 1 + int(f > 0.45) + int(f > 0.75)
	if multiplier > was:
		events.append("faster")
	if controls.punch:
		last_punch_side = controls.punch_side
		_punch()
	var from := distance
	blocked = false
	var wall := barrier()
	if wall != null and turbo <= 0.0:
		var stop_at := wall.at - BARRIER_STOP
		if distance + speed * dt >= stop_at:
			distance = maxf(distance, stop_at)
			speed = 0.0
			blocked = true
	if not blocked:
		distance += speed * dt
	_points += speed * dt * multiplier * 0.5
	_judge(from, distance)
	if int(distance / MILESTONE) > int(from / MILESTONE):
		events.append("milestone")
	_spawn_ahead()
	_despawn()
	if lives <= 0:
		state = State.OVER
		events.append("over")


func _min_speed() -> float:
	return lerpf(MIN_SPEED.x, MIN_SPEED.y, difficulty)


func _max_speed() -> float:
	return lerpf(MAX_SPEED.x, MAX_SPEED.y, difficulty)


func _move_player(dt: float, controls: RunnerControls) -> void:
	var wanted := clampi(controls.lane, -1, 1)
	if wanted != lane_target:
		lane_target = wanted
		events.append("lane")
	player_x = move_toward(player_x, lane_target, dt / LANE_SWITCH_S)

	if controls.jump and _jump_t < 0.0:
		_jump_t = 0.0
		_duck_left = 0.0
		events.append("jump")
	if _jump_t >= 0.0:
		_jump_t += dt
		if _jump_t >= JUMP_S:
			_jump_t = -1.0
	height = JUMP_HEIGHT * sin(PI * _jump_t / JUMP_S) if _jump_t >= 0.0 else 0.0

	if controls.duck and not _was_ducking and _jump_t < 0.0:
		_duck_left = DUCK_MIN_S
		events.append("duck")
	_was_ducking = controls.duck
	_duck_left = maxf(_duck_left - dt, 0.0)
	ducking = _jump_t < 0.0 and (controls.duck or _duck_left > 0.0)


## The next barrier not yet broken, if it is close.
func barrier() -> Thing:
	for thing in things:
		if thing.kind == Kind.BARRIER and not thing.done and ahead(thing) < SPAWN_AHEAD:
			return thing
	return null


func _punch() -> void:
	var wall := barrier()
	if wall != null and ahead(wall) <= BARRIER_STOP + 1.5:
		wall.hits += 1
		if wall.hits >= BARRIER_HITS:
			wall.done = true
			wall.smashed = true
			smashes += 1
			_points += BARRIER_POINTS * multiplier
			events.append("barrier_break")
		else:
			events.append("barrier_hit")
		return
	var best: Thing = null
	for thing in things:
		var z := ahead(thing)
		if thing.kind == Kind.CRATE and not thing.done and (thing.lane == lane() or thing.lane == lane_target) \
				and z > -HIT_MARGIN and z < PUNCH_REACH and (best == null or z < ahead(best)):
			best = thing
	if best == null:
		events.append("punch")
		return
	# Mid lane switch a crate row can block both lanes: one punch clears both.
	for thing in things:
		if thing.kind == Kind.CRATE and not thing.done and absf(thing.at - best.at) < 0.1 \
				and (thing.lane == lane() or thing.lane == lane_target):
			thing.done = true
			thing.smashed = true
			smashes += 1
			_points += SMASH_POINTS * multiplier
	events.append("smash")


## Checks everything the player passed between from and to.
func _judge(from: float, to: float) -> void:
	for thing in things:
		if thing.done:
			continue
		if thing.kind == Kind.BARRIER:
			if thing.at <= to:
				thing.done = true
				thing.smashed = true
				events.append("barrier_break")
			continue
		var margin := HIT_MARGIN if _is_obstacle(thing.kind) else PICK_MARGIN
		var delay := HIT_DELAY if _is_obstacle(thing.kind) else 0.0
		if thing.at - margin > to - delay or thing.at + thing.length + margin < from - delay:
			continue
		if _is_obstacle(thing.kind):
			# Once a lane switch is under way the old lane is safe.
			var off := absf(player_x - thing.lane)
			var in_lane := off < 0.3 or (thing.lane == lane_target and off < 0.5)
			if in_lane and not _clears(thing):
				thing.done = true
				# Knocked over, so the view never ends up inside it.
				thing.smashed = true
				if turbo > 0.0:
					smashes += 1
					_points += SMASH_POINTS * multiplier
					events.append("smash")
				elif invulnerable <= 0.0:
					last_hit_kind = thing.kind
					_hit()
		elif thing.lane == lane() or (magnet > 0.0 and thing.kind == Kind.COIN):
			if thing.high and height < CLEAR_HEIGHT and magnet <= 0.0:
				continue
			thing.done = true
			_pick(thing)
	# Magnet pulls in coins a bit ahead in any lane.
	if magnet > 0.0:
		for thing in things:
			var z := ahead(thing)
			if not thing.done and thing.kind == Kind.COIN and z > 0.0 and z < MAGNET_REACH * 0.25:
				thing.done = true
				_pick(thing)


func _clears(thing: Thing) -> bool:
	match thing.kind:
		Kind.HURDLE:
			return height >= CLEAR_HEIGHT
		Kind.BAR:
			return ducking
		Kind.CRATE:
			return thing.smashed
	return false


func _hit() -> void:
	lives -= 1
	hits += 1
	invulnerable = INVULNERABLE_S
	speed *= HIT_SLOWDOWN
	events.append("hit")


func _pick(thing: Thing) -> void:
	match thing.kind:
		Kind.COIN:
			coins += 1
			_points += COIN_POINTS * multiplier
			events.append("coin")
		Kind.GEM:
			gems += 1
			_points += GEM_POINTS * multiplier
			events.append("gem")
		Kind.HEART:
			lives = mini(lives + 1, MAX_LIVES)
			events.append("heart")
		Kind.MAGNET:
			magnet = MAGNET_S
			events.append("magnet")
		Kind.STAR:
			turbo = TURBO_S
			events.append("turbo")


static func is_pickup(kind: int) -> bool:
	return kind >= Kind.COIN and kind <= Kind.STAR


static func _is_obstacle(kind: int) -> bool:
	return kind <= Kind.CRATE


func _spawn_ahead() -> void:
	while _next_row_at < distance + SPAWN_AHEAD:
		var d := clampf(_next_row_at / DIFFICULTY_DISTANCE, 0.0, 1.0)
		# Rows at least ~1 s apart at top speed, so a jump or duck is over before the next one.
		var gap := maxf(lerpf(26.0, 14.0, d) * _rng.randf_range(0.9, 1.25),
			lerpf(MAX_SPEED.x, MAX_SPEED.y, d) * 1.0 + 1.0)
		if _next_row_at >= _next_barrier_at:
			_add(Kind.BARRIER, 0, _next_row_at, 0.6)
			_next_barrier_at += BARRIER_EVERY
			_next_row_at += 18.0
			continue
		_spawn_row(_next_row_at, gap, d)
		_next_row_at += gap


func _spawn_row(at: float, gap: float, d: float) -> void:
	var count := 1
	var roll := _rng.randf()
	if d > 0.08 and roll < lerpf(0.3, 0.6, d):
		count = 2
	if d > 0.5 and roll < lerpf(0.0, 0.2, d):
		count = 3
	var lanes := [-1, 0, 1]
	for i in range(2, 0, -1):
		var j := _rng.randi_range(0, i)
		var tmp: int = lanes[i]
		lanes[i] = lanes[j]
		lanes[j] = tmp
	var full := -1
	if d > 0.02 and _rng.randf() < FULL_ROW_SHARE:
		var kinds := [Kind.HURDLE, Kind.CRATE] + ([Kind.BAR] if d > 0.1 else [])
		full = kinds[_rng.randi_range(0, kinds.size() - 1)]
		count = 3
	var blocked: Array = lanes.slice(0, count)
	var walls := 0
	for l in blocked:
		var kind := _pick_obstacle(d) if full < 0 else full
		# At least one lane in a row is never a wall.
		if kind == Kind.WALL and walls >= 2:
			kind = Kind.HURDLE
		if kind == Kind.WALL:
			walls += 1
		var length := 0.3
		if kind == Kind.WALL:
			length = minf(_rng.randf_range(4.0, lerpf(6.0, 12.0, d)), gap - 6.0)
		elif kind == Kind.CRATE:
			length = 1.0
		_add(kind, l, at, length)
	# Coins between this row and the next, in one lane, floating over a hurdle in it.
	var free: Array = lanes.slice(count) if count < 3 else [blocked[0]]
	var coin_lane: int = free[_rng.randi_range(0, free.size() - 1)]
	var start := at + 13.0 if _blocked_by(coin_lane, at) else at - 6.0
	var n := _rng.randi_range(4, 7)
	var step := 2.2
	for i in n:
		var z := start + i * step
		if z > at + gap - 5.0:
			break
		var kind := Kind.COIN
		if i == n - 1:
			var r := _rng.randf()
			if r < 0.07:
				kind = Kind.GEM
			elif r < 0.1:
				kind = Kind.HEART
			elif r < 0.13:
				kind = Kind.MAGNET
			elif r < 0.2 and d > 0.03:
				kind = Kind.STAR
		var coin := _add(kind, coin_lane, z, 0.0)
		coin.high = _hurdle_near(coin_lane, z)


func _pick_obstacle(d: float) -> int:
	var weights := [3.0, 2.0 * minf(d * 10.0, 1.0), 1.5 + d, 1.5]
	var total := 0.0
	for w in weights:
		total += w
	var r := _rng.randf() * total
	var kinds := [Kind.HURDLE, Kind.BAR, Kind.WALL, Kind.CRATE]
	for i in weights.size():
		r -= weights[i]
		if r <= 0.0:
			return kinds[i]
	return Kind.HURDLE


func _add(kind: int, lane_index: int, at: float, length: float) -> Thing:
	var thing := Thing.new()
	thing.id = _next_id
	_next_id += 1
	thing.kind = kind
	thing.lane = lane_index
	thing.at = at
	thing.length = length
	things.append(thing)
	return thing


func _blocked_by(lane_index: int, at: float) -> bool:
	for thing in things:
		if thing.lane == lane_index and _is_obstacle(thing.kind) and absf(thing.at - at) < 0.1:
			return true
	return false


func _hurdle_near(lane_index: int, z: float) -> bool:
	for thing in things:
		if thing.kind == Kind.HURDLE and thing.lane == lane_index and absf(thing.at - z) < 2.5:
			return true
	return false


func _despawn() -> void:
	while not things.is_empty() and ahead(things[0]) + things[0].length < -DESPAWN_BEHIND:
		things.pop_front()
