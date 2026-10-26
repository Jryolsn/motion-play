class_name BodyMotionSettings
extends Resource
## Which body movements a game uses and how strongly. Save a copy as a .tres per game and
## turn off what the game should not allow, e.g. move_depth = false to lock forward/back.

@export_group("Pose")
## Move like a mirror image: raise your right hand and the avatar's hand on that side goes up.
@export var mirror := true
## Let the avatar turn with the player. Off keeps it facing the camera.
@export var allow_turning := true

@export_group("Sideways")
@export var move_sideways := true
## Avatar meters per player meter.
@export_range(0.0, 5.0, 0.1) var sideways_gain := 1.0
## Furthest the avatar goes from the center, in meters.
@export_range(0.0, 10.0, 0.1) var sideways_limit := 1.8

@export_group("Jump")
@export var move_vertical := true
@export_range(0.0, 5.0, 0.1) var vertical_gain := 1.0
## Lift off the floor ignored as noise, in meters.
@export_range(0.0, 0.3, 0.01) var vertical_deadzone := 0.03
## Lift that counts as a jump for the jumped signal, in meters. Works with move_vertical off.
@export_range(0.0, 1.0, 0.01) var jump_threshold := 0.08

@export_group("Forward and back")
@export var move_depth := true
@export_range(0.0, 5.0, 0.1) var depth_gain := 1.0
@export_range(0.0, 10.0, 0.1) var depth_limit := 1.2
## Phone camera field of view along the long side of the frame, in degrees.
@export_range(30.0, 120.0, 1.0) var camera_fov := 65.0

@export_group("Hands")
## Bend the avatar's fingers from the phone's hand tracking. The grip values and grip signal
## in main.gd work either way.
@export var track_fingers := true
## Grip (0 open, 1 fist) above which a hand counts as closed, and below which it opens again.
@export_range(0.0, 1.0, 0.05) var grip_closed := 0.6
@export_range(0.0, 1.0, 0.05) var grip_open := 0.35

@export_group("Framing")
## Tell the player to back up, come closer or step sideways when the phone cannot see the
## whole body. Games can read main.gd's framing_hint either way.
@export var show_framing_hints := true

@export_group("Smoothing")
## Lower is smoother when standing still but lags more.
@export_range(0.05, 10.0, 0.05) var smoothing_min_cutoff := 1.0
## Higher follows fast moves (jumps) with less lag.
@export_range(0.0, 10.0, 0.1) var smoothing_beta := 2.0


## The avatar's offset from the stage center for a raw BodyPlacement offset.
func stage_offset(raw: Vector3) -> Vector3:
	var out := Vector3.ZERO
	if move_sideways:
		out.x = clampf(raw.x * sideways_gain * (-1.0 if mirror else 1.0), -sideways_limit, sideways_limit)
	if move_vertical:
		out.y = maxf(raw.y - vertical_deadzone, 0.0) * vertical_gain
	if move_depth:
		out.z = clampf(raw.z * depth_gain, -depth_limit, depth_limit)
	return out
