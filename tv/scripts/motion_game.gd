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

## Whether a person (not the recording) played the current round, see begin_round().
var _round_live := false
var _was_live := false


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


## Bump to clear saved records once, after a fix that made old ones meaningless.
const RECORDS_VERSION := 1


## Before version 1 the demo and the recording saved records too (T-040), so old
## records are cleared once.
static func clear_old_records(path := PREFS_PATH) -> void:
	var prefs := ConfigFile.new()
	prefs.load(path)
	if prefs.get_value("game", "records_version", 0) >= RECORDS_VERSION:
		return
	for section in ["best", "top"]:
		if prefs.has_section(section):
			prefs.erase_section(section)
	prefs.set_value("game", "records_version", RECORDS_VERSION)
	prefs.save(path)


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


## True when a person plays (phone live), false while the recording or a demo plays.
func player_is_live() -> bool:
	return stage.has_method("is_live") and stage.is_live()


## Call when a round starts: remembers whether a person plays it.
func begin_round() -> void:
	_round_live = player_is_live()
	_was_live = _round_live


## Pause timers on this: the player is out of view, or the phone went silent mid-round.
func waiting_for_player() -> bool:
	return not player_in_view() or (_round_live and not player_is_live())


## Call every frame. When the phone connects during a recording round, starts a fresh
## round so the recording's points are not inherited. Returns true if it restarted.
func restart_if_player_arrived() -> bool:
	var live := player_is_live()
	var arrived := live and not _was_live
	_was_live = live
	if arrived and not _round_live:
		_game_restart()
		return true
	return false


## Saves the score as a record only if a person played the whole round. Returns true on a
## new record.
func save_round_best(score: int) -> bool:
	return _round_live and player_is_live() and save_best(score)
