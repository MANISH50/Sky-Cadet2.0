class_name EWD
extends Control
## Engine & Warning Display: N1 dials, EGT, N2, fuel flow, fuel on board, APU, flaps,
## gear, spoilers, brakes and the warning/caution/memo messages.

var w
const GREEN := Color(0.2, 1.0, 0.35)
const AMBER := Color(1.0, 0.65, 0.0)
const RED := Color(1.0, 0.15, 0.1)
const WHITE := Color(0.95, 0.95, 0.95)
const CYAN := Color(0.2, 0.9, 1.0)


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
	draw_rect(r, Color(0.25, 0.25, 0.25), false, 2)
	if w == null or not w.sys.battery:
		return
	var fm: FlightModel = w.fm
	var sys: AircraftSystems = w.sys
	var s := size.x / 360.0
	var prop: bool = sys.engine_kind == "turboprop"
	var theme: Dictionary = w.spec.get("ui_theme", {})
	if theme.has("panel"):
		var pc: Array = theme.panel
		draw_rect(Rect2(Vector2(2, 2), size - Vector2(4, 4)), Color(pc[0], pc[1], pc[2]) * 0.6)
	for i in 2:
		var e: Dictionary = sys.engines[i]
		var cx := size.x * (0.27 + 0.46 * i)
		_dial(Vector2(cx, 62 * s), 44 * s, e.n1, 0.0, 110.0, 100.0, "%.1f" % e.n1, s, sys.throttle * 80.0 + 20.0 if sys.engine_running(i) else -1.0)
		_dial(Vector2(cx, 160 * s), 32 * s, e.egt, 0.0, 1000.0, 750.0, str(int(e.egt)), s, -1.0)
		_txt(Vector2(cx - 50 * s, 216 * s), "%.1f" % e.n2, GREEN if e.n2 > 1.0 else WHITE, int(17 * s), HORIZONTAL_ALIGNMENT_CENTER, 100 * s)
		_txt(Vector2(cx - 50 * s, 238 * s), str(int(roundf(sys.fuel_flow_kgh[i] / 10.0) * 10.0)), GREEN, int(15 * s), HORIZONTAL_ALIGNMENT_CENTER, 100 * s)
		var st := sys.engine_state_name(i)
		if st != "RUN":
			_txt(Vector2(cx - 50 * s, 120 * s), st, AMBER if st == "FAIL" else CYAN, int(14 * s), HORIZONTAL_ALIGNMENT_CENTER, 100 * s)
	_txt(Vector2(0, 66 * s), "TQ" if prop else "N1", CYAN, int(14 * s), HORIZONTAL_ALIGNMENT_CENTER, size.x)
	_txt(Vector2(0, 66 * s + 14 * s), "%", CYAN, int(12 * s), HORIZONTAL_ALIGNMENT_CENTER, size.x)
	_txt(Vector2(0, 164 * s), "ITT" if prop else "EGT", CYAN, int(14 * s), HORIZONTAL_ALIGNMENT_CENTER, size.x)
	_txt(Vector2(0, 216 * s), "NH" if prop else "N2", CYAN, int(14 * s), HORIZONTAL_ALIGNMENT_CENTER, size.x)
	_txt(Vector2(0, 238 * s), "FF", CYAN, int(14 * s), HORIZONTAL_ALIGNMENT_CENTER, size.x)
	# Thrust lever mode.
	_txt(Vector2(0, 18 * s), sys.throttle_detent_name(), CYAN, int(15 * s), HORIZONTAL_ALIGNMENT_CENTER, size.x)
	# Fuel, APU.
	var y := 266 * s
	var low_fuel := float(w.spec.get("fuel_capacity_kg", 19000)) * 0.08
	_txt(Vector2(8 * s, y), "FOB %d KG" % int(fm.fuel_kg), GREEN if fm.fuel_kg > low_fuel else AMBER, int(15 * s))
	if sys.apu_master or sys.apu_n > 1.0:
		_txt(Vector2(size.x * 0.55, y), ("APU AVAIL" if sys.apu_running else "APU N %d%%" % int(sys.apu_n)), GREEN, int(15 * s))
	# Flaps, gear, spoilers, autobrake, trim.
	y += 24 * s
	var flap_txt := "FLAP %s" % ("0" if sys.flaps_lever == 0 else str(FlightModel.FLAP_DETENTS[sys.flaps_lever]))
	var moving := absf(fm.flaps_deg - sys.flaps_deg_target) > 0.2
	_txt(Vector2(8 * s, y), flap_txt, CYAN if moving else GREEN, int(15 * s))
	var gx := size.x * 0.48
	for i in 3:
		var col := GREEN if fm.gear_pos > 0.99 else (RED if fm.gear_pos > 0.01 else Color(0.25, 0.25, 0.25))
		var gp := Vector2(gx + i * 20 * s, y - 12 * s)
		draw_colored_polygon(PackedVector2Array([gp, gp + Vector2(14 * s, 0), gp + Vector2(7 * s, 14 * s)]), col)
	_txt(Vector2(gx + 64 * s, y), "GEAR", WHITE, int(13 * s))
	y += 22 * s
	var spd := "SPLR ARM" if sys.spoilers_armed else ""
	if fm.spoilers > 0.05:
		spd = "SPD BRK" if not sys.ground_spoilers_deployed else "GND SPLR"
	_txt(Vector2(8 * s, y), spd, CYAN if fm.spoilers < 0.05 else GREEN, int(14 * s))
	_txt(Vector2(size.x * 0.48, y), "A/BRK " + sys.autobrake_name() + (" ON" if sys.autobrake_active else ""), CYAN if sys.autobrake > 0 else Color(0.5, 0.5, 0.5), int(14 * s))
	y += 20 * s
	if sys.parking_brake:
		_txt(Vector2(8 * s, y), "PARK BRK", AMBER, int(14 * s))
	if sys.seatbelt_sign:
		_txt(Vector2(size.x * 0.48, y), "SEAT BELTS", GREEN, int(14 * s))
	if theme.get("eicas", false):
		# Wide-body EICAS page: fuel tanks, doors and cabin.
		y += 22 * s
		var tank := fm.fuel_kg / 3.0
		_txt(Vector2(8 * s, y), "FUEL L %d  C %d  R %d" % [int(tank), int(tank), int(tank)], GREEN, int(14 * s))
		y += 20 * s
		var doors := "DOORS OPEN" if fm.on_ground and not monitor_moving(fm) and not sys.beacon else "DOORS CLOSED"
		_txt(Vector2(8 * s, y), doors, AMBER if doors == "DOORS OPEN" else GREEN, int(14 * s))
		_txt(Vector2(size.x * 0.48, y), "CAB ALT %d" % int(minf(fm.alt_ft * 0.2, 8000.0)), GREEN, int(14 * s))
	# Messages (warnings red, cautions amber, memos green), newest first.
	y += 22 * s
	var msgs: Array = w.ecam_messages()
	for m in msgs:
		if y > size.y - 4 * s:
			break
		var col := GREEN
		if m.level == 1:
			col = AMBER
		elif m.level == 2:
			col = RED
		_txt(Vector2(8 * s, y), m.text, col, int(14 * s))
		y += 18 * s


func monitor_moving(fm: FlightModel) -> bool:
	return fm.gs_kt > 2.0


func _dial(c: Vector2, rad: float, v: float, lo: float, hi: float, redline: float, label: String, s: float, cmd: float) -> void:
	var a0 := deg_to_rad(150.0)
	var span := deg_to_rad(210.0)
	draw_arc(c, rad, a0, a0 + span * (redline - lo) / (hi - lo), 32, WHITE, 2)
	draw_arc(c, rad, a0 + span * (redline - lo) / (hi - lo), a0 + span, 8, RED, 3)
	var t := clampf((v - lo) / (hi - lo), 0, 1)
	var a := a0 + span * t
	draw_line(c, c + Vector2(cos(a), sin(a)) * rad, GREEN if v < redline else RED, 3)
	if cmd >= 0.0:
		var ca := a0 + span * clampf((cmd - lo) / (hi - lo), 0, 1)
		draw_circle(c + Vector2(cos(ca), sin(ca)) * (rad + 5 * s), 3.5 * s, CYAN)
	draw_rect(Rect2(c + Vector2(4 * s, 2 * s), Vector2(60 * s, 22 * s)), Color.BLACK)
	draw_rect(Rect2(c + Vector2(4 * s, 2 * s), Vector2(60 * s, 22 * s)), Color(0.4, 0.4, 0.4), false, 1)
	_txt(c + Vector2(4 * s, 19 * s), label, GREEN if v < redline else RED, int(17 * s), HORIZONTAL_ALIGNMENT_CENTER, 60 * s)
