class_name RunnerControls
extends RefCounted
## What the player asks for this frame, from the body (RunnerGestures), the keyboard or the
## autopilot. The course (RunnerCourse) only reads this.

## How hard the player runs, 0 standing still to 1 sprinting.
var run := 0.0
## Wanted lane: -1 left, 0 middle, 1 right (as seen on the TV).
var lane := 0
## True while the player stands out at the frame edge, off the road on the grass (slower).
var grass := false
## True when the player has stopped running for a while (not while jumping or ducking):
## the course then slows to a stop.
var stopped := false
## True while the player is ducking.
var duck := false
## True for one frame when a jump starts.
var jump := false
## True for one frame when a punch is thrown, and with which hand: -1 left, 1 right (as on the TV).
var punch := false
var punch_side := 1
## True for one frame on each detected step (camera bob and footstep sound).
var step := false


## Clears the one-frame flags after the course has read them.
func consume() -> void:
	jump = false
	punch = false
	step = false
