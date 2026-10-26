class_name MotionGame
extends Node
## Base class for a game on the avatar stage (main.gd). A game is a script in
## tv/games/<name>/ that extends this class and is listed in main.gd's GAMES.
##
## The stage owns tracking, the avatar and the frame guide. A game listens to the stage's
## signals and draws its own UI on `ui`. Override the _game_* methods; all are optional.

## Shown in the game list on the TV.
var title := "Spel"
## Which body movements the game uses (and show_framing_hints). null keeps the stage's
## default settings.
var motion: BodyMotionSettings
## Off hides the fps and packet stats in the corner.
var show_debug_hud := true

## The stage (main.gd). Set before the game enters the tree.
var stage
## Full-screen layer above the stage for the game's own UI.
var ui: Control


func _ready() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 2
	add_child(layer)
	ui = Control.new()
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(ui)
	stage.pose_updated.connect(_game_pose)
	stage.jumped.connect(_game_jump)
	_game_start()


## Called once the UI exists.
func _game_start() -> void:
	pass


## Called for each new pose. Points are in avatar space as shown on the TV: x towards the
## right of the screen, y up, +z towards the viewer, after the stage's mirror setting.
func _game_pose(_points: PackedVector3Array, _visibility: PackedFloat32Array) -> void:
	pass


func _game_jump() -> void:
	pass


## The OK button on the remote. Restarts by default.
func _game_restart() -> void:
	for child in ui.get_children():
		child.queue_free()
	_game_start()


## False while the stage asks the player to move into view; pause timers on it. True while
## the demo recording plays.
func player_in_view() -> bool:
	return stage.player_in_view()
