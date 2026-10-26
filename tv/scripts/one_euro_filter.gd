class_name OneEuroFilter
extends RefCounted
## One Euro filter (Casiez et al. 2012) over a set of points: strong smoothing when
## still (less jitter), little smoothing when moving fast (less lag).

var min_cutoff: float
var beta: float
var d_cutoff: float
var _value := PackedVector3Array()
var _speed := PackedVector3Array()


func _init(p_min_cutoff := 1.0, p_beta := 0.5, p_d_cutoff := 1.0) -> void:
	min_cutoff = p_min_cutoff
	beta = p_beta
	d_cutoff = p_d_cutoff


func reset() -> void:
	_value.clear()


## dt is the time in seconds since the previous call.
func filter(points: PackedVector3Array, dt: float) -> PackedVector3Array:
	if _value.size() != points.size() or dt <= 0.0:
		_value = points.duplicate()
		_speed.resize(points.size())
		_speed.fill(Vector3.ZERO)
		return _value.duplicate()

	var speed_alpha := _alpha(d_cutoff, dt)
	for i in points.size():
		_speed[i] = _speed[i].lerp((points[i] - _value[i]) / dt, speed_alpha)
		var cutoff := min_cutoff + beta * _speed[i].length()
		_value[i] = _value[i].lerp(points[i], _alpha(cutoff, dt))
	return _value.duplicate()


static func _alpha(cutoff: float, dt: float) -> float:
	var tau := 1.0 / (TAU * cutoff)
	return 1.0 / (1.0 + tau / dt)
