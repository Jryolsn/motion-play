extends Control
## Small live stick figure of the player, so they can see that the phone tracks them while
## the view is first person.

const BONES := [[11, 12], [11, 23], [12, 24], [23, 24], [11, 13], [13, 15], [12, 14], [14, 16],
	[23, 25], [25, 27], [24, 26], [26, 28]]

var points := PackedVector3Array():
	set(value):
		points = value
		queue_redraw()
var color := Color(0.5, 1.0, 0.6)


func _draw() -> void:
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
