class_name Lever
extends Control
## Cockpit lever: vertical (thrust, flaps, speedbrake) or horizontal spring-centred (rudder).
## value is 0..1 (top = 1 for vertical levers) or -1..1 for centred levers.

signal changed(value: float)

var title := ""
var detents: Array = []         # [{v: float, label: String}]
var snap_detents := false       # flaps: only stop at detents
var spring_center := false      # rudder: returns to 0 when released
var horizontal := false
var value := 0.0
var handle_color := Color(0.85, 0.85, 0.88)
var _touch := -1
var target := -INF              # green "go here" mark from the coach (-INF = none)
var _drawn_target := -INF


func _init(p_title := "") -> void:
	title = p_title
	mouse_filter = Control.MOUSE_FILTER_STOP


func set_value(v: float, emit := false) -> void:
	var nv := clampf(v, -1.0 if spring_center else 0.0, 1.0)
	if not is_equal_approx(nv, value):
		value = nv
		queue_redraw()
		if emit:
			changed.emit(value)


func _process(_dt: float) -> void:
	if target != -INF or _drawn_target != -INF:
		queue_redraw()


## Green band at the coach's target position; turns solid when the handle is on it.
func _draw_target(t: Rect2) -> void:
	_drawn_target = target
	if target == -INF:
		return
	var on := absf(value - target) < 0.04
	var pulse := 0.55 + 0.45 * sin(Time.get_ticks_msec() / 1000.0 * 6.0)
	var col := Color(0.3, 1.0, 0.45, 1.0 if on else pulse)
	var font := ThemeDB.fallback_font
	if horizontal:
		var x := t.position.x + (target + 1.0) * 0.5 * t.size.x
		draw_rect(Rect2(x - 24, t.position.y - 20, 48, 52), col, false, 5.0)
		draw_string(font, Vector2(x - 40, t.position.y - 26), "HERE", HORIZONTAL_ALIGNMENT_CENTER, 80, 16, col)
	else:
		var hw := minf(size.x * 0.4, 50.0)
		var y := t.end.y - target * t.size.y
		draw_rect(Rect2(t.get_center().x - hw / 2.0 - 6, y - 20, hw + 12, 40), col, false, 5.0)


func _track() -> Rect2:
	if horizontal:
		return Rect2(30, size.y * 0.66 - 6, size.x - 60, 12)
	return Rect2(size.x * 0.3 - 6, 40, 12, size.y - 70)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and _touch == -1:
			_touch = event.index
			_drag_to(event.position)
		elif not event.pressed and event.index == _touch:
			_touch = -1
			if spring_center:
				set_value(0.0, true)
			elif snap_detents:
				_snap()
		accept_event()
	elif event is InputEventScreenDrag and event.index == _touch:
		_drag_to(event.position)
		accept_event()
	elif event is InputEventMouseButton:
		accept_event()


func _drag_to(p: Vector2) -> void:
	var t := _track()
	var v: float
	if horizontal:
		v = (p.x - t.position.x) / t.size.x * 2.0 - 1.0
	else:
		v = 1.0 - (p.y - t.position.y) / t.size.y
	v = clampf(v, -1.0 if spring_center else 0.0, 1.0)
	if not snap_detents and not spring_center:
		# Detents "click": snap when close.
		for d in detents:
			if absf(v - float(d.v)) < 0.03:
				v = float(d.v)
	if snap_detents:
		var best := value
		var bd := 9.0
		for d in detents:
			if absf(v - float(d.v)) < bd:
				bd = absf(v - float(d.v))
				best = float(d.v)
		v = best
	set_value(v, true)


func _snap() -> void:
	queue_redraw()


func _draw() -> void:
	var font := ThemeDB.fallback_font
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.08, 0.09, 0.1, 0.85))
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.35, 0.37, 0.4), false, 1.5)
	draw_string(font, Vector2(0, 26), title, HORIZONTAL_ALIGNMENT_CENTER, size.x, 18, Color(0.75, 0.75, 0.75))
	var t := _track()
	draw_rect(t, Color(0.02, 0.02, 0.02))
	if horizontal:
		var x := t.position.x + (value + 1.0) * 0.5 * t.size.x
		draw_line(Vector2(t.get_center().x, t.position.y - 8), Vector2(t.get_center().x, t.end.y + 8), Color(0.5, 0.5, 0.5), 2)
		draw_rect(Rect2(x - 18, t.position.y - 14, 36, 40), handle_color)
		_draw_target(t)
		draw_string(font, Vector2(4, size.y - 8), "L", HORIZONTAL_ALIGNMENT_LEFT, 20, 18, Color(0.6, 0.6, 0.6))
		draw_string(font, Vector2(size.x - 20, size.y - 8), "R", HORIZONTAL_ALIGNMENT_LEFT, 20, 18, Color(0.6, 0.6, 0.6))
		return
	var hw := minf(size.x * 0.4, 50.0)
	var lx := t.get_center().x + hw / 2.0 + 4.0
	for d in detents:
		var y := t.end.y - float(d.v) * t.size.y
		draw_line(Vector2(t.position.x - 14, y), Vector2(lx - 2, y), Color(0.55, 0.55, 0.55), 2)
		var active: bool = absf(value - float(d.v)) < 0.02
		draw_string(font, Vector2(lx, y + 7), str(d.label), HORIZONTAL_ALIGNMENT_LEFT, size.x - lx - 2, 16, Color(0.3, 1, 0.5) if active else Color(0.75, 0.75, 0.75))
	var hy := t.end.y - value * t.size.y
	draw_rect(Rect2(t.get_center().x - hw / 2.0, hy - 14, hw, 28), handle_color)
	draw_rect(Rect2(t.get_center().x - hw / 2.0, hy - 14, hw, 28), Color(0.2, 0.2, 0.2), false, 2)
	_draw_target(t)
