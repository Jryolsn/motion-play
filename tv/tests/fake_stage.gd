extends Node3D
## Stands in for main.gd so games can run headless without an avatar or phone.

signal jumped
signal pose_updated(points: PackedVector3Array, visibility: PackedFloat32Array)

var settings := BodyMotionSettings.new()
var body_offset := Vector3.ZERO
var player_offset := Vector3.ZERO
var in_view := true
var image_landmarks := PackedVector2Array()
var image_aspect := 0.0
var live := false
var world := WorldEnvironment.new()


func _init() -> void:
	add_child(world)


func is_live() -> bool:
	return live
var hands := PackedVector2Array([Vector2(0.4, 0.4), Vector2(0.6, 0.4)])


func player_in_view() -> bool:
	return in_view


func hand_screen_positions() -> PackedVector2Array:
	return hands
