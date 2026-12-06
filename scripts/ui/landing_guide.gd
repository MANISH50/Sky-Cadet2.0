class_name LandingGuide
extends PanelContainer
## Landing guide card for passenger and free flights (outside the lessons). On every approach
## it shows where you are (distance, height against the glide path, speed against the target)
## and the landing steps in order, ticking each one off as it is done. Tap it to fold it to
## one line.

var title: RichTextLabel
var body: RichTextLabel
var collapsed := false
var _last := ""

const W := 470.0
const GREEN := "#7dff9a"
const NOW := "#ffd35a"
const TODO := "#8a98a8"


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.02, 0.03, 0.045, 0.72)
	sb.set_corner_radius_all(6)
	sb.border_color = Color(0.35, 0.75, 1.0, 0.35)
	sb.set_border_width_all(1)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	add_theme_stylebox_override("panel", sb)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(vb)
	title = _rich(21)
	vb.add_child(title)
	body = _rich(20)
	vb.add_child(body)
	gui_input.connect(func(e: InputEvent):
		if (e is InputEventMouseButton and e.pressed) or (e is InputEventScreenTouch and e.pressed):
			collapsed = not collapsed
			body.visible = not collapsed
			_last = ""
			reset_size())


func _rich(font: int) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.autowrap_mode = TextServer.AUTOWRAP_OFF
	r.custom_minimum_size = Vector2(W - 28.0, 0)
	r.add_theme_font_size_override("normal_font_size", font)
	r.add_theme_font_size_override("bold_font_size", font)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


## Should the card be on screen now?
static func wanted(f) -> bool:
	if not GameState.settings.get("landing_guide", true) or f.mode == "lesson" or f.crash_seq or f.finished:
		return false
	if not f.monitor.took_off or f.go_around_active or f.dest.is_empty():
		return false
	if f.fm.on_ground:
		return f.landed and f.fm.gs_kt > 30.0
	return f.landing_phase


## The landing steps: [text, done] in flying order.
static func steps(f) -> Array:
	var s: AircraftSystems = f.sys
	var fm: FlightModel = f.fm
	var lev := int(s.flaps_lever)
	var down: bool = fm.on_ground and f.landed
	var flap_txt := func(i: int) -> String: return str(FlightModel.FLAP_DETENTS[i])
	var out := []
	out.append(["Slow down below %d kt (FCU SPD, or less thrust)" % int(f.flap_next_kt) if lev == 0 else "Slow down", lev >= 1 or down])
	out.append(["Flaps %s  (below %d kt)" % [flap_txt.call(1), int(fm.flap_limits[1]) - 5], lev >= 1 or down])
	out.append(["Flaps %s  (below %d kt)" % [flap_txt.call(2), int(fm.flap_limits[2]) - 5], lev >= 2 or down])
	out.append(["GEAR down  (below %d kt)" % (int(fm.gear_limit_kt) - 5), s.gear_down])
	out.append(["Flaps %s  (below %d kt)" % [flap_txt.call(3), int(fm.flap_limits[3]) - 5], lev >= 3 or down])
	out.append(["Flaps %s - full  (below %d kt)" % [flap_txt.call(4), int(fm.flap_limits[4]) - 3], lev >= 4 or down])
	out.append(["Arm the spoilers (PED: GND SPLR)", s.spoilers_armed or down])
	out.append(["Landing speed %d kt" % int(f.vapp), (lev >= 4 and absf(fm.ias_kt - f.vapp) < 8.0) or fm.agl_ft < 50.0 or down])
	out.append(["Follow the glide path (green rings)", fm.agl_ft < 50.0 or down])
	out.append(["50 ft: THRUST to IDLE, raise the nose a little", down])
	out.append(["Touchdown: REV, then hold BRAKES", down and fm.gs_kt < 40.0])
	return out


## Index of the step to do now (first one not done), or -1.
static func current(list: Array) -> int:
	for i in list.size():
		if not list[i][1]:
			return i
	return -1


func step(f, bottom_y: float) -> void:
	var on := wanted(f)
	if visible != on:
		visible = on
		_last = ""
	if not on:
		return
	var fm: FlightModel = f.fm
	var km: float = f.dist_to_dest_m / 1000.0
	var rwy := "%02d" % (int(roundf(float(f.dest.get("heading", 90.0)) / 10.0)) % 36)
	var head := "[b][color=#8fd3ff]LANDING GUIDE[/color][/b]  ·  RWY %s  ·  [b]%.1f km[/b]" % [rwy, km]
	if collapsed:
		head += "   [color=%s](tap to open)[/color]" % TODO
	else:
		var thr: Vector3 = f.dest.threshold
		var h_ft: float = (fm.pos.y - thr.y) * 3.281
		var path_ft: float = (Guidance.GS_TAN * f.dist_to_dest_m + fm.gear_height) * 3.281
		var diff := h_ft - path_ft
		var path_txt := "[color=%s]on the path[/color]" % GREEN
		if fm.on_ground:
			path_txt = "[color=%s]down[/color]" % GREEN
		elif diff > 150.0:
			path_txt = "[color=%s]%d ft HIGH - go down more[/color]" % [NOW, int(diff)]
		elif diff < -150.0:
			path_txt = "[color=%s]%d ft LOW - go down less[/color]" % [NOW, int(-diff)]
		var want: float = f.appr_kt
		var spd_txt := "[color=%s]%d kt[/color]" % [GREEN if absf(fm.ias_kt - want) < 10.0 else NOW, int(fm.ias_kt)]
		head += "\nHeight [b]%d ft[/b] - %s\nSpeed %s  (aim for %d kt)" % [int(maxf(h_ft, 0.0)), path_txt, spd_txt, int(want)]
	var lines := []
	if not collapsed:
		var list := steps(f)
		var cur := current(list)
		for i in list.size():
			if list[i][1]:
				lines.append("[color=%s]✓  %s[/color]" % [GREEN, list[i][0]])
			elif i == cur:
				lines.append("[color=%s][b]▶  %s[/b][/color]" % [NOW, list[i][0]])
			else:
				lines.append("[color=%s]○  %s[/color]" % [TODO, list[i][0]])
	var txt := head + "|" + "\n".join(lines)
	if txt != _last:
		_last = txt
		title.text = head
		body.text = "\n".join(lines)
		body.visible = not collapsed
		reset_size()
	position = Vector2(12.0, maxf(TOP_H_MIN, bottom_y - size.y))


const TOP_H_MIN := 84.0
