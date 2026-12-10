class_name PFD
extends Control
## Primary Flight Display: attitude with pitch ladder, bank scale, flight path vector,
## speed tape with V-speeds and limits, altitude tape, vertical speed, heading, ILS
## deviation, radio altitude and flight-mode annunciator.

var w   # Flight scene
const SKY := Color(0.13, 0.45, 0.85)
const GROUND := Color(0.5, 0.33, 0.15)
const GREEN := Color(0.2, 1.0, 0.35)
const AMBER := Color(1.0, 0.65, 0.0)
const CYAN := Color(0.2, 0.9, 1.0)
const MAGENTA := Color(1.0, 0.3, 1.0)
const WHITE := Color(0.95, 0.95, 0.95)
const RED := Color(1.0, 0.15, 0.1)
const YELLOW := Color(1.0, 0.92, 0.0)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP


func _process(_dt: float) -> void:
	if is_visible_in_tree():
		queue_redraw()


func _txt(p: Vector2, s: String, col := WHITE, fs := 16, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	draw_string(ThemeDB.fallback_font, p, s, align, width, fs, col)


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	draw_rect(r, Color(0.02, 0.02, 0.03))
	if w == null:
		return
	var fm: FlightModel = w.fm
	var sys: AircraftSystems = w.sys
	if not sys.battery:
		draw_rect(r, Color(0.01, 0.01, 0.01))
		draw_rect(r, Color(0.25, 0.25, 0.25), false, 2)
		return
	var s := minf(size.x, size.y) / 400.0
	var dials: bool = w.spec.get("ui_theme", {}).get("dials", false)
	var extra := maxf(0.0, size.x / s - 400.0)   # wide-screen PFD (Heavy 350): a wider attitude ball
	var att_c := Vector2(size.x * 0.47, size.y * 0.47)
	var att_r := Rect2(att_c - Vector2(110 + extra * 0.35, 115) * s, Vector2(220 + extra * 0.7, 230) * s)
	if dials:
		# "Classic" cockpit: round speed and height dials either side of a smaller attitude ball.
		att_c = Vector2(size.x * 0.49, size.y * 0.47)
		att_r = Rect2(att_c - Vector2(80, 115) * s, Vector2(160, 230) * s)
	_draw_attitude(fm, att_c, att_r, s)
	if dials:
		_draw_speed_dial(fm, Vector2(52 * s, att_c.y), 46 * s, s)
		_draw_alt_dial(fm, Vector2(size.x - 82 * s, att_c.y), 46 * s, s)
	else:
		_draw_speed(fm, sys, Rect2(Vector2(6 * s, att_r.position.y), Vector2(62 * s, att_r.size.y)), s)
		_draw_altitude(fm, Rect2(Vector2(size.x - 92 * s, att_r.position.y), Vector2(58 * s, att_r.size.y)), s)
	_draw_vs(fm, Rect2(Vector2(size.x - 30 * s, att_r.position.y + 20 * s), Vector2(26 * s, att_r.size.y - 40 * s)), s)
	_draw_heading(fm, Rect2(Vector2(att_r.position.x, size.y - 42 * s), Vector2(att_r.size.x, 38 * s)), s)
	_draw_fma(fm, s)
	_draw_ils(fm, att_c, att_r, s)
	_draw_guide(fm, att_c, att_r, s)
	draw_rect(r, Color(0.25, 0.25, 0.25), false, 2)


func _draw_attitude(fm: FlightModel, c: Vector2, rect: Rect2, s: float) -> void:
	var ppd := 6.0 * s     # pixels per degree of pitch
	var pitch := fm.pitch_deg
	var roll := fm.roll_deg
	# Draw sky/ground as a rotated polygon clipped (approximately) to the attitude box.
	var xf := Transform2D(-deg_to_rad(roll), c)
	var horizon_y := pitch * ppd
	var big := 600.0 * s
	var sky_poly := PackedVector2Array([Vector2(-big, horizon_y - big), Vector2(big, horizon_y - big), Vector2(big, horizon_y), Vector2(-big, horizon_y)])
	var gnd_poly := PackedVector2Array([Vector2(-big, horizon_y), Vector2(big, horizon_y), Vector2(big, horizon_y + big), Vector2(-big, horizon_y + big)])
	sky_poly = _clip(xf * sky_poly, rect)
	gnd_poly = _clip(xf * gnd_poly, rect)
	if sky_poly.size() >= 3:
		draw_colored_polygon(sky_poly, SKY)
	if gnd_poly.size() >= 3:
		draw_colored_polygon(gnd_poly, GROUND)
	# Horizon line and pitch ladder.
	for deg in range(-30, 35, 5):
		var y := horizon_y - deg * ppd
		var half := (40.0 if deg % 10 == 0 else 20.0) * s
		if deg == 0:
			half = 140.0 * s
		var a := xf * Vector2(-half, y)
		var b := xf * Vector2(half, y)
		if rect.grow(-6 * s).has_point((a + b) / 2.0):
			draw_line(a, b, WHITE, 2.0 if deg == 0 else 1.5)
			if deg != 0 and deg % 10 == 0:
				_txt(xf * Vector2(half + 4 * s, y + 6 * s), str(absi(deg)), WHITE, int(14 * s))
	# Flight path vector ("bird"): where the aircraft is actually going.
	if not fm.on_ground and fm.vel.length() > 20.0:
		var gamma := rad_to_deg(asin(clampf(fm.vel.y / fm.vel.length(), -1, 1)))
		var drift := wrapf(fm.track_deg - fm.heading_deg, -180, 180)
		var fp := c + Vector2(clampf(drift, -12, 12) * ppd, -(gamma - pitch) * ppd).rotated(-deg_to_rad(roll))
		if rect.has_point(fp):
			draw_arc(fp, 7 * s, 0, TAU, 16, GREEN, 2)
			draw_line(fp + Vector2(7 * s, 0), fp + Vector2(18 * s, 0), GREEN, 2)
			draw_line(fp - Vector2(7 * s, 0), fp - Vector2(18 * s, 0), GREEN, 2)
			draw_line(fp - Vector2(0, 7 * s), fp - Vector2(0, 13 * s), GREEN, 2)
	# Bank scale and pointer.
	var arc_r := 100.0 * s
	for b in [-45, -30, -20, -10, 0, 10, 20, 30, 45]:
		var ang := deg_to_rad(b - 90.0)
		var p1 := c + Vector2(cos(ang), sin(ang)) * arc_r
		var p2 := c + Vector2(cos(ang), sin(ang)) * (arc_r + (10.0 if b % 30 == 0 or b == 0 else 6.0) * s)
		draw_line(p1, p2, WHITE, 2)
	var pa := deg_to_rad(-roll - 90.0)
	var tip := c + Vector2(cos(pa), sin(pa)) * (arc_r - 2 * s)
	var perp := Vector2(-sin(pa), cos(pa))
	var base := c + Vector2(cos(pa), sin(pa)) * (arc_r - 14 * s)
	var bank_col := AMBER if absf(roll) > 35.0 else YELLOW
	draw_colored_polygon(PackedVector2Array([tip, base + perp * 7 * s, base - perp * 7 * s]), bank_col)
	# Fixed aircraft symbol.
	draw_rect(Rect2(c - Vector2(70, 3) * s, Vector2(40, 6) * s), Color.BLACK)
	draw_rect(Rect2(c + Vector2(30, -3) * s, Vector2(40, 6) * s), Color.BLACK)
	draw_rect(Rect2(c - Vector2(68, 2) * s, Vector2(36, 4) * s), YELLOW)
	draw_rect(Rect2(c + Vector2(32, -2) * s, Vector2(36, 4) * s), YELLOW)
	draw_rect(Rect2(c - Vector2(4, 4) * s, Vector2(8, 8) * s), YELLOW)
	# Flight director bars: fly the yellow aircraft symbol onto the green cross.
	if w.guidance_on and w.guidance and w.guidance.valid:
		var g: Guidance = w.guidance
		var fy := clampf(c.y - (g.fd_pitch - pitch) * ppd, rect.position.y + 10 * s, rect.end.y - 10 * s)
		var fx := clampf(c.x + (g.fd_roll - roll) * 2.6 * s, rect.position.x + 10 * s, rect.end.x - 10 * s)
		draw_line(Vector2(c.x - 60 * s, fy), Vector2(c.x + 60 * s, fy), GREEN, 3.0)
		draw_line(Vector2(fx, c.y - 60 * s), Vector2(fx, c.y + 60 * s), GREEN, 3.0)
		if g.flare_cue and w.assist_level == 0:
			_txt(Vector2(rect.position.x, rect.position.y + 60 * s), "FLARE", Color(1, 0.9, 0.2), int(34 * s), HORIZONTAL_ALIGNMENT_CENTER, rect.size.x)
	# Slip/skid indicator under the roll pointer.
	var slip := clampf(rad_to_deg(fm.beta) * 2.0, -12, 12) * s
	draw_rect(Rect2(base + Vector2(slip - 7 * s, 2 * s), Vector2(14, 4) * s), bank_col)
	if fm.stall_warning:
		_txt(Vector2(rect.position.x, rect.end.y - 30 * s), "STALL", RED, int(30 * s), HORIZONTAL_ALIGNMENT_CENTER, rect.size.x)
	# Radio altitude.
	if fm.agl_ft < 2500.0 and fm.gear_pos > 0.0:
		var ra := fm.agl_ft
		var ra_txt := str(int(roundf(ra / 10.0) * 10.0)) if ra > 50.0 else str(int(maxf(ra, 0.0)))
		_txt(Vector2(rect.position.x, rect.end.y - 6 * s), ra_txt, AMBER if ra < 400 else GREEN, int(22 * s), HORIZONTAL_ALIGNMENT_CENTER, rect.size.x)


## Sutherland-Hodgman clip of a convex polygon to a rectangle.
static func _clip(poly: PackedVector2Array, rect: Rect2) -> PackedVector2Array:
	var out := poly
	var edges := [
		[Vector2(rect.position.x, 0), Vector2(1, 0)],
		[Vector2(rect.end.x, 0), Vector2(-1, 0)],
		[Vector2(0, rect.position.y), Vector2(0, 1)],
		[Vector2(0, rect.end.y), Vector2(0, -1)],
	]
	for e in edges:
		var ep: Vector2 = e[0]
		var n: Vector2 = e[1]
		var inp := out
		out = PackedVector2Array()
		if inp.is_empty():
			break
		for i in inp.size():
			var a := inp[i]
			var b := inp[(i + 1) % inp.size()]
			var da := (a - ep).dot(n)
			var db := (b - ep).dot(n)
			if da >= 0:
				out.append(a)
			if (da >= 0) != (db >= 0):
				out.append(a + (b - a) * (da / (da - db)))
	return out


func _draw_speed(fm: FlightModel, sys: AircraftSystems, r: Rect2, s: float) -> void:
	draw_rect(r, Color(0.25, 0.27, 0.3))
	var ias := fm.ias_kt
	var ppk := 2.6 * s   # pixels per knot
	var cy := r.get_center().y
	var vs: Dictionary = fm.v_speeds()
	var lo := ias - r.size.y / 2.0 / ppk
	var hi := ias + r.size.y / 2.0 / ppk
	var k := int(floorf(lo / 10.0) * 10.0)
	while k <= hi:
		var y := cy - (k - ias) * ppk
		if y > r.position.y and y < r.end.y and k >= 30:
			draw_line(Vector2(r.end.x - 10 * s, y), Vector2(r.end.x, y), WHITE, 1.5)
			if k % 20 == 0:
				_txt(Vector2(r.position.x + 2 * s, y + 6 * s), str(k), WHITE, int(15 * s))
		k += 10
	# Max speed barber pole and low speed (stall) band.
	var vmax := minf(fm.vmo_kt, fm.flap_limit_kt(fm.flaps_deg))
	if fm.gear_pos > 0.05:
		vmax = minf(vmax, fm.gear_limit_kt)
	var y_max := cy - (vmax - ias) * ppk
	if y_max > r.position.y:
		var top := r.position.y
		var yy := minf(y_max, r.end.y)
		var i := 0
		var seg := 8.0 * s
		var y0 := yy
		while y0 > top:
			draw_rect(Rect2(r.end.x - 8 * s, maxf(y0 - seg, top), 8 * s, minf(seg, y0 - top)), RED if i % 2 == 0 else Color.BLACK)
			y0 -= seg
			i += 1
	var vstall := fm.stall_speed() * FlightModel.MS_TO_KT
	var vls := vstall * 1.13
	var y_vls := cy - (vls - ias) * ppk
	var y_st := cy - (vstall - ias) * ppk
	if y_vls < r.end.y and not fm.on_ground:
		draw_rect(Rect2(r.end.x - 6 * s, maxf(y_vls, r.position.y), 3 * s, minf(r.end.y, y_st) - maxf(y_vls, r.position.y)), AMBER)
		if y_st < r.end.y:
			draw_rect(Rect2(r.end.x - 8 * s, maxf(y_st, r.position.y), 8 * s, r.end.y - maxf(y_st, r.position.y)), RED)
	# V-speeds on the ground / during takeoff.
	if fm.on_ground or fm.agl_ft < 400.0 and w.phase_takeoff:
		for item in [["1", vs.v1, CYAN], ["R", vs.vr, CYAN], ["2", vs.v2, MAGENTA]]:
			var y := cy - (float(item[1]) - ias) * ppk
			if y > r.position.y and y < r.end.y:
				_txt(Vector2(r.end.x + 1 * s, y + 6 * s), item[0], item[2], int(16 * s))
	# Selected speed bug (also shown to beginners as the "target speed").
	if w.ap.athr_on or w.ap.ap_on or w.assist_level == 0:
		var sel: float = w.ap.spd_sel
		var y := clampf(cy - (sel - ias) * ppk, r.position.y, r.end.y)
		draw_colored_polygon(PackedVector2Array([Vector2(r.end.x, y), Vector2(r.end.x + 10 * s, y - 7 * s), Vector2(r.end.x + 10 * s, y + 7 * s)]), MAGENTA)
	# Speed trend arrow (10 s prediction).
	var trend: float = w.speed_trend_kt * 10.0
	if absf(trend) > 2.0:
		var y2 := clampf(cy - trend * ppk, r.position.y, r.end.y)
		draw_line(Vector2(r.end.x - 4 * s, cy), Vector2(r.end.x - 4 * s, y2), YELLOW, 2)
	# Current speed window.
	draw_rect(Rect2(r.position.x, cy - 13 * s, r.size.x, 26 * s), Color.BLACK)
	draw_rect(Rect2(r.position.x, cy - 13 * s, r.size.x, 26 * s), YELLOW, false, 2)
	_txt(Vector2(r.position.x, cy + 8 * s), str(int(roundf(ias))), WHITE, int(20 * s), HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
	if fm.mach > 0.45:
		_txt(Vector2(r.position.x, r.end.y + 18 * s), ".%02d" % int(fm.mach * 100), GREEN, int(16 * s))
	if w.ap.athr_on or w.ap.ap_on or w.assist_level == 0:
		_txt(Vector2(r.position.x, r.position.y - 4 * s), str(int(w.ap.spd_sel)), MAGENTA, int(16 * s), HORIZONTAL_ALIGNMENT_CENTER, r.size.x)


## Round airspeed indicator: 0 at the top-left, max at about 300 degrees round.
func _draw_speed_dial(fm: FlightModel, c: Vector2, rad: float, s: float) -> void:
	var top := ceilf((fm.vmo_kt + 40.0) / 50.0) * 50.0
	var ang := func(v: float) -> float: return deg_to_rad(135.0 + 270.0 * clampf(v, 0.0, top) / top)
	draw_circle(c, rad + 3 * s, Color(0.1, 0.1, 0.1))
	draw_circle(c, rad, Color(0.03, 0.03, 0.04))
	var vs0: float = fm.stall_speed(30.0) * FlightModel.MS_TO_KT
	var vs_clean: float = fm.stall_speed(0.0) * FlightModel.MS_TO_KT
	draw_arc(c, rad - 3 * s, ang.call(vs0), ang.call(fm.flap_limits[-1]), 24, WHITE, 3 * s)
	draw_arc(c, rad - 8 * s, ang.call(vs_clean), ang.call(fm.vmo_kt), 32, GREEN, 3 * s)
	var a_v: float = ang.call(fm.vmo_kt)
	draw_line(c + Vector2(cos(a_v), sin(a_v)) * (rad - 12 * s), c + Vector2(cos(a_v), sin(a_v)) * rad, RED, 3 * s)
	var k := 0.0
	while k <= top:
		var a: float = ang.call(k)
		var d := Vector2(cos(a), sin(a))
		var big := int(k) % 50 == 0
		draw_line(c + d * (rad - (9 if big else 5) * s), c + d * rad, WHITE, 1.5)
		if int(k) % 100 == 0 and k > 0.0:
			_txt(c + d * (rad - 20 * s) + Vector2(-14 * s, 5 * s), str(int(k)), WHITE, int(11 * s), HORIZONTAL_ALIGNMENT_CENTER, 28 * s)
		k += 10.0
	if w.ap.athr_on or w.ap.ap_on or w.assist_level == 0:
		var ab: float = ang.call(w.ap.spd_sel)
		draw_circle(c + Vector2(cos(ab), sin(ab)) * (rad + 1 * s), 4 * s, MAGENTA)
	var an: float = ang.call(fm.ias_kt)
	draw_line(c, c + Vector2(cos(an), sin(an)) * (rad - 6 * s), YELLOW if fm.ias_kt < fm.max_speed_kt() else RED, 3 * s)
	draw_circle(c, 4 * s, WHITE)
	draw_rect(Rect2(c + Vector2(-20 * s, 12 * s), Vector2(40 * s, 18 * s)), Color.BLACK)
	_txt(c + Vector2(-20 * s, 27 * s), str(int(roundf(fm.ias_kt))), WHITE, int(15 * s), HORIZONTAL_ALIGNMENT_CENTER, 40 * s)
	_txt(c + Vector2(-30 * s, -rad - 6 * s), "KNOTS", CYAN, int(11 * s), HORIZONTAL_ALIGNMENT_CENTER, 60 * s)


## Round altimeter: one turn of the needle = 1000 ft, the full height in the window.
func _draw_alt_dial(fm: FlightModel, c: Vector2, rad: float, s: float) -> void:
	var ang := func(ft: float) -> float: return deg_to_rad(-90.0 + 360.0 * fposmod(ft, 1000.0) / 1000.0)
	draw_circle(c, rad + 3 * s, Color(0.1, 0.1, 0.1))
	draw_circle(c, rad, Color(0.03, 0.03, 0.04))
	for i in 50:
		var a: float = ang.call(i * 20.0)
		var d := Vector2(cos(a), sin(a))
		var big := i % 5 == 0
		draw_line(c + d * (rad - (9 if big else 4) * s), c + d * rad, WHITE, 1.5)
		if big:
			_txt(c + d * (rad - 18 * s) + Vector2(-10 * s, 5 * s), str(i / 5), WHITE, int(12 * s), HORIZONTAL_ALIGNMENT_CENTER, 20 * s)
	var ab: float = ang.call(w.ap.alt_sel)
	draw_circle(c + Vector2(cos(ab), sin(ab)) * (rad + 1 * s), 4 * s, CYAN)
	var an: float = ang.call(fm.alt_ft)
	draw_line(c, c + Vector2(cos(an), sin(an)) * (rad - 6 * s), YELLOW, 3 * s)
	draw_circle(c, 4 * s, WHITE)
	draw_rect(Rect2(c + Vector2(-26 * s, 12 * s), Vector2(52 * s, 18 * s)), Color.BLACK)
	_txt(c + Vector2(-26 * s, 27 * s), str(int(roundf(fm.alt_ft / 10.0) * 10.0)), GREEN, int(15 * s), HORIZONTAL_ALIGNMENT_CENTER, 52 * s)
	_txt(c + Vector2(-40 * s, -rad - 6 * s), "FEET  sel %d" % int(w.ap.alt_sel), CYAN, int(11 * s), HORIZONTAL_ALIGNMENT_CENTER, 80 * s)


func _draw_altitude(fm: FlightModel, r: Rect2, s: float) -> void:
	draw_rect(r, Color(0.25, 0.27, 0.3))
	var alt := fm.alt_ft
	var ppf := 0.24 * s   # pixels per foot
	var cy := r.get_center().y
	var lo := alt - r.size.y / 2.0 / ppf
	var hi := alt + r.size.y / 2.0 / ppf
	var a := int(floorf(lo / 100.0) * 100.0)
	while a <= hi:
		var y := cy - (a - alt) * ppf
		if y > r.position.y and y < r.end.y:
			draw_line(Vector2(r.position.x, y), Vector2(r.position.x + 8 * s, y), WHITE, 1.5)
			if a % 500 == 0:
				_txt(Vector2(r.position.x + 10 * s, y + 6 * s), str(a / 100) if a >= 0 else "", WHITE, int(15 * s))
		a += 100
	# Ground reference (red band at ground level).
	var gnd_alt := (fm.pos.y - fm.gear_height - fm.agl) * FlightModel.M_TO_FT
	var yg := cy - (gnd_alt - alt) * ppf
	if yg < r.end.y:
		draw_rect(Rect2(r.position.x, maxf(yg, r.position.y), 6 * s, r.end.y - maxf(yg, r.position.y)), RED)
	# Selected altitude.
	var sel: float = w.ap.alt_sel
	_txt(Vector2(r.position.x - 4 * s, r.position.y - 4 * s), str(int(sel)), CYAN, int(15 * s))
	var ys := clampf(cy - (sel - alt) * ppf, r.position.y, r.end.y)
	draw_rect(Rect2(r.position.x, ys - 6 * s, 6 * s, 12 * s), CYAN)
	draw_rect(Rect2(r.position.x - 4 * s, cy - 13 * s, r.size.x + 4 * s, 26 * s), Color.BLACK)
	draw_rect(Rect2(r.position.x - 4 * s, cy - 13 * s, r.size.x + 4 * s, 26 * s), YELLOW, false, 2)
	_txt(Vector2(r.position.x - 4 * s, cy + 8 * s), str(int(roundf(alt / 10.0) * 10.0)), GREEN, int(18 * s), HORIZONTAL_ALIGNMENT_CENTER, r.size.x + 4 * s)


func _draw_vs(fm: FlightModel, r: Rect2, s: float) -> void:
	draw_rect(r, Color(0.18, 0.2, 0.22))
	var cy := r.get_center().y
	var h := r.size.y / 2.0
	for v in [-6000, -2000, -1000, 0, 1000, 2000, 6000]:
		var y := cy - _vs_scale(v) * h
		draw_line(Vector2(r.position.x, y), Vector2(r.position.x + 6 * s, y), WHITE, 1)
	# Wanted climb/descent (beginner guide): cyan mark - bring the needle to it.
	if w.guidance_on and w.guidance.valid and not fm.on_ground and not w.ap.ap_on and w.assist_level == 0:
		var yt := cy - _vs_scale(w.guidance.vs_cmd_fpm) * h
		draw_colored_polygon(PackedVector2Array([Vector2(r.position.x, yt), Vector2(r.position.x - 9 * s, yt - 6 * s), Vector2(r.position.x - 9 * s, yt + 6 * s)]), CYAN)
	var vs := fm.vs_fpm
	var y := cy - _vs_scale(vs) * h
	var col := GREEN if absf(vs) < 6000 else AMBER
	draw_line(Vector2(r.end.x + 4 * s, cy), Vector2(r.position.x + 2 * s, y), col, 3)
	if absf(vs) > 200:
		_txt(Vector2(r.position.x - 8 * s, y + (-8 * s if vs > 0 else 18 * s)), str(int(roundf(absf(vs) / 100.0))), col, int(14 * s))


static func _vs_scale(v: float) -> float:
	var a := absf(v)
	var t := 0.0
	if a <= 1000.0:
		t = a / 1000.0 * 0.4
	elif a <= 2000.0:
		t = 0.4 + (a - 1000.0) / 1000.0 * 0.3
	else:
		t = 0.7 + clampf((a - 2000.0) / 4000.0, 0.0, 1.0) * 0.3
	return signf(v) * t


func _draw_heading(fm: FlightModel, r: Rect2, s: float) -> void:
	draw_rect(r, Color(0.25, 0.27, 0.3))
	var hdg := fm.heading_deg
	var ppd := 4.0 * s
	var cx := r.get_center().x
	for d in range(int(hdg) - 30, int(hdg) + 31):
		if d % 5 != 0:
			continue
		var x := cx + (d - hdg) * ppd
		if x < r.position.x or x > r.end.x:
			continue
		draw_line(Vector2(x, r.position.y), Vector2(x, r.position.y + (10 if d % 10 == 0 else 5) * s), WHITE, 1.5)
		if d % 10 == 0:
			var lbl := str(int(fposmod(d, 360)) / 10)
			_txt(Vector2(x - 15 * s, r.position.y + 28 * s), lbl, WHITE, int(15 * s), HORIZONTAL_ALIGNMENT_CENTER, 30 * s)
	draw_line(Vector2(cx, r.position.y - 6 * s), Vector2(cx, r.position.y + 14 * s), YELLOW, 3)
	if w.ap.ap_on:
		var x := clampf(cx + wrapf(w.ap.hdg_sel - hdg, -180, 180) * ppd, r.position.x, r.end.x)
		draw_colored_polygon(PackedVector2Array([Vector2(x, r.position.y), Vector2(x - 6 * s, r.position.y - 8 * s), Vector2(x + 6 * s, r.position.y - 8 * s)]), CYAN)
	# Track diamond.
	if fm.gs_kt > 30:
		var tx := cx + wrapf(fm.track_deg - hdg, -180, 180) * ppd
		draw_colored_polygon(PackedVector2Array([Vector2(tx, r.position.y + 2 * s), Vector2(tx - 5 * s, r.position.y + 9 * s), Vector2(tx, r.position.y + 16 * s), Vector2(tx + 5 * s, r.position.y + 9 * s)]), GREEN)


func _draw_fma(fm: FlightModel, s: float) -> void:
	var ap: Autopilot = w.ap
	var sys: AircraftSystems = w.sys
	var y := 18.0 * s
	var cols := [size.x * 0.03, size.x * 0.25, size.x * 0.47, size.x * 0.72]
	var thr := sys.throttle_detent_name()
	if ap.athr_on:
		thr = "SPEED"
	_txt(Vector2(cols[0], y), thr, GREEN, int(15 * s))
	var vert := ""
	var lat := ""
	if ap.ap_on:
		vert = ap.vertical_mode
		if vert == "ALT" and absf(ap.alt_sel - fm.alt_ft) > 250.0:
			vert = "CLB" if ap.alt_sel > fm.alt_ft else "DES"
		lat = ap.lateral_mode
		if vert == "GS" and ap.loc_captured and fm.agl_ft < 400.0:
			vert = "LAND"
			lat = "LAND"
		elif vert == "FLARE":
			lat = "FLARE"
		elif vert == "ROLLOUT":
			vert = "ROLL OUT"
			lat = "ROLL OUT"
		if ap.appr_armed and not ap.loc_captured:
			_txt(Vector2(cols[2], y + 18 * s), "LOC", CYAN, int(13 * s))
		if ap.appr_armed and not ap.gs_captured:
			_txt(Vector2(cols[1], y + 18 * s), "G/S", CYAN, int(13 * s))
	_txt(Vector2(cols[1], y), vert, GREEN, int(15 * s))
	_txt(Vector2(cols[2], y), lat, GREEN, int(15 * s))
	var eng := ("AP1 " if ap.ap_on else "") + ("A/THR" if ap.athr_on else "")
	_txt(Vector2(cols[3], y), eng, WHITE, int(14 * s))


func _draw_ils(fm: FlightModel, c: Vector2, rect: Rect2, s: float) -> void:
	var dev: Dictionary = w.ils
	if dev.is_empty() or not dev.ahead or dev.dist_m > 40000.0:
		return
	_txt(Vector2(6 * s, size.y - 8 * s), "ILS %s" % w.ils_name, MAGENTA, int(14 * s))
	# Localizer: 1 dot = 0.8 degrees, glideslope: 1 dot = 0.35 degrees.
	var dot := 22.0 * s
	var lx := c.x + clampf(-dev.loc_deg / 0.8, -2.2, 2.2) * dot
	var ly := rect.end.y + 4 * s
	for i in [-2, -1, 1, 2]:
		draw_arc(Vector2(c.x + i * dot, ly + 5 * s), 3 * s, 0, TAU, 8, WHITE, 1.5)
	draw_colored_polygon(PackedVector2Array([Vector2(lx, ly - 2 * s), Vector2(lx + 7 * s, ly + 5 * s), Vector2(lx, ly + 12 * s), Vector2(lx - 7 * s, ly + 5 * s)]), MAGENTA)
	var gx := rect.end.x + 6 * s
	var gy := c.y + clampf(dev.gs_deg / 0.35, -2.2, 2.2) * dot
	for i in [-2, -1, 1, 2]:
		draw_arc(Vector2(gx, c.y + i * dot), 3 * s, 0, TAU, 8, WHITE, 1.5)
	draw_colored_polygon(PackedVector2Array([Vector2(gx - 6 * s, gy), Vector2(gx, gy - 7 * s), Vector2(gx + 6 * s, gy), Vector2(gx, gy + 7 * s)]), MAGENTA)


## Beginner guide: one line of plain words (what the green guide wants) and, on the landing
## approach, a big TOO HIGH / ON PATH / TOO LOW judgment.
func _draw_guide(fm: FlightModel, c: Vector2, rect: Rect2, s: float) -> void:
	if w.assist_level == 2:
		return
	var t: String = w.command_text() if w.assist_level == 0 else ""
	if t != "":
		var bw := minf(size.x - 8.0, maxf(rect.size.x + 40 * s, 300 * s))
		var box := Rect2(Vector2(clampf(c.x - bw / 2.0, 4.0, size.x - bw - 4.0), rect.position.y + 2 * s), Vector2(bw, 22 * s))
		draw_rect(box, Color(0, 0, 0, 0.55))
		_txt(Vector2(box.position.x, box.position.y + 17 * s), t, GREEN, int(15 * s), HORIZONTAL_ALIGNMENT_CENTER, box.size.x)
	var gs: int = w.glide_state
	if gs != 2 and w.guidance_on and fm.agl_ft > 60.0:
		var words: String = ["TOO LOW", "ON PATH", "TOO HIGH"][gs + 1]
		var col: Color = [AMBER, GREEN, AMBER][gs + 1]
		var y := rect.position.y + 48 * s
		draw_rect(Rect2(Vector2(c.x - 60 * s, y - 18 * s), Vector2(120 * s, 24 * s)), Color(0, 0, 0, 0.6))
		_txt(Vector2(c.x - 60 * s, y), words, col, int(18 * s), HORIZONTAL_ALIGNMENT_CENTER, 120 * s)
