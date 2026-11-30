class_name YokePad
extends Control
## Virtual yoke / side-stick. Drag inside the pad; releases spring back to neutral.
## value.x = roll (-1 left .. +1 right), value.y = pitch (+1 = pull back / nose up).

var value := Vector2.ZERO
var invert_pitch := false
var sensitivity := 1.0
var _touch := -1
var _origin := Vector2.ZERO
var _knob := Vector2.ZERO


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP


func _radius() -> float:
	return minf(size.x, size.y) * 0.5 - 10.0


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and _touch == -1:
			_touch = event.index
			_set_from(event.position)
		elif not event.pressed and event.index == _touch:
			_touch = -1
			_knob = Vector2.ZERO
			value = Vector2.ZERO
			queue_redraw()
		accept_event()
	elif event is InputEventScreenDrag and event.index == _touch:
		_set_from(event.position)
		accept_event()
	elif event is InputEventMouseButton:
		accept_event()


func _set_from(p: Vector2) -> void:
	var c := size / 2.0
	var d := (p - c) / _radius()
	if d.length() > 1.0:
		d = d.normalized()
	_knob = d
	# Small dead zone and a softer response near the centre for fine control.
	var shaped := Vector2(_shape(d.x), _shape(d.y)) * sensitivity
	value.x = clampf(shaped.x, -1, 1)
	value.y = clampf(shaped.y if not invert_pitch else -shaped.y, -1, 1)
	queue_redraw()


static func _shape(v: float) -> float:
	var a := absf(v)
	if a < 0.04:
		return 0.0
	a = (a - 0.04) / 0.96
	return signf(v) * (0.45 * a + 0.55 * a * a)


func _draw() -> void:
	var c := size / 2.0
	var r := _radius()
	draw_circle(c, r + 8.0, Color(0.08, 0.09, 0.1, 0.85))
	draw_arc(c, r, 0, TAU, 64, Color(0.5, 0.52, 0.55), 2.0)
	draw_line(c - Vector2(r, 0), c + Vector2(r, 0), Color(0.3, 0.32, 0.35), 1.0)
	draw_line(c - Vector2(0, r), c + Vector2(0, r), Color(0.3, 0.32, 0.35), 1.0)
	var font := ThemeDB.fallback_font
	var top := "PUSH" if not invert_pitch else "PULL"
	var bot := "PULL" if not invert_pitch else "PUSH"
	draw_string(font, c + Vector2(-40, -r + 24), top, HORIZONTAL_ALIGNMENT_CENTER, 80, 18, Color(0.6, 0.6, 0.6))
	draw_string(font, c + Vector2(-40, r - 10), bot, HORIZONTAL_ALIGNMENT_CENTER, 80, 18, Color(0.6, 0.6, 0.6))
	# Yoke-shaped knob.
	var k := c + _knob * r
	var col := Color(0.85, 0.85, 0.88) if _touch >= 0 else Color(0.65, 0.66, 0.7)
	draw_rect(Rect2(k - Vector2(50, 10), Vector2(100, 20)), col)
	draw_rect(Rect2(k - Vector2(56, 10), Vector2(14, 44)), col)
	draw_rect(Rect2(k + Vector2(42, -10), Vector2(14, 44)), col)
	draw_circle(k, 12, Color(0.25, 0.25, 0.28))
