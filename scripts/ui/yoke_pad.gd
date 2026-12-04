class_name YokePad
extends Control
## Virtual yoke / side-stick. Drag inside the pad; releases spring back to neutral.
## value.x = roll (-1 left .. +1 right), value.y = pitch (+1 = pull back / nose up).

var value := Vector2.ZERO
var invert_pitch := false
var alarm := false          # set by the flight scene when the aircraft is out of control
var ghost := Vector2.INF    # where to hold the stick to recover (-1..1), INF = none
var sensitivity := 1.0
var live := false           # ghost follows the green path: keep the handle in the ring
var _ghost_drawn := Vector2.INF
var steady := false         # steady stick active: letting go keeps the plane flying straight
var easy := false           # Easy stick: the handle position sets the climb rate and bank
var easy_vs := 0.0          # commanded climb (fpm), for the caption
var easy_bank := 0.0
var _drawn_easy := false
var _touch := -1
var _drawn_steady := false
var _origin := Vector2.ZERO
var _knob := Vector2.ZERO


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP


func _process(dt: float) -> void:
	# The ring glides steadily to a new place (never a frame-rate dependent chase).
	if ghost == Vector2.INF:
		_ghost_drawn = Vector2.INF
	elif _ghost_drawn == Vector2.INF or _ghost_drawn.distance_to(ghost) > 0.6:
		_ghost_drawn = ghost
	else:
		_ghost_drawn = _ghost_drawn.move_toward(ghost, dt * 0.8)
	if alarm or ghost != Vector2.INF or steady != _drawn_steady or easy != _drawn_easy or (easy and _touch >= 0):
		queue_redraw()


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


## Handle position (0..1) that gives a shaped output f (inverse of _shape, no sensitivity).
static func _unshape_pos(f: float) -> float:
	var a := (-0.45 + sqrt(0.2025 + 2.2 * clampf(f, 0.0, 1.0))) / 1.1
	return 0.04 + 0.96 * a


static func _shape(v: float) -> float:
	var a := absf(v)
	if a < 0.04:
		return 0.0
	a = (a - 0.04) / 0.96
	return signf(v) * (0.45 * a + 0.55 * a * a)


func _draw() -> void:
	var c := size / 2.0
	var r := _radius()
	var t := Time.get_ticks_msec() / 1000.0
	_drawn_steady = steady
	_drawn_easy = easy
	draw_circle(c, r + 8.0, Color(0.08, 0.09, 0.1, 0.85))
	if alarm:
		# Out of control: the stick pad glows red so the eye goes straight to it.
		draw_arc(c, r + 6.0, 0, TAU, 64, Color(1.0, 0.25, 0.2, 0.55 + 0.45 * sin(t * 8.0)), 8.0)
	draw_arc(c, r, 0, TAU, 64, Color(0.5, 0.52, 0.55), 2.0)
	draw_line(c - Vector2(r, 0), c + Vector2(r, 0), Color(0.3, 0.32, 0.35), 1.0)
	draw_line(c - Vector2(0, r), c + Vector2(0, r), Color(0.3, 0.32, 0.35), 1.0)
	var font := ThemeDB.fallback_font
	var top := "NOSE DOWN" if not invert_pitch else "NOSE UP"
	var bot := "NOSE UP" if not invert_pitch else "NOSE DOWN"
	if easy:
		top = "GO DOWN" if not invert_pitch else "CLIMB"
		bot = "CLIMB" if not invert_pitch else "GO DOWN"
		# Tick marks: 1000 and 2000 ft/min each way.
		for f in [0.5, 1.0]:
			for sgn in [-1.0, 1.0]:
				var yy: float = c.y + sgn * r * _unshape_pos(f)
				draw_line(Vector2(c.x - 10, yy), Vector2(c.x + 10, yy), Color(0.45, 0.47, 0.5), 2.0)
	var lc := Color(0.78, 0.8, 0.84)
	draw_string(font, c + Vector2(-70, -r + 26), top, HORIZONTAL_ALIGNMENT_CENTER, 140, 19, lc)
	draw_string(font, c + Vector2(-70, r - 30), bot, HORIZONTAL_ALIGNMENT_CENTER, 140, 19, lc)
	draw_string(font, c + Vector2(-r + 4, 6), "TURN", HORIZONTAL_ALIGNMENT_LEFT, 60, 16, lc)
	draw_string(font, c + Vector2(-r + 4, 24), "LEFT", HORIZONTAL_ALIGNMENT_LEFT, 60, 16, lc)
	draw_string(font, c + Vector2(r - 60, 6), "TURN", HORIZONTAL_ALIGNMENT_RIGHT, 56, 16, lc)
	draw_string(font, c + Vector2(r - 60, 24), "RIGHT", HORIZONTAL_ALIGNMENT_RIGHT, 56, 16, lc)
	# Recovery target: "hold the stick here".
	if ghost != Vector2.INF and _ghost_drawn != Vector2.INF:
		var gp := c + _ghost_drawn * r
		var on := _knob.distance_to(_ghost_drawn) < 26.0 / r
		var pulse := 0.5 + 0.5 * sin(t * 6.0)
		var gc := Color(0.3, 1.0, 0.45, 1.0 if on else 0.5 + 0.5 * pulse)
		draw_arc(gp, 26.0, 0, TAU, 32, gc, 7.0 if on else 5.0)
		if _ghost_drawn.length() > 0.05:
			draw_line(c, gp, Color(0.3, 1.0, 0.45, 0.45), 4.0)
		var tag := "HOLD HERE"
		if live:
			tag = "LET GO" if _ghost_drawn.length() < 0.06 else ("GOOD!" if on and _touch >= 0 else "FOLLOW")
		draw_string(font, gp + Vector2(-50, -32), tag, HORIZONTAL_ALIGNMENT_CENTER, 100, 16, Color(0.4, 1.0, 0.5))
	# Yoke-shaped knob.
	var k := c + _knob * r
	var col := Color(0.85, 0.85, 0.88) if _touch >= 0 else Color(0.65, 0.66, 0.7)
	draw_rect(Rect2(k - Vector2(50, 10), Vector2(100, 20)), col)
	draw_rect(Rect2(k - Vector2(56, 10), Vector2(14, 44)), col)
	draw_rect(Rect2(k + Vector2(42, -10), Vector2(14, 44)), col)
	draw_circle(k, 12, Color(0.25, 0.25, 0.28))
	# Live caption: what this stick position does.
	var parts := []
	if easy:
		if absf(easy_vs) >= 100.0 and _touch >= 0:
			parts.append(("climb %d ft/min" if easy_vs > 0 else "go down %d ft/min") % int(roundf(absf(easy_vs) / 100.0) * 100.0))
		if absf(easy_bank) >= 2.0:
			parts.append("turn %s %d°" % ["right" if easy_bank > 0 else "left", int(absf(easy_bank))])
	elif value.y > 0.08:
		parts.append("nose up")
	elif value.y < -0.08:
		parts.append("nose down")
	if value.x > 0.08 and not easy:
		parts.append("turning right")
	elif value.x < -0.08 and not easy:
		parts.append("turning left")
	var joined := " + ".join(parts)
	if joined != "":
		joined = joined.substr(0, 1).to_upper() + joined.substr(1)
	var cap := "Let go = stick goes back to the middle" if parts.is_empty() and _touch >= 0 else joined
	if easy:
		if _touch < 0 and parts.is_empty():
			cap = "Let go = hold height, wings level"
		elif _touch >= 0 and parts.is_empty():
			cap = "Middle = hold height"
		elif live and ghost != Vector2.INF and _touch < 0:
			cap = "Keep the handle in the green ring"
	elif live and ghost != Vector2.INF:
		cap = "Keep the handle in the green ring"
	elif _touch < 0 and parts.is_empty():
		cap = "Let go = plane flies straight" if steady else "Drag the handle to fly"
	draw_string(font, Vector2(0, size.y - 2), cap, HORIZONTAL_ALIGNMENT_CENTER, size.x, 17, Color(1.0, 0.85, 0.35))
