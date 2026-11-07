extends CanvasLayer
## Dev loop: in APKs built by tools/dev_build.sh --apk (feature "dev"), files in user://dev.pck replace the ones in the APK
## before the main scene loads. Pushed by tools/dev.sh; remove the file to go back.
## New class_name scripts need a full APK install, since the class list is read at startup.

const PACK_PATH := "user://dev.pck"
const STAMP_PATH := "res://dev_build.txt"


func _init() -> void:
	if not OS.has_feature("dev") or not FileAccess.file_exists(PACK_PATH):
		return
	if not ProjectSettings.load_resource_pack(PACK_PATH, true):
		push_error("dev pack failed to load")
		return
	var stamp := "dev"
	if FileAccess.file_exists(STAMP_PATH):
		stamp = FileAccess.get_file_as_string(STAMP_PATH).strip_edges()
	print("dev pack loaded: ", stamp)
	layer = 100
	var label := Label.new()
	label.text = "DEV " + stamp
	label.modulate = Color(1, 1, 1, 0.6)
	label.add_theme_font_size_override("font_size", 20)
	label.position = Vector2(16, 8)
	add_child(label)
