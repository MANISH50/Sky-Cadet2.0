class_name FlightReview
extends Control
## "See my flight": after-flight review drawn from the FlightLog - the map track coloured by
## phase with event markers, a height chart against the ideal profile (speed as a second line),
## per-phase scores and one tip for the weakest phase.

const PHASE_COLORS := [Color(1.0, 0.85, 0.3), Color(0.4, 0.9, 1.0), Color(0.9, 0.5, 1.0), Color(0.45, 1.0, 0.55),
	Color(1.0, 0.6, 0.3), Color(1.0, 0.45, 0.75), Color(0.3, 1.0, 0.85), Color(1.0, 1.0, 1.0), Color(0.7, 0.75, 0.85)]
const EVENT_COLORS := {"note": Color(1.0, 0.55, 0.2), "touchdown": Color(0.4, 1.0, 0.5), "goaround": Color(1.0, 0.3, 0.3), "liftoff": Color(0.5, 0.85, 1.0)}

var w
var data := {}       # {scores, overall, tip}
var _close: Button


func open(flight) -> void:
	w = flight
	data = w.review()
	visible = true
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	position = Vector2.ZERO
	size = get_viewport_rect().size
	if _close == null:
		_close = Button.new()
		_close.text = "Close"
		_close.custom_minimum_size = Vector2(200, 66)
		_close.pressed.connect(close)
		add_child(_close)
	_close.position = Vector2(size.x - 224, size.y - 86)
	if w.ui.debrief:
		w.ui.debrief.visible = false
	move_to_front()
	queue_redraw()


func close() -> void:
	visible = false
	if w and w.finished and w.ui.debrief:
		w.ui.debrief.visible = true


func _process(_dt: float) -> void:
	if visible:
		var vs := get_viewport_rect().size
		if size != vs:
			size = vs
			queue_redraw()
		if _close:
			_close.position = Vector2(size.x - 224, size.y - 86)


func _font() -> Font:
	return ThemeDB.fallback_font


func _txt(p: Vector2, t: String, c: Color, fs: int, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	draw_string(_font(), p, t, align, width, fs, c)


func _draw() -> void:
	if w == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.03, 0.05, 0.08, 0.96))
	var pad := 24.0
	_txt(Vector2(pad, 48), "YOUR FLIGHT", Color(1, 0.85, 0.3), 36)
	_txt(Vector2(pad + 300, 48), "Review %d / 100" % int(data.get("overall", 0)), Color(0.5, 1, 0.6), 32)
	var top := 70.0
	var bottom_h := size.y * 0.34
	var map_r := Rect2(pad, top, size.x * 0.56 - pad, size.y - top - bottom_h - pad * 2)
	var score_r := Rect2(map_r.end.x + pad, top, size.x - map_r.end.x - pad * 2, map_r.size.y)
	var chart_r := Rect2(pad, map_r.end.y + pad, size.x - pad * 2 - 240, bottom_h - 30)
	_draw_map(map_r)
	_draw_scores(score_r)
	_draw_chart(chart_r)


# ------------------------------------------------------------------ map track
func _draw_map(r: Rect2) -> void:
	draw_rect(r, Color(0.06, 0.1, 0.14))
	draw_rect(r, Color(0.3, 0.4, 0.5), false, 2)
	var log: FlightLog = w.flight_log
	var pts: Array = []
	for s in log.samples:
		pts.append(Vector2(s.x, s.z))
	for rt in w.route:
		pts.append(Vector2(rt.pos.x, rt.pos.z))
	if pts.size() < 2:
		return
	var bb := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		bb = bb.expand(p)
	bb = bb.grow(maxf(1500.0, maxf(bb.size.x, bb.size.y) * 0.08))
	var k := minf(r.size.x / bb.size.x, r.size.y / bb.size.y)
	var off := r.position + (r.size - bb.size * k) / 2.0
	var tf := func(p: Vector2) -> Vector2: return off + (p - bb.position) * k
	# Airports.
	for code in w.world.airports:
		var ap: Airport = w.world.airports[code]
		var o: Vector3 = ap.global_position
		if not bb.has_point(Vector2(o.x, o.z)):
			continue
		var a: Vector2 = tf.call(Vector2(o.x - ap.runway_length / 2.0, o.z))
		var b: Vector2 = tf.call(Vector2(o.x + ap.runway_length / 2.0, o.z))
		draw_line(a, b, Color(0.8, 0.8, 0.85), 4)
		_txt(a + Vector2(0, -8), code, Color(0.8, 0.85, 0.9), 16)
	# Planned route.
	var prev: Vector2 = Vector2.INF
	for rt in w.route:
		var p: Vector2 = tf.call(Vector2(rt.pos.x, rt.pos.z))
		if prev != Vector2.INF:
			draw_dashed_line(prev, p, Color(1.0, 0.3, 0.9, 0.7), 2, 10)
		draw_circle(p, 3, Color(1.0, 0.3, 0.9))
		prev = p
	# Flown track, coloured by phase.
	for i in range(1, log.samples.size()):
		var a2: Dictionary = log.samples[i - 1]
		var b2: Dictionary = log.samples[i]
		draw_line(tf.call(Vector2(a2.x, a2.z)), tf.call(Vector2(b2.x, b2.z)), PHASE_COLORS[int(b2.ph)], 3)
	# Events.
	var shown := 0
	for e in log.events:
		var p2: Vector2 = tf.call(Vector2(e.x, e.z))
		var c: Color = EVENT_COLORS.get(e.kind, Color.WHITE)
		draw_circle(p2, 8, c)
		draw_circle(p2, 8, Color.BLACK, false, 2)
		if e.kind != "liftoff" and shown < 6:
			_txt(Vector2(p2.x + 12, p2.y - 6 + shown * 18), str(e.text), c, 15)
			shown += 1
	# Phase legend.
	var lx := r.position.x + 10
	for i in 8:   # phases drawn on the map (not SHUT DOWN)
		draw_rect(Rect2(lx, r.end.y - 22, 14, 14), PHASE_COLORS[i])
		_txt(Vector2(lx + 18, r.end.y - 10), str(FlightLog.PHASE_NAMES[i]).capitalize(), Color(0.8, 0.8, 0.8), 13)
		lx += 18 + 9 * str(FlightLog.PHASE_NAMES[i]).length() + 10


# ------------------------------------------------------------------ scores
func _draw_scores(r: Rect2) -> void:
	draw_rect(r, Color(0.06, 0.1, 0.14))
	draw_rect(r, Color(0.3, 0.4, 0.5), false, 2)
	var y := r.position.y + 36
	_txt(Vector2(r.position.x + 14, y), "How each part went", Color(0.6, 0.85, 1.0), 24)
	y += 14
	var scores: Array = data.get("scores", [])
	var row_h := clampf((r.size.y - 170.0) / maxf(1.0, scores.size()), 26.0, 46.0)
	for p in scores:
		y += row_h
		var sc := int(p.score)
		var st := 3 if sc >= 85 else (2 if sc >= 65 else (1 if sc >= 40 else 0))
		draw_rect(Rect2(r.position.x + 14, y - 14, 12, 12), PHASE_COLORS[int(p.idx)])
		_txt(Vector2(r.position.x + 34, y), str(p.name).capitalize(), Color.WHITE, 21)
		_txt(Vector2(r.position.x + 190, y), "★".repeat(st) + "☆".repeat(3 - st), Color(1, 0.85, 0.2), 22)
		var bar := Rect2(r.position.x + 270, y - 16, maxf(40.0, r.size.x - 350), 16)
		draw_rect(bar, Color(0.15, 0.18, 0.22))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * sc / 100.0, bar.size.y)), Color(0.3, 0.9, 0.5) if sc >= 65 else Color(1.0, 0.6, 0.25))
		_txt(Vector2(bar.end.x + 8, y), str(sc), Color.WHITE, 20)
	var tip: Dictionary = data.get("tip", {})
	if str(tip.get("text", "")) != "":
		var tr := Rect2(r.position.x + 10, r.end.y - 130, r.size.x - 20, 120)
		draw_rect(tr, Color(0.08, 0.2, 0.12))
		_txt(tr.position + Vector2(10, 26), "TIP" + ((" - " + str(tip.phase).capitalize()) if str(tip.phase) != "" else ""), Color(0.5, 1, 0.6), 20)
		_wrap(str(tip.text), tr.position + Vector2(10, 52), tr.size.x - 20, 19, Color(0.9, 1, 0.92))


func _wrap(t: String, p: Vector2, width: float, fs: int, c: Color) -> void:
	var line := ""
	var y := p.y
	for word in t.split(" "):
		var test := (line + " " + word).strip_edges()
		if _font().get_string_size(test, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > width and line != "":
			_txt(Vector2(p.x, y), line, c, fs)
			y += fs + 4
			line = word
		else:
			line = test
	if line != "":
		_txt(Vector2(p.x, y), line, c, fs)


# ------------------------------------------------------------------ height chart
func _draw_chart(r: Rect2) -> void:
	draw_rect(r, Color(0.06, 0.1, 0.14))
	draw_rect(r, Color(0.3, 0.4, 0.5), false, 2)
	var log: FlightLog = w.flight_log
	var n := log.samples.size()
	if n < 2:
		return
	# Distance flown along the track (km).
	var dist := [0.0]
	for i in range(1, n):
		var a: Dictionary = log.samples[i - 1]
		var b: Dictionary = log.samples[i]
		dist.append(dist[-1] + Vector2(b.x - a.x, b.z - a.z).length() / 1000.0)
	var total: float = maxf(1.0, dist[-1])
	var max_alt := 1000.0
	var max_spd := 100.0
	for s in log.samples:
		max_alt = maxf(max_alt, float(s.alt))
		max_spd = maxf(max_spd, float(s.ias))
	max_alt = ceilf(max_alt * 1.15 / 1000.0) * 1000.0
	var inner := r.grow_individual(-56, -24, -56, -30)
	var px := func(d: float) -> float: return inner.position.x + inner.size.x * d / total
	var py := func(alt: float) -> float: return inner.end.y - inner.size.y * clampf(alt / max_alt, 0.0, 1.0)
	# Grid.
	for k in 5:
		var a2 := max_alt * k / 4.0
		var y: float = py.call(a2)
		draw_line(Vector2(inner.position.x, y), Vector2(inner.end.x, y), Color(1, 1, 1, 0.08), 1)
		_txt(Vector2(r.position.x + 4, y + 5), "%d" % int(a2), Color(0.7, 0.8, 0.9), 13)
	_txt(Vector2(r.position.x + 8, r.position.y + 18), "HEIGHT (ft)", Color(0.7, 0.8, 0.9), 14)
	_txt(Vector2(r.end.x - 120, r.position.y + 18), "SPEED (kt)", Color(1.0, 0.85, 0.3), 14)
	_txt(Vector2(inner.end.x - 60, r.end.y - 6), "%.0f km" % total, Color(0.7, 0.8, 0.9), 13)
	# Ideal profile: climb about 300 ft per km, cruise, then a 3-degree descent (about 170 ft per km) to the end.
	var cruise := 0.0
	for s in log.samples:
		cruise = maxf(cruise, float(s.alt))
	var end_alt := float(log.samples[-1].alt) if bool(log.samples[-1].gnd) else 0.0
	var start_alt := float(log.samples[0].alt)
	var ideal := PackedVector2Array()
	for i in 41:
		var d := total * i / 40.0
		var up := start_alt + d * 300.0
		var down := end_alt + (total - d) * 170.0
		ideal.append(Vector2(px.call(d), py.call(minf(cruise, minf(up, down)))))
	draw_polyline(ideal, Color(1, 1, 1, 0.35), 3)
	# Flown height (coloured by phase) and speed.
	for i in range(1, n):
		var a: Dictionary = log.samples[i - 1]
		var b: Dictionary = log.samples[i]
		draw_line(Vector2(px.call(dist[i - 1]), py.call(a.alt)), Vector2(px.call(dist[i]), py.call(b.alt)), PHASE_COLORS[int(b.ph)], 3)
		var sa: float = inner.end.y - inner.size.y * float(a.ias) / (max_spd * 1.1)
		var sb: float = inner.end.y - inner.size.y * float(b.ias) / (max_spd * 1.1)
		draw_line(Vector2(px.call(dist[i - 1]), sa), Vector2(px.call(dist[i]), sb), Color(1.0, 0.85, 0.3, 0.7), 1.5)
	_txt(Vector2(inner.position.x + 8, inner.position.y + 14), "white = ideal height", Color(1, 1, 1, 0.5), 13)
