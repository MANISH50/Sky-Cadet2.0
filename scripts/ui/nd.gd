class_name ND
extends Control
## Navigation Display (heading-up arc/rose mode): compass, route, runways, taxi route,
## wind, ground speed and distance to the next waypoint. Tap to change range.

var w
var range_nm := 10.0
const RANGES := [2.0, 5.0, 10.0, 20.0, 40.0, 80.0]
const GREEN := Color(0.2, 1.0, 0.35)
const CYAN := Color(0.2, 0.9, 1.0)
const MAGENTA := Color(1.0, 0.3, 1.0)
const WHITE := Color(0.95, 0.95, 0.95)
const AMBER := Color(1.0, 0.65, 0.0)
var _touch := -1


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			var i := RANGES.find(range_nm)
			range_nm = RANGES[(i + 1) % RANGES.size()]
		accept_event()
	elif event is InputEventMouseButton:
		accept_event()


func _process(_dt: float) -> void:
	if is_visible_in_tree():
		queue_redraw()


func _txt(p: Vector2, s: String, col := WHITE, fs := 16, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	draw_string(ThemeDB.fallback_font, p, s, align, width, fs, col)


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	draw_rect(r, Color(0.02, 0.02, 0.03))
	draw_rect(r, Color(0.25, 0.25, 0.25), false, 2)
	if w == null or not w.sys.battery:
		return
	var fm: FlightModel = w.fm
	var s := minf(size.x, size.y) / 400.0
	var c := Vector2(size.x * 0.5, size.y * 0.78)
	var rad := size.y * 0.66
	var hdg := fm.heading_deg
	var m_per_px := range_nm * 1852.0 / rad
	# Compass arc.
	draw_arc(c, rad, deg_to_rad(-90 - 55), deg_to_rad(-90 + 55), 48, WHITE, 2)
	for d in range(0, 360, 5):
		var rel := wrapf(d - hdg, -180, 180)
		if absf(rel) > 55:
			continue
		var a := deg_to_rad(rel - 90.0)
		var dir := Vector2(cos(a), sin(a))
		var len := (12.0 if d % 10 == 0 else 6.0) * s
		draw_line(c + dir * rad, c + dir * (rad - len), WHITE, 1.5)
		if d % 30 == 0:
			_txt(c + dir * (rad + 14 * s) - Vector2(15 * s, -6 * s), str(d / 10), WHITE, int(16 * s), HORIZONTAL_ALIGNMENT_CENTER, 30 * s)
	draw_line(c + Vector2(0, -rad - 4 * s), c + Vector2(0, -rad + 16 * s), Color(1, 0.92, 0), 3)
	# Half-range ring.
	draw_arc(c, rad * 0.5, deg_to_rad(-90 - 55), deg_to_rad(-90 + 55), 32, Color(0.6, 0.6, 0.6), 1)
	_txt(c + Vector2(-rad * 0.5 * 0.6, -rad * 0.5 * 0.85), str(range_nm / 2.0).trim_suffix(".0"), CYAN, int(13 * s))
	# Helper: world point -> screen.
	var to_screen := func(p: Vector3) -> Vector2:
		var rel := p - fm.pos
		var h := deg_to_rad(hdg)
		var fwd := Vector2(sin(h), -cos(h))   # world xz of heading
		var right := Vector2(cos(h), sin(h))
		var v := Vector2(rel.x, rel.z)
		return c + Vector2(v.dot(right), -v.dot(fwd)) / m_per_px
	# Runways.
	for rw in w.runways():
		var a: Vector2 = to_screen.call(rw[0])
		var b: Vector2 = to_screen.call(rw[1])
		if r.has_point(a) or r.has_point(b):
			var n := (b - a).normalized().orthogonal() * maxf(2.0, 45.0 / m_per_px)
			draw_colored_polygon(PackedVector2Array([a + n, b + n, b - n, a - n]), WHITE)
			# Extended centreline (dashed) for runway 09 approach.
			var ext: Vector2 = to_screen.call(rw[0] - FlightModel.heading_vector(deg_to_rad(90)) * 18000.0)
			_dashed(a, ext, Color(0.7, 0.7, 0.7), s)
			_txt(a + Vector2(6, 0), rw[2], WHITE, int(13 * s))
	# Taxi route on the ground, flight route in the air.
	var pts: Array = w.guidance_points()
	if pts.size() >= 1:
		var prev: Vector2 = to_screen.call(fm.pos)
		var col := MAGENTA if not fm.on_ground else GREEN
		for i in pts.size():
			var p: Vector2 = to_screen.call(pts[i])
			var seg := _clip_segment(prev, p, r.grow(-2))
			if not seg.is_empty():
				draw_line(seg[0], seg[1], col, 2.5)
			if not fm.on_ground and r.has_point(p):
				draw_colored_polygon(PackedVector2Array([p + Vector2(0, -6 * s), p + Vector2(6 * s, 0), p + Vector2(0, 6 * s), p + Vector2(-6 * s, 0)]), WHITE if i == 0 else col)
			prev = p
	# Destination: "LAND HERE" on the runway, or an arrow at the edge pointing to it.
	if not fm.on_ground and not w.dest.is_empty():
		var dp: Vector2 = to_screen.call(w.dest.threshold)
		var inner := r.grow(-26 * s)
		var label := "%s  %.0f km" % [w.dest.code, w.dist_to_dest_m / 1000.0]
		if inner.has_point(dp):
			draw_circle(dp, 7 * s, Color(0.3, 1.0, 0.45))
			_txt(dp + Vector2(-80 * s, -14 * s), "LAND HERE", Color(0.3, 1.0, 0.45), int(14 * s), HORIZONTAL_ALIGNMENT_CENTER, 160 * s)
		else:
			var dvec := (dp - c).normalized()
			# Point on the inner rectangle edge along the direction to the destination.
			var tt := 1e9
			if absf(dvec.x) > 0.001:
				tt = minf(tt, ((inner.end.x if dvec.x > 0 else inner.position.x) - c.x) / dvec.x)
			if absf(dvec.y) > 0.001:
				tt = minf(tt, ((inner.end.y if dvec.y > 0 else inner.position.y) - c.y) / dvec.y)
			var ep := c + dvec * tt
			var nn := dvec.orthogonal()
			draw_colored_polygon(PackedVector2Array([ep + dvec * 14 * s, ep - dvec * 8 * s + nn * 10 * s, ep - dvec * 8 * s - nn * 10 * s]), Color(0.3, 1.0, 0.45))
		_txt(Vector2(size.x - 160 * s, 60 * s), label, Color(0.3, 1.0, 0.45), int(15 * s), HORIZONTAL_ALIGNMENT_RIGHT, 150 * s)
	# Traffic (TCAS style): white diamond = other aircraft, amber = close; +/- hundreds of feet.
	if w.traffic:
		for tp in w.traffic.planes:
			var sp: Vector2 = to_screen.call(tp.fm.pos)
			if not r.grow(-6).has_point(sp):
				continue
			var d: float = tp.fm.pos.distance_to(fm.pos)
			var dh: float = (tp.fm.pos.y - fm.pos.y) * FlightModel.M_TO_FT
			var close := d < 5556.0 and absf(dh) < 1200.0
			var tc := AMBER if close else WHITE
			var q := 7.0 * s
			var poly := PackedVector2Array([sp + Vector2(0, -q), sp + Vector2(q, 0), sp + Vector2(0, q), sp + Vector2(-q, 0)])
			if close:
				draw_colored_polygon(poly, tc)
			else:
				draw_polyline(poly + PackedVector2Array([poly[0]]), tc, 2.0)
			var tag := ("%+03d" % int(roundf(dh / 100.0)))
			_txt(sp + Vector2(-16 * s, -10 * s), tag, tc, int(12 * s))
	# Selected heading bug.
	if w.ap.ap_on:
		var rel := wrapf(w.ap.hdg_sel - hdg, -180, 180)
		if absf(rel) < 55:
			var a := deg_to_rad(rel - 90.0)
			var d := Vector2(cos(a), sin(a))
			draw_colored_polygon(PackedVector2Array([c + d * rad, c + d * (rad + 12 * s) + d.orthogonal() * 7 * s, c + d * (rad + 12 * s) - d.orthogonal() * 7 * s]), CYAN)
	# Track line.
	if fm.gs_kt > 30:
		var ta := deg_to_rad(wrapf(fm.track_deg - hdg, -180, 180) - 90.0)
		_dashed(c, c + Vector2(cos(ta), sin(ta)) * rad, GREEN, s)
	# Own aircraft symbol.
	draw_line(c + Vector2(0, -16 * s), c + Vector2(0, 18 * s), Color(1, 0.92, 0), 3)
	draw_line(c + Vector2(-16 * s, 0), c + Vector2(16 * s, 0), Color(1, 0.92, 0), 3)
	draw_line(c + Vector2(-7 * s, 14 * s), c + Vector2(7 * s, 14 * s), Color(1, 0.92, 0), 3)
	# Data block.
	var fs := int(15 * s)
	_txt(Vector2(8 * s, 20 * s), "GS %d  TAS %d" % [int(fm.gs_kt), int(fm.tas * FlightModel.MS_TO_KT)], WHITE, fs)
	var wv: Vector3 = fm.wind_vector()
	var wk := Vector2(wv.x, wv.z).length() * FlightModel.MS_TO_KT
	if wk > 1.0:
		var wfrom := fposmod(rad_to_deg(atan2(-wv.x, wv.z)), 360.0)
		_txt(Vector2(8 * s, 40 * s), "%03d/%d" % [int(wfrom), int(wk)], WHITE, fs)
		var wa := deg_to_rad(wfrom - hdg + 90.0)
		var wc := Vector2(26 * s, 66 * s)
		var wd := Vector2(cos(wa), sin(wa))
		draw_line(wc - wd * 14 * s, wc + wd * 14 * s, GREEN, 2)
		draw_line(wc + wd * 14 * s, wc + wd * 6 * s + wd.orthogonal() * 6 * s, GREEN, 2)
	var wp: Dictionary = w.next_waypoint_info()
	if not wp.is_empty():
		_txt(Vector2(size.x - 160 * s, 20 * s), wp.name, MAGENTA, fs, HORIZONTAL_ALIGNMENT_RIGHT, 150 * s)
		_txt(Vector2(size.x - 160 * s, 40 * s), "%.1f NM" % wp.dist_nm, WHITE, fs, HORIZONTAL_ALIGNMENT_RIGHT, 150 * s)
	if not wp.is_empty() and not fm.on_ground and not w.landing_phase:
		var xk: float = absf(w.xtk_m) / 1000.0
		var on_line: bool = xk < 0.5
		var lane := "ON THE LINE" if on_line else "%.1f km %s of line" % [xk, "RIGHT" if w.xtk_m > 0.0 else "LEFT"]
		_txt(Vector2(size.x - 230 * s, size.y - 30 * s), lane, GREEN if on_line else AMBER, fs, HORIZONTAL_ALIGNMENT_RIGHT, 220 * s)
	if w.landing_phase and not fm.on_ground:
		var xw: Dictionary = w.crosswind()
		if absf(xw.cross_kt) >= 3.0:
			_txt(Vector2(size.x - 260 * s, size.y - 30 * s), "Crosswind %d kt from the %s" % [int(round(absf(xw.cross_kt))), xw.side], AMBER if absf(xw.cross_kt) >= 12.0 else WHITE, fs, HORIZONTAL_ALIGNMENT_RIGHT, 250 * s)
	_txt(Vector2(8 * s, size.y - 10 * s), "RNG %s" % str(range_nm).trim_suffix(".0"), CYAN, int(13 * s))
	if w.ap.appr_armed or not w.ils.is_empty() and w.ils.ahead and w.ils.dist_m < 30000.0:
		_txt(Vector2(size.x - 150 * s, size.y - 10 * s), "ILS %s 109.9" % w.ils_name, MAGENTA, int(13 * s), HORIZONTAL_ALIGNMENT_RIGHT, 140 * s)


## Liang-Barsky clip of segment a-b to a rectangle. Returns [] when fully outside.
static func _clip_segment(a: Vector2, b: Vector2, rect: Rect2) -> Array:
	var t0 := 0.0
	var t1 := 1.0
	var d := b - a
	var checks := [[-d.x, a.x - rect.position.x], [d.x, rect.end.x - a.x], [-d.y, a.y - rect.position.y], [d.y, rect.end.y - a.y]]
	for c in checks:
		var p: float = c[0]
		var q: float = c[1]
		if absf(p) < 0.000001:
			if q < 0.0:
				return []
		else:
			var t := q / p
			if p < 0.0:
				t0 = maxf(t0, t)
			else:
				t1 = minf(t1, t)
	if t0 > t1:
		return []
	return [a + d * t0, a + d * t1]


func _dashed(a0: Vector2, b0: Vector2, col: Color, s: float) -> void:
	var seg := _clip_segment(a0, b0, Rect2(Vector2.ZERO, size).grow(-2))
	if seg.is_empty():
		return
	var a: Vector2 = seg[0]
	var b: Vector2 = seg[1]
	var len := a.distance_to(b)
	if len < 1.0:
		return
	var d := (b - a) / len
	var t := 0.0
	while t < len:
		draw_line(a + d * t, a + d * minf(t + 8 * s, len), col, 1.5)
		t += 14 * s
