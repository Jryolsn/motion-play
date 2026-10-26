class_name StarRound
extends RefCounted
## Rules for "Fånga stjärnorna": stars fall from the top of the screen and the player catches
## them with the avatar's hands. Positions are shares of the screen (x 0..1, y 0..1 down).

const DURATION := 60.0
const SPAWN_INTERVAL := 1.2
## Screen heights per second.
const FALL_SPEED := 0.16
## Catch distance in screen heights.
const CATCH_RADIUS := 0.08
## Stars start this far from the center, as a share of the screen width.
const SPREAD := 0.3

enum State { PLAYING, DONE }

var state := State.PLAYING
var score := 0
var time_left := DURATION
var stars := PackedVector2Array()
## Screen width / height, for distances.
var aspect := 16.0 / 9.0
var _spawn_in := 0.0
var _rng := RandomNumberGenerator.new()


func _init(seed_value := -1) -> void:
	if seed_value >= 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()


## Advances by dt with the hands' screen positions. paused freezes the round. Returns how
## many stars were caught.
func update(dt: float, hands: PackedVector2Array, paused := false) -> int:
	if state == State.DONE or paused:
		return 0
	time_left -= dt
	if time_left <= 0.0:
		time_left = 0.0
		state = State.DONE
		stars.clear()
		return 0
	_spawn_in -= dt
	if _spawn_in <= 0.0:
		_spawn_in = SPAWN_INTERVAL
		stars.append(Vector2(0.5 + _rng.randf_range(-SPREAD, SPREAD), 0.0))
	var caught := 0
	var kept := PackedVector2Array()
	for star in stars:
		star.y += FALL_SPEED * dt
		if _touches(star, hands):
			caught += 1
		elif star.y < 1.05:
			kept.append(star)
	stars = kept
	score += caught
	return caught


func _touches(star: Vector2, hands: PackedVector2Array) -> bool:
	for hand in hands:
		var d := Vector2((hand.x - star.x) * aspect, hand.y - star.y)
		if d.length() < CATCH_RADIUS:
			return true
	return false
