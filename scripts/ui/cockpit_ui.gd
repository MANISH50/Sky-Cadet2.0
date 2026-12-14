class_name CockpitUI
extends CanvasLayer
## The flight deck UI: main instrument panel (PFD, ND, EWD), flight controls (yoke, rudder,
## thrust, flaps, gear, brakes), pop-up panels (overhead, pedestal, FCU, checklists, ATC),
## the flight instructor box with control highlighting, alerts, pause menu and debrief.

const PANEL_H := 400.0
const TOP_H := 74.0

var w   # Flight scene
var elevator := 0.0
var aileron := 0.0
var rudder := 0.0
var toe_brake := 0.0
var panel := ""            # open popup: "", overhead, pedestal, fcu, checklist, atc
var panel_hidden := false

var root: Control
var main_panel: Control
var top_bar: HBoxContainer
var popups := {}
var controls := {}         # highlight id -> Control
var yoke: YokePad
var rudder_lever: Lever
var throttle: Lever
var flaps: Lever
var speedbrake: Lever
var pfd: PFD
var nd: ND
var ewd: EWD
var instructor: PanelContainer
var instr_title: Label
var instr_text: RichTextLabel
var instr_next: Button
var instr_why: Button
var instr_doit: Button
var hand: HandHint
var _why_text := ""
var _instr_base := ""
var _why_open := false
var overlay: WeatherOverlay
var toast_label: Label
var _toast_t := 0.0
var replay_mode := false
var instr_progress: Label
var atc_strip: RichTextLabel
var atc_log: Array = []
var alert_label: Label
var master_warn: TouchButton
var master_caut: TouchButton
var cam_button: TouchButton
var rate_button: TouchButton
var atc_request: Button
var atc_text: RichTextLabel
var checklist_box: VBoxContainer
var checklist_tabs: HFlowContainer
var checklist_index := 0
var mission_strip: Label
var trip_label: Label
var landing_guide: LandingGuide
var highlight: HighlightOverlay
var pause_menu: PanelContainer
var debrief: PanelContainer
var panel_skin: PanelBg
var windscreen: WindscreenFx   # rain on the glass, wipers, low-sun glare
var crew_label: Label          # the first officer reading the checklist with you
var crew_check: Button
var crew_read: Button
var _read_idx := -1            # item being read (-1 = not reading)
var _outside := false          # outside camera views: panel folded away, controls dimmed
var _skin_night := -1.0
var dim: ColorRect
var callout_label: Label
var finish_button: Button
var _btns := {}            # id -> TouchButton for lit-state refresh
var _fcu_labels := {}
var _atc_flash := 0.0
var _callout_t := 0.0
var _theme: Theme

const CHECKLISTS := [
	{"name": "BEFORE START", "items": [
		["Battery", "ON", "s.battery"], ["Nav lights", "ON", "s.nav_lights"], ["APU", "AVAIL", "s.apu_running or s.both_engines_running"],
		["APU bleed", "ON", "s.apu_bleed or s.both_engines_running"], ["Fuel pumps", "ON", "s.fuel_pumps"],
		["Seat belts", "ON", "s.seatbelt_sign"], ["Start clearance", "OBTAINED", "w.atc_state != 'PARKED' and w.atc_state != 'CLEARANCE'"],
		["Beacon", "ON", "s.beacon"], ["Parking brake", "SET", "s.parking_brake or s.both_engines_running"]]},
	{"name": "AFTER START", "items": [
		["Both engines", "AVAIL", "s.both_engines_running"], ["Engine mode", "NORM", "not s.eng_mode_start"],
		["APU bleed", "OFF", "not s.apu_bleed"], ["APU master", "OFF", "not s.apu_master"],
		["Flaps", "SET (5)", "s.flaps_lever >= 1"], ["Taxi light", "ON", "s.taxi_lights"]]},
	{"name": "BEFORE TAKEOFF", "items": [
		["Takeoff clearance", "RECEIVED", "w.atc_state == 'TAKEOFF'"], ["Flaps", "5", "s.flaps_lever == 2"],
		["Transponder", "TA/RA", "s.transponder"], ["Autobrake", "MAX", "s.autobrake == 3"],
		["Spoilers", "ARMED", "s.spoilers_armed"], ["Strobe", "ON", "s.strobe"], ["Landing lights", "ON", "s.landing_lights"],
		["Parking brake", "RELEASED", "not s.parking_brake"]]},
	{"name": "AFTER TAKEOFF", "items": [
		["Gear", "UP", "not s.gear_down"], ["Flaps", "UP", "s.flaps_lever == 0"], ["Thrust", "CLIMB", "s.throttle < 0.9 or ap.athr_on"],
		["Spoilers", "DISARMED", "not s.spoilers_armed"], ["Autobrake", "OFF", "s.autobrake == 0"]]},
	{"name": "APPROACH", "items": [
		["Seat belts", "ON", "s.seatbelt_sign"], ["Landing lights", "ON", "s.landing_lights"], ["Approach clearance", "RECEIVED", "w.atc_state == 'APPROACH' or w.atc_state == 'LANDING'"],
		["APPR", "ARMED", "ap.appr_armed or not ap.ap_on"], ["Autobrake", "LO / MED", "s.autobrake == 1 or s.autobrake == 2"]]},
	{"name": "LANDING", "items": [
		["Gear", "DOWN - 3 GREEN", "f.gear_pos > 0.99"], ["Flaps", "30 (FULL)", "s.flaps_lever == 4"],
		["Spoilers", "ARMED", "s.spoilers_armed"], ["Landing clearance", "RECEIVED", "w.atc_state == 'LANDING' or w.atc_state == 'LANDED'"]]},
	{"name": "AFTER LANDING", "items": [
		["Spoilers", "DISARMED", "not s.spoilers_armed"], ["Flaps", "UP", "s.flaps_lever == 0"], ["Strobe", "OFF", "not s.strobe"],
		["Landing lights", "OFF", "not s.landing_lights"], ["Taxi light", "ON", "s.taxi_lights or w.shutting_down"], ["Taxi to the gate", "CLEARED", "w.atc_state == 'TAXI_IN' or w.atc_state == 'DONE' or w.shutting_down"]]},
	{"name": "PARKING & SHUTDOWN", "items": [
		["Parking brake", "SET", "s.parking_brake"], ["APU", "STARTED", "s.apu_running or not s.any_engine_running"],
		["Engine 1 fuel", "CUTOFF", "not s.eng1_fuel"], ["Engine 2 fuel", "CUTOFF", "not s.eng2_fuel"], ["Engines", "STOPPED", "s.engines_stopped"],
		["Beacon", "OFF", "not s.beacon"], ["Seat belts", "OFF", "not s.seatbelt_sign"], ["Fuel pumps", "OFF", "not s.fuel_pumps"],
		["Outside lights", "OFF", "not s.outside_lights_on"], ["Transponder", "STBY", "not s.transponder"],
		["APU master", "OFF", "not s.apu_master"], ["Battery", "OFF (cold & dark)", "not s.battery"]]},
]


func setup(flight) -> void:
	w = flight
	layer = 10
	_theme = _make_theme()
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = _theme
	add_child(root)
	windscreen = WindscreenFx.new()
	windscreen.w = w
	root.add_child(windscreen)
	_build_top_bar()
	_build_main_panel()
	_build_instructor()
	_build_atc_strip()
	_build_alerts()
	_build_overhead()
	_build_pedestal()
	_build_fcu()
	_build_checklist()
	_build_atc_popup()
	_build_pause_menu()
	_build_debrief()
	instructor.move_to_front()
	atc_strip.move_to_front()
	highlight = HighlightOverlay.new()
	highlight.ui = self
	highlight.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(highlight)
	overlay = WeatherOverlay.new()
	overlay.w = w
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(overlay)
	root.move_child(overlay, 0)
	toast_label = Label.new()
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.add_theme_font_size_override("font_size", 30)
	toast_label.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	toast_label.add_theme_constant_override("outline_size", 8)
	toast_label.add_theme_color_override("font_outline_color", Color.BLACK)
	toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hand = HandHint.new()
	hand.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(hand)
	toast_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	toast_label.offset_top = 160
	toast_label.offset_bottom = 210
	root.add_child(toast_label)
	get_viewport().size_changed.connect(_layout)
	_layout()


func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = int(round(24 * float(w.spec.get("ui_theme", {}).get("font_scale", 1.0)))) if w and w.spec else 24
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.07, 0.09, 0.93)
	sb.border_color = Color(0.35, 0.4, 0.48)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(14)
	t.set_stylebox("panel", "PanelContainer", sb)
	var bn := StyleBoxFlat.new()
	bn.bg_color = Color(0.16, 0.3, 0.52)
	bn.set_corner_radius_all(8)
	bn.set_content_margin_all(10)
	var bh := bn.duplicate()
	bh.bg_color = Color(0.22, 0.4, 0.68)
	var bp := bn.duplicate()
	bp.bg_color = Color(0.1, 0.2, 0.36)
	t.set_stylebox("normal", "Button", bn)
	t.set_stylebox("hover", "Button", bh)
	t.set_stylebox("pressed", "Button", bp)
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	var bd := bn.duplicate()
	bd.bg_color = Color(0.2, 0.2, 0.22)
	t.set_stylebox("disabled", "Button", bd)
	return t


# ============================================================ building blocks
func _tb(id: String, text: String, style := "push", sub := "", on_text := "") -> TouchButton:
	var b := TouchButton.new(text, style)
	b.sub_text = sub
	b.on_text = on_text
	if id != "":
		controls[id] = b
		_btns[id] = b
	return b


func _popup(name: String, title: String, width := 960.0) -> VBoxContainer:
	var pc := PanelContainer.new()
	pc.visible = false
	pc.custom_minimum_size = Vector2(width, 0)
	root.add_child(pc)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	pc.add_child(vb)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 16)
	vb.add_child(hb)
	var x := _tb("", "CLOSE", "key")
	x.custom_minimum_size = Vector2(110, 52)
	x.font_size = 18
	x.pressed.connect(func(): open_panel(""))
	hb.add_child(x)
	var l := Label.new()
	l.text = title
	l.add_theme_font_size_override("font_size", 26)
	l.add_theme_color_override("font_color", Color(0.6, 0.85, 1.0))
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(l)
	popups[name] = pc
	return vb


func _section(parent: Control, title: String) -> HBoxContainer:
	var vb := VBoxContainer.new()
	parent.add_child(vb)
	var l := Label.new()
	l.text = title
	l.add_theme_font_size_override("font_size", 18)
	l.add_theme_color_override("font_color", Color(0.75, 0.75, 0.75))
	vb.add_child(l)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	vb.add_child(hb)
	return hb


func open_panel(name: String) -> void:
	if panel == name:
		name = ""
	panel = name
	for k in popups:
		popups[k].visible = (k == name)
	if name == "checklist":
		_refresh_checklist()
	if name == "atc":
		_refresh_atc()
	_layout()


# ============================================================ top bar
func _build_top_bar() -> void:
	top_bar = HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 8)
	root.add_child(top_bar)
	var defs := [
		["btn.menu", "II", "Pause", func(): toggle_pause()],
		["btn.camera", "CAM", "Cockpit", func(): w.cycle_camera()],
		["btn.overhead", "OVHD", "panel", func(): open_panel("overhead")],
		["btn.pedestal", "PED", "engines", func(): open_panel("pedestal")],
		["btn.fcu", "FCU", "autopilot", func(): open_panel("fcu")],
		["btn.checklist", "CHKL", "checklist", func(): open_panel("checklist")],
		["btn.atc", "ATC", "radio", func(): open_panel("atc")],
		["btn.hide", "PANEL", "hide", func(): panel_hidden = not panel_hidden; _layout()],
		["btn.simrate", "SIM", "x1", func(): w.cycle_sim_rate()],
		["btn.rewind", "REW", "10 sec", func(): w.rewind(10.0)],
	]
	for d in defs:
		var b := _tb(d[0], d[1], "key", d[2])
		b.custom_minimum_size = Vector2(118, TOP_H - 8)
		b.font_size = 21
		b.pressed.connect(d[3])
		top_bar.add_child(b)
	cam_button = _btns["btn.camera"]
	rate_button = _btns["btn.simrate"]
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_bar.add_child(spacer)
	master_caut = _tb("btn.caution", "MASTER", "push", "CAUT")
	master_caut.lit_color = Color(1.0, 0.65, 0.0)
	master_caut.on_text = "CAUT"
	master_caut.custom_minimum_size = Vector2(120, TOP_H - 8)
	master_caut.pressed.connect(func(): w.silence_alerts())
	top_bar.add_child(master_caut)
	master_warn = _tb("btn.warning", "MASTER", "push", "WARN")
	master_warn.lit_color = Color(1.0, 0.15, 0.1)
	master_warn.on_text = "WARN"
	master_warn.custom_minimum_size = Vector2(120, TOP_H - 8)
	master_warn.pressed.connect(func(): w.silence_alerts())
	top_bar.add_child(master_warn)


# ============================================================ main panel
func _build_main_panel() -> void:
	main_panel = Control.new()
	main_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(main_panel)
	var bg := ColorRect.new()
	bg.name = "Bg"
	var deck: Dictionary = w.spec.get("flight_deck", {})
	PanelSkin.setup(deck, 0.0)
	bg.color = PanelSkin.paint()
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	main_panel.add_child(bg)
	panel_skin = PanelBg.new()
	panel_skin.name = "Skin"
	bg.add_child(panel_skin)
	yoke = YokePad.new()
	yoke.control = str(deck.get("control", "yoke"))
	controls["yoke"] = yoke
	main_panel.add_child(yoke)
	rudder_lever = Lever.new("STEER (on the ground)")
	rudder_lever.horizontal = true
	rudder_lever.spring_center = true
	controls["rudder"] = rudder_lever
	main_panel.add_child(rudder_lever)
	pfd = PFD.new()
	pfd.w = w
	controls["pfd"] = pfd
	main_panel.add_child(pfd)
	nd = ND.new()
	nd.w = w
	controls["nd"] = nd
	main_panel.add_child(nd)
	ewd = EWD.new()
	ewd.w = w
	controls["ewd"] = ewd
	main_panel.add_child(ewd)
	throttle = Lever.new(str(deck.get("thrust_name", "THRUST")))
	throttle.kind = "thrust"
	var tl: Array = deck.get("thrust_labels", ["IDLE", "CL", "FLX", "TOGA"])
	throttle.detents = [{"v": 0.0, "label": tl[0]}, {"v": 0.82, "label": tl[1]}, {"v": 0.92, "label": tl[2]}, {"v": 1.0, "label": tl[3]}]
	throttle.changed.connect(func(v): w.on_throttle_moved(v))
	controls["throttle"] = throttle
	main_panel.add_child(throttle)
	flaps = Lever.new("FLAPS")
	flaps.kind = "flap"
	flaps.snap_detents = true
	flaps.detents = [{"v": 0.0, "label": "0"}, {"v": 0.25, "label": "1"}, {"v": 0.5, "label": "5"}, {"v": 0.75, "label": "15"}, {"v": 1.0, "label": "30"}]
	flaps.changed.connect(func(v): w.sys.flaps_lever = int(roundf(v * 4.0)))
	controls["flaps"] = flaps
	main_panel.add_child(flaps)
	speedbrake = Lever.new("SPD BRK")
	speedbrake.kind = "spdbrk"
	speedbrake.detents = [{"v": 0.0, "label": "RET"}, {"v": 0.5, "label": "1/2"}, {"v": 1.0, "label": "FULL"}]
	speedbrake.changed.connect(func(v): w.sys.speedbrake = v)
	controls["speedbrake"] = speedbrake
	main_panel.add_child(speedbrake)
	var gear := _tb("gear", "GEAR", "key", "DOWN")
	gear.lit_color = Color(0.25, 1.0, 0.45)
	gear.pressed.connect(func(): w.toggle_gear())
	main_panel.add_child(gear)
	var rev := _tb("rev", "REV", "key", "reverse")
	rev.lit_color = Color(1.0, 0.65, 0.0)
	rev.pressed.connect(func(): w.toggle_reverse())
	main_panel.add_child(rev)
	var brakes := _tb("brakes", "BRAKES", "hold", "hold")
	brakes.lit_color = Color(1.0, 0.65, 0.0)
	brakes.held.connect(func(d): toe_brake = 1.0 if d else 0.0; brakes.set_lit(d))
	main_panel.add_child(brakes)
	var pbrake := _tb("pbrake", "PARK BRK", "key", "")
	pbrake.lit_color = Color(1.0, 0.25, 0.2)
	pbrake.pressed.connect(func(): w.sys.parking_brake = not w.sys.parking_brake)
	main_panel.add_child(pbrake)
	for t in [["trim_up", "TRIM", "nose dn", -1.0], ["trim_dn", "TRIM", "nose up", 1.0]]:
		var tb := _tb(t[0], t[1], "hold", t[2])
		var dir: float = t[3]
		tb.held.connect(func(d): w.trim_input = dir if d else 0.0)
		main_panel.add_child(tb)
	finish_button = Button.new()
	finish_button.text = "FINISH FLIGHT"
	finish_button.visible = false
	finish_button.pressed.connect(func(): w.finish_flight(false))
	root.add_child(finish_button)


## Wide-body "Wide" cockpit: PFD and ND 25% wider on long phone screens (falls back to square).
func wide_display_factor(vs: Vector2) -> float:
	if w == null or w.spec == null or str(w.spec.get("ui_theme", {}).get("name", "")) != "Wide":
		return 1.0
	return 1.25 if vs.x / maxf(1.0, vs.y) >= 1.9 else 1.0


func _layout() -> void:
	if root == null:
		return
	var vs := root.get_viewport_rect().size
	if w and w.camera:
		w.camera.panel_px = 0.0 if panel_hidden else PANEL_H
		w.camera.top_px = TOP_H
	top_bar.position = Vector2(8, 4)
	top_bar.size = Vector2(vs.x - 16, TOP_H - 8)
	var ph := PANEL_H if not panel_hidden else 0.0
	main_panel.visible = true
	main_panel.position = Vector2(0, vs.y - PANEL_H)
	main_panel.size = Vector2(vs.x, PANEL_H)
	var bg := main_panel.get_node("Bg") as ColorRect
	bg.size = main_panel.size
	var pad := 8.0
	var extra := maxf(0.0, vs.x - 1920.0)
	var x := pad
	var yoke_w := 330.0 + extra * 0.15
	yoke.position = Vector2(x, pad)
	yoke.size = Vector2(yoke_w, PANEL_H - 100)
	rudder_lever.position = Vector2(x, PANEL_H - 88)
	rudder_lever.size = Vector2(yoke_w, 80)
	x += yoke_w + pad
	var disp := PANEL_H - 2 * pad
	var dk := wide_display_factor(vs)
	for d in [pfd, nd]:
		d.position = Vector2(x, pad)
		d.size = Vector2(disp * dk, disp)
		x += disp * dk + pad
	ewd.position = Vector2(x, pad)
	ewd.size = Vector2(disp * 0.9, disp)
	x += disp * 0.9 + pad
	var right_w := vs.x - x - pad
	throttle.position = Vector2(x, pad)
	throttle.size = Vector2(minf(150.0, right_w * 0.3), disp)
	x += throttle.size.x + pad
	flaps.position = Vector2(x, pad)
	flaps.size = Vector2(minf(110.0, right_w * 0.22), disp * 0.62)
	speedbrake.position = Vector2(x, pad + disp * 0.62 + pad)
	speedbrake.size = Vector2(flaps.size.x, disp * 0.38 - pad)
	x += flaps.size.x + pad
	var col_w := vs.x - x - pad
	var bh := (disp - 4 * pad) / 5.0
	var ids := ["gear", "rev", "brakes", "pbrake"]
	for i in ids.size():
		var b: Control = controls[ids[i]]
		b.position = Vector2(x, pad + i * (bh + pad))
		b.size = Vector2(col_w, bh)
	var tu: Control = controls["trim_up"]
	var td: Control = controls["trim_dn"]
	tu.position = Vector2(x, pad + 4 * (bh + pad))
	tu.size = Vector2(col_w / 2.0 - 4, bh)
	td.position = Vector2(x + col_w / 2.0 + 4, pad + 4 * (bh + pad))
	td.size = Vector2(col_w / 2.0 - 4, bh)
	# Left-handed: mirror the whole panel (stick on the right, thrust on the left).
	if int(GameState.settings.get("left_hand", 0)) == 1:
		for c in [yoke, rudder_lever, pfd, nd, ewd, throttle, flaps, speedbrake, controls["gear"], controls["rev"], controls["brakes"], controls["pbrake"], tu, td]:
			(c as Control).position.x = vs.x - (c as Control).position.x - (c as Control).size.x
	var pl: float = [0.55, 0.75, 1.0][clampi(int(GameState.settings.get("panel_light", 2)), 0, 2)]
	for d in [pfd, nd, ewd]:
		d.self_modulate = Color(pl, pl, pl)
	windscreen.position = Vector2.ZERO
	windscreen.size = vs
	windscreen.band = Rect2(0, TOP_H, vs.x, vs.y - TOP_H - (0.0 if panel_hidden else PANEL_H))
	# Hide the instrument displays (not the controls) when the panel is collapsed.
	for d in [pfd, nd, ewd]:
		d.visible = not (panel_hidden or _outside)
	bg.visible = not (panel_hidden or _outside)
	panel_skin.size = bg.size
	panel_skin.displays = [pfd, nd, ewd]
	panel_skin.queue_redraw()
	# Popups: centred in the space above the panel.
	var avail_top := TOP_H + 4
	var avail_h := vs.y - PANEL_H - avail_top - 6
	for k in popups:
		var pc: PanelContainer = popups[k]
		pc.reset_size()
		var sz := pc.get_combined_minimum_size()
		pc.size = Vector2(minf(sz.x, vs.x - 20), minf(sz.y, avail_h))
		pc.position = Vector2(10, avail_top + maxf(0.0, (avail_h - pc.size.y) / 2.0))
	# Instructor box top-right of the windscreen area (narrower when a panel is open beside it).
	var instr_w := minf(820.0, vs.x * 0.45)
	if panel != "" and popups.has(panel):
		instr_w = clampf(vs.x - popups[panel].size.x - 34.0, 420.0, instr_w)
	instr_text.custom_minimum_size.x = instr_w - 40.0
	check_label.custom_minimum_size.x = instr_w - 40.0
	instructor.size = Vector2(instr_w, 0)
	instructor.reset_size()
	instructor.position = Vector2(vs.x - instructor.size.x - 12, TOP_H + 6)
	atc_strip.position = Vector2(12, TOP_H + 6)
	atc_strip.size = Vector2(minf(820.0, vs.x * 0.45), 170)
	mission_strip.reset_size()
	mission_strip.position = Vector2(12, vs.y - PANEL_H - 44)
	trip_label.reset_size()
	trip_label.position = Vector2(12, vs.y - PANEL_H - 44 - trip_label.get_combined_minimum_size().y - 6)
	alert_label.position = Vector2(vs.x * 0.25, vs.y - PANEL_H - 150)
	alert_label.size = Vector2(vs.x * 0.5, 60)
	callout_label.reset_size()
	callout_label.position = Vector2((vs.x - callout_label.get_combined_minimum_size().x) * 0.5, vs.y * 0.3)
	finish_button.position = Vector2(vs.x - 320, vs.y - PANEL_H - 80)
	finish_button.size = Vector2(300, 66)
	for p in [pause_menu, debrief]:
		p.reset_size()
		p.position = (vs - p.size) / 2.0


# ============================================================ instructor
func _build_instructor() -> void:
	instructor = PanelContainer.new()
	instructor.visible = false
	root.add_child(instructor)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	instructor.add_child(vb)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 18)   # keep "Start" and "2 / 27" apart
	vb.add_child(hb)
	instr_title = Label.new()
	instr_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	instr_title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3))
	instr_title.add_theme_font_size_override("font_size", 22)
	instr_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(instr_title)
	instr_progress = Label.new()
	instr_progress.add_theme_font_size_override("font_size", 20)
	instr_progress.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	hb.add_child(instr_progress)
	# Look back at earlier instructions.
	hist_back = Button.new()
	hist_back.text = "<  BACK"
	hist_back.custom_minimum_size = Vector2(130, 48)
	hist_back.tooltip_text = "Read the earlier instruction again"
	hist_back.pressed.connect(func(): _browse(-1))
	hb.add_child(hist_back)
	hist_fwd = Button.new()
	hist_fwd.text = "NOW  >"
	hist_fwd.custom_minimum_size = Vector2(130, 48)
	hist_fwd.pressed.connect(func(): _browse(1))
	hist_fwd.visible = false
	hb.add_child(hist_fwd)
	instr_text = RichTextLabel.new()
	instr_text.bbcode_enabled = true
	instr_text.fit_content = true
	instr_text.scroll_active = false
	instr_text.add_theme_font_size_override("normal_font_size", 28)
	instr_text.add_theme_font_size_override("bold_font_size", 28)
	instr_text.custom_minimum_size = Vector2(760, 0)
	instr_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(instr_text)
	# Live "how am I doing" line (Flying School).
	check_label = RichTextLabel.new()
	check_label.bbcode_enabled = true
	check_label.fit_content = true
	check_label.scroll_active = false
	check_label.add_theme_font_size_override("normal_font_size", 26)
	check_label.add_theme_font_size_override("bold_font_size", 26)
	check_label.add_theme_color_override("default_color", Color(0.55, 0.9, 1.0))
	check_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	check_label.visible = false
	# Same width as the instruction text: a wrapped fit_content label with no width
	# measures one word per line and stretched the box down over the panel.
	check_label.custom_minimum_size = Vector2(760, 0)
	vb.add_child(check_label)
	# Wait timer: countdown text + bar.
	timer_box = HBoxContainer.new()
	timer_box.add_theme_constant_override("separation", 12)
	timer_box.visible = false
	vb.add_child(timer_box)
	timer_label = Label.new()
	timer_label.add_theme_font_size_override("font_size", 26)
	timer_label.add_theme_color_override("font_color", Color(0.55, 0.9, 1.0))
	timer_label.custom_minimum_size = Vector2(230, 0)
	timer_box.add_child(timer_label)
	timer_bar = ProgressBar.new()
	timer_bar.min_value = 0.0
	timer_bar.max_value = 1.0
	timer_bar.show_percentage = false
	timer_bar.custom_minimum_size = Vector2(0, 26)
	timer_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	timer_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.2, 0.7, 1.0)
	fill.set_corner_radius_all(6)
	var bgs := StyleBoxFlat.new()
	bgs.bg_color = Color(0.15, 0.18, 0.22)
	bgs.set_corner_radius_all(6)
	timer_bar.add_theme_stylebox_override("fill", fill)
	timer_bar.add_theme_stylebox_override("background", bgs)
	timer_box.add_child(timer_bar)
	instr_next = Button.new()
	instr_next.text = "NEXT  >"
	instr_next.custom_minimum_size = Vector2(220, 60)
	instr_next.size_flags_horizontal = Control.SIZE_SHRINK_END
	instr_next.pressed.connect(func(): w.lesson_next())
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 14)
	vb.add_child(row)
	instr_why = Button.new()
	instr_why.text = "WHY?"
	instr_why.custom_minimum_size = Vector2(150, 60)
	instr_why.pressed.connect(func():
		_why_open = not _why_open
		_refresh_instr_text())
	instr_doit = Button.new()
	instr_doit.text = "DO IT FOR ME"
	instr_doit.custom_minimum_size = Vector2(230, 60)
	instr_doit.visible = false
	var dsb := StyleBoxFlat.new()
	dsb.bg_color = Color(0.15, 0.55, 0.3)
	dsb.set_corner_radius_all(8)
	dsb.set_content_margin_all(10)
	instr_doit.add_theme_stylebox_override("normal", dsb)
	instr_doit.pressed.connect(func(): w.coach_do_current())
	row.add_child(instr_doit)
	row.add_child(instr_why)
	row.add_child(instr_next)


func show_instruction(title: String, text: String, step_no: int, total: int, needs_next: bool, why := "", header := "FLIGHT INSTRUCTOR", urgent := false, hl := "") -> void:
	# Remember what was said so the player can read it again with BACK.
	var entry := {"title": title, "text": text, "step_no": step_no, "total": total, "needs_next": needs_next, "why": why, "header": header, "hl": hl}
	if history.is_empty() or history[history.size() - 1].text != text:
		history.append(entry)
		if history.size() > 20:
			history.pop_front()
	_live_highlight = hl
	if browse_index >= 0 and not urgent:
		hist_back.disabled = browse_index <= 0
		return   # keep showing the earlier step; the live one is waiting
	browse_index = -1
	_show_entry(entry, false)


func _show_entry(entry: Dictionary, old: bool) -> void:
	var title: String = entry.title
	var text: String = entry.text
	var step_no: int = entry.step_no
	var total: int = entry.total
	var needs_next: bool = entry.needs_next and not old
	var why: String = entry.why
	var header: String = entry.header
	highlight.target_id = entry.hl
	if old:
		header = "EARLIER STEP  (%d of %d)" % [browse_index + 1, history.size()]
		text = "[color=#a0a8b0]%s[/color]\n[color=#7dff9a]✓ already shown - tap NOW > to go back to the current step[/color]" % text
	hist_back.disabled = (browse_index if old else history.size() - 1) <= 0
	hist_fwd.visible = old
	instructor.visible = true
	instr_title.text = header + ("  ·  " + title if title != "" else "")
	instr_progress.text = "%d / %d" % [step_no, total] if total > 1 else ""
	_instr_base = text
	_why_text = why
	_why_open = false
	instr_why.visible = why != ""
	_refresh_instr_text()
	instr_next.visible = needs_next
	instr_next.text = "NEXT  >" if step_no < total else ("GOT IT" if total <= 1 else "FINISH")
	instructor.reset_size()
	call_deferred("_layout")


func _refresh_instr_text() -> void:
	var t := _instr_base
	if _why_open and _why_text != "":
		t += "\n[color=#8fd3ff][i]Why: " + _why_text + "[/i][/color]"
	instr_text.text = t
	instr_why.text = "HIDE" if _why_open else "WHY?"
	instructor.reset_size()
	call_deferred("_layout")


var history: Array = []
var browse_index := -1          # -1 = showing the live step
var _browse_t := 0.0
var _live_highlight := ""
var hist_back: Button
var hist_fwd: Button
var timer_box: HBoxContainer
var timer_label: Label
var timer_bar: ProgressBar


func _browse(dirn: int) -> void:
	if history.is_empty():
		return
	if browse_index < 0:
		if dirn > 0:
			return
		browse_index = history.size() - 1
	browse_index += dirn
	_browse_t = 0.0
	if browse_index >= history.size() - 1 or browse_index < 0:
		browse_index = -1
		_show_entry(history[history.size() - 1], false)
		return
	_show_entry(history[browse_index], true)


func set_live_highlight(id: String) -> void:
	_live_highlight = id
	if browse_index < 0:
		highlight.target_id = id


## Countdown for waits: seconds < 0 hides it.
func set_timer(seconds: float, fraction: float, label := "Wait") -> void:
	if seconds < 0.0 or browse_index >= 0:
		if timer_box.visible:
			timer_box.visible = false
			instructor.reset_size()
			call_deferred("_layout")
		return
	var s := int(ceil(seconds))
	timer_label.text = "%s  %d:%02d" % [label, s / 60, s % 60] if s > 0 else "Almost done..."
	timer_bar.value = clampf(fraction, 0.0, 1.0)
	if not timer_box.visible:
		timer_box.visible = true
		instructor.reset_size()
		call_deferred("_layout")


var check_label: RichTextLabel


## Live check line under the instruction ("" hides it).
func set_check(text: String) -> void:
	var on := text != "" and browse_index < 0
	if on:
		if check_label.text != text:
			var relayout := check_label.text.count("\n") != text.count("\n")
			check_label.text = text
			if relayout and check_label.visible:
				instructor.reset_size()
				call_deferred("_layout")
	if check_label.visible != on:
		check_label.visible = on
		instructor.reset_size()
		call_deferred("_layout")


## Green tick when a step is completed.
func done_tick() -> void:
	toast_label.add_theme_color_override("font_color", Color(0.4, 1.0, 0.5))
	toast("✓  Done!")
	_toast_t = 1.5


func set_doit(on: bool) -> void:
	if instr_doit.visible != on:
		instr_doit.visible = on
		instructor.reset_size()
		call_deferred("_layout")


func toast(text: String) -> void:
	toast_label.text = text
	# Keep the toast clear of the instructor / coach box at the top right.
	toast_label.offset_right = -(instructor.size.x + 24.0) if instructor.visible else 0.0
	_toast_t = 3.5


var review_panel: FlightReview

## After-flight review over the debrief.
func open_review() -> void:
	if review_panel == null:
		review_panel = FlightReview.new()
		root.add_child(review_panel)
	review_panel.open(w)


func hide_debrief() -> void:
	debrief.visible = false
	dim.visible = false
	highlight.visible = true


## Hide everything but the replay overlay while the landing replay plays.
func set_replay_mode(on: bool) -> void:
	replay_mode = on
	top_bar.visible = not on
	main_panel.visible = not on
	debrief.visible = not on and w.finished
	dim.visible = not on and w.finished
	atc_strip.visible = false
	mission_strip.visible = not on
	trip_label.visible = not on
	overlay.visible = not on


func hide_instruction() -> void:
	instructor.visible = false


# ============================================================ ATC + alerts
## Dark smoked-glass data block (no outlined game text over the windscreen).
func _glass_box() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.02, 0.025, 0.03, 0.62)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	sb.border_color = Color(1, 1, 1, 0.06)
	sb.set_border_width_all(1)
	return sb


func _build_atc_strip() -> void:
	atc_strip = RichTextLabel.new()
	atc_strip.bbcode_enabled = true
	atc_strip.scroll_active = false
	atc_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	atc_strip.add_theme_font_size_override("normal_font_size", 21)
	atc_strip.add_theme_constant_override("outline_size", 6)
	atc_strip.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	root.add_child(atc_strip)
	mission_strip = Label.new()
	mission_strip.add_theme_font_size_override("font_size", 20)
	mission_strip.add_theme_color_override("font_color", Color(0.55, 0.95, 0.6))
	mission_strip.add_theme_stylebox_override("normal", _glass_box())
	root.add_child(mission_strip)
	# Where we are in the trip: "CRUISE · 38 km to Harbour Field · start going down in 14 km".
	trip_label = Label.new()
	trip_label.add_theme_font_size_override("font_size", 20)
	trip_label.add_theme_color_override("font_color", Color(0.6, 0.9, 1.0))
	trip_label.add_theme_stylebox_override("normal", _glass_box())
	trip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(trip_label)
	# Landing guide card (passenger and free flights): steps and numbers on every approach.
	landing_guide = LandingGuide.new()
	root.add_child(landing_guide)


func add_atc(station: String, text: String, is_pilot: bool) -> void:
	var line := ""
	if is_pilot:
		line = "[color=#9ad0ff]YOU:[/color] " + text
	elif station == "":
		line = text
	else:
		line = "[color=#7dff9a]%s:[/color] %s" % [station.to_upper(), text]
	atc_log.append(line)
	if atc_log.size() > 12:
		atc_log.pop_front()
	_atc_flash = 14.0
	_refresh_atc()


func _build_alerts() -> void:
	alert_label = Label.new()
	alert_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	alert_label.add_theme_font_size_override("font_size", 38)
	alert_label.add_theme_constant_override("outline_size", 8)
	alert_label.add_theme_color_override("font_outline_color", Color.BLACK)
	alert_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(alert_label)
	callout_label = Label.new()
	callout_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	callout_label.add_theme_font_size_override("font_size", 30)
	callout_label.add_theme_color_override("font_color", Color(1.0, 0.78, 0.3))
	callout_label.add_theme_stylebox_override("normal", _glass_box())
	callout_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(callout_label)


func show_callout(text: String) -> void:
	if debrief.visible or w.crash_seq or w.monitor.crash_reason != "":
		return   # nothing on top of the accident report / debrief
	callout_label.text = text.to_upper()
	_callout_t = 2.0


# ============================================================ overhead panel
func _build_overhead() -> void:
	var vb := _popup("overhead", "OVERHEAD PANEL")
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 34)
	grid.add_theme_constant_override("v_separation", 12)
	vb.add_child(grid)
	var s := _section(grid, "ELEC")
	_ovh(s, "ovh.battery", "BAT", "OFF", "ON", func(): w.sys.battery = not w.sys.battery)
	s = _section(grid, "APU")
	_ovh(s, "ovh.apu_master", "MASTER", "", "ON", func(): w.sys.apu_master = not w.sys.apu_master)
	_ovh(s, "ovh.apu_start", "START", "", "ON", func(): if w.sys.apu_master and w.sys.battery: w.sys.apu_start = true)
	s = _section(grid, "AIR")
	_ovh(s, "ovh.apu_bleed", "APU BLEED", "", "ON", func(): w.sys.apu_bleed = not w.sys.apu_bleed)
	s = _section(grid, "FUEL")
	_ovh(s, "ovh.fuel_pumps", "PUMPS", "OFF", "ON", func(): w.sys.fuel_pumps = not w.sys.fuel_pumps)
	s = _section(grid, "SIGNS")
	_ovh(s, "ovh.seatbelt", "SEAT BELTS", "OFF", "ON", func(): w.toggle_seatbelts())
	s = _section(grid, "CABIN")
	var pa := _ovh(s, "ovh.pa", "PA", "", "SENT", func(): w.make_pa())
	pa.lit_color = Color(0.4, 0.8, 1.0)
	_ovh(s, "ovh.visor", "SUN VISOR", "UP", "DOWN", func(): w.visual.visor_down = not w.visual.visor_down)
	s = _section(vb, "EXTERIOR LIGHTS")
	_ovh(s, "ovh.beacon", "BEACON", "OFF", "ON", func(): w.sys.beacon = not w.sys.beacon)
	_ovh(s, "ovh.nav", "NAV & LOGO", "OFF", "ON", func(): w.sys.nav_lights = not w.sys.nav_lights)
	_ovh(s, "ovh.strobe", "STROBE", "OFF", "ON", func(): w.sys.strobe = not w.sys.strobe)
	_ovh(s, "ovh.landing", "LAND", "OFF", "ON", func(): w.sys.landing_lights = not w.sys.landing_lights)
	_ovh(s, "ovh.taxi", "TAXI", "OFF", "ON", func(): w.sys.taxi_lights = not w.sys.taxi_lights)


func _ovh(parent: Control, id: String, text: String, off_text: String, on_text: String, cb: Callable) -> TouchButton:
	var b := _tb(id, text, "push", off_text, on_text)
	b.custom_minimum_size = Vector2(150, 96)
	b.font_size = 20
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


# ============================================================ pedestal
func _build_pedestal() -> void:
	var vb := _popup("pedestal", "PEDESTAL")
	var s := _section(vb, "ENGINE START")
	_ovh(s, "ped.eng_mode", "ENG MODE", "NORM", "IGN/START", func(): w.sys.eng_mode_start = not w.sys.eng_mode_start)
	_ovh(s, "ped.eng1_start", "ENG 1", "START", "START", func(): w.press_engine_start(0))
	_ovh(s, "ped.eng2_start", "ENG 2", "START", "START", func(): w.press_engine_start(1))
	var f1 := _ovh(s, "ped.eng1_fuel", "ENG 1 FUEL", "CUTOFF", "RUN", func(): w.sys.engines[0].fuel = not w.sys.engines[0].fuel)
	var f2 := _ovh(s, "ped.eng2_fuel", "ENG 2 FUEL", "CUTOFF", "RUN", func(): w.sys.engines[1].fuel = not w.sys.engines[1].fuel)
	f1.custom_minimum_size.x = 170
	f2.custom_minimum_size.x = 170
	s = _section(vb, "TRANSPONDER · BRAKES · SPOILERS")
	_ovh(s, "ped.xpdr", "XPDR", "STBY", "TA/RA", func(): w.sys.transponder = not w.sys.transponder)
	var ab := _ovh(s, "ped.autobrake", "AUTOBRAKE", "OFF", "", func(): w.sys.cycle_autobrake())
	ab.custom_minimum_size.x = 170
	_ovh(s, "ped.spoilers", "GND SPLR", "", "ARMED", func(): w.sys.spoilers_armed = not w.sys.spoilers_armed)
	_ovh(s, "ped.pbrake", "PARK BRK", "OFF", "SET", func(): w.sys.parking_brake = not w.sys.parking_brake)


# ============================================================ FCU (autopilot)
func _build_fcu() -> void:
	var vb := _popup("fcu", "FCU - AUTOPILOT", 1100)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 14)
	vb.add_child(hb)
	_fcu_knob(hb, "fcu.spd", "SPD", "spd_sel", [-10, -1, 1, 10], 100, 350)
	_fcu_knob(hb, "fcu.hdg", "HDG", "hdg_sel", [-10, -1, 1, 10], 0, 360)
	_fcu_knob(hb, "fcu.alt", "ALT", "alt_sel", [-1000, -100, 100, 1000], 0, 39000)
	_fcu_knob(hb, "fcu.vs", "V/S", "vs_sel", [-500, -100, 100, 500], -4000, 4000)
	var s := _section(vb, "MODES")
	_ovh(s, "fcu.ap", "AP 1", "", "ON", func(): w.toggle_ap())
	_ovh(s, "fcu.athr", "A/THR", "", "ON", func(): w.toggle_athr())
	_ovh(s, "fcu.appr", "APPR", "", "ARM", func(): w.ap.appr_armed = not w.ap.appr_armed)
	_ovh(s, "fcu.nav", "NAV", "HDG", "NAV", func(): w.ap.lateral_mode = "HDG" if w.ap.lateral_mode == "NAV" else "NAV")
	_ovh(s, "fcu.vsmode", "V/S MODE", "", "ON", func(): w.ap.vertical_mode = "ALT" if w.ap.vertical_mode == "VS" else "VS")


func _fcu_knob(parent: Control, id: String, title: String, prop: String, steps: Array, lo: int, hi: int) -> void:
	var vb := VBoxContainer.new()
	parent.add_child(vb)
	controls[id] = vb
	var l := Label.new()
	l.text = title
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_color_override("font_color", Color(0.75, 0.75, 0.75))
	vb.add_child(l)
	var val := Label.new()
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	val.add_theme_font_size_override("font_size", 40)
	val.add_theme_color_override("font_color", Color(1.0, 0.75, 0.2))
	vb.add_child(val)
	_fcu_labels[prop] = val
	var hb := HBoxContainer.new()
	vb.add_child(hb)
	for st in steps:
		var b := _tb("", ("+" if st > 0 else "") + str(st), "key")
		b.custom_minimum_size = Vector2(64, 66)
		b.font_size = 18
		var step: int = st
		b.pressed.connect(func():
			var v: float = w.ap.get(prop) + step
			if prop == "hdg_sel":
				v = fposmod(v, 360.0)
			w.ap.set(prop, clampf(v, lo, hi)))
		hb.add_child(b)


# ============================================================ checklist
func _build_checklist() -> void:
	var vb := _popup("checklist", "CHECKLISTS  (auto-ticked)", 1000)
	checklist_tabs = HFlowContainer.new()
	vb.add_child(checklist_tabs)
	for i in CHECKLISTS.size():
		var b := Button.new()
		b.text = CHECKLISTS[i].name
		b.add_theme_font_size_override("font_size", 17)
		var idx := i
		b.pressed.connect(func(): checklist_index = idx; _read_idx = -1; crew_check.visible = false; crew_read.visible = true; crew_label.text = ""; _refresh_checklist())
		checklist_tabs.add_child(b)
	checklist_box = VBoxContainer.new()
	vb.add_child(checklist_box)
	# Read it together: the first officer calls each item, you check it and answer.
	var crew := HBoxContainer.new()
	crew.add_theme_constant_override("separation", 14)
	crew_read = Button.new()
	crew_read.text = "READ WITH FO"
	crew_read.custom_minimum_size = Vector2(220, 64)
	crew_read.pressed.connect(start_crew_read)
	crew.add_child(crew_read)
	crew_check = Button.new()
	crew_check.text = "CHECKED"
	crew_check.custom_minimum_size = Vector2(200, 64)
	crew_check.visible = false
	crew_check.pressed.connect(crew_answer)
	crew.add_child(crew_check)
	crew_label = Label.new()
	crew_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	crew_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	crew_label.custom_minimum_size = Vector2(500, 0)
	crew_label.add_theme_color_override("font_color", Color(0.6, 0.85, 1.0))
	crew_label.add_theme_font_size_override("font_size", 22)
	crew.add_child(crew_label)
	vb.add_child(crew)
	crew.visible = int(GameState.settings.get("crew_checklists", 1)) == 1


## The first officer reads the open checklist: a challenge for each item ("Flaps?"), and you
## answer with CHECKED once the item really is done - like a real two-pilot crew.
func start_crew_read() -> void:
	_read_idx = 0
	crew_check.visible = true
	crew_read.visible = false
	_crew_challenge()


func _crew_challenge() -> void:
	var cl: Dictionary = CHECKLISTS[checklist_index]
	if _read_idx >= cl.items.size():
		var done := "%s checklist complete." % cl.name.capitalize()
		crew_label.text = "FO: " + done
		w.audio.say(done)
		_read_idx = -1
		crew_check.visible = false
		crew_read.visible = true
		return
	var item: Array = cl.items[_read_idx]
	crew_label.text = "FO: %s?" % item[0]
	w.audio.say("%s?" % item[0])


func crew_answer() -> void:
	if _read_idx < 0:
		return
	var cl: Dictionary = CHECKLISTS[checklist_index]
	var item: Array = cl.items[_read_idx]
	if w.eval_condition(item[2]):
		w.audio.chime("click")
		crew_label.text = "YOU: %s." % item[1].capitalize()
		_read_idx += 1
		get_tree().create_timer(0.9).timeout.connect(func(): if _read_idx >= 0: _crew_challenge())
	else:
		var t := "%s is not %s yet." % [item[0], item[1].to_lower()]
		crew_label.text = "FO: " + t
		w.audio.say(t)


func _refresh_checklist() -> void:
	for c in checklist_box.get_children():
		c.queue_free()
	var cl: Dictionary = CHECKLISTS[checklist_index]
	for item in cl.items:
		var hb := HBoxContainer.new()
		var ok: bool = w.eval_condition(item[2])
		var l1 := Label.new()
		l1.text = ("[x]  " if ok else "[  ]  ") + item[0]
		l1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l1.add_theme_color_override("font_color", Color(0.3, 1.0, 0.45) if ok else Color(0.9, 0.9, 0.9))
		var l2 := Label.new()
		l2.text = item[1]
		l2.add_theme_color_override("font_color", Color(0.3, 1.0, 0.45) if ok else Color(0.4, 0.85, 1.0))
		hb.add_child(l1)
		hb.add_child(l2)
		checklist_box.add_child(hb)


# ============================================================ ATC popup
func _build_atc_popup() -> void:
	var vb := _popup("atc", "ATC RADIO", 1000)
	atc_text = RichTextLabel.new()
	atc_text.bbcode_enabled = true
	atc_text.fit_content = true
	atc_text.custom_minimum_size = Vector2(960, 220)
	atc_text.scroll_following = true
	atc_text.add_theme_font_size_override("normal_font_size", 22)
	vb.add_child(atc_text)
	atc_request = Button.new()
	atc_request.custom_minimum_size = Vector2(500, 76)
	atc_request.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	atc_request.pressed.connect(func(): w.atc.request(); _refresh_atc())
	vb.add_child(atc_request)
	controls["atc.request"] = atc_request


func _refresh_atc() -> void:
	if atc_text == null:
		return
	atc_text.text = "\n".join(atc_log.slice(maxi(0, atc_log.size() - 6)))
	var lbl: String = w.atc.request_label()
	atc_request.text = lbl if lbl != "" else "(nothing to request - listen out)"
	atc_request.disabled = lbl == ""


# ============================================================ pause menu
func _build_pause_menu() -> void:
	pause_menu = PanelContainer.new()
	pause_menu.visible = false
	pause_menu.process_mode = Node.PROCESS_MODE_ALWAYS
	root.add_child(pause_menu)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	vb.custom_minimum_size = Vector2(560, 0)
	pause_menu.add_child(vb)
	var t := Label.new()
	t.text = "PAUSED"
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_size_override("font_size", 36)
	vb.add_child(t)
	for d in [["Resume", func(): toggle_pause()], ["Restart", func(): w.restart()], ["Exit to Main Menu", func(): GameState.go_to_menu()]]:
		var b := Button.new()
		b.text = d[0]
		b.custom_minimum_size = Vector2(0, 70)
		b.pressed.connect(d[1])
		vb.add_child(b)
	var snd := CheckButton.new()
	snd.text = "Louder engine sound (speaker-safe)"
	snd.button_pressed = int(GameState.settings.get("engine_sound", 0)) == 1
	snd.toggled.connect(func(v): GameState.settings.engine_sound = 1 if v else 0; GameState.save_progress())
	# The options sit in two columns so the menu fits a phone screen without scrolling.
	var opts := GridContainer.new()
	opts.columns = 2
	opts.add_theme_constant_override("h_separation", 18)
	opts.add_child(snd)
	vb.add_child(opts)
	for opt in [["coach", "Coach: tell me every step"], ["hand_hints", "Show me with a hand when I'm stuck"], ["traffic_labels", "Traffic labels"], ["voice", "Voice callouts & ATC speech"], ["invert_pitch", "Invert pitch (drag up = nose up)"], ["auto_trim", "Auto-trim assist"], ["steady_stick", "Steady stick: let go = plane flies straight"], ["easy_stick", "Easy stick (Beginner): stick sets climb & turn"], ["speed_helper", "Speed helper: thrust set for you after takeoff"], ["show_guidance", "Taxi guidance chevrons"]]:
		var cb := CheckButton.new()
		cb.text = opt[1]
		cb.button_pressed = GameState.settings.get(opt[0], false)
		var key: String = opt[0]
		cb.toggled.connect(func(v): GameState.settings[key] = v; GameState.save_progress(); w.apply_settings())
		opts.add_child(cb)


## Android BACK button: pause (or resume) instead of quitting the app mid-flight.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_inside_tree():
		if debrief and debrief.visible:
			return
		toggle_pause()


func toggle_pause() -> void:
	if debrief and debrief.visible:
		return   # the flight is over: the debrief has its own buttons
	var p := not get_tree().paused
	get_tree().paused = p
	pause_menu.visible = p
	_layout()


# ============================================================ debrief
func _build_debrief() -> void:
	dim = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.visible = false
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(dim)
	debrief = PanelContainer.new()
	debrief.visible = false
	debrief.process_mode = Node.PROCESS_MODE_ALWAYS
	root.add_child(debrief)


# ============================================================ crash + accident report
var _crash_rect: ColorRect
var _crash_label: Label

## Red flash and a big "CRASH" banner at the moment of impact.
func crash_flash(reason: String) -> void:
	if _crash_rect == null:
		_crash_rect = ColorRect.new()
		_crash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_crash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		root.add_child(_crash_rect)
		_crash_label = Label.new()
		_crash_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_crash_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_crash_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_crash_label.add_theme_font_size_override("font_size", 44)
		_crash_label.add_theme_constant_override("outline_size", 12)
		_crash_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
		_crash_label.add_theme_color_override("font_color", Color(1, 0.35, 0.25))
		root.add_child(_crash_label)
	var vs := root.get_viewport_rect().size
	_crash_rect.visible = true
	_crash_label.visible = true
	_crash_rect.color = Color(1, 0.1, 0.05, 0.55)
	_crash_label.text = "CRASH\n" + reason
	_crash_label.position = Vector2(vs.x * 0.15, vs.y * 0.18)
	_crash_label.size = Vector2(vs.x * 0.7, 160)
	_crash_rect.move_to_front()
	_crash_label.move_to_front()
	instructor.visible = false
	finish_button.visible = false
	var tw := create_tween()
	tw.tween_property(_crash_rect, "color:a", 0.12, 0.9)


func crash_flash_clear() -> void:
	if _crash_rect:
		_crash_rect.visible = false
		_crash_label.visible = false


func _acc_label(text: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	return l


func _acc_section(parent: Control, heading: String) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.add_child(_acc_label(heading, 20, Color(1, 0.62, 0.45)))
	parent.add_child(box)
	return box


## The premium accident report: case card, the plane's state at impact, the chain of events,
## why it happened and how to avoid it next time.
func _accident_view(vb: VBoxContainer, acc: Dictionary) -> void:
	var head := PanelContainer.new()
	var hs := StyleBoxFlat.new()
	hs.bg_color = Color(0.55, 0.06, 0.05)
	hs.set_corner_radius_all(10)
	hs.content_margin_left = 18
	hs.content_margin_right = 18
	hs.content_margin_top = 8
	hs.content_margin_bottom = 8
	head.add_theme_stylebox_override("panel", hs)
	var hh := HBoxContainer.new()
	head.add_child(hh)
	var t1 := _acc_label("ACCIDENT REPORT", 30, Color(1, 1, 1))
	t1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hh.add_child(t1)
	var case_l := _acc_label("Case %s" % acc.get("case", ""), 22, Color(1, 0.8, 0.75))
	case_l.autowrap_mode = TextServer.AUTOWRAP_OFF
	hh.add_child(case_l)
	vb.add_child(head)
	vb.add_child(_acc_label(str(acc.get("title", "")).to_upper(), 34, Color(1, 0.4, 0.3)))
	vb.add_child(_acc_label(str(acc.get("reason", "")), 22, Color(0.92, 0.92, 0.95)))
	# State at impact: a row of tiles.
	var f: Dictionary = acc.get("facts", {})
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	var tiles := [
		["SPEED", "%d kt" % int(f.get("ias", 0))], ["DOWN RATE", "%d ft/min" % int(-float(f.get("vs", 0)))],
		["BANK", "%d°" % int(absf(float(f.get("bank", 0))))], ["PITCH", "%+d°" % int(f.get("pitch", 0))],
		["GEAR / FLAPS", "%s / %d°" % [f.get("gear", "-"), int(f.get("flaps", 0))]], ["THRUST", "%d%%" % int(f.get("thrust", 0))],
	]
	for tdata in tiles:
		var tile := PanelContainer.new()
		var ts := StyleBoxFlat.new()
		ts.bg_color = Color(0.12, 0.13, 0.17)
		ts.border_color = Color(0.6, 0.2, 0.15)
		ts.set_border_width_all(2)
		ts.set_corner_radius_all(8)
		ts.content_margin_left = 10
		ts.content_margin_right = 10
		ts.content_margin_top = 4
		ts.content_margin_bottom = 4
		tile.add_theme_stylebox_override("panel", ts)
		tile.custom_minimum_size = Vector2(150, 0)
		var tv := VBoxContainer.new()
		tv.add_theme_constant_override("separation", 0)
		tv.add_child(_acc_label(tdata[0], 15, Color(0.65, 0.68, 0.75)))
		tv.add_child(_acc_label(tdata[1], 24, Color(1, 1, 1)))
		tile.add_child(tv)
		grid.add_child(tile)
	vb.add_child(_acc_label("THE PLANE AT IMPACT", 20, Color(1, 0.62, 0.45)))
	vb.add_child(grid)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 24)
	vb.add_child(cols)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.custom_minimum_size = Vector2(470, 0)
	cols.add_child(left)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.custom_minimum_size = Vector2(470, 0)
	cols.add_child(right)
	var chain := _acc_section(left, "WHAT HAPPENED")
	for c in acc.get("chain", []):
		var tt := float(c.t)
		var stamp := "T%+ds" % int(roundf(tt)) if absf(tt) >= 0.5 else "IMPACT"
		chain.add_child(_acc_label("%s   %s" % [stamp, c.text], 18, Color(0.85, 0.87, 0.92)))
	chain.add_child(_acc_label("IMPACT   " + str(acc.get("reason", "")), 18, Color(1, 0.45, 0.35)))
	var why := _acc_section(right, "WHY IT HAPPENED")
	why.add_child(_acc_label(str(acc.get("why", "")), 18, Color(0.88, 0.9, 0.95)))
	var avoid := _acc_section(right, "HOW TO AVOID IT")
	for a in acc.get("avoid", []):
		avoid.add_child(_acc_label("✔  " + str(a), 18, Color(0.6, 1, 0.7)))


func _accident_buttons(hb: HBoxContainer, acc: Dictionary) -> void:
	var specs := [["Watch the crash", func(): w.play_crash_replay()], ["Rewind 10 s & retry", func(): w.rewind(10.0)]]
	var lid := str(acc.get("lesson", ""))
	if lid != "" and lid != str(GameState.session.get("id", "")):
		specs.append(["Practise: " + str(acc.get("lesson_title", lid)), func(): get_tree().paused = false; GameState.start_lesson(lid)])
	specs.append(["Fly Again", func(): w.restart()])
	specs.append(["Main Menu", func(): GameState.go_to_menu()])
	for sp in specs:
		var b := Button.new()
		b.text = sp[0]
		b.custom_minimum_size = Vector2(200, 66)
		b.pressed.connect(sp[1])
		hb.add_child(b)


func show_debrief(data: Dictionary) -> void:
	for c in debrief.get_children():
		c.queue_free()
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	vb.custom_minimum_size = Vector2(980, 0)
	debrief.add_child(vb)
	crash_flash_clear()
	var acc: Dictionary = data.get("accident", {})
	if not acc.is_empty():
		vb.custom_minimum_size = Vector2(1040, 0)
		_accident_view(vb, acc)
		var ahb := HBoxContainer.new()
		ahb.alignment = BoxContainer.ALIGNMENT_CENTER
		ahb.add_theme_constant_override("separation", 14)
		vb.add_child(ahb)
		_accident_buttons(ahb, acc)
		_show_debrief_panel()
		return
	var title := Label.new()
	title.text = data.title
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 38)
	title.add_theme_color_override("font_color", Color(1, 0.4, 0.3) if data.failed else Color(0.5, 1, 0.6))
	vb.add_child(title)
	var stars := Label.new()
	stars.text = "★".repeat(data.stars) + "☆".repeat(3 - data.stars) + "     Score %d / 100     +%d XP" % [data.score, data.xp]
	stars.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stars.add_theme_font_size_override("font_size", 34)
	stars.add_theme_color_override("font_color", Color(1, 0.85, 0.2))
	vb.add_child(stars)
	var body := RichTextLabel.new()
	body.bbcode_enabled = true
	body.fit_content = true
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(940, 0)
	body.add_theme_font_size_override("normal_font_size", 22)
	body.text = data.body
	vb.add_child(body)
	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 20)
	vb.add_child(hb)
	if data.get("rewind", false):
		var rw := Button.new()
		rw.text = "Rewind & Retry"
		rw.custom_minimum_size = Vector2(240, 70)
		rw.pressed.connect(func(): w.rewind(10.0))
		hb.add_child(rw)
	if data.get("review", false):
		var rv := Button.new()
		rv.text = "See my flight"
		rv.custom_minimum_size = Vector2(240, 70)
		rv.pressed.connect(open_review)
		hb.add_child(rv)
	if data.get("replay", false):
		var rp := Button.new()
		rp.text = "Watch Replay"
		rp.custom_minimum_size = Vector2(240, 70)
		rp.pressed.connect(func(): w.play_replay())
		hb.add_child(rp)
	var retry := Button.new()
	retry.text = "Fly Again"
	retry.custom_minimum_size = Vector2(240, 70)
	retry.pressed.connect(func(): w.restart())
	hb.add_child(retry)
	if data.get("next_id", "") != "":
		var nxt := Button.new()
		nxt.text = "Next Lesson >"
		nxt.custom_minimum_size = Vector2(240, 70)
		var nid: String = data.next_id
		nxt.pressed.connect(func(): get_tree().paused = false; GameState.start_lesson(nid))
		hb.add_child(nxt)
	if data.get("after_id", "") != "":
		var aft := Button.new()
		aft.text = "Taxi In & Shut Down >"
		aft.custom_minimum_size = Vector2(280, 70)
		var aid: String = data.after_id
		aft.pressed.connect(func(): get_tree().paused = false; GameState.start_lesson(aid))
		hb.add_child(aft)
	var menu := Button.new()
	menu.text = "Main Menu"
	menu.custom_minimum_size = Vector2(240, 70)
	menu.pressed.connect(func(): GameState.go_to_menu())
	hb.add_child(menu)
	_show_debrief_panel()


func _show_debrief_panel() -> void:
	debrief.visible = true
	dim.visible = true
	highlight.target_id = ""
	highlight.visible = false
	instructor.visible = false
	finish_button.visible = false
	for k in popups:
		popups[k].visible = false
	dim.move_to_front()
	debrief.move_to_front()
	for i in 3:
		await get_tree().process_frame
		debrief.reset_size()
		_layout()


# ============================================================ per-frame refresh
func refresh(dt: float) -> void:
	var sys: AircraftSystems = w.sys
	# Panel lighting follows the time of day (warm integral lighting at night).
	var nf: float = w.world.night_factor() if w.world else 0.0
	if absf(nf - _skin_night) > 0.05:
		_skin_night = nf
		PanelSkin.night = nf
		(main_panel.get_node("Bg") as ColorRect).color = PanelSkin.paint()
		for c in main_panel.get_children():
			(c as CanvasItem).queue_redraw()
		panel_skin.queue_redraw()
		for b in top_bar.get_children():
			(b as CanvasItem).queue_redraw()
	windscreen.step(dt, w.camera.mode == "COCKPIT" and not w.crash_seq, w.visual != null and w.visual.rain)
	if w.crash_seq:
		instructor.visible = false
		finish_button.visible = false
		return
	var ap: Autopilot = w.ap
	yoke.invert_pitch = GameState.settings.invert_pitch
	elevator = yoke.value.y
	aileron = yoke.value.x
	rudder = rudder_lever.value
	var steer_title := "STEER (on the ground)" if w.fm.on_ground else "RUDDER (rarely needed in the air)"
	if rudder_lever.title != steer_title:
		rudder_lever.title = steer_title
		rudder_lever.handle_color = Color(0.85, 0.85, 0.88) if w.fm.on_ground else Color(0.55, 0.55, 0.58)
		rudder_lever.queue_redraw()
	if not throttle._touch >= 0:
		throttle.set_value(sys.throttle)
	if not flaps._touch >= 0:
		flaps.set_value(sys.flaps_lever / 4.0)
	if not speedbrake._touch >= 0:
		speedbrake.set_value(sys.speedbrake)
	_lit("ovh.battery", sys.battery)
	_lit("ovh.apu_master", sys.apu_master)
	var apu_b: TouchButton = _btns["ovh.apu_start"]
	apu_b.on_text = "AVAIL" if sys.apu_running else "ON"
	_lit("ovh.apu_start", sys.apu_start or sys.apu_running)
	_lit("ovh.apu_bleed", sys.apu_bleed)
	_lit("ovh.fuel_pumps", sys.fuel_pumps)
	_lit("ovh.seatbelt", sys.seatbelt_sign)
	_lit("ovh.pa", w.pa_done)
	_lit("ovh.visor", w.visual != null and w.visual.visor_down)
	_lit("ovh.beacon", sys.beacon)
	_lit("ovh.nav", sys.nav_lights)
	_lit("ovh.strobe", sys.strobe)
	_lit("ovh.landing", sys.landing_lights)
	_lit("ovh.taxi", sys.taxi_lights)
	_lit("ped.eng_mode", sys.eng_mode_start)
	for i in 2:
		var e: Dictionary = sys.engines[i]
		var sb: TouchButton = _btns["ped.eng%d_start" % (i + 1)]
		sb.on_text = "AVAIL" if e.state == AircraftSystems.Eng.RUNNING else ("FAULT" if e.state == AircraftSystems.Eng.FAILED else "START")
		sb.lit_color = Color(0.25, 1.0, 0.45) if e.state == AircraftSystems.Eng.RUNNING else (Color(1, 0.65, 0) if e.state == AircraftSystems.Eng.FAILED else Color(0.3, 0.9, 1.0))
		_lit("ped.eng%d_start" % (i + 1), e.start or e.state != AircraftSystems.Eng.OFF)
		_lit("ped.eng%d_fuel" % (i + 1), e.fuel)
	_lit("ped.xpdr", sys.transponder)
	var abb: TouchButton = _btns["ped.autobrake"]
	abb.on_text = sys.autobrake_name()
	_lit("ped.autobrake", sys.autobrake > 0)
	_lit("ped.spoilers", sys.spoilers_armed)
	_lit("ped.pbrake", sys.parking_brake)
	_lit("fcu.ap", ap.ap_on)
	_lit("fcu.athr", ap.athr_on)
	_lit("fcu.appr", ap.appr_armed)
	_lit("fcu.nav", ap.lateral_mode == "NAV")
	_lit("fcu.vsmode", ap.vertical_mode == "VS")
	for prop in _fcu_labels:
		var v: float = ap.get(prop)
		(_fcu_labels[prop] as Label).text = ("%03d" % int(v)) if prop == "hdg_sel" else str(int(v))
	var gear_b: TouchButton = _btns["gear"]
	gear_b.sub_text = "DOWN" if sys.gear_down else "UP"
	gear_b.lit_color = Color(0.25, 1.0, 0.45) if w.fm.gear_pos > 0.99 else Color(1, 0.2, 0.15)
	gear_b.set_lit(w.fm.gear_pos > 0.01)
	gear_b.queue_redraw()
	_lit("rev", sys.reverse)
	_lit("pbrake", sys.parking_brake)
	(_btns["pbrake"] as TouchButton).sub_text = "SET" if sys.parking_brake else "off"
	cam_button.sub_text = CameraRig.MODE_LABELS[w.camera.mode]
	cam_button.queue_redraw()
	rate_button.sub_text = "x%d" % w.sim_rate
	rate_button.set_lit(w.sim_rate > 1)
	rate_button.queue_redraw()
	var hide_b: TouchButton = _btns["btn.hide"]
	hide_b.sub_text = "show" if panel_hidden else "hide"
	hide_b.queue_redraw()
	# Master warning / caution.
	master_warn.set_lit(w.master_warning and fmod(Time.get_ticks_msec() / 1000.0, 0.8) < 0.5)
	master_caut.set_lit(w.master_caution)
	# Alerts text.
	var alerts: Array = w.active_alerts()
	if alerts.is_empty():
		alert_label.text = ""
	else:
		alert_label.text = alerts[0].text
		alert_label.add_theme_color_override("font_color", Color(1, 0.2, 0.15) if alerts[0].level == 2 else Color(1, 0.7, 0.1))
	# ATC subtitle.
	_atc_flash -= dt
	if _atc_flash > 0.0 and panel == "":
		atc_strip.visible = true
		atc_strip.text = "\n".join(atc_log.slice(maxi(0, atc_log.size() - 3)))
	else:
		atc_strip.visible = false
	if panel == "atc":
		var lbl: String = w.atc.request_label()
		if atc_request.text != lbl and lbl != "":
			_refresh_atc()
	if panel == "checklist" and Engine.get_process_frames() % 20 == 0:
		_refresh_checklist()
	if browse_index >= 0:
		_browse_t += dt
		if _browse_t > 10.0:
			_browse(99)
	_toast_t -= dt
	if _toast_t <= 0.0:
		toast_label.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	toast_label.visible = _toast_t > 0.0
	(_btns["btn.rewind"] as TouchButton).disabled = not w.recorder.can_rewind()
	_callout_t -= dt
	callout_label.visible = _callout_t > 0.0 and not debrief.visible
	# Outside views look like a camera, not a game screen: the displays fold away, the
	# controls stay usable but dimmed, and one line of flight data remains.
	var out: bool = w.camera.mode != "COCKPIT" and not replay_mode
	if out != _outside:
		_outside = out
		for c in [yoke, rudder_lever, throttle, flaps, speedbrake, controls["gear"], controls["rev"], controls["brakes"], controls["pbrake"], controls["trim_up"], controls["trim_dn"]]:
			(c as CanvasItem).modulate.a = 0.6 if out else 1.0
		_layout()
	var st: String = w.status_text()
	if _outside:
		st = "IAS %d   ALT %d   V/S %+d   HDG %03d     %s" % [int(w.fm.ias_kt), int(w.fm.alt_ft), int(roundf(w.fm.vs_fpm / 50.0) * 50.0), int(roundf(w.fm.heading_deg)) % 360, st]
	var pt: String = w.phase_text()
	if st != mission_strip.text or pt != trip_label.text:
		mission_strip.text = st
		trip_label.text = pt
		mission_strip.reset_size()
		trip_label.reset_size()
		trip_label.position.y = mission_strip.position.y - trip_label.size.y - 6
	if not replay_mode:
		mission_strip.self_modulate.a = 1.0 if st != "" else 0.0
		trip_label.self_modulate.a = 1.0 if pt != "" else 0.0
	if panel == "" and not replay_mode and not _outside:
		landing_guide.step(w, (trip_label.position.y if pt != "" else mission_strip.position.y) - 8.0)
	else:
		landing_guide.visible = false
	# Keep the ATC subtitle clear of the landing guide card (it sits top-left too).
	var atc_x := 12.0
	if landing_guide.visible and atc_strip.visible:
		var g_top: float = landing_guide.position.y
		var a_bot: float = atc_strip.position.y + atc_strip.size.y
		if g_top < a_bot:
			atc_x = landing_guide.position.x + landing_guide.size.x + 12.0
	if atc_x != atc_strip.position.x:
		var vs2 := get_viewport().get_visible_rect().size
		var right_lim: float = instructor.position.x - 12.0 if instructor.visible else vs2.x - 12.0
		atc_strip.position.x = atc_x
		atc_strip.size.x = clampf(right_lim - atc_x, 280.0, minf(820.0, vs2.x * 0.45))
	finish_button.visible = w.can_finish() and not debrief.visible
	if finish_button.visible:
		finish_button.text = w.finish_label()
	# Battery off after the shutdown: the screens go dark.
	var dark: bool = w.shutting_down and not sys.battery
	for id in ["pfd", "nd", "ewd"]:
		var d: Control = controls.get(id)
		if d:
			d.modulate = Color(0.08, 0.08, 0.1) if dark else Color.WHITE


func _lit(id: String, v: bool) -> void:
	var b: TouchButton = _btns.get(id)
	if b:
		b.set_lit(v)
		b.queue_redraw()


## The control to highlight for an id; falls back to the button that opens its panel.
func highlight_target(id: String) -> Control:
	if id == "":
		return null
	if id == "btn.atc" and panel == "atc":
		return atc_request
	var c: Control = controls.get(id)
	if c and c.is_visible_in_tree():
		return c
	var prefix := id.get_slice(".", 0)
	var opener := {"ovh": "btn.overhead", "ped": "btn.pedestal", "fcu": "btn.fcu", "atc": "btn.atc"}
	if opener.has(prefix):
		return controls.get(opener[prefix])
	if id in ["pfd", "nd", "ewd"] and panel_hidden:
		return controls.get("btn.hide")
	return c


class HighlightOverlay:
	extends Control
	var ui
	var target_id := ""
	var _t := 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(dt: float) -> void:
		_t += dt
		queue_redraw()

	func _draw() -> void:
		if target_id == "" or ui == null:
			return
		var c: Control = ui.highlight_target(target_id)
		if c == null or not c.is_visible_in_tree():
			return
		var r := Rect2(c.global_position - global_position, c.size).grow(6.0 + sin(_t * 6.0) * 4.0)
		var a := 0.55 + 0.45 * sin(_t * 6.0)
		draw_rect(r, Color(1.0, 0.85, 0.1, a), false, 5.0)
		# Arrow pointing at the control.
		var tip := Vector2(r.get_center().x, r.position.y - 4)
		var up := 1.0
		if tip.y < 140:
			tip = Vector2(r.get_center().x, r.end.y + 4)
			up = -1.0
		var bob := sin(_t * 5.0) * 8.0
		tip.y -= bob * up
		draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-18, -30 * up), tip + Vector2(18, -30 * up)]), Color(1.0, 0.85, 0.1, a))
		draw_rect(Rect2(tip + Vector2(-6, -60 * up if up > 0 else 30), Vector2(12, 30)), Color(1.0, 0.85, 0.1, a))
