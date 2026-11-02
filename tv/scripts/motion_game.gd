class_name MotionGame
extends Node
## Base class for a game on the avatar stage (main.gd). A game is a script in
## tv/games/<name>/ that extends this class and is listed in main.gd's GAMES.
##
## The stage owns tracking, the avatar and the frame guide. A game listens to the stage's
## signals and draws its own UI on `ui`. Override the _game_* methods; all are optional.

## Shared with main.gd: the chosen game and best scores.
const PREFS_PATH := "user://prefs.cfg"

const INTRO_S := 4.0

## Shown in the game list on the TV.
var title := "Spel"
## Which body movements the game uses (and show_framing_hints). null keeps the stage's
## default settings.
var motion: BodyMotionSettings
## Off hides the fps and packet stats in the corner.
var show_debug_hud := true
## How to play, shown big when the game starts and faded out after INTRO_S.
var instructions := ""
## True hides the avatar and the stage's floor and camera, for games with their own world
## and camera (such as first-person games). The stage puts them back when the game ends.
var hide_stage := false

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
	if instructions != "":
		_show_intro()


func _show_intro() -> void:
	var label := Label.new()
	label.text = instructions
	label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	label.grow_vertical = Control.GROW_DIRECTION_BOTH
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 52)
	label.add_theme_constant_override("outline_size", 14)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	# Below the stage's game name banner, which also sits in the middle.
	label.offset_top += 180
	label.offset_bottom += 180
	ui.add_child(label)
	if not label.is_inside_tree():
		return
	var tween := label.create_tween()
	tween.tween_interval(INTRO_S)
	tween.tween_property(label, "modulate:a", 0.0, 0.5)
	tween.tween_callback(label.queue_free)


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


## The best score saved for this game, 0 if none.
func best_score() -> int:
	var prefs := ConfigFile.new()
	prefs.load(PREFS_PATH)
	return prefs.get_value("best", title, 0)


## Saves the score if it beats the best for this game. Returns true on a new record.
func save_best(score: int) -> bool:
	var prefs := ConfigFile.new()
	prefs.load(PREFS_PATH)
	if score <= prefs.get_value("best", title, 0):
		return false
	prefs.set_value("best", title, score)
	prefs.save(PREFS_PATH)
	return true


## False while the stage asks the player to move into view; pause timers on it. True while
## the demo recording plays.
func player_in_view() -> bool:
	return stage.player_in_view()
