extends Control
## Stick figure of a target pose, drawn in the angles PoseMatcher uses.

const WRONG_COLOR := Color(1.0, 0.45, 0.35)

var target: Array = [-90, -90, -90, -90]:
	set(value):
		target = value
		queue_redraw()
var color := Color.WHITE:
	set(value):
		color = value
		queue_redraw()
## Per arm segment (PoseMatcher.SEGMENTS order): true draws it red as "not there yet".
var wrong: Array[bool] = [false, false, false, false]:
	set(value):
		if value != wrong:
			wrong = value
			queue_redraw()


func _draw() -> void:
	var points := PoseMatcher.points_for(target)
	var unit := size.y / 1.9
	var origin := Vector2(size.x * 0.5, size.y * 0.97)
	var to_screen := func(p: Vector3) -> Vector2: return origin + Vector2(p.x, -p.y) * unit
	var width := maxf(unit * 0.06, 4.0)
	var hips: Vector2 = (to_screen.call(points[23]) + to_screen.call(points[24])) * 0.5
	var neck: Vector2 = (to_screen.call(points[11]) + to_screen.call(points[12])) * 0.5
	draw_line(hips, neck, color, width, true)
	draw_line(to_screen.call(points[11]), to_screen.call(points[12]), color, width, true)
	draw_circle(neck + Vector2(0, -unit * 0.17), unit * 0.11, color)
	for i in PoseMatcher.SEGMENTS.size():
		var seg: Array = PoseMatcher.SEGMENTS[i]
		var seg_color := WRONG_COLOR if wrong[i] else color
		draw_line(to_screen.call(points[seg[0]]), to_screen.call(points[seg[1]]), seg_color, width, true)
	for foot in [Vector2(-0.12, 0.0), Vector2(0.12, 0.0)]:
		draw_line(hips, origin + foot * unit, color, width, true)
