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
var kind := "plain"             # thrust, flap, spdbrk: how the handle is drawn
var _touch := -1
var target := -INF              # green "go here" mark from the coach (-INF = none)
var _drawn_target := -INF
## Called with no arguments when the handle drops into a gate (the flight sets it to the
## detent "clunk" sound). Static so every lever shares it.
static var on_detent := Callable()


func _init(p_title := "") -> void:
	title = p_title
	mouse_filter = Control.MOUSE_FILTER_STOP


func set_value(v: float, emit := false) -> void:
	var nv := clampf(v, -1.0 if spring_center else 0.0, 1.0)
	if not is_equal_approx(nv, value):
		var was := value
		value = nv
		queue_redraw()
		if emit:
			if on_detent.is_valid() and not spring_center:
				for d in detents:
					if is_equal_approx(nv, float(d.v)) and not is_equal_approx(was, float(d.v)):
						on_detent.call()
						break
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
	var pulse := 0.55 + 0.45 * sin(Time.get_ticks_msec() / 1000.0 * 3.5)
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
	PanelSkin.draw_plate(self, Rect2(Vector2.ZERO, size), false)
	PanelSkin.engraved(self, Vector2(0, 24), title, size.x, 17)
	var t := _track()
	# The slot the lever runs in.
	draw_rect(t.grow(2), Color(0, 0, 0, 0.55))
	draw_rect(t, Color(0.015, 0.015, 0.018))
	if horizontal:
		var x := t.position.x + (value + 1.0) * 0.5 * t.size.x
		draw_line(Vector2(t.get_center().x, t.position.y - 8), Vector2(t.get_center().x, t.end.y + 8), PanelSkin.ink().darkened(0.3), 2)
		var kr := Rect2(x - 18, t.position.y - 14, 36, 40)
		draw_rect(kr, handle_color.darkened(0.15))
		draw_rect(Rect2(kr.position, Vector2(kr.size.x, 6)), handle_color.lightened(0.1))
		draw_rect(kr, Color(0, 0, 0, 0.6), false, 1.5)
		_draw_target(t)
		PanelSkin.engraved(self, Vector2(4, size.y - 8), "L", 20, 17, HORIZONTAL_ALIGNMENT_LEFT)
		PanelSkin.engraved(self, Vector2(size.x - 20, size.y - 8), "R", 20, 17, HORIZONTAL_ALIGNMENT_LEFT)
		return
	var hw := minf(size.x * 0.4, 50.0)
	var lx := t.get_center().x + hw / 2.0 + 4.0
	for d in detents:
		var y := t.end.y - float(d.v) * t.size.y
		# Gate notch beside the slot and the engraved detent name.
		draw_line(Vector2(t.position.x - 12, y), Vector2(t.position.x - 3, y), PanelSkin.ink().darkened(0.2), 2)
		draw_line(Vector2(t.end.x + 3, y), Vector2(lx - 2, y), PanelSkin.ink().darkened(0.45), 1)
		var active: bool = absf(value - float(d.v)) < 0.02
		PanelSkin.engraved(self, Vector2(lx, y + 6), str(d.label), size.x - lx - 2, 15, HORIZONTAL_ALIGNMENT_LEFT,
			Color(0.45, 1.0, 0.55) if active else Color(-1, 0, 0))
	var hy := t.end.y - value * t.size.y
	var cx := t.get_center().x
	match kind:
		"thrust":
			# Two thrust levers side by side, each a T-shaped grip on a stem.
			for side in [-1.0, 1.0]:
				var gx: float = cx + side * hw * 0.26
				var gw := hw * 0.46
				draw_rect(Rect2(gx - 3, hy, 6, t.end.y - hy + 4), Color(0.1, 0.1, 0.11))
				var g := Rect2(gx - gw / 2.0, hy - 13, gw, 26)
				draw_rect(g, Color(0.16, 0.16, 0.17))
				draw_rect(Rect2(g.position, Vector2(g.size.x, 5)), Color(0.32, 0.32, 0.34))
				for i in 3:
					draw_line(Vector2(g.position.x + 3, g.position.y + 10 + i * 5), Vector2(g.end.x - 3, g.position.y + 10 + i * 5), Color(0.05, 0.05, 0.05), 1)
				draw_rect(g, Color(0, 0, 0, 0.7), false, 1.5)
		"flap":
			# Flap lever knob shaped like a wing section.
			var pts := PackedVector2Array()
			for i in 13:
				var u := float(i) / 12.0
				pts.append(Vector2(cx - hw / 2.0 + u * hw, hy - 11.0 * sin(PI * pow(u, 0.6)) - 2.0))
			for i in 13:
				var u := 1.0 - float(i) / 12.0
				pts.append(Vector2(cx - hw / 2.0 + u * hw, hy + 9.0 * sin(PI * pow(u, 0.8)) * 0.6 + 2.0))
			draw_rect(Rect2(cx - 3, hy, 6, t.end.y - hy + 4), Color(0.1, 0.1, 0.11))
			draw_colored_polygon(pts, Color(0.8, 0.8, 0.82))
			draw_polyline(pts + PackedVector2Array([pts[0]]), Color(0.15, 0.15, 0.16), 1.5)
		"spdbrk":
			draw_rect(Rect2(cx - 3, hy, 6, t.end.y - hy + 4), Color(0.1, 0.1, 0.11))
			var pr := Rect2(cx - hw / 2.0, hy - 9, hw, 18)
			draw_rect(pr, Color(0.22, 0.22, 0.24))
			draw_rect(Rect2(pr.position + Vector2(0, 7), Vector2(pr.size.x, 4)), Color(0.9, 0.9, 0.9))
			draw_rect(pr, Color(0, 0, 0, 0.7), false, 1.5)
		_:
			draw_rect(Rect2(cx - hw / 2.0, hy - 14, hw, 28), handle_color)
			draw_rect(Rect2(cx - hw / 2.0, hy - 14, hw, 28), Color(0.2, 0.2, 0.2), false, 2)
	_draw_target(t)
