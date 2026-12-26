extends Node3D
## Stands in for main.gd so games can run headless without an avatar or phone. Every signal
## and public property here must also exist on main.gd (checked in stage_tests.gd).

signal jumped
signal pose_updated(points: PackedVector3Array, visibility: PackedFloat32Array)
signal grip_changed(side: String, closed: bool)

var settings := BodyMotionSettings.new()
var body_offset := Vector3.ZERO
var player_offset := Vector3.ZERO
var image_landmarks := PackedVector2Array()
var image_aspect := 0.0
var left_grip := 0.0
var right_grip := 0.0
var hand_closed := [false, false]
var framing_hint := FramingGuide.Hint.NONE
var camera := Camera3D.new()
var world := WorldEnvironment.new()

## Test controls, not on main.gd.
var in_view := true
var live := false
var hands := PackedVector2Array([Vector2(0.4, 0.4), Vector2(0.6, 0.4)])
var recenter_count := 0


func _init() -> void:
	add_child(world)
	add_child(camera)


func is_live() -> bool:
	return live


func player_in_view() -> bool:
	return in_view


func hand_screen_positions() -> PackedVector2Array:
	return hands


func recenter() -> void:
	recenter_count += 1
