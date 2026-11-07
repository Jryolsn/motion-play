extends Control
## Small live stick figure of the player, so they can see that the phone tracks them while
## the view is first person. With the camera frame it is drawn where the phone sees the player,
## over the lane zones (grass at the edges), mirrored like the TV.

const BONES := [[11, 12], [11, 23], [12, 24], [23, 24], [11, 13], [13, 15], [12, 14], [14, 16],
	[23, 25], [25, 27], [24, 26], [26, 28]]
const LANE_COLOR := Color(1, 1, 1, 0.08)
const GRASS_COLOR := Color(0.3, 0.8, 0.3, 0.25)

var points := PackedVector3Array()
## Image landmarks (x in frame heights, not mirrored) and the frame's aspect, or empty.
var image := PackedVector2Array()
var aspect := 0.0
var color := Color(0.5, 1.0, 0.6)


func set_pose(new_points: PackedVector3Array, new_image := PackedVector2Array(), new_aspect := 0.0) -> void:
	points = new_points
	image = new_image
	aspect = new_aspect
	queue_redraw()


func _draw() -> void:
	if image.size() >= 33 and aspect > 0.0:
		_draw_framed()
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.35))
	if points.size() < 33:
		return
	var unit := size.y / 2.0
	var origin := Vector2(size.x * 0.5, size.y * 0.47)
	var width := maxf(unit * 0.05, 3.0)
	for bone in BONES:
		var a := origin + Vector2(points[bone[0]].x, -points[bone[0]].y) * unit
		var b := origin + Vector2(points[bone[1]].x, -points[bone[1]].y) * unit
		draw_line(a, b, color, width, true)
	var head := origin + Vector2(points[0].x, -points[0].y) * unit
	draw_circle(head, unit * 0.09, color)


func _draw_framed() -> void:
	# The camera frame, fitted into this control.
	var h := minf(size.y, size.x / aspect)
	var w := h * aspect
	var frame := Rect2(Vector2((size.x - w) * 0.5, size.y - h), Vector2(w, h))
	draw_rect(frame, Color(0, 0, 0, 0.35))
	var lane := RunnerGestures.LANE_ZONE * 0.5 * w
	var grass := RunnerGestures.GRASS_ZONE * 0.5 * w
	var mid := frame.position.x + w * 0.5
	draw_rect(Rect2(frame.position, Vector2(w * 0.5 - grass, h)), GRASS_COLOR)
	draw_rect(Rect2(Vector2(mid + grass, frame.position.y), Vector2(w * 0.5 - grass, h)), GRASS_COLOR)
	for x in [mid - lane, mid + lane]:
		draw_line(Vector2(x, frame.position.y), Vector2(x, frame.end.y), Color(1, 1, 1, 0.3), 2.0)
	var width := maxf(h * 0.02, 3.0)
	for bone in BONES:
		draw_line(_to_frame(image[bone[0]], frame), _to_frame(image[bone[1]], frame), color, width, true)
	draw_circle(_to_frame(image[0], frame), h * 0.04, color)


## Mirrored, so the player's left is on the left like on the TV.
func _to_frame(p: Vector2, frame: Rect2) -> Vector2:
	return frame.position + Vector2((1.0 - p.x / aspect) * frame.size.x, p.y * frame.size.y)
