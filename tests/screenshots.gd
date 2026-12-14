extends Node
## Renders screenshots of the game for visual checks (needs a display / software GPU).
##   xvfb-run godot --path . res://tests/screenshots.tscn -- <out_dir>

var out_dir := "user://shots"


func _ready() -> void:
	GameState.persist = false
	GameState.progress.full_pilot = not OS.has_environment("FREE")
	if OS.has_environment("QUALITY"):
		GameState.settings.quality = int(OS.get_environment("QUALITY"))
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	get_window().size = Vector2i(1920, 1080)
	var only := OS.get_environment("SHOTS")
	if only == "perf":
		await _perf()
		get_tree().quit()
		return
	if only == "premium":
		# SkyCadet 2.0 look test: the same views with and without the art packs.
		await _premium_shots(OS.get_environment("PREMIUM_ONLY"))
		get_tree().quit()
		return
	if only == "" or only == "v1":
		await _menu()
		await _scenario("gate_cockpit", {"mode": "lesson", "id": "L2_start"}, "COCKPIT", func(f): f.ui.open_panel("overhead"))
		await _scenario("final_cockpit", {"mode": "lesson", "id": "L7_landing"}, "COCKPIT", func(f): pass, 2.0)
		await _scenario("final_orbit", {"mode": "lesson", "id": "L7_landing"}, "ORBIT", func(f): pass)
	if only == "shop":
		# Free version menus (FREE=1): locked cards and the Full Pilot page.
		var m: Node = load("res://scenes/main_menu.tscn").instantiate()
		add_child(m)
		await _frames(20)
		m.show_lessons()
		await _frames(10)
		_save("free_lessons")
		m.show_free()
		await _frames(10)
		_save("free_freeflight")
		m.show_shop()
		await _frames(10)
		_save("free_shop")
		get_tree().quit()
		return
	if only == "sweep":
		await _sweep(OS.get_environment("SWEEP_ONLY"))
		get_tree().quit()
		return
	if only == "v49":
		await _v49_shots()
		get_tree().quit()
		return
	if only == "v48":
		await _v48_shots(OS.get_environment("V48_ONLY"), OS.get_environment("V48_TAG"))
		get_tree().quit()
		return
	if only == "v47":
		await _v47_shots(OS.get_environment("V47_ONLY"))
		get_tree().quit()
		return
	if only == "v46":
		await _v46_shots(OS.get_environment("V46_ONLY"))
		get_tree().quit()
		return
	if only == "v45":
		await _v45_shots()
		get_tree().quit()
		return
	if only == "v45r":
		await _scenario("v45_review", {"mode": "lesson", "id": "E1_circuit", "aircraft": "SC-T72"}, "ORBIT", func(f):
			_fly_lesson(f, 560.0)
			f.ui.open_review(), 1.0)
		get_tree().quit()
		return
	if only == "v45w":
		get_window().size = Vector2i(2340, 1080)
		await _frames(5)
		await _scenario("v45_350_wide", {"mode": "mission", "id": "M1_first_revenue", "aircraft": "SC-350"}, "COCKPIT", func(f):
			_cruise(f, 7600.0, -35.0)
			for i in 60 * 4:
				f._sim_step(1.0 / 60.0)
				if i % 6 == 0:
					f._update_help(0.1), 3.0)
		get_tree().quit()
		return
	if only == "v44":
		await _v44_shots()
		get_tree().quit()
		return
	if only == "v43":
		await _v43_shots()
		get_tree().quit()
		return
	if only == "v42":
		await _v42_shots()
		get_tree().quit()
		return
	if only == "v41":
		await _v41_shots()
		get_tree().quit()
		return
	if only == "v4":
		await _view_shots()
		get_tree().quit()
		return
	if only == "v3":
		await _coach_shots()
		get_tree().quit()
		return
	# ---- v2 features
	await _menu2()
	await _scenario("fd_cockpit", {"mode": "lesson", "id": "L6_approach"}, "COCKPIT", func(f):
		f.ap.disengage()
		_fly(f, 70.0))
	await _scenario("hoops_wide", {"mode": "lesson", "id": "L7_landing"}, "WIDE", func(f): pass, 1.5)
	await _scenario("in_cloud_night", {"mode": "challenge", "id": "C5_night"}, "COCKPIT", func(f): pass, 2.0)
	await _scenario("clouds_above", {"mode": "mission", "id": "M2_return_crosswind"}, "WIDE", func(f):
		f.sys.set_airborne(0, false)
		f.fm.gear_pos = 0.0
		f.fm.place_in_air(Vector3(85000, 2300, -6000), 270.0, 250.0, 0.0)
		f.monitor.took_off = true, 1.0)
	await _scenario("rain_ground_storm", {"mode": "mission", "id": "M4_night"}, "COCKPIT", func(f): f.lesson_next(), 3.0)
	await _scenario("night_cockpit_glow", {"mode": "mission", "id": "M4_night"}, "COCKPIT", func(f):
		f.lesson_next()
		f.camera.look_pitch = deg_to_rad(-18.0), 1.0)
	await _scenario("pushback_wide", {"mode": "mission", "id": "M1_first_revenue"}, "ORBIT", func(f):
		f.lesson_next()
		f.atc.request()
		f.atc.request()
		_fly(f, 10.0)
		f.sys.parking_brake = false
		_fly(f, 22.0)
		f.camera.orbit_yaw = deg_to_rad(140.0)
		f.camera.orbit_dist = 90.0, 0.5)
	await _scenario("tyre_smoke", {"mode": "free", "id": "free", "start": "runway"}, "ORBIT", func(f):
		f.lesson_next()
		var tf := Transform3D(f.fm.basis, f.fm.pos)
		for i in 3:
			f.effects.tyre_smoke(tf * Vector3(-4.0 + i * 4.0, -3.2, 20.0 + i * 6.0), 1.2)
		f.camera.orbit_yaw = deg_to_rad(30.0)
		f.camera.orbit_dist = 70.0, 0.05)
	await _scenario("ai_traffic", {"mode": "free", "id": "free", "start": "runway_hold"}, "COCKPIT", func(f):
		f.lesson_next()
		var ap: Airport = f.world.airports["SKC"]
		f.traffic._spawn_arrival(ap)
		f.traffic.planes[0].along = -1400.0
		_fly(f, 18.0)
		f.camera.look_yaw = deg_to_rad(35.0)
		f.camera.look_pitch = deg_to_rad(-3.0), 0.3)
	await _scenario("debrief_v2", {"mode": "challenge", "id": "C1_butter"}, "WIDE", func(f):
		f.lesson_next()
		f.monitor.penalize("taxispd", "Taxi speed above 30 knots", 5)
		f.monitor.landing = {"fpm": -390.0, "rating": "Hard", "centerline_m": 9.5, "distance_m": 950.0, "ias_kt": 131.0, "on_runway": true}
		f.landed = true
		f.finish_flight(false))
	await _perf()
	get_tree().quit()


func _fly(f, seconds: float) -> void:
	for i in int(seconds * 60.0):
		f.ui.refresh(1.0 / 60.0)
		var g: Guidance = f.guidance
		if g.valid and not f.fm.on_ground:
			var e := clampf((g.fd_pitch - f.fm.pitch_deg) * 0.12 - rad_to_deg(f.fm.q) * 0.05, -0.6, 0.6)
			var a := clampf((g.fd_roll - f.fm.roll_deg) * 0.05, -0.6, 0.6)
			f.ui.yoke.value = Vector2(a, e)
		f._sim_step(1.0 / 60.0)


func _hand(f, id: String, t := 1.6) -> void:
	var step: Dictionary = f._help_step
	var g: Dictionary = f.hand_gesture_for(step)
	var tgt: Control = f.ui.highlight_target(id)
	if tgt != f.ui.controls.get(id) and tgt is TouchButton:
		g = {"type": "tap"}
	f.ui.hand.play(tgt, g)
	f.ui.hand._t = t


func _quiet(f) -> void:
	if OS.has_environment("HIDE"):
		for h in OS.get_environment("HIDE").split(","):
			match h:
				"roads": f.world.roads.visible = false
				"fog": f.world.env.fog_enabled = false
				"overlay": f.ui.overlay.visible = false
				"adjust": f.world.env.adjustment_enabled = false
				"clouds": f.clouds.visible = false
				"terrain": f.world.get_node("Terrain").visible = false
				"grass":
					for c in f.world.airports["SKC"].get_children():
						if c is MeshInstance3D and c.mesh is BoxMesh and (c.mesh as BoxMesh).size.z == 900.0:
							c.visible = false
	f.lesson_next()
	GameState.settings.coach = false
	f.ui.hide_instruction()


func _v41_shots() -> void:
	# Waiting at the red lights with the countdown.
	await _scenario("v41_hold_wait", {"mode": "mission", "id": "M1_first_revenue"}, "COCKPIT", func(f):
		f.lesson_next()
		f._apply_start("runway_hold")
		f.atc.set_state(ATC.S.TAXI)
		var ap: Airport = f.world.airports["SKC"]
		f.traffic._spawn_arrival(ap)
		f.traffic.planes[0].along = -900.0
		f.atc.request()
		for i in 60 * 8:
			f._sim_step(1.0 / 60.0)
			if i % 6 == 0:
				f._update_help(0.1)
		f.traffic._update_labels()
		f.camera.look_yaw = deg_to_rad(28.0), 0.3)
	# Cleared: red lights off, green lead-on lights.
	await _scenario("v41_cleared", {"mode": "mission", "id": "M1_first_revenue"}, "COCKPIT", func(f):
		f.lesson_next()
		f._apply_start("runway_hold")
		f.atc.set_state(ATC.S.TAXI)
		f.atc.request()
		for i in 30:
			f._sim_step(1.0 / 60.0)
			f._update_help(0.1)
		f.camera.look_pitch = deg_to_rad(-14.0), 0.3)
	# APU wait timer + BACK to read the earlier step.
	await _scenario("v41_timer", {"mode": "mission", "id": "M1_first_revenue"}, "COCKPIT", func(f):
		f.lesson_next()
		for k in [["battery"], ["nav_lights"], ["apu_master"]]:
			f.sys.set(k[0], true)
			for i in 25:
				f._sim_step(1.0 / 60.0)
				f._update_help(0.1)
		f.sys.apu_start = true
		for i in 70:
			f._sim_step(1.0 / 60.0)
			f._update_help(0.05), 0.2)
	await _scenario("v41_back", {"mode": "mission", "id": "M1_first_revenue"}, "COCKPIT", func(f):
		f.lesson_next()
		for k in ["battery", "nav_lights"]:
			f.sys.set(k, true)
			for i in 25:
				f._sim_step(1.0 / 60.0)
				f._update_help(0.1)
		f.ui._browse(-1), 0.2)


func _cruise(f, alt_ft: float, hdg_off: float) -> void:
	f.lesson_next()
	f.sys.set_airborne(0, false)
	f.sys.seatbelt_sign = true
	f.fm.gear_pos = 0.0
	f.monitor.took_off = true
	f.ap.alt_sel = 8000
	f.ap.spd_sel = 250
	f.ap.athr_on = true
	f.atc.set_state(ATC.S.DEPARTURE)
	var wp: Vector3 = f.route[0].pos
	var p: Vector3 = f.origin.threshold + FlightModel.heading_vector(deg_to_rad(90.0)) * 9000.0
	var brg := fposmod(rad_to_deg(atan2(wp.x - p.x, -(wp.z - p.z))), 360.0)
	f.fm.place_in_air(Vector3(p.x, alt_ft / FlightModel.M_TO_FT, p.z), fposmod(brg + hdg_off, 360.0), 250.0, 0.0)
	f._hold_gamma = INF


func _v42_shots() -> void:
	# Hand-flying in cruise, pointing away from the pink line: turn hint + trip line.
	await _scenario("v42_turn", {"mode": "mission", "id": "M1_first_revenue"}, "COCKPIT", func(f):
		_cruise(f, 8000.0, -60.0)
		for i in 60 * 3:
			f._sim_step(1.0 / 60.0)
			if i % 6 == 0:
				f._update_help(0.1), 1.6)
	# Too low: drag the stick a tiny bit (HOLD HERE ring on the stick pad).
	await _scenario("v42_low", {"mode": "mission", "id": "M1_first_revenue"}, "COCKPIT", func(f):
		_cruise(f, 7400.0, 0.0)
		for i in 60 * 3:
			f._sim_step(1.0 / 60.0)
			if i % 6 == 0:
				f._update_help(0.1), 1.6)
	# Close to the top of descent with the autopilot on: "Soon we go down to land".
	await _scenario("v42_tod", {"mode": "mission", "id": "M1_first_revenue"}, "COCKPIT", func(f):
		_cruise(f, 8000.0, 0.0)
		var thr: Vector3 = f.dest.threshold
		var tod_m: float = ((8000.0 - 3000.0) / 1000.0 * 3.0 + 10.0) * 1852.0 + 6000.0
		var dir: Vector3 = (f.origin.threshold - thr)
		dir.y = 0.0
		dir = dir.normalized()
		var p: Vector3 = thr + dir * tod_m
		f.fm.place_in_air(Vector3(p.x, 8000.0 / FlightModel.M_TO_FT, p.z), fposmod(rad_to_deg(atan2(-dir.x, dir.z)), 360.0), 250.0, 0.0)
		f.route_index = f.route.size() - 1
		f.ap.ap_on = true
		f.ap.lateral_mode = "NAV"
		for i in 60 * 3:
			f._sim_step(1.0 / 60.0)
			if i % 6 == 0:
				f._update_help(0.1), 0.5)


## Follow the ring and press DO IT FOR ME like the scripted beginner (for review shots).
func _fly_lesson(f, seconds: float) -> void:
	var t := 0.0
	var last := -10.0
	while t < seconds and not f.lesson.done and f.monitor.crash_reason == "":
		var step: Dictionary = f.lesson.current()
		if f.lesson.needs_next_button() and f.lesson.step_time > 0.5:
			f.lesson_next()
		if str(step.get("highlight", "")) == "pbrake":
			f.sys.parking_brake = false
		if step.has("do") and f.lesson.step_time > 1.5 and t - last > 2.0:
			last = t
			f.coach_do(str(step.do))
		var ring: Vector2 = f._stick_target()
		if ring == Vector2.INF:
			ring = Vector2.ZERO
		f.ui.elevator = YokePad._shape(ring.y)
		f.ui.aileron = YokePad._shape(ring.x)
		f._sim_step(1.0 / 60.0)
		t += 1.0 / 60.0


func _v45_shots() -> void:
	var saved_m: Dictionary = GameState.progress.missions.duplicate()
	var saved_l: Dictionary = GameState.progress.lessons.duplicate()
	# Hangar with locks (new pilot) and the Landing & Emergencies lessons.
	GameState.progress.missions = {}
	GameState.progress.lessons = {"L4_takeoff": 3}
	GameState.settings.aircraft = "SC-T72"
	var m: Node = load("res://scenes/main_menu.tscn").instantiate()
	add_child(m)
	await _frames(20)
	m.show_hangar()
	await _frames(20)
	_save("v45_hangar_locks")
	m.show_lessons()
	await _frames(10)
	var sc := m.find_children("*", "ScrollContainer", true, false)
	if not sc.is_empty():
		sc[0].scroll_vertical = 100000
	await _frames(10)
	_save("v45_lessons_emergency")
	m.show_free()
	await _frames(10)
	_save("v45_free_pickers")
	m.queue_free()
	await _frames(2)
	GameState.progress.missions = saved_m
	GameState.progress.lessons = saved_l
	# Mixed traffic at the gates (top view).
	await _scenario("v45_gate_traffic", {"mode": "free", "id": "free", "start": "gate_engines_running", "aircraft": "SC-190"}, "TOP", func(f):
		_quiet(f)
		f.camera.top_height = 650.0, 1.5)
	# Circuit on downwind: the rectangle on the map.
	await _scenario("v45_circuit", {"mode": "lesson", "id": "E1_circuit"}, "COCKPIT", func(f):
		for i in 6:
			f.lesson_next()
		f.sys.set_airborne(2, false)
		f.fm.gear_pos = 0.0
		f.monitor.took_off = true
		f.route_index = 2
		var thr: Vector3 = f.origin.threshold
		f.fm.place_in_air(thr + Vector3(1500, 457, -3500), 270.0, 170.0, 0.0)
		f.ap.athr_on = true
		f.ap.spd_sel = 170
		for i in 60 * 3:
			f._sim_step(1.0 / 60.0)
			if i % 6 == 0:
				f._update_help(0.1), 2.0)
	# Go-around call on short final.
	await _scenario("v45_goaround", {"mode": "lesson", "id": "E2_goaround"}, "COCKPIT", func(f):
		f.lesson_next()
		var thr: Vector3 = f.dest.threshold
		var d := 2400.0
		f.fm.place_in_air(thr + Vector3(-d, Guidance.GS_TAN * (d + 300.0) + f.fm.gear_height, 0), 90.0, f.vapp, -3.0)
		for i in 60 * 2:
			f._sim_step(1.0 / 60.0)
			if i % 6 == 0:
				f._update_help(0.1), 0.6)
	# Engine failure just after takeoff: warning and the climb.
	await _scenario("v45_engine_fail", {"mode": "lesson", "id": "E3_engfail"}, "COCKPIT", func(f):
		_fly_lesson(f, 45.0), 1.5)
	# Crosswind on final: crab and the ND readout.
	await _scenario("v45_crosswind", {"mode": "lesson", "id": "E4_crosswind"}, "COCKPIT", func(f):
		f.lesson_next()
		_fly_lesson(f, 60.0), 1.0)
	# After-flight review: a whole circuit, then "See my flight".
	await _scenario("v45_review", {"mode": "lesson", "id": "E1_circuit", "aircraft": "SC-T72"}, "ORBIT", func(f):
		_fly_lesson(f, 560.0)
		f.ui.open_review(), 1.0)
	# Gull Island: from the air and from final.
	await _scenario("v45_island_orbit", {"mode": "free", "id": "free", "start": "runway", "airport": "GUL", "aircraft": "SC-T72"}, "WIDE", func(f): _quiet(f), 1.5)
	await _scenario("v45_island_final", {"mode": "free", "id": "free", "start": "final", "airport": "GUL", "aircraft": "SC-T72"}, "COCKPIT", func(f): _quiet(f), 1.5)
	# Time of day and weather.
	await _scenario("v45_sunset", {"mode": "free", "id": "free", "start": "runway", "time": "sunset", "aircraft": "SC-190"}, "ORBIT", func(f): _quiet(f), 1.5)
	await _scenario("v45_night_approach", {"mode": "free", "id": "free", "start": "final", "time": "night"}, "COCKPIT", func(f): _quiet(f), 1.5)
	await _scenario("v45_rain", {"mode": "free", "id": "free", "start": "final", "weather": "rain"}, "COCKPIT", func(f): _quiet(f), 2.0)
	await _scenario("v45_low_cloud", {"mode": "free", "id": "free", "start": "approach", "weather": "low_cloud"}, "COCKPIT", func(f):
		_quiet(f)
		var thr: Vector3 = f.dest.threshold
		var d := 3500.0
		f.fm.place_in_air(thr + Vector3(-d, Guidance.GS_TAN * (d + 300.0) + f.fm.gear_height, 0), 90.0, 140.0, -3.0), 1.0)
	GameState.settings.aircraft = "SC-320"


func _v44_shots() -> void:
	# Hangar with the Prop 72 chosen, and the Flying School list.
	GameState.settings.aircraft = "SC-T72"
	var m: Node = load("res://scenes/main_menu.tscn").instantiate()
	add_child(m)
	await _frames(20)
	m.show_hangar()
	await _frames(20)
	_save("v44_hangar")
	m.show_lessons()
	await _frames(10)
	_save("v44_lessons")
	m.queue_free()
	await _frames(2)
	# Each plane: outside on the runway, and the cockpit in cruise (phase card, lane readout, command ring).
	for id in GameState.aircraft_order:
		await _scenario("v44_%s_outside" % id, {"mode": "free", "id": "free", "start": "runway", "aircraft": id}, "ORBIT", func(f): _quiet(f), 1.0)
		await _scenario("v44_%s_cockpit" % id, {"mode": "mission", "id": "M1_first_revenue", "aircraft": id}, "COCKPIT", func(f):
			_cruise(f, 7600.0, -35.0)
			for i in 60 * 4:
				f._sim_step(1.0 / 60.0)
				if i % 6 == 0:
					f._update_help(0.1), 3.0)
	# Flying School: climb with the Easy stick ring (Prop 72).
	await _scenario("v44_school_climb", {"mode": "lesson", "id": "S2_climb"}, "COCKPIT", func(f):
		for i in 60 * 6:
			f._sim_step(1.0 / 60.0)
			if i % 6 == 0:
				f._update_help(0.1)
			if i == 60:
				f.lesson_next(), 2.0)
	# Glide path judgment on final.
	await _scenario("v44_glide", {"mode": "lesson", "id": "S8_glide"}, "COCKPIT", func(f):
		f.lesson_next()
		f.fm.pos.y += 40.0
		for i in 60 * 4:
			f._sim_step(1.0 / 60.0)
			if i % 6 == 0:
				f._update_help(0.1), 2.0)
	GameState.settings.aircraft = "SC-320"


func _v43_shots() -> void:
	# Live green ring: follow it with the handle.
	await _scenario("v43_ring", {"mode": "mission", "id": "M1_first_revenue"}, "COCKPIT", func(f):
		_cruise(f, 7700.0, -40.0)
		for i in 60 * 4:
			f._sim_step(1.0 / 60.0)
			if i % 6 == 0:
				f._update_help(0.1), 4.5)
	# Takeoff: green mark on the THRUST lever at TOGA.
	await _scenario("v43_toga", {"mode": "free", "id": "free", "start": "runway"}, "COCKPIT", func(f):
		f.lesson_next()
		f.atc.set_state(ATC.S.TAKEOFF)
		f.sys.parking_brake = false
		for i in 60 * 2:
			f._sim_step(1.0 / 60.0)
			if i % 6 == 0:
				f._update_help(0.1), 4.5)


func _view_shots() -> void:
	GameState.settings.coach = false
	# Cockpit view after pushback, looking at the taxiway.
	if OS.has_environment("ONLY_FINAL"):
		await _scenario("v4_final_dbg", {"mode": "free", "id": "free", "start": "final"}, "COCKPIT", func(f): _quiet(f), 1.0)
		return
	if OS.has_environment("ONLY_TOP"):
		await _scenario("v4_top_q%s" % OS.get_environment("ONLY_TOP"), {"mode": "free", "id": "free", "start": "gate_engines_running"}, "TOP", func(f):
			_quiet(f)
			f.camera.top_height = float(OS.get_environment("TOPH")) if OS.has_environment("TOPH") else 2200.0, 1.0)
		return
	await _scenario("v4_gate", {"mode": "free", "id": "free", "start": "gate_engines_running"}, "COCKPIT", func(f): _quiet(f), 1.0)
	# Taxiing along A, looking ahead and slightly right toward the runway.
	await _scenario("v4_taxi", {"mode": "free", "id": "free", "start": "gate_engines_running"}, "COCKPIT", func(f):
		_quiet(f)
		f.atc.set_state(ATC.S.TAXI)
		f.sys.parking_brake = false
		f.coach_do("taxi")
		for i in 60 * 45:
			f._help["taxi"] = 1.0
			f._sim_step(1.0 / 60.0)
		f.camera.look_yaw = deg_to_rad(-25.0), 1.0)
	# Holding point A1: signs, painted letters, stop bar.
	await _scenario("v4_hold", {"mode": "free", "id": "free", "start": "runway_hold"}, "COCKPIT", func(f):
		_quiet(f)
		f.camera.look_pitch = deg_to_rad(-12.0), 1.0)
	# Lined up on runway 09.
	await _scenario("v4_runway", {"mode": "free", "id": "free", "start": "runway"}, "COCKPIT", func(f): _quiet(f), 1.0)
	# Short final: runway vs taxiways vs apron vs roads from the air.
	await _scenario("v4_final", {"mode": "free", "id": "free", "start": "final"}, "COCKPIT", func(f): _quiet(f), 1.0)
	# Looking left out of the side window on final: roads, cars, city.
	await _scenario("v4_side", {"mode": "free", "id": "free", "start": "final"}, "COCKPIT", func(f):
		_quiet(f)
		f.camera.look_yaw = deg_to_rad(-70.0)
		f.camera.look_pitch = deg_to_rad(-20.0), 1.0)
	# Overhead view of the airport, roads and city.
	await _scenario("v4_top", {"mode": "free", "id": "free", "start": "gate_engines_running"}, "TOP", func(f):
		_quiet(f)
		f.camera.top_height = 2200.0, 1.0)
	if OS.has_environment("ONLY_TOP"):
		GameState.settings.quality = int(OS.get_environment("ONLY_TOP"))
		await _scenario("v4_top_q%s" % OS.get_environment("ONLY_TOP"), {"mode": "free", "id": "free", "start": "gate_engines_running"}, "TOP", func(f):
			_quiet(f)
			f.camera.top_height = 2200.0, 1.0)
		GameState.settings.quality = 1
		return
	# Ground level near the terminal: car park, kerb road, highway, vehicles with labels.
	await _scenario("v4_landside", {"mode": "free", "id": "free", "start": "gate_engines_running"}, "ORBIT", func(f):
		_quiet(f)
		f.camera.orbit_yaw = deg_to_rad(20.0)
		f.camera.orbit_pitch = deg_to_rad(25.0)
		f.camera.orbit_dist = 260.0, 1.0)
	# AI traffic with labels and its own livery.
	await _scenario("v4_traffic", {"mode": "free", "id": "free", "start": "runway_hold"}, "COCKPIT", func(f):
		_quiet(f)
		var ap: Airport = f.world.airports["SKC"]
		f.traffic._spawn_arrival(ap)
		f.traffic.planes[0].along = -1600.0
		for i in 60 * 20:
			f._sim_step(1.0 / 60.0)
		f.traffic._update_labels()
		f.camera.look_yaw = deg_to_rad(40.0)
		f.camera.look_pitch = deg_to_rad(-2.0), 0.3)
	# Night taxi: car lights, street lights, taxiway lights.
	await _scenario("v4_night", {"mode": "mission", "id": "M4_night"}, "WIDE", func(f):
		_quiet(f)
		f.camera.orbit_dist = 120.0, 1.5)
	GameState.settings.coach = true


func _coach_shots() -> void:
	# 1. Cold & dark: the coach says "tap BAT"; the hand taps OVHD (BAT is inside).
	await _scenario("coach_bat", {"mode": "mission", "id": "M1_first_revenue"}, "COCKPIT", func(f):
		f.lesson_next()
		for i in 5: f._update_help(0.1)
		_hand(f, "ovh.battery", 0.6), 0.05)
	# 2. Same step with the panel open: hand on the BAT switch, DO IT FOR ME offered.
	await _scenario("coach_bat_open", {"mode": "mission", "id": "M1_first_revenue"}, "COCKPIT", func(f):
		f.lesson_next()
		f.ui.open_panel("overhead")
		for i in 5: f._update_help(0.1)
		f._help_demos = 2
		f.ui.set_doit(true)
		_hand(f, "ovh.battery", 0.6), 0.05)
	# 3. The user's screenshot: taxiing at 50+ kt -> "Too fast! Slide THRUST down", hand drags the lever.
	await _scenario("coach_taxi_fast", {"mode": "lesson", "id": "L3_taxi"}, "COCKPIT", func(f):
		f.atc.set_state(ATC.S.TAXI)
		f.sys.parking_brake = false
		f.sys.throttle = 0.75
		f.lesson.jump_to(5)
		for i in 60 * 30:
			f._sim_step(1.0 / 60.0)
			if f.fm.gs_kt > 45.0:
				break
		for i in 12: f._update_help(0.1)
		_hand(f, "throttle", 1.9), 0.05)
	# 4. Out of control in the air: tilting right -> stick pad glows red, hand drags LEFT.
	await _scenario("coach_bank", {"mode": "free", "id": "free", "start": "approach"}, "COCKPIT", func(f):
		f.lesson_next()
		f.ap.disengage()
		f.fm.basis = Basis.from_euler(Vector3(f.fm.pitch, -f.fm.heading, -deg_to_rad(55.0)), EULER_ORDER_YXZ)
		f._sim_step(1.0 / 60.0)
		for i in 12: f._update_help(0.1)
		_hand(f, "yoke", 1.8), 0.05)
	# 5. Takeoff: "NOW! drag the stick DOWN", hand on the yoke pad.
	await _scenario("coach_rotate", {"mode": "free", "id": "free", "start": "runway"}, "COCKPIT", func(f):
		f.lesson_next()
		f.sys.parking_brake = false
		f.sys.throttle = 1.0
		for i in 60 * 60:
			f._sim_step(1.0 / 60.0)
			if f.fm.ias_kt > f.vr:
				break
		for i in 12: f._update_help(0.1)
		_hand(f, "yoke", 1.7), 0.05)


func _menu2() -> void:
	GameState.progress.badges = {"butter": "2026-11-30", "first_solo": "2026-11-30", "night_owl": "2026-11-30"}
	var m: Node = load("res://scenes/main_menu.tscn").instantiate()
	add_child(m)
	await _frames(15)
	m.show_challenges()
	await _frames(8)
	_save("menu_challenges")
	m.show_settings()
	await _frames(8)
	_save("menu_settings")
	m.show_logbook()
	await _frames(8)
	_save("menu_logbook")
	m.queue_free()
	await _frames(2)


func _perf() -> void:
	for q in ([0] if OS.has_environment("PHIDE") else [0, 2]):
		GameState.settings.quality = q
		GameState.session = {"mode": "mission", "id": "M6_checkride"}
		var f: Node = load("res://scenes/flight.tscn").instantiate()
		add_child(f)
		await _frames(5)
		f.audio.enabled = false
		f.camera.set_mode("WIDE")
		if OS.has_environment("PHIDE"):
			for h in OS.get_environment("PHIDE").split(","):
				match h:
					"roads": f.world.roads.visible = false; f.world.roads.cars.clear()
					"terrain": f.world.get_node("Terrain").material_override = StandardMaterial3D.new()
					"labels": GameState.settings.traffic_labels = false
					"traffic": f.traffic.visible = false
		await _frames(30)
		var t0 := Time.get_ticks_usec()
		await _frames(90)
		var ms := (Time.get_ticks_usec() - t0) / 90000.0
		print("PERF quality=%s  %.1f ms/frame (software renderer)" % [GameState.QUALITY_NAMES[q], ms])
		_save("perf_quality_%d" % q)
		f.queue_free()
		await _frames(3)
	GameState.settings.quality = 1


func _menu() -> void:
	var m: Node = load("res://scenes/main_menu.tscn").instantiate()
	add_child(m)
	await _frames(20)
	m.show_lessons()
	await _frames(10)
	_save("menu_lessons")
	m.show_missions()
	await _frames(10)
	_save("menu_missions")
	m.queue_free()
	await _frames(2)


func _scenario(name: String, session: Dictionary, cam: String, setup: Callable, sim_seconds := 1.0) -> void:
	GameState.session = session
	var f: Node = load("res://scenes/flight.tscn").instantiate()
	add_child(f)
	await _frames(3)
	f.audio.enabled = false
	f.audio.voice_enabled = false
	f.camera.set_mode(cam)
	setup.call(f)
	await _frames(int(sim_seconds * 60))
	_save(name)
	f.queue_free()
	get_tree().paused = false
	await _frames(3)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	var img := get_viewport().get_texture().get_image()
	img.save_png(out_dir.path_join(name + ".png"))
	print("saved ", name)


# ============================================================ v4.6: park & shut down
func _gate_arrival(f) -> void:
	if f._brief_open:
		f.lesson_next()
	f.sys.set_cold_and_dark()
	f.sys.set_engines_running()
	f.sys.taxi_lights = true
	f.sys.transponder = true
	f.sys.parking_brake = true
	f.fm.place_on_ground(f.dest.gate, float(f.dest.get("gate_heading", 180.0)))
	f.landed = true
	f.monitor.took_off = true
	f.atc.set_state(ATC.S.TAXI_IN)
	f.dest_ap.set_bridge(false, true)
	_steps(f, 1.0)


func _steps(f, seconds: float) -> void:
	for i in int(seconds * 60.0):
		f._sim_step(1.0 / 60.0)
		if i % 6 == 0:
			f._update_help(0.1)


func _v46_shots(pick := "") -> void:
	if pick == "settings":
		var m: Node = load("res://scenes/main_menu.tscn").instantiate()
		add_child(m)
		await _frames(20)
		m.show_settings()
		await _frames(20)
		_save("v46_settings")
		m.queue_free()
		return
	if pick == "bridge":
		await _v46_bridge()
		return
	# Coach: engines off (PED open, ENG 1 FUEL highlighted, hand shows the tap).
	await _scenario("v46_engines_off", {"mode": "mission", "id": "M1_first_revenue"}, "COCKPIT", func(f):
		_gate_arrival(f)
		f.coach_do("apu_start")
		_steps(f, 10.0)
		f.ui.open_panel("pedestal"), 3.0)
	# Engines spooling down: keep the beacon on.
	await _scenario("v46_spin_down", {"mode": "mission", "id": "M1_first_revenue"}, "COCKPIT", func(f):
		_gate_arrival(f)
		f.coach_do("apu_start")
		_steps(f, 10.0)
		f.coach_do("eng_off:0")
		f.coach_do("eng_off:1")
		_steps(f, 2.0), 0.5)
	await _v46_bridge()
	# Cold & dark: everything off, screens dark, the coach says well done.
	await _scenario("v46_cold_dark", {"mode": "mission", "id": "M1_first_revenue"}, "COCKPIT", func(f):
		_gate_arrival(f)
		f.coach_do("apu_start")
		_steps(f, 10.0)
		for a in ["eng_off:0", "eng_off:1"]:
			f.coach_do(a)
		_steps(f, 8.0)
		for a in ["beacon_off", "belts_off", "pumps_off", "light_off:taxi", "light_off:nav", "light_off:strobe", "light_off:land", "xpdr_off", "apu_off"]:
			f.coach_do(a)
		_steps(f, 2.0)
		f.coach_do("battery_off")
		_steps(f, 1.0), 0.05)
	# Debrief with the shutdown line.
	await _scenario("v46_debrief", {"mode": "mission", "id": "M1_first_revenue"}, "COCKPIT", func(f):
		_gate_arrival(f)
		f.coach_do("apu_start")
		_steps(f, 10.0)
		for a in ["eng_off:0", "eng_off:1"]:
			f.coach_do(a)
		_steps(f, 8.0)
		for a in ["beacon_off", "belts_off", "pumps_off", "light_off:taxi", "light_off:nav", "light_off:strobe", "light_off:land", "xpdr_off", "apu_off"]:
			f.coach_do(a)
		_steps(f, 2.0)
		f.coach_do("battery_off")
		_steps(f, 6.0), 1.0)
	# The new lesson: just landed, slow down.
	await _scenario("v46_lesson", {"mode": "lesson", "id": "L8_shutdown"}, "COCKPIT", func(f): pass, 3.0)


func _v46_bridge() -> void:
	# Outside: engines off, seat belts off, the jet bridge drives to the door.
	await _scenario("v46_bridge", {"mode": "mission", "id": "M1_first_revenue"}, "TOP", func(f):
		f.camera.top_height = 110.0
		_gate_arrival(f)
		f.coach_do("apu_start")
		_steps(f, 10.0)
		f.coach_do("eng_off:0")
		f.coach_do("eng_off:1")
		_steps(f, 8.0)
		f.coach_do("beacon_off")
		f.coach_do("belts_off")
		_steps(f, 1.0), 5.0)


# ============================================================ v4.7: traffic + accidents
func _v47_collide(f) -> void:
	if f._brief_open:
		f.lesson_next()
	for i in 60:
		f._sim_step(1.0 / 60.0)
	var deps: Array = f.traffic.planes.filter(func(q): return q.kind == "departure")
	var p = deps[0]
	# Taxi the player into the first plane in the queue.
	f.fm.place_on_ground(p.fm.pos + FlightModel.heading_vector(deg_to_rad(p.fm.heading_deg)) * 60.0, p.fm.heading_deg + 180.0)
	f.sys.set_engines_running()
	f._sim_step(1.0 / 60.0)
	p.fm.pos = f.fm.pos + Vector3(5, 0, 0)
	p.fm.on_ground = true
	p.height = 0.0
	f._check_traffic()


func _v47_shots(pick := "") -> void:
	GameState.settings.traffic = 2
	if pick == "" or pick == "settings":
		var m: Node = load("res://scenes/main_menu.tscn").instantiate()
		add_child(m)
		await _frames(20)
		m.show_settings()
		await _frames(20)
		_save("v47_settings")
		m.queue_free()
	if pick == "" or pick == "queue":
		await _scenario("v47_queue", {"mode": "mission", "id": "M1_first_revenue"}, "TOP", func(f):
			if f._brief_open:
				f.lesson_next()
			var deps: Array = f.traffic.planes.filter(func(q): return q.kind == "departure")
			if not deps.is_empty():
				f.fm.place_on_ground(deps[deps.size() - 1].fm.pos + Vector3(-120, 0, 0), 90.0)
			f.camera.top_height = 420.0, 3.0)
	if pick == "" or pick == "crash":
		await _scenario("v47_crash", {"mode": "mission", "id": "M1_first_revenue"}, "COCKPIT", _v47_collide, 0.2)
	if pick == "" or pick == "report":
		await _scenario("v47_report", {"mode": "mission", "id": "M1_first_revenue"}, "COCKPIT", _v47_collide, 8.0)
	GameState.settings.traffic = 1


# ============================================================ v4.8: realistic cockpits
## Whole-game sweep: start every lesson, mission, challenge and free-flight variant, let it
## run (guidance-following hands in the air), log the state and grab a screenshot.
func _sweep(pick := "") -> void:
	GameState.settings.traffic = 1
	var list: Array = []
	for l in GameState.lessons:
		list.append(["lesson_" + l.id, {"mode": "lesson", "id": l.id}, "SC-320"])
	for m in GameState.missions:
		list.append(["mission_" + m.id, {"mode": "mission", "id": m.id}, ""])
	for c in GameState.challenges:
		list.append(["challenge_" + c.id, {"mode": "challenge", "id": c.id}, ""])
	for plane in ["SC-320", "SC-T72", "SC-190", "SC-350"]:
		for st in ["gate_cold", "gate_engines_running", "runway", "airborne_climb", "final"]:
			list.append(["free_%s_%s" % [plane, st], {"mode": "free", "id": "free", "start": st, "aircraft": plane}, plane])
		for tw in [["night", "rain"], ["sunset", "low_cloud"], ["day", "crosswind"]]:
			list.append(["free_%s_final_%s_%s" % [plane, tw[0], tw[1]], {"mode": "free", "id": "free", "start": "final", "aircraft": plane, "time": tw[0], "weather": tw[1]}, plane])
		for l in ["L4_takeoff", "L7_landing", "L8_shutdown"]:
			list.append(["lesson_%s_%s" % [l, plane], {"mode": "lesson", "id": l}, plane])
	for item in list:
		if pick != "" and not str(item[0]).contains(pick):
			continue
		if item[2] != "":
			GameState.settings.aircraft = item[2]
		print("SWEEP_BEGIN ", item[0])
		GameState.session = item[1]
		var f: Node = load("res://scenes/flight.tscn").instantiate()
		add_child(f)
		await _frames(3)
		f.audio.enabled = false
		f.audio.voice_enabled = false
		var coach0: String = f.ui.instr_text.get_parsed_text() if f.ui.instr_text else ""
		f.lesson_next()
		_fly(f, 8.0)
		await _frames(30)
		_save("sweep_" + str(item[0]))
		print("SWEEP_END %s | crash=%s agl=%.0f ias=%.0f vs=%.0f ground=%s phase=%s | coach0=%s | coach=%s" % [item[0], f.monitor.crash_reason, f.fm.agl_ft, f.fm.ias_kt, f.fm.vs_fpm, f.fm.on_ground, f.phase_text(), coach0.replace("\n", " ").left(90), (f.ui.instr_text.get_parsed_text() if f.ui.instr_text else "").replace("\n", " ").left(90)])
		f.queue_free()
		get_tree().paused = false
		Engine.time_scale = 1.0
		await _frames(3)
	GameState.settings.aircraft = "SC-320"
	# Every popup once, the pause menu and the debrief.
	GameState.session = {"mode": "free", "id": "free", "start": "gate_engines_running"}
	var p: Node = load("res://scenes/flight.tscn").instantiate()
	add_child(p)
	await _frames(3)
	p.audio.enabled = false
	p.audio.voice_enabled = false
	for pn in ["overhead", "pedestal", "fcu", "checklist", "atc"]:
		print("SWEEP_BEGIN popup_" + pn)
		p.ui.open_panel(pn)
		await _frames(20)
		_save("sweep_popup_" + pn)
		print("SWEEP_END popup_" + pn)
	p.ui.open_panel("")
	p.queue_free()
	await _frames(3)


func _v49_shots() -> void:
	GameState.settings.traffic = 0
	var fin := {"mode": "free", "id": "free", "start": "final", "aircraft": "SC-320"}
	await _scenario("v49_overhead", fin, "COCKPIT", func(f):
		_quiet(f)
		f.sys.beacon = true; f.sys.strobe = true; f.sys.landing_lights = true
		f.camera.glance_return = false
		f.camera.look_pitch = deg_to_rad(30.0), 1.0)
	var rain := fin.duplicate(); rain["weather"] = "rain"
	await _scenario("v49_rain", rain, "COCKPIT", func(f): _quiet(f), 3.0)
	for visor in [false, true]:
		var sun := {"mode": "free", "id": "free", "start": "final", "aircraft": "SC-T72", "time": "sunset"}
		await _scenario("v49_sunset_visor_%s" % ("down" if visor else "up"), sun, "COCKPIT", func(f):
			_quiet(f)
			f.camera.glance_return = false
			var to_sun: Vector3 = f.world.sun.global_transform.basis.z
			var fwd: Vector3 = -f.fm.basis.z
			f.camera.look_yaw = -atan2(fwd.cross(to_sun).y, fwd.dot(to_sun)) * -1.0
			f.visual.visor_down = visor, 1.5)
	var night := fin.duplicate(); night["time"] = "night"; night["weather"] = "rain"
	await _scenario("v49_night_beams", night, "COCKPIT", func(f): _quiet(f); f.sys.landing_lights = true, 1.5)
	GameState.settings.left_hand = 1
	await _scenario("v49_left_hand", {"mode": "free", "id": "free", "start": "gate_engines_running", "aircraft": "SC-190"}, "COCKPIT", func(f): _quiet(f), 1.0)
	GameState.settings.left_hand = 0


func _v48_shots(pick := "", tag := "") -> void:
	GameState.settings.traffic = 1
	for plane in ["SC-320", "SC-T72", "SC-190", "SC-350"]:
		if pick != "" and pick != plane and pick != "final" and pick != "gate":
			continue
		if pick == "" or pick == plane or pick == "final":
			await _scenario("v48%s_final_%s" % [tag, plane], {"mode": "free", "id": "free", "start": "final", "aircraft": plane}, "COCKPIT", func(f): _quiet(f), 1.5)
		if pick == "" or pick == plane or pick == "gate":
			await _scenario("v48%s_gate_%s" % [tag, plane], {"mode": "free", "id": "free", "start": "gate_engines_running", "aircraft": plane}, "COCKPIT", func(f): _quiet(f), 1.0)
	if pick == "" or pick == "extra":
		await _scenario("v48%s_outside_T72" % tag, {"mode": "free", "id": "free", "start": "final", "aircraft": "SC-T72"}, "WIDE", func(f): _quiet(f), 1.5)
		await _scenario("v48%s_night_320" % tag, {"mode": "free", "id": "free", "start": "final", "time": "night", "aircraft": "SC-320"}, "COCKPIT", func(f): _quiet(f), 1.5)
		await _scenario("v48%s_night_T72" % tag, {"mode": "free", "id": "free", "start": "final", "time": "night", "aircraft": "SC-T72"}, "COCKPIT", func(f): _quiet(f), 1.5)


# ============================================================ SkyCadet 2.0 look test
func _premium_shots(only: String) -> void:
	var list := [
		["p_climb_wide", {"mode": "free", "id": "free", "start": "airborne_climb"}, "WIDE"],
		["p_cruise_orbit", {"mode": "free", "id": "free", "start": "airborne_level"}, "ORBIT"],
		["p_final_orbit", {"mode": "free", "id": "free", "start": "final"}, "ORBIT"],
		["p_runway_wide", {"mode": "free", "id": "free", "start": "runway"}, "WIDE"],
		["p_final_cockpit", {"mode": "free", "id": "free", "start": "final"}, "COCKPIT"],
		["p_sunset_orbit", {"mode": "free", "id": "free", "start": "airborne_level", "time": "sunset"}, "ORBIT"],
		["p_night_orbit", {"mode": "free", "id": "free", "start": "airborne_level", "time": "night"}, "ORBIT"],
		["p_rain_wide", {"mode": "free", "id": "free", "start": "final", "weather": "rain"}, "WIDE"],
	]
	for s in list:
		if only != "" and not only.split(",").has(str(s[0]).trim_prefix("p_")):
			continue
		await _scenario(s[0], s[1], s[2], func(f): _quiet(f), 1.5)
