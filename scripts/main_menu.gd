extends Node3D
## Main menu: a slowly orbiting SC-320 on the apron, plus Flight School, Passenger Flights,
## Free Flight, Pilot Logbook and Settings.

var _cam: Camera3D
var _plane: AircraftVisual
var _t := 0.0
var _content: VBoxContainer
var _ui: Control
var _fm := FlightModel.new()
var _sys := AircraftSystems.new()
var _sun: DirectionalLight3D
var _scroll: ScrollContainer
# Touch scrolling (see _input): drags anywhere on the list scroll it, even when
# they start on a card or button; a short tap still presses the button.
const DRAG_START_PX := 14.0
var _press := false
var _dragging := false
var _press_y := 0.0
var _press_scroll := 0.0
var _scroll_f := 0.0
var _fling := 0.0
var _last_y := 0.0
var _last_t := 0
var _last_header := ""
var _keep_scroll := -1
var _keep_frames := 0


func _ready() -> void:
	_build_backdrop()
	_build_ui()
	Store.changed.connect(_on_store_changed)
	if GameState.open_shop:
		GameState.open_shop = false
		show_shop()
	else:
		show_home()


func _build_backdrop() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.1, 0.3, 0.7)
	sm.sky_horizon_color = Color(0.95, 0.7, 0.5)
	sm.ground_horizon_color = Color(0.5, 0.45, 0.4)
	sm.ground_bottom_color = Color(0.15, 0.15, 0.15)
	sky.sky_material = sm
	env.sky = sky
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-25, -40, 0)
	sun.light_color = Color(1.0, 0.85, 0.7)
	add_child(sun)
	_sun = sun
	_apply_quality()
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(2000, 2000)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.22, 0.22, 0.23)
	ground.material_override = gm
	ground.position.y = -3.3
	add_child(ground)
	_set_plane(str(GameState.settings.get("aircraft", "SC-320")))
	_sys.set_engines_running()
	_sys.strobe = false
	_sys.landing_lights = true
	_sys.taxi_lights = true
	_cam = Camera3D.new()
	_cam.fov = 50
	_cam.cull_mask = 0xFFFFF & ~AircraftVisual.LAYER_COCKPIT
	add_child(_cam)
	_cam.current = true


## The turntable backdrop is decoration: keep it light so the menu stays smooth
## on phones (no sun shadows below High, 3D resolution and AA from Settings).
func _apply_quality() -> void:
	Quality.apply_viewport(get_viewport())
	if _sun:
		_sun.shadow_enabled = Quality.level() >= 2


func _process(dt: float) -> void:
	_scroll_step(dt)
	_t += dt
	_plane.update_from(_fm, _sys, dt)
	var a := _t * 0.12 + 0.6
	var k := _plane.size_scale
	_cam.position = Vector3(sin(a) * 52.0 * k, 4.0 * k + sin(_t * 0.2) * 2.0, cos(a) * 52.0 * k)
	_cam.look_at(Vector3(0, 0, -2), Vector3.UP)
	_cam.h_offset = 14.0
	_cam.v_offset = 9.0


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_ui = Control.new()
	_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.theme = _theme()
	layer.add_child(_ui)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 36)
	_ui.add_child(margin)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 30)
	margin.add_child(hb)
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(520, 0)
	left.add_theme_constant_override("separation", 14)
	hb.add_child(left)
	var title := Label.new()
	title.text = "SKYCADET 2.0"
	title.add_theme_font_size_override("font_size", 84)
	title.add_theme_color_override("font_color", Color.WHITE)
	title.add_theme_constant_override("outline_size", 10)
	title.add_theme_color_override("font_outline_color", Color(0.05, 0.15, 0.3))
	left.add_child(title)
	var sub := Label.new()
	sub.name = "Sub"
	sub.text = "FLIGHT ACADEMY  ·  " + str(GameState.aircraft_spec().get("name", "Cadet 320"))
	sub.add_theme_font_size_override("font_size", 28)
	sub.add_theme_color_override("font_color", Color(0.85, 0.92, 1.0))
	sub.add_theme_constant_override("outline_size", 6)
	sub.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	left.add_child(sub)
	var rank := Label.new()
	rank.name = "Rank"
	rank.add_theme_font_size_override("font_size", 24)
	rank.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
	rank.add_theme_constant_override("outline_size", 6)
	rank.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	# Wrap instead of widening the column: a long rank line pushed the right panel off-screen.
	for l in [sub, rank]:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 520
	left.add_child(rank)
	var fp := Button.new()
	fp.name = "FullPilot"
	fp.text = "★ Full Pilot" if not GameState.full_pilot else "★ Full Pilot - unlocked"
	fp.custom_minimum_size = Vector2(480, 64)
	fp.add_theme_font_size_override("font_size", 28)
	fp.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
	fp.pressed.connect(show_shop)
	for d in [["Flight School", show_lessons], ["Passenger Flights", show_missions], ["Challenges", show_challenges], ["Free Flight", show_free], ["Hangar", show_hangar], ["Pilot Logbook", show_logbook], ["Downloads", show_downloads], ["Settings", show_settings]]:
		var b := Button.new()
		b.text = d[0]
		b.custom_minimum_size = Vector2(480, 76)
		b.add_theme_font_size_override("font_size", 32)
		b.pressed.connect(d[1])
		left.add_child(b)
	left.add_child(fp)
	var right := PanelContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(right)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(scroll)
	_scroll = scroll
	scroll.scroll_deadzone = 100000   # its own drag is replaced by _input below
	# A finger-sized scrollbar.
	var bar := scroll.get_v_scroll_bar()
	bar.custom_minimum_size.x = 22
	var track := StyleBoxFlat.new()
	track.bg_color = Color(1, 1, 1, 0.06)
	track.set_corner_radius_all(11)
	bar.add_theme_stylebox_override("scroll", track)
	for st in ["grabber", "grabber_highlight", "grabber_pressed"]:
		var g := StyleBoxFlat.new()
		g.bg_color = Color(0.75, 0.82, 0.9, 0.55 if st == "grabber" else 0.8)
		g.set_corner_radius_all(11)
		bar.add_theme_stylebox_override(st, g)
	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 12)
	# Keep the cards clear of the finger-sized scrollbar.
	var gutter := MarginContainer.new()
	gutter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gutter.add_theme_constant_override("margin_right", 30)
	gutter.mouse_filter = Control.MOUSE_FILTER_PASS
	scroll.add_child(gutter)
	gutter.add_child(_content)
	_update_rank()


## Swap the turntable plane on the apron for another type.
func _set_plane(id: String) -> void:
	if _plane:
		_plane.queue_free()
	var spec := GameState.aircraft_spec(id)
	_plane = AircraftVisual.new()
	_plane.spec_visual = spec.get("visual", {})
	add_child(_plane)
	_fm.load_type(spec)
	_sys.load_type(spec)
	_fm.pos = Vector3(0, 3.3 * (float(_plane.spec_visual.get("scale", 1.0)) - 1.0), 0)


## Hangar: pick the plane for passenger flights, challenges, free flight and the Flying School.
func show_hangar() -> void:
	_clear("Hangar", "Choose your plane. Every plane has the same controls and hand gestures - only the size, speed and cockpit look change. The main lessons always use the Cadet 320.")
	var cur := str(GameState.settings.get("aircraft", "SC-320"))
	for id in GameState.aircraft_order:
		var sp: Dictionary = GameState.aircraft_spec(id)
		var fm := FlightModel.new()
		fm.load_type(sp)
		fm.fuel_kg = float(sp.fuel_capacity_kg) * 0.3
		fm.payload_kg = float(sp.seats) * 0.8 * 95.0
		var v := fm.v_speeds()
		var diff := int(sp.get("difficulty", 2))
		var body := "%s  ·  difficulty %s\n%s\nTop speed %d kt  ·  landing speed about %d kt  ·  %d seats  ·  wing span %.0f m  ·  cockpit: %s" % [
			sp.kind, "●".repeat(diff) + "○".repeat(4 - diff), sp.blurb, int(sp.limits.vmo_kt), int(v.vapp), int(sp.seats),
			float(sp.airframe.wing_span), sp.ui_theme.name]
		var pid: String = id
		var open: bool = GameState.plane_unlocked(id) or id == cur
		var paid: bool = GameState.premium_locked("plane", id)
		if paid:
			body += "\n★ Comes with Full Pilot."
		elif not open:
			body += "\nLOCKED: " + GameState.plane_unlock_text(id) + "  (or switch on \"Unlock all planes\" in Settings)"
		_card(("✔ " if id == cur else ("LOCKED  " if not open and not paid else "")) + "%s  (%s)" % [sp.name, id], body, -1, not open, _pick_plane.bind(pid), "SELECTED" if id == cur else "FLY THIS PLANE", GameState.premium_locked("plane", id))


func _pick_plane(pid: String) -> void:
	GameState.settings["aircraft"] = pid
	var sub := find_child("Sub", true, false) as Label
	if sub:
		sub.text = "FLIGHT ACADEMY  ·  " + str(GameState.aircraft_spec(pid).get("name", ""))
	GameState.save_progress()
	_set_plane(pid)
	show_hangar()


func _update_rank() -> void:
	var p: Dictionary = GameState.progress
	var r := _ui.find_child("Rank", true, false) as Label
	var nxt := GameState.next_rank_xp()
	var xp_txt := "%d XP (next rank %d)" % [p.xp, nxt] if nxt > int(p.xp) else "%d XP (top rank)" % int(p.xp)
	r.text = "%s  ·  %s  ·  %.1f h  ·  %d landings" % [GameState.rank_name(), xp_txt, p.hours, p.landings]


func _theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 26
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.06, 0.1, 0.86)
	sb.set_corner_radius_all(14)
	sb.set_content_margin_all(22)
	t.set_stylebox("panel", "PanelContainer", sb)
	var bn := StyleBoxFlat.new()
	bn.bg_color = Color(0.1, 0.32, 0.6, 0.92)
	bn.set_corner_radius_all(12)
	bn.set_content_margin_all(12)
	var bh := bn.duplicate()
	bh.bg_color = Color(0.16, 0.42, 0.78)
	var bd := bn.duplicate()
	bd.bg_color = Color(0.25, 0.25, 0.28, 0.9)
	t.set_stylebox("normal", "Button", bn)
	t.set_stylebox("hover", "Button", bh)
	var bsel := bn.duplicate()
	bsel.bg_color = Color(0.15, 0.55, 0.35, 0.95)
	t.set_stylebox("pressed", "Button", bsel)
	t.set_stylebox("disabled", "Button", bd)
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	return t


var _page := ""


func _clear(header: String, intro := "") -> void:
	_page = ""
	# Rebuilding the same page (an option tap) keeps the list where it was;
	# a new page opens at the top.
	_keep_scroll = _scroll.scroll_vertical if header == _last_header else 0
	_keep_frames = 3
	_last_header = header
	_fling = 0.0
	for c in _content.get_children():
		c.queue_free()
	var h := Label.new()
	h.text = header
	h.add_theme_font_size_override("font_size", 40)
	h.add_theme_color_override("font_color", Color(0.6, 0.85, 1.0))
	_content.add_child(h)
	if intro != "":
		var l := Label.new()
		l.text = intro
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.add_theme_color_override("font_color", Color(0.85, 0.85, 0.85))
		_content.add_child(l)


func _card(title: String, body: String, stars: int, locked: bool, action: Callable, button := "FLY", premium := false) -> void:
	var pc := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.1, 0.13, 0.18, 0.95)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(16)
	pc.add_theme_stylebox_override("panel", sb)
	_content.add_child(pc)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 18)
	pc.add_child(hb)
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(vb)
	var t := Label.new()
	t.text = title + ("    " + "★".repeat(stars) + "☆".repeat(3 - stars) if stars >= 0 else "")
	t.add_theme_font_size_override("font_size", 30)
	vb.add_child(t)
	var b := Label.new()
	b.text = body
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.add_theme_font_size_override("font_size", 22)
	b.add_theme_color_override("font_color", Color(0.78, 0.8, 0.85))
	vb.add_child(b)
	var btn := Button.new()
	btn.text = "LOCKED" if locked else button
	btn.disabled = locked
	if premium:
		# Behind the Full Pilot unlock: the button opens the Full Pilot page.
		btn.text = "★ FULL\nPILOT"
		btn.disabled = false
		btn.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
		action = show_shop
	btn.custom_minimum_size = Vector2(170, 80)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.pressed.connect(action)
	hb.add_child(btn)


## Android BACK button: back to the home page first, then leave the app.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_inside_tree() and _content:
		if _last_header != "Welcome, Cadet":
			show_home()
		else:
			get_tree().quit()


func show_home() -> void:
	_clear("Welcome, Cadet", "Learn to fly a twin-jet airliner exactly the way airline pilots do: real cockpit flows, checklists, ATC clearances, V-speeds, flaps and gear schedules, ILS approaches and landings.\n\nStart with the FLIGHT SCHOOL: an instructor guides you through every step and highlights each switch you need to touch. Then take real passengers on PASSENGER FLIGHTS, where an examiner scores your procedures, passenger comfort and landing.")
	var tips := Label.new()
	tips.text = "Controls: drag the YOKE pad (down = pull back / nose up), slide the THRUST lever, steer on the ground with the TILLER, and use OVHD / PED / FCU for the switches. CAM cycles Cockpit, Wide, 360° and Top views."
	tips.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tips.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	_content.add_child(tips)


func show_lessons() -> void:
	_clear("Flight School", "Lessons take you from a cold, dark aircraft to a smooth touchdown. The FLYING SCHOOL lessons (green) teach one skill at a time between takeoff and landing - short, and you can repeat them as often as you like. They use the plane chosen in the HANGAR" + (": the Cadet Prop 72 is the easiest for first tries." if GameState.full_pilot else ".") + ("" if GameState.full_pilot else "\nFree version: the first four lessons. ★ lessons come with Full Pilot."))
	var header := ""
	var shown_secs := {}   # each section header once, even if the list goes back and forth
	for i in GameState.lessons.size():
		var l: Dictionary = GameState.lessons[i]
		var sec := "" if not l.get("school", false) else str(l.get("section", "school"))
		if sec != "" and sec != header and not shown_secs.has(sec):
			shown_secs[sec] = true
			var h := Label.new()
			if sec == "emergency":
				h.text = "LANDING & EMERGENCIES  ·  circuits, go-arounds, engine failure, crosswind"
				h.add_theme_color_override("font_color", Color(1.0, 0.7, 0.35))
			else:
				h.text = "FLYING SCHOOL  ·  one skill at a time, after takeoff and before landing"
				h.add_theme_color_override("font_color", Color(0.45, 1.0, 0.55))
			h.add_theme_font_size_override("font_size", 26)
			_content.add_child(h)
		header = sec
		var stars := int(GameState.progress.lessons.get(l.id, 0))
		var id: String = l.id
		_card(l.title, l.summary + _best_str(id), stars, not GameState.lesson_unlocked(i), func(): GameState.start_lesson(id), "START", GameState.premium_locked("lesson", id))


func show_missions() -> void:
	_clear("Passenger Flights", "Full flights with real passengers. Fly every procedure yourself - no instructor, but checklists, ATC and the autopilot are there to help. Complete a flight to unlock the next.")
	for i in GameState.missions.size():
		var m: Dictionary = GameState.missions[i]
		var stars := int(GameState.progress.missions.get(m.id, 0))
		var id: String = m.id
		# Same passenger count as the flight itself: scaled to the plane chosen in the Hangar.
		var sp: Dictionary = GameState.aircraft_spec(str(GameState.settings.get("aircraft", "SC-320")))
		var pax := int(m.passengers)
		if str(sp.get("id", "SC-320")) != "SC-320" and not m.has("planes"):
			pax = int(round(pax * float(sp.get("seats", 180)) / 180.0))
		pax = mini(pax, int(sp.get("seats", 180)))
		var info := "%s → %s  ·  %d pax  ·  wind %03d/%d%s  ·  %s\n%s" % [m.from, m.to, pax, int(m.wind_from), int(m.wind_kt), (" G%d" % int(m.wind_kt + m.gust_kt)) if m.gust_kt > 0 else "", _time_str(m.time_h), m.brief]
		var fits := plane_fits(m)
		if not fits:
			info += "\n✈ Needs the %s - change plane in the HANGAR." % " or ".join(m.planes.map(func(p): return str(GameState.aircraft_spec(p).name)))
		elif m.has("planes"):
			info += "\n✈ Made for: %s" % ", ".join(m.planes.map(func(p): return str(GameState.aircraft_spec(p).name)))
		_card(m.title, info + _best_str(id), stars, not GameState.mission_unlocked(i) or not fits, func(): GameState.start_mission(id), "FLY", GameState.premium_locked("mission", id))


## Can the chosen plane fly this mission (short island runway, heavy-only routes)?
static func plane_fits(m: Dictionary) -> bool:
	if not m.has("planes"):
		return true
	return m.planes.has(str(GameState.settings.get("aircraft", "SC-320")))


## "Best review 87/100" line for a lesson or flight card.
func _best_str(id: String) -> String:
	var b := GameState.best_review(id)
	return "" if b < 0 else "\nBest flight review: %d / 100" % b


func _time_str(h: float) -> String:
	return "%02d:%02d" % [int(h), int((h - int(h)) * 60)]


func show_challenges() -> void:
	_clear("Challenges", "Short, focused scenarios - perfect for practising one skill. Each takes a couple of minutes. Beat the goal to earn stars and badges.")
	var daily := GameState.daily_challenge()
	var done_today: bool = GameState.progress.get("daily_done", "") == Time.get_date_string_from_system()
	_card("★ " + str(daily.title), "%s\nGOAL: %s\nToday's weather: wind %03d/%d kt, %s.%s" % [daily.brief, daily.goal_text, int(daily.wind_from), int(daily.wind_kt), _time_str(daily.time_h), "\nCompleted today - come back tomorrow for a new one!" if done_today else "  Double XP!"], -1, false, func(): GameState.start_challenge(str(daily.id), true))
	for c in GameState.challenges:
		var stars := int(GameState.progress.challenges.get(c.id, 0))
		var id: String = c.id
		_card(c.title, "%s\nGOAL: %s" % [c.brief, c.goal_text], stars, false, func(): GameState.start_challenge(id), "FLY", GameState.premium_locked("challenge", id))


func show_free() -> void:
	_clear("Free Flight", "Practise anything, no score. Pick the airport, the time of day and the weather first." + ("" if GameState.full_pilot else "\nFree version: the Cadet 320 by day in clear weather. ★ options come with Full Pilot."))
	var ap_id := str(GameState.settings.get("free_airport", "SKC"))
	if ap_id == "GUL" and str(GameState.settings.get("aircraft", "SC-320")) in ["SC-320", "SC-350"]:
		ap_id = "SKC"   # the island runway is too short for the big jets
	_choice_row("Airport", [["SKC", "Cadet Intl"], ["HBF", "Harbor Field"], ["GUL", "Gull Island"]], "free_airport")
	_choice_row("Time", [["day", "Day"], ["sunset", "Sunset"], ["night", "Night"]], "free_time")
	_choice_row("Weather", [["clear", "Clear"], ["rain", "Rain"], ["low_cloud", "Low cloud"], ["crosswind", "Crosswind"]], "free_weather")
	if ap_id != str(GameState.settings.get("free_airport", "SKC")):
		var warn := Label.new()
		warn.text = "Gull Island's 1600 m runway is too short for the %s - starting at Cadet International. %s" % [str(GameState.aircraft_spec().name), "Pick the Prop 72 or Jet 190 in the HANGAR." if GameState.full_pilot else "The Prop 72 and Jet 190 come with ★ Full Pilot."]
		warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		warn.add_theme_color_override("font_color", Color(1.0, 0.7, 0.35))
		_content.add_child(warn)
		GameState.settings["free_airport"] = ap_id
	var ap_name: String = World.AIRPORTS[ap_id].name
	_card("Cold & Dark at the Gate", "Start from a completely powered-down aircraft at %s." % ap_name, -1, false, func(): GameState.start_free_flight("gate_cold"))
	_card("Engines Running at the Gate", "Ready to taxi.", -1, false, func(): GameState.start_free_flight("gate_engines_running"))
	_card("Lined Up on Runway 09", "Cleared for takeoff - just push the thrust levers.", -1, false, func(): GameState.start_free_flight("runway"))
	_card("ILS Approach", "12 nm out, autopilot on, practise approaches and landings.", -1, false, func(): GameState.start_free_flight("approach"))
	_card("Short Final", "4 nm final, fully configured - landing practice.", -1, false, func(): GameState.start_free_flight("final"))


## A row of choice buttons that store a string setting (free flight pickers).
func _choice_row(title: String, opts: Array, key: String) -> void:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	var l := Label.new()
	l.text = title
	l.custom_minimum_size = Vector2(200, 0)
	hb.add_child(l)
	for o in opts:
		var b := Button.new()
		b.text = o[1]
		b.toggle_mode = true
		b.button_pressed = str(GameState.settings.get(key, "")) == o[0]
		b.custom_minimum_size = Vector2(190, 64)
		var v: String = o[0]
		var kind: String = {"free_time": "time", "free_weather": "weather"}.get(key, "")
		if kind != "" and GameState.premium_locked(kind, v):
			b.text = "★ " + str(o[1])
			b.button_pressed = false
			b.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
			b.pressed.connect(show_shop)
			hb.add_child(b)
			continue
		b.pressed.connect(func():
			GameState.settings[key] = v
			GameState.save_progress()
			show_free())
		hb.add_child(b)
	_content.add_child(hb)

# ===================================================================== Full Pilot page
func _on_store_changed() -> void:
	if _page == "shop" and is_inside_tree():
		show_shop()


func show_shop() -> void:
	var owned := GameState.full_pilot
	_clear("★ Full Pilot", "Thank you for flying SkyCadet! Everything is unlocked on this device." if owned else "One payment, no ads, no subscription. Unlock the whole flight academy:")
	_page = "shop"
	var fp := find_child("FullPilot", true, false) as Button
	if fp:
		fp.text = "★ Full Pilot - unlocked" if owned else "★ Full Pilot"
	var items := Label.new()
	items.text = "\n".join([
		"✓  All 20 Flight School lessons - flying, landing, circuits, go-arounds, engine failure, crosswind, taxi-in and shutdown",
		"✓  All 10 passenger flights, including night, rain, low cloud and the island runway",
		"✓  All 7 challenges, any time (the daily challenge is free for everyone)",
		"✓  Every plane: Cadet Prop 72, Jet 190 and Heavy 350",
		"✓  Free flight at sunset and night, in rain, low cloud and crosswind",
		"✓  Free updates: new content added later is included"])
	items.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	items.add_theme_font_size_override("font_size", 24)
	items.add_theme_color_override("font_color", Color(0.75, 1.0, 0.8) if owned else Color(0.9, 0.92, 0.96))
	_content.add_child(items)
	if not owned:
		var free := Label.new()
		free.text = "Free for everyone: the first 4 lessons (cockpit, start-up, taxi, takeoff), the first passenger flight, the daily challenge and free flight in the Cadet 320."
		free.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		free.add_theme_font_size_override("font_size", 20)
		free.add_theme_color_override("font_color", Color(0.7, 0.75, 0.82))
		_content.add_child(free)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	_content.add_child(row)
	if not owned:
		var buy := Button.new()
		buy.name = "Buy"
		var price: String = Store.price_text
		if Store.busy:
			buy.text = "Waiting for Google Play..."
			buy.disabled = true
		elif Store.can_test_unlock:
			buy.text = "UNLOCK FOR TESTING (debug build)"
		else:
			buy.text = ("UNLOCK FULL PILOT  ·  " + price) if price != "" else "UNLOCK FULL PILOT"
		buy.custom_minimum_size = Vector2(520, 90)
		buy.add_theme_font_size_override("font_size", 30)
		buy.pressed.connect(func(): Store.buy())
		row.add_child(buy)
	var restore := Button.new()
	restore.name = "Restore"
	restore.text = "RESTORE PURCHASE"
	restore.custom_minimum_size = Vector2(320, 90)
	restore.pressed.connect(func(): Store.restore())
	row.add_child(restore)
	if Store.status != "":
		var st := Label.new()
		st.name = "Status"
		st.text = Store.status
		st.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		st.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
		_content.add_child(st)
	var note := Label.new()
	note.text = "Paid once through Google Play and linked to your Google account: reinstall or change phone and tap RESTORE PURCHASE. SkyCadet is a flight-training game for learning the basics, not certified pilot training."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 18)
	note.add_theme_color_override("font_color", Color(0.6, 0.65, 0.72))
	_content.add_child(note)


func show_logbook() -> void:
	var p: Dictionary = GameState.progress
	_clear("Pilot Logbook", "Rank: %s\nExperience: %d XP\nFlight hours: %.1f\nPassenger flights: %d\nLandings: %d\nBest landing: %s" % [GameState.rank_name(), p.xp, p.hours, p.flights, p.landings, ("%d fpm" % int(p.best_landing_fpm)) if p.landings > 0 else "-"])
	var bh := Label.new()
	bh.text = "Badges (%d / %d)" % [p.badges.size(), GameState.BADGES.size()]
	bh.add_theme_font_size_override("font_size", 30)
	bh.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
	_content.add_child(bh)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 30)
	_content.add_child(grid)
	for id in GameState.BADGES:
		var b: Dictionary = GameState.BADGES[id]
		var got: bool = p.badges.has(id)
		var bl := Label.new()
		bl.text = ("● " if got else "○ ") + b.title + " - " + b.desc
		bl.custom_minimum_size = Vector2(520, 0)
		bl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		bl.add_theme_font_size_override("font_size", 20)
		bl.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35) if got else Color(0.5, 0.52, 0.56))
		grid.add_child(bl)
	var lh := Label.new()
	lh.text = "Recent flights"
	lh.add_theme_font_size_override("font_size", 30)
	_content.add_child(lh)
	for e in p.logbook:
		var title := ""
		if e.kind == "lesson":
			title = GameState.lesson_by_id(e.id).get("title", e.id)
		elif e.kind == "challenge":
			title = GameState.challenge_by_id(e.id).get("title", e.id)
		else:
			title = GameState.mission_by_id(e.id).get("title", e.id)
		var l := Label.new()
		l.text = "%s   %s   %s   +%d XP" % [e.date, title, "★".repeat(int(e.stars)) + "☆".repeat(3 - int(e.stars)), int(e.xp)]
		l.add_theme_font_size_override("font_size", 22)
		_content.add_child(l)


## Art packs from the cloud (scripts/ui/downloads.gd): sizes, download, update, remove.
func show_downloads() -> void:
	_clear("Downloads", "Premium art downloads from the cloud, so the app stays small. Without it the game uses the built-in look, and packs already on the phone work offline.")
	var d := DownloadsPanel.new()
	d.name = "Downloads"
	_content.add_child(d)


func show_settings() -> void:
	_apply_quality()
	_clear("Settings")
	_option_row("Assist level", GameState.ASSIST_NAMES, "assist", "Beginner: auto-rudder, stall and bank protection, flare cue, gentler scoring.  Pro: no aids, no guidance, stricter scoring, +25% XP.")
	_delay_row()
	_option_row("Traffic", ["None", "Less", "High"], "traffic", "Other planes at the airports (passenger and free flights).  None: you have the sky to yourself.  Less: a few planes.  High: rows of planes wait to take off and land one after another - wait your turn, follow ATC, and watch for TRAFFIC alerts.")
	_option_row("Engine sound", AudioManager.SOUND_NAMES, "engine_sound", "Simple: the normal engine sound.  Louder: a higher, louder and wider jet whine that drags down slowly when you bring the thrust back. A safety limiter keeps it within what phone speakers can handle.")
	_option_row("Head movement", ["Off", "Normal", "Strong"], "head_motion", "In the cockpit your head moves like a real pilot's: pushed back on the takeoff run, a dip at touchdown, small bumps on the runway. Choose Off if it makes you uncomfortable.")
	_option_row("Look-around", ["Stay", "Return"], "glance_return", "Drag the windscreen to look around.  Return: like a pilot's glance, the view drifts back to straight ahead a moment after you let go.  Stay: it stays where you left it (double-tap to recentre).")
	_option_row("Panel lights", ["Night", "Dim", "Full"], "panel_light", "Brightness of the instrument panel and screens. Night or Dim is easier on the eyes in a dark room.")
	_option_row("Hand", ["Right-handed", "Left-handed"], "left_hand", "Left-handed: the stick goes on the right side of the panel and the thrust levers on the left.")
	_option_row("Graphics quality", GameState.QUALITY_NAMES, "quality", "Lite for older phones (fewer clouds, trees and effects, no shadows). High adds shadows and MSAA. Ultra: full resolution and the longest shadows, for the fastest phones. Chosen automatically at first start.")
	Graphics.apply()
	for opt in [["coach", "Coach: tell me every step (plain English)"], ["hand_hints", "Show me with a hand when I'm stuck"], ["landing_guide", "Landing guide card on every approach"], ["traffic_labels", "Labels on other aircraft and vehicles"], ["flight_guidance", "Flight director & sky-path hoops"], ["haptics", "Vibration (touchdown, stall, warnings)"]]:
		var cb2 := CheckButton.new()
		cb2.text = opt[1]
		cb2.button_pressed = GameState.settings.get(opt[0], true)
		var key2: String = opt[0]
		cb2.toggled.connect(func(v): GameState.settings[key2] = v; GameState.save_progress())
		_content.add_child(cb2)
	for opt in [["voice", "Voice callouts, instructor & ATC speech"], ["sound", "Engine & cockpit sounds"], ["invert_pitch", "Invert pitch (drag UP = nose up)"], ["auto_trim", "Auto-trim assist (recommended for beginners)"], ["steady_stick", "Steady stick: let go and the plane keeps flying straight"], ["easy_stick", "Easy stick (Beginner): stick position = climb/descent and turn; centre = hold height"], ["speed_helper", "Speed helper: after takeoff the thrust is set for you (no overspeed)"], ["unlock_all_planes", "Unlock all planes in the Hangar"], ["surprises", "Surprises on passenger flights (a go-around or an engine failure)"], ["show_guidance", "Green taxi guidance chevrons"]]:
		var cb := CheckButton.new()
		cb.text = opt[1]
		cb.button_pressed = GameState.settings.get(opt[0], false)
		var key: String = opt[0]
		cb.toggled.connect(func(v): GameState.settings[key] = v; GameState.save_progress())
		_content.add_child(cb)
	var hb := HBoxContainer.new()
	var l := Label.new()
	l.text = "Yoke sensitivity"
	l.custom_minimum_size = Vector2(300, 0)
	hb.add_child(l)
	var sl := HSlider.new()
	sl.min_value = 0.5
	sl.max_value = 1.5
	sl.step = 0.05
	sl.value = GameState.settings.sensitivity
	sl.custom_minimum_size = Vector2(400, 50)
	sl.value_changed.connect(func(v): GameState.settings.sensitivity = v; GameState.save_progress())
	hb.add_child(sl)
	_content.add_child(hb)
	var reset := Button.new()
	reset.text = "Reset all progress"
	reset.custom_minimum_size = Vector2(0, 70)
	# Two taps: the first one asks, the second one (within 5 s) erases.
	reset.pressed.connect(func():
		if not reset.has_meta("armed"):
			reset.set_meta("armed", true)
			reset.text = "Tap again to erase ALL progress (Full Pilot stays)"
			reset.add_theme_color_override("font_color", Color(1, 0.45, 0.35))
			get_tree().create_timer(5.0).timeout.connect(func():
				if is_instance_valid(reset):
					reset.remove_meta("armed")
					reset.text = "Reset all progress"
					reset.remove_theme_color_override("font_color"))
			return
		GameState.reset_progress()
		_update_rank()
		show_settings())
	_content.add_child(reset)


func _option_row(title: String, names: Array, key: String, help: String) -> void:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	var l := Label.new()
	l.text = title
	l.custom_minimum_size = Vector2(300, 0)
	hb.add_child(l)
	for i in names.size():
		var b := Button.new()
		b.text = names[i]
		b.toggle_mode = true
		b.button_pressed = int(GameState.settings.get(key, 1)) == i
		b.custom_minimum_size = Vector2(170, 64)
		var idx := i
		b.pressed.connect(func():
			GameState.settings[key] = idx
			GameState.save_progress()
			show_settings())
		hb.add_child(b)
	_content.add_child(hb)
	var h := Label.new()
	h.text = help
	h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	h.add_theme_font_size_override("font_size", 19)
	h.add_theme_color_override("font_color", Color(0.7, 0.72, 0.76))
	_content.add_child(h)


func _delay_row() -> void:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	var l := Label.new()
	l.text = "Hand appears after"
	l.custom_minimum_size = Vector2(300, 0)
	hb.add_child(l)
	for d in [2.0, 5.0, 8.0]:
		var b := Button.new()
		b.text = "%d sec" % int(d)
		b.toggle_mode = true
		b.button_pressed = is_equal_approx(float(GameState.settings.get("hint_delay", 2.0)), d)
		b.custom_minimum_size = Vector2(170, 64)
		var dd: float = d
		b.pressed.connect(func():
			GameState.settings.hint_delay = dd
			GameState.save_progress()
			show_settings())
		hb.add_child(b)
	_content.add_child(hb)


# --- Touch scrolling -------------------------------------------------------
# Godot's ScrollContainer only drags when the finger lands on something that
# lets the touch through; cards, buttons and toggles cover most of the list
# and swallowed it. So the menu handles drags itself, before the GUI sees them.
# Touch arrives as emulated mouse events (emulate_mouse_from_touch).

func _scroll_rect() -> Rect2:
	var r := _scroll.get_global_rect()
	var bar := _scroll.get_v_scroll_bar()
	if bar.visible:
		r.size.x -= bar.size.x + 4.0   # leave the scrollbar to itself
	return r


func _input(event: InputEvent) -> void:
	if _scroll == null or not _scroll.is_visible_in_tree():
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_press = _scroll_rect().has_point(event.position)
			_dragging = false
			if _press:
				_fling = 0.0
				_press_y = event.position.y
				_press_scroll = _scroll.scroll_vertical
				_scroll_f = _press_scroll
				_last_y = event.position.y
				_last_t = Time.get_ticks_usec()
		else:
			if _dragging:
				# A drag is not a tap: move the release away so the button the
				# finger ended on does not fire, but still resets its look.
				event.position = Vector2(-10000, -10000)
				event.global_position = event.position
				if Time.get_ticks_usec() - _last_t > 80000:
					_fling = 0.0   # finger rested before lifting: no glide
			_press = false
			_dragging = false
	elif event is InputEventMouseMotion and _press:
		var y: float = event.position.y
		if not _dragging and absf(y - _press_y) > DRAG_START_PX:
			_dragging = true
			_press_y = y   # no jump when the drag kicks in
			_press_scroll = _scroll.scroll_vertical
			# Let this one motion through, far away, so a pressed button sees
			# the finger "leave" and will not fire on release.
			event.position = Vector2(-10000, -10000)
			event.global_position = event.position
			_last_y = y
			_last_t = Time.get_ticks_usec()
			return
		if _dragging:
			var now := Time.get_ticks_usec()
			var dt := maxf((now - _last_t) / 1000000.0, 0.001)
			var v := -(y - _last_y) / dt
			_fling = lerpf(_fling, v, 0.5) if dt < 0.1 else v
			_last_y = y
			_last_t = now
			_scroll_f = _press_scroll - (y - _press_y)
			_scroll.scroll_vertical = int(round(_scroll_f))
			get_viewport().set_input_as_handled()
	elif (event is InputEventScreenDrag) and _dragging:
		get_viewport().set_input_as_handled()   # the built-in drag must not scroll too


## Glide after a flick (frame-rate independent) and restore the scroll after a rebuild.
func _scroll_step(dt: float) -> void:
	if _scroll == null:
		return
	if _keep_frames > 0:
		_keep_frames -= 1
		_scroll.scroll_vertical = _keep_scroll
		_scroll_f = _keep_scroll
		return
	if _press or absf(_fling) < 20.0:
		_fling = 0.0 if not _press else _fling
		return
	_scroll_f += _fling * minf(dt, 0.1)
	var top := _scroll.get_v_scroll_bar().max_value - _scroll.size.y
	if _scroll_f <= 0.0 or _scroll_f >= top:
		_scroll_f = clampf(_scroll_f, 0.0, maxf(top, 0.0))
		_fling = 0.0
	_scroll.scroll_vertical = int(round(_scroll_f))
	_fling *= exp(-3.5 * minf(dt, 0.1))
