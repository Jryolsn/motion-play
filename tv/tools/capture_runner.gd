extends SceneTree
## Saves screenshots of the runner demo (needs a display, e.g. xvfb-run):
## godot --path tv --rendering-driver opengl3 --resolution 1280x720 --fixed-fps 30 --script res://tools/capture_runner.gd
var game
var stage
var frames := 0
var shots := [60, 240, 420, 600]
func _initialize() -> void:
	_setup.call_deferred()
func _setup() -> void:
	stage = load("res://tests/fake_stage.gd").new()
	root.add_child(stage)
	game = load("res://games/runner/runner.gd").new()
	game.stage = stage
	stage.add_child(game)
func _process(_delta: float) -> bool:
	frames += 1
	if frames in shots:
		var img := root.get_texture().get_image()
		img.save_png("user://runner_%d.png" % frames)
	return frames > shots[-1]
