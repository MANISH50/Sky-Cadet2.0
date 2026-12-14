extends Node
## Headless test suite. Run:
##   godot --headless --path . res://tests/run_tests.tscn
## Exits with code 0 when everything passes.

var failures := 0
var passes := 0
const DT := 1.0 / 60.0


func check(cond: bool, name: String, detail := "") -> void:
	if cond:
		passes += 1
		print("  PASS  ", name, ("  (" + detail + ")") if detail != "" else "")
	else:
		failures += 1
		print("  FAIL  ", name, ("  (" + detail + ")") if detail != "" else "")


func _ready() -> void:
	if OS.has_environment("ONLY"):
		GameState.persist = false
		GameState.progress.full_pilot = true
		GameState.settings.assist = 1
		for n in OS.get_environment("ONLY").split(","):
			await call(n)
		print("== %d passed, %d failed ==" % [passes, failures])
		get_tree().quit(1 if failures > 0 else 0)
		return
	if OS.has_environment("ONLY_STEADY"):
		GameState.persist = false
		GameState.settings.assist = 1
		await test_steady_stick()
		await test_hand_fly_hints()
		print("== %d passed, %d failed ==" % [passes, failures])
		get_tree().quit()
		return
	if OS.has_environment("ONLY_OBEDIENT"):
		GameState.persist = false
		GameState.settings.assist = 1
		await test_obedient_beginner()
		get_tree().quit()
		return
	print("== SkyCadet tests ==")
	GameState.persist = false
	GameState.progress.full_pilot = true
	GameState.settings.assist = 1
	test_atmosphere()
	test_vspeeds()
	test_takeoff_roll()
	test_stall()
	test_idle_glide()
	test_level_flight_hands_off()
	test_turn()
	test_taxi_handling()
	test_engine_start()
	test_apu_needed_for_start()
	test_lesson_conditions_parse()
	test_checklist_conditions_parse()
	test_ils_geometry()
	test_badges()
	test_beginner_assists()
	test_graphics_levels()
	test_no_scripts_guard()
	await test_pack_job()
	await test_packs_flow()
	await test_full_flight_scene()
	GameState.settings.quality = 0
	await test_full_flight_scene()
	GameState.settings.quality = 2
	await test_full_flight_scene()
	GameState.settings.quality = 1
	await test_lesson_scene()
	await test_flight_director()
	await test_rewind()
	await test_pushback()
	await test_traffic_runway_safety()
	await test_challenges_load()
	await test_coach_rules()
	await test_coach_recovery()
	await test_hand_hint()
	await test_obedient_beginner()
	await test_roads_and_traffic()
	test_single_action_steps()
	await test_auto_takeoff_clearance()
	await test_history_and_timer()
	await test_steady_stick()
	await test_hand_fly_hints()
	await test_servicing()
	await test_easy_stick()
	await test_flying_school()
	test_aircraft_types()
	test_premium_visual()
	await test_aircraft_level_speed()
	await test_aircraft_beginner_flights()
	await test_v45_planes()
	await test_v45_goaround_route()
	await test_v45_places()
	await test_v46_shutdown()
	test_v46_engine_sound()
	await test_v47_traffic_queue()
	await test_v47_crash()
	await test_v48_flight_deck()
	await test_v49_realism()
	await test_landing_guide()
	await test_full_pilot()
	await test_menu_scroll()
	await test_qa_fixes()
	await test_autoland()
	print("== %d passed, %d failed ==" % [passes, failures])
	get_tree().quit(1 if failures > 0 else 0)


func new_fm(pax := 120) -> FlightModel:
	var fm := FlightModel.new()
	fm.payload_kg = pax * 100.0
	fm.fuel_kg = 7000.0
	return fm


func test_atmosphere() -> void:
	print("atmosphere")
	check(is_equal_approx(FlightModel.density(0.0), 1.225), "sea level density")
	check(absf(FlightModel.density(3048.0) - 0.905) < 0.01, "density at 10 000 ft", str(FlightModel.density(3048.0)))


func test_vspeeds() -> void:
	print("v-speeds")
	var fm := new_fm()
	var v := fm.v_speeds()
	check(v.vr > 125 and v.vr < 155, "VR plausible for a 61 t airliner", str(v))
	check(v.vapp > 120 and v.vapp < 150, "Vapp plausible", str(v.vapp))
	check(v.v1 < v.vr and v.vr < v.v2, "V1 < VR < V2")


func test_takeoff_roll() -> void:
	print("takeoff roll")
	var fm := new_fm()
	var sys := AircraftSystems.new()
	sys.set_engines_running()
	sys.parking_brake = false
	sys.flaps_lever = 2
	fm.flaps_deg = 5.0
	fm.place_on_ground(Vector3.ZERO, 90.0)
	sys.throttle = 1.0
	var v := fm.v_speeds()
	var t := 0.0
	var dist_vr := -1.0
	var lift_off_dist := -1.0
	while t < 90.0:
		if fm.ias_kt >= v.vr:
			if dist_vr < 0.0:
				dist_vr = fm.pos.x
			fm.elevator = 0.65 if fm.pitch_deg < 14.0 else 0.0
		sys.update(1.0 / 60.0, fm)
		fm.step(1.0 / 60.0)
		t += 1.0 / 60.0
		if not fm.on_ground and lift_off_dist < 0.0:
			lift_off_dist = fm.pos.x
		if fm.agl_ft > 400:
			break
	check(dist_vr > 900.0 and dist_vr < 2200.0, "ground roll to VR 900-2200 m", "%.0f m" % dist_vr)
	check(lift_off_dist > 0.0 and lift_off_dist < 2700.0, "lifts off before the end of a 3 km runway", "%.0f m" % lift_off_dist)
	check(fm.agl_ft > 400.0, "climbs to 400 ft", "%.0f ft after %.0f s, VS %.0f" % [fm.agl_ft, t, fm.vs_fpm])
	check(not fm.tail_strike, "no tail strike with a normal rotation")


func test_stall() -> void:
	print("stall")
	var fm := new_fm()
	fm.place_in_air(Vector3(0, 3000, 0), 90.0, 130.0, 0.0)
	var t := 0.0
	var warned := false
	var stalled := false
	while t < 30.0:
		fm.elevator = 1.0
		fm.step(1.0 / 60.0)
		warned = warned or fm.stall_warning
		stalled = stalled or fm.stalled
		t += 1.0 / 60.0
	check(warned, "stall warning when pulling at low speed")
	check(stalled, "aircraft stalls when the pull is held")


func test_idle_glide() -> void:
	print("idle glide")
	var fm := new_fm()
	fm.place_in_air(Vector3(0, 3000, 0), 90.0, 220.0, 0.0)
	for i in 60 * 60:
		fm.step(1.0 / 60.0)
	check(fm.pos.y < 3000.0 - 300.0, "aircraft descends with idle thrust", "%.0f m" % fm.pos.y)
	check(fm.ias_kt > 150.0 and fm.ias_kt < 320.0, "airspeed stays sane hands-off", "%.0f kt" % fm.ias_kt)
	check(absf(fm.roll_deg) < 5.0, "wings stay level", "%.1f deg" % fm.roll_deg)


func test_level_flight_hands_off() -> void:
	print("cruise thrust hands-off")
	var fm := new_fm()
	var sys := AircraftSystems.new()
	sys.set_airborne(0, false)
	sys.throttle = 0.62
	fm.gear_pos = 0.0
	fm.place_in_air(Vector3(0, 3000, 0), 90.0, 250.0, 0.0)
	var alt0 := fm.pos.y
	var max_dev := 0.0
	for i in 60 * 90:
		sys.update(1.0 / 60.0, fm)
		fm.step(1.0 / 60.0)
		max_dev = maxf(max_dev, absf(fm.pos.y - alt0))
	check(max_dev < 900.0, "phugoid stays bounded over 90 s", "max dev %.0f m, now %.0f kt" % [max_dev, fm.ias_kt])


func test_turn() -> void:
	print("banked turn")
	var fm := new_fm()
	var sys := AircraftSystems.new()
	sys.set_airborne(0, false)
	sys.throttle = 0.7
	fm.gear_pos = 0.0
	fm.place_in_air(Vector3(0, 3000, 0), 90.0, 250.0, 0.0)
	var h0 := fm.heading_deg
	for i in 60 * 30:
		fm.aileron = 0.5 if fm.roll_deg < 25.0 else 0.0
		fm.elevator = 0.15
		sys.update(1.0 / 60.0, fm)
		fm.step(1.0 / 60.0)
	var turned := wrapf(fm.heading_deg - h0, -180, 180)
	check(turned > 30.0, "right bank turns the aircraft right", "%.0f deg in 30 s, bank %.0f" % [turned, fm.roll_deg])


func test_taxi_handling() -> void:
	print("taxi handling")
	var fm := new_fm()
	var sys := AircraftSystems.new()
	sys.set_engines_running()
	sys.parking_brake = false
	fm.place_on_ground(Vector3.ZERO, 0.0)
	sys.throttle = 0.25
	_run(sys, fm, 12.0)
	sys.throttle = 0.0
	_run(sys, fm, 30.0)
	check(fm.gs_kt > 4.0 and fm.gs_kt < 30.0, "breakaway thrust then idle gives a taxi speed", "%.1f kt" % fm.gs_kt)
	var h0 := fm.heading_deg
	fm.rudder = 0.5
	_run(sys, fm, 2.0)
	var rate := wrapf(fm.heading_deg - h0, -180, 180) / 2.0
	check(rate > 1.0 and rate < 15.0, "half tiller turns gently", "%.1f deg/s at %.0f kt" % [rate, fm.gs_kt])
	fm.rudder = 0.0
	sys.parking_brake = false
	fm.brake = 1.0
	for i in 600:
		sys.update(1.0 / 60.0, fm)
		fm.brake = 1.0
		fm.step(1.0 / 60.0)
	check(fm.gs_kt < 0.5, "brakes stop the aircraft", "%.2f kt" % fm.gs_kt)


func test_engine_start() -> void:
	print("engine start sequence")
	var fm := new_fm()
	fm.place_on_ground(Vector3.ZERO, 0.0)
	var sys := AircraftSystems.new()
	sys.set_cold_and_dark()
	sys.battery = true
	sys.apu_master = true
	sys.apu_start = true
	_run(sys, fm, 40.0)
	check(sys.apu_running, "APU reaches AVAIL", "%.0f%%" % sys.apu_n)
	sys.apu_bleed = true
	sys.fuel_pumps = true
	sys.eng_mode_start = true
	sys.engines[1].start = true
	_run(sys, fm, 15.0)
	check(sys.engines[1].n2 > 20.0, "engine 2 cranks above 20% N2", "%.1f" % sys.engines[1].n2)
	sys.engines[1].fuel = true
	_run(sys, fm, 30.0)
	check(sys.engine_running(1), "engine 2 lights off and stabilises", sys.engine_state_name(1))
	check(not sys.engines[1].hot_start, "no hot start when fuel added after 20% N2")
	check(absf(sys.engines[1].n1 - 20.0) < 1.0, "idle N1 about 20%", "%.1f" % sys.engines[1].n1)


func test_apu_needed_for_start() -> void:
	print("no bleed air, no start")
	var fm := new_fm()
	fm.place_on_ground(Vector3.ZERO, 0.0)
	var sys := AircraftSystems.new()
	sys.set_cold_and_dark()
	sys.battery = true
	sys.eng_mode_start = true
	sys.engines[0].start = true
	_run(sys, fm, 10.0)
	check(sys.engines[0].n2 < 1.0, "engine does not crank without APU bleed")


func _run(sys: AircraftSystems, fm: FlightModel, seconds: float) -> void:
	for i in int(seconds * 60.0):
		sys.update(1.0 / 60.0, fm)
		fm.step(1.0 / 60.0)


func test_lesson_conditions_parse() -> void:
	print("lesson data")
	var bad := 0
	var count := 0
	for l in GameState.lessons:
		for st in l.steps:
			var c: String = st.get("cond", "")
			if c == "":
				continue
			count += 1
			var e := Expression.new()
			if e.parse(c, ["s", "f", "w", "ap"]) != OK:
				bad += 1
				print("    bad condition in ", l.id, ": ", c, " -> ", e.get_error_text())
	check(GameState.lessons.size() == 20, "20 lessons loaded (7 + 8 Flying School + park & shut down + 4 Landing & Emergencies)")
	check(GameState.missions.size() >= 5, "missions loaded", str(GameState.missions.size()))
	check(bad == 0, "all %d lesson conditions parse" % count)


func test_checklist_conditions_parse() -> void:
	var bad := 0
	for cl in CockpitUI.CHECKLISTS:
		for item in cl.items:
			var e := Expression.new()
			if e.parse(item[2], ["s", "f", "w", "ap"]) != OK:
				bad += 1
				print("    bad checklist condition: ", item[2])
	check(bad == 0, "all checklist conditions parse")


func test_ils_geometry() -> void:
	print("ILS geometry")
	var appr := {"threshold": Vector3(-1500, 0, 0), "heading": 90.0, "length": 3000.0}
	var on := Autopilot.ils_deviation_for(appr, Vector3(-1500 - 5000, tan(deg_to_rad(3.0)) * 5300.0, 0))
	check(absf(on.gs_deg) < 0.05 and absf(on.loc_deg) < 0.05, "on the beam at 5 km", str(on))
	var right := Autopilot.ils_deviation_for(appr, Vector3(-6500, 280, 300))
	check(right.loc_deg > 0.0, "south of runway 09 course is right of course")


# ---------------------------------------------------------------- integration
func _spawn(session: Dictionary) -> Node:
	GameState.session = session
	var scene: PackedScene = load("res://scenes/flight.tscn")
	var f := scene.instantiate()
	add_child(f)
	await get_tree().process_frame
	return f


func test_full_flight_scene() -> void:
	print("integration: scripted takeoff, autopilot route, ILS and landing (SKC -> HBF)")
	var f = await _spawn({"mode": "mission", "id": "M1_first_revenue"})
	f.set_physics_process(false)
	f.audio.voice_enabled = false
	f.audio.enabled = false
	# Fast-forward through the ground phase by configuring as if the pilot did the flows.
	f._apply_start("runway")
	f.atc.set_state(ATC.S.TAKEOFF)
	f.sys.parking_brake = false
	f.sys.seatbelt_sign = true
	f.sys.throttle = 1.0
	var vs: Dictionary = f.fm.v_speeds()
	var t := 0.0
	var max_t := 60.0 * 30.0
	var phase := "takeoff"
	var dt := 1.0 / 60.0
	var touchdown := {}
	var loc_cap := false
	var gs_cap := false
	while t < max_t and not f.finished:
		var fm: FlightModel = f.fm
		var sys: AircraftSystems = f.sys
		match phase:
			"takeoff":
				if fm.ias_kt > vs.vr:
					f.ui.yoke.value = Vector2(0, 0.6 if fm.pitch_deg < 13.0 else 0.0)
				if fm.agl_ft > 50:
					sys.gear_down = false
				if fm.agl_ft > 1200:
					f.ui.yoke.value = Vector2.ZERO
					sys.flaps_lever = 0
					f.ap.alt_sel = 10000
					f.ap.spd_sel = 250
					f.ap.athr_on = true
					f.ap.engage(fm)
					f.ap.lateral_mode = "NAV"
					phase = "enroute"
			"enroute":
				if f.atc.state == ATC.S.APPROACH:
					f.ap.alt_sel = 3000
					f.ap.spd_sel = 210
					f.ap.appr_armed = true
					phase = "approach"
			"approach":
				loc_cap = loc_cap or f.ap.loc_captured
				gs_cap = gs_cap or f.ap.gs_captured
				# Standard deceleration and configuration schedule.
				if sys.flaps_lever < 1 and fm.ias_kt < 225:
					sys.flaps_lever = 1
				if f.ap.loc_captured:
					f.ap.spd_sel = minf(f.ap.spd_sel, 180)
					if sys.flaps_lever < 2 and fm.ias_kt < 205:
						sys.flaps_lever = 2
				if f.ap.gs_captured:
					sys.gear_down = true
					if sys.flaps_lever < 3 and fm.ias_kt < 195:
						sys.flaps_lever = 3
					if sys.flaps_lever < 4 and fm.ias_kt < 180 and fm.gear_pos > 0.9:
						sys.flaps_lever = 4
						f.ap.spd_sel = vs.vapp
						sys.spoilers_armed = true
						sys.autobrake = 2
				if fm.agl_ft < 200:
					f.ap.disengage()
					phase = "flare"
			"flare":
				# Hold the glide path, then flare at 30 ft.
				var dev: Dictionary = f.ils
				var e := 0.0
				if fm.agl_ft > 35:
					e = clampf(-dev.gs_deg * 0.6 - fm.vs_fpm / 3000.0 - 0.25, -0.5, 0.5)
					e = clampf((-750.0 - fm.vs_fpm) / 1500.0 + (fm.alpha_trim - fm.alpha) * 0.0, -0.5, 0.5)
				else:
					f.ap.athr_on = false
					sys.throttle = 0.0
					e = clampf((-150.0 - fm.vs_fpm) / 600.0, -0.3, 0.8)
				var ail := clampf(-fm.roll_deg * 0.05 - dev.cross_m * 0.004, -0.4, 0.4)
				f.ui.yoke.value = Vector2(ail, e)
				if fm.on_ground:
					touchdown = f.monitor.landing.duplicate()
					f.ui.yoke.value = Vector2.ZERO
					sys.reverse = true
					sys.throttle = 0.8
					phase = "rollout"
			"rollout":
				var hdg_err := wrapf(fm.heading_deg - 90.0, -180, 180)
				f.ui.rudder_lever.value = clampf(-f.runway_position().cross_m * 0.03 - hdg_err * 0.15, -0.6, 0.6)
				if fm.gs_kt < 60:
					sys.reverse = false
					sys.throttle = 0.0
				if fm.gs_kt < 20:
					f.ui.toe_brake = 1.0
				if fm.gs_kt < 1:
					break
		f._sim_step(dt)
		f.ui.refresh(dt)
		t += dt
		if OS.has_environment("SKY_DEBUG") and int(t * 60) % 1200 == 0:
			print("    t=%4.0f %-8s alt=%5.0f ias=%3.0f vs=%5.0f hdg=%3.0f wp=%d dist=%5.0f gs=%.2f loc=%.2f lat=%s vert=%s atc=%s" % [t, phase, fm.alt_ft, fm.ias_kt, fm.vs_fpm, fm.heading_deg, f.route_index, f.dist_to_dest_m, f.ils.gs_deg, f.ils.loc_deg, f.ap.lateral_mode, f.ap.vertical_mode, f.atc.state_name])
	var fm2: FlightModel = f.fm
	check(f.monitor.took_off, "aircraft took off")
	check(f.route_index >= 1, "route sequenced by NAV", "wp %d" % f.route_index)
	check(loc_cap, "localizer captured")
	check(gs_cap, "glideslope captured")
	check(not touchdown.is_empty(), "touched down", str(touchdown))
	if not touchdown.is_empty():
		check(touchdown.on_runway, "touchdown on the runway")
		check(absf(touchdown.fpm) < 600.0, "landing rate below 600 fpm", "%d fpm" % int(touchdown.fpm))
		check(touchdown.centerline_m < 15.0, "within 15 m of the centre line", "%.1f m" % touchdown.centerline_m)
	check(f.monitor.crash_reason == "", "no crash", f.monitor.crash_reason)
	check(fm2.gs_kt < 5.0 and f.on_runway, "stopped on the runway", "%.0f kt, %.0f s" % [fm2.gs_kt, t])
	check(f.monitor.total_penalty() <= 10, "examiner penalties small", str(f.monitor.penalties))
	print("    penalties: ", f.monitor.penalties)
	print("    ATC: ", f.atc.state_name, "  fuel used: %d kg" % int(f.fuel_start - fm2.fuel_kg))
	f.queue_free()
	await get_tree().process_frame


func test_lesson_scene() -> void:
	print("integration: lesson 2 (cold & dark start) driven by its own conditions")
	var f = await _spawn({"mode": "lesson", "id": "L2_start"})
	f.set_physics_process(false)
	f.audio.voice_enabled = false
	f.audio.enabled = false
	var dt := 1.0 / 60.0
	var t := 0.0
	var sys: AircraftSystems = f.sys
	# A scripted trainee who does whatever the highlighted control asks.
	while t < 400.0 and not f.lesson.done:
		var step: Dictionary = f.lesson.current()
		var h: String = step.get("highlight", "")
		if f.lesson.needs_next_button() and f.lesson.step_time > 0.5:
			f.lesson_next()
		elif f.lesson.step_time > 1.5 and Engine.get_physics_frames() % 30 == 0 or (f.lesson.step_time > 1.5 and int(t * 60) % 30 == 0):
			_trainee_action(f, h, str(step.get("cond", "")))
		f._sim_step(dt)
		t += dt
	check(f.lesson.done, "lesson completed by following the instructor", "step %d/%d after %.0f s" % [f.lesson.index, f.lesson.steps.size(), t])
	check(sys.both_engines_running, "both engines running at the end")
	f.queue_free()
	await get_tree().process_frame


func test_badges() -> void:
	print("badges")
	GameState.progress.badges = {}
	check(GameState.award_badge("butter"), "a new badge is awarded")
	check(not GameState.award_badge("butter"), "a badge is only awarded once")
	check(not GameState.award_badge("no_such_badge"), "unknown badges are rejected")
	GameState.progress.badges = {}
	var d := GameState.daily_challenge()
	check(d.get("daily", false) and d.has("goal"), "daily challenge is generated", str(d.get("title", "")))


func test_beginner_assists() -> void:
	print("beginner assists")
	var fm := new_fm()
	fm.place_in_air(Vector3(0, 3000, 0), 90.0, 220.0, 0.0)
	var fake := _AssistHost.new()
	fake.fm = fm
	GameState.settings.assist = 0
	var max_bank := 0.0
	var stalled := false
	for i in 60 * 25:
		fm.aileron = 1.0
		fm.elevator = 1.0
		fake.apply()
		fm.step(1.0 / 60.0)
		max_bank = maxf(max_bank, absf(fm.roll_deg))
		stalled = stalled or fm.stalled
	GameState.settings.assist = 1
	check(max_bank < 40.0, "bank protection holds the bank near 33 degrees", "%.0f deg" % max_bank)
	check(not stalled, "stall protection prevents a stall with full back stick")


class _AssistHost:
	## Runs the flight scene's Beginner assist logic against a bare FlightModel.
	var fm: FlightModel
	func apply() -> void:
		var crit := fm.critical_alpha()
		if fm.alpha > crit - deg_to_rad(3.0) and fm.elevator > -0.15:
			fm.elevator = minf(fm.elevator, -0.15)
		if absf(fm.roll_deg) > 33.0 and signf(fm.aileron) != -signf(fm.roll_deg):
			fm.aileron = -signf(fm.roll_deg) * 0.3


func _sim(f, seconds: float) -> void:
	for i in int(seconds * 60.0):
		f._sim_step(1.0 / 60.0)
		if f.finished:
			return


func test_flight_director() -> void:
	print("integration: hand-flying the ILS by following only the flight director bars")
	var f = await _spawn({"mode": "lesson", "id": "L6_approach"})
	f.set_physics_process(false)
	f.audio.enabled = false
	f.audio.voice_enabled = false
	f.ap.disengage()
	f.ap.athr_on = true
	f.ap.spd_sel = 180
	f.sys.flaps_lever = 2
	var fm: FlightModel = f.fm
	var g: Guidance = f.guidance
	var worst_v := 0.0
	var worst_l := 0.0
	var approach_seen := false
	for i in 60 * 200:
		# A pilot who simply puts the aircraft symbol on the flight-director cross.
		var e := clampf((g.fd_pitch - fm.pitch_deg) * 0.12 - rad_to_deg(fm.q) * 0.05, -0.6, 0.6)
		var a := clampf((g.fd_roll - fm.roll_deg) * 0.05, -0.6, 0.6)
		f.ui.yoke.value = Vector2(a, e) if g.valid else Vector2.ZERO
		f.ui.refresh(1.0 / 60.0)
		f._sim_step(1.0 / 60.0)
		if g.mode == "APPROACH":
			approach_seen = true
			if f.ils.dist_m < 12000.0:
				worst_v = maxf(worst_v, absf(g.vertical_error_m))
				worst_l = maxf(worst_l, absf(g.lateral_error_m))
		if fm.agl_ft < 300.0:
			break
	check(approach_seen, "guidance switches to APPROACH mode")
	check(worst_l < 120.0, "following the FD keeps the localizer inside 12 km", "worst %.0f m" % worst_l)
	check(worst_v < 60.0, "following the FD keeps the glide path inside 12 km", "worst %.0f m" % worst_v)
	check(f.guidance.path.size() > 0, "sky-path hoops generated")
	f.queue_free()
	await get_tree().process_frame


func test_rewind() -> void:
	print("integration: rewind and crash recovery")
	var f = await _spawn({"mode": "lesson", "id": "L7_landing"})
	f.set_physics_process(false)
	f.audio.enabled = false
	f.audio.voice_enabled = false
	_sim(f, 12.0)
	var snaps: Array = f.recorder.snaps
	var expected: Vector3 = snaps[snaps.size() - 20].fm.pos
	var pos_now: Vector3 = f.fm.pos
	f.rewind(10.0)
	check(f.fm.pos.is_equal_approx(expected), "rewind restores the position from 10 s earlier", "%.0f m back" % pos_now.distance_to(f.fm.pos))
	_sim(f, 3.0)
	check(not f.finished and f.fm.alt_ft > 300.0, "simulation continues after rewind")
	f.monitor._crash("test crash")
	f.finish_flight(false)
	check(f.finished, "crash ends the flight")
	f.rewind(10.0)
	check(not f.finished and f.monitor.crash_reason == "" and not get_tree().paused, "rewind after a crash resumes flying")
	_sim(f, 2.0)
	f.queue_free()
	get_tree().paused = false
	await get_tree().process_frame


func test_pushback() -> void:
	print("integration: pushback from the stand")
	var f = await _spawn({"mode": "mission", "id": "M1_first_revenue"})
	f.set_physics_process(false)
	f.audio.enabled = false
	f.audio.voice_enabled = false
	check(f.at_stand and absf(f.fm.heading_deg - 180.0) < 1.0, "aircraft parked nose-in at the stand")
	f.atc.request()   # clearance
	f.atc.request()   # pushback & start
	check(f.pushback_state == "approaching", "pushback approved by ATC", f.pushback_state)
	_sim(f, 10.0)
	check(f.pushback_state == "connected", "tug connects", f.pushback_state)
	f.sys.parking_brake = false
	_sim(f, 70.0)
	check(f.pushback_state == "disconnect" or f.pushback_state == "done", "pushback completes", f.pushback_state)
	check(absf(f.fm.heading_deg - 270.0) < 2.0, "aircraft faces west after the push", "%.0f deg" % f.fm.heading_deg)
	check(f.surface == "paved", "still on the apron")
	check(f.monitor.total_penalty() == 0, "no penalties during pushback", str(f.monitor.penalties))
	f.queue_free()
	await get_tree().process_frame


func test_traffic_runway_safety() -> void:
	print("integration: AI traffic never uses the runway while the player is on it")
	var f = await _spawn({"mode": "mission", "id": "M1_first_revenue"})
	f.set_physics_process(false)
	f.audio.enabled = false
	f.audio.voice_enabled = false
	f._apply_start("runway")
	f.atc.set_state(ATC.S.TAKEOFF)
	var t: Traffic = f.traffic
	t._timers["SKC_arr"] = 1.0
	t._timers["SKC_dep"] = 2.0
	var violations := 0
	var seen := {}
	for i in 60 * 300:
		f._sim_step(1.0 / 60.0)
		for p in t.planes:
			seen[p.kind + ":" + p.phase] = true
			if p.airport.code == "SKC" and p.phase in ["flare", "rollout", "lineup", "takeoff"]:
				violations += 1
	check(seen.size() > 0, "AI traffic spawned", str(seen.keys()))
	check(seen.has("arrival:goaround") or seen.has("departure:holding"), "AI yields to the player (go-around or hold)", str(seen.keys()))
	check(violations == 0, "no AI on the runway while the player occupies it", "%d frames" % violations)
	f.queue_free()
	await get_tree().process_frame


func test_challenges_load() -> void:
	print("integration: every challenge loads and its goal can be evaluated")
	for c in GameState.challenges:
		var f = await _spawn({"mode": "challenge", "id": c.id})
		f.set_physics_process(false)
		f.audio.enabled = false
		f.audio.voice_enabled = false
		_sim(f, 2.0)
		var e1 := Expression.new()
		var e2 := Expression.new()
		var ok: bool = e1.parse(str(c.end), ["s", "f", "w", "ap"]) == OK and e2.parse(str(c.goal), ["s", "f", "w", "ap"]) == OK
		if ok:
			e2.execute([f.sys, f.fm, f, f.ap], null, false)
			ok = not e2.has_execute_failed()
		check(ok and not f.finished, "challenge %s starts and evaluates" % c.id)
		f.queue_free()
		get_tree().paused = false
		await get_tree().process_frame
	# Engine cut at V1 actually fails an engine.
	var g = await _spawn({"mode": "challenge", "id": "C3_v1_cut"})
	g.set_physics_process(false)
	g.audio.enabled = false
	g.sys.parking_brake = false
	g.sys.throttle = 1.0
	_sim(g, 30.0)
	check(g.sys.engines[0].state == AircraftSystems.Eng.FAILED, "V1 cut fails engine 1 on the roll")
	g.queue_free()
	await get_tree().process_frame


func test_coach_rules() -> void:
	print("coach rules")
	var f = await _spawn({"mode": "free", "id": "free", "start": "gate_cold"})
	f.set_physics_process(false)
	f.audio.enabled = false
	var bad := []
	var raw = JSON.parse_string(FileAccess.open("res://data/coach.json", FileAccess.READ).get_as_text())
	check(f.coach.rules.size() == raw.size(), "all %d coach rules parse" % raw.size())
	for r in f.coach.rules:
		f.coach._true(r)
		if r._expr.has_execute_failed():
			bad.append(r.id)
		var h: String = r.get("highlight", "")
		if h != "" and not f.ui.controls.has(h):
			bad.append(r.id + ":" + h)
	for l in GameState.lessons:
		for st in l.steps:
			var h: String = st.get("highlight", "")
			if h != "" and not f.ui.controls.has(h):
				bad.append(l.id + ":" + h)
	check(bad.is_empty(), "every rule evaluates and every highlight exists", str(bad))
	f.lesson_next()   # dismiss the brief
	for i in 30:
		f._update_help(0.1)
	check(str(f.coach.current.get("id", "")) == "s_bat", "cold & dark: first step is the battery", str(f.coach.current.get("id", "")))
	check(f.ui.instructor.visible and "BAT" in f.ui.instr_text.text, "coach text shown", f.ui.instr_text.text)
	f.queue_free()
	await get_tree().process_frame


func test_coach_recovery() -> void:
	print("coach recovery rules")
	var cases := [
		["bank 60 right", func(fm): fm.basis = Basis.from_euler(Vector3(fm.pitch, -fm.heading, -deg_to_rad(60.0)), EULER_ORDER_YXZ), "r_bank_right"],
		["dive", func(fm): fm.basis = Basis.from_euler(Vector3(-deg_to_rad(20.0), -fm.heading, 0), EULER_ORDER_YXZ), "r_dive"],
		["nose high", func(fm): fm.basis = Basis.from_euler(Vector3(deg_to_rad(28.0), -fm.heading, 0), EULER_ORDER_YXZ), "r_nose_high|r_stall"],
	]
	for c in cases:
		var f = await _spawn({"mode": "free", "id": "free", "start": "approach"})
		f.set_physics_process(false)
		f.audio.enabled = false
		f.lesson_next()
		f.ap.disengage()
		c[1].call(f.fm)
		f._sim_step(1.0 / 60.0)
		for i in 10:
			f._update_help(0.1)
		check(str(f.coach.current.get("id", "")) in str(c[2]).split("|"), "recovery for %s within 1 s" % c[0], str(f.coach.current.get("id", "")))
		check(f.ui.yoke.alarm == (str(f.coach.current.get("highlight", "")) == "yoke"), "stick pad glows for %s" % c[0])
		f.queue_free()
		await get_tree().process_frame
	# The user's screenshot: taxiing at 52 kt with the thrust lever left up.
	var g = await _spawn({"mode": "lesson", "id": "L3_taxi"})
	g.set_physics_process(false)
	g.audio.enabled = false
	g.atc.set_state(ATC.S.TAXI)
	g.sys.parking_brake = false
	g.sys.throttle = 0.75
	g.ui.open_panel("overhead")
	var hit := false
	var closed := false
	for i in 60 * 40:
		g._sim_step(1.0 / 60.0)
		if i % 6 == 0:
			g._update_help(0.1)
		if str(g.coach.current.get("id", "")) == "r_taxi_fast":
			hit = true
		if g.ui.panel == "":
			closed = true
		if hit and closed:
			break
	check(hit, "taxiing too fast: coach says slide THRUST down", "%.0f kt" % g.fm.gs_kt)
	check(closed, "the panel covering the windscreen closes while taxiing")
	g.coach_do_current()
	_sim(g, 12.0)
	check(g.fm.gs_kt < 25.0, "DO IT FOR ME slows the aircraft down", "%.0f kt" % g.fm.gs_kt)
	g.queue_free()
	await get_tree().process_frame


func test_hand_hint() -> void:
	print("hand hints")
	var f = await _spawn({"mode": "free", "id": "free", "start": "gate_cold"})
	f.set_physics_process(false)
	f.audio.enabled = false
	f.lesson_next()
	GameState.settings.hint_delay = 5.0
	for i in 40:
		f._update_help(0.1)
	check(not f.ui.hand.playing, "no hand before the delay")
	for i in 30:
		f._update_help(0.1)
	check(f.ui.hand.playing and f.ui.hand.target == f.ui.controls["btn.overhead"], "hand taps OVHD first (BAT is inside it)")
	for i in 160:
		f._update_help(0.1)
		f.ui.hand._process(0.1)
	check(f.ui.instr_doit.visible, "DO IT FOR ME offered when still stuck after the demonstration")
	f.coach_do_current()
	check(f.sys.battery, "DO IT FOR ME turns the battery on")
	GameState.settings.coach = false
	f.ui.hand.stop()
	for i in 200:
		f._update_help(0.1)
	check(not f.ui.hand.playing, "no hand when the Coach is switched off")
	GameState.settings.coach = true
	GameState.settings.hint_delay = 8.0
	f.queue_free()
	await get_tree().process_frame


func test_obedient_beginner() -> void:
	await _obedient_flight("")


func _obedient_flight(plane: String, mission := "M1_first_revenue") -> void:
	print("integration: obedient beginner - only does what the Coach shows (DO IT FOR ME), %s " % mission, plane)
	var sess := {"mode": "mission", "id": mission}
	if plane != "":
		sess["aircraft"] = plane
	var f = await _spawn(sess)
	var tag: String = ("" if plane == "" else "[%s] " % plane) + ("" if mission == "M1_first_revenue" else "[%s] " % mission)
	var max_over := 0.0
	var tail := false
	f.set_physics_process(false)
	f.audio.enabled = false
	f.audio.voice_enabled = false
	f.lesson_next()
	var dt := 1.0 / 60.0
	var t := 0.0
	var last_id := ""
	var ids := []
	var act_t := 0.0
	var phases := []
	var phase_t := 0.0
	var dbg_fr := 0
	while t < 3600.0 and not f.finished:
		f._sim_step(dt)
		f._update_help(dt)
		t += dt
		act_t += dt
		var id: String = str(f.coach.current.get("id", ""))
		if id != last_id:
			last_id = id
			ids.append(id)
			if OS.has_environment("SKY_DEBUG"):
				print("    t=%5.0f %-14s alt=%5.0f gs=%3.0f ias=%3.0f atc=%s" % [t, id, f.fm.alt_ft, f.fm.gs_kt, f.fm.ias_kt, f.atc.state_name])
		if OS.has_environment("TAXI_DBG") and t > float(OS.get_environment("TAXI_DBG")) and t < float(OS.get_environment("TAXI_DBG")) + 35.0 and int(t * 60.0) % 60 == 0:
			print("    taxi t=%.0f pos=(%.0f,%.0f) hdg=%.0f gs=%.0f rud=%.2f steer=%.0f surf=%s cross=%.1f lu=%s" % [t, f.fm.pos.x, f.fm.pos.z, f.fm.heading_deg, f.fm.gs_kt, f.fm.rudder, rad_to_deg(f.fm.steer_angle), f.surface, f.runway_position().cross_m, f.lined_up])
		dbg_fr += 1
		if OS.has_environment("LAND_DBG") and (f.landing_phase or OS.has_environment("ALL_DBG")) and not f.fm.on_ground and dbg_fr % 300 == 0:
			print("    land t=%.0f agl=%.0f vs=%.0f ias=%.0f pitch=%.1f thr=%.2f athr=%s sel=%.0f flap=%d gear=%s spdbrk=%.1f step=%s ap=%s/%s gm=%s ga=%s ils=%s rel=%s ri=%d" % [t, f.fm.agl_ft, f.fm.vs_fpm, f.fm.ias_kt, f.fm.pitch_deg, f.sys.throttle, f.ap.athr_on, f.ap.spd_sel, f.sys.flaps_lever, f.sys.gear_down, f.fm.spoilers, id, f.ap.ap_on, f.ap.lateral_mode, f.guidance.mode, f.go_around_active, "" if f.ils.is_empty() else "%.0f/%.0f/%s" % [f.ils.dist_m, f.ils.cross_m, f.ils.ahead], f.fm.pos - f.dest.threshold, f.route_index])
		if not f.fm.on_ground:
			max_over = maxf(max_over, f.fm.ias_kt - f.fm.vmo_kt)
		if f.fm.on_ground and f.fm.pitch_deg > rad_to_deg(f.fm.tail_strike_pitch):
			tail = true
		if t - phase_t >= 1.0:
			phase_t = t
			var pg: Dictionary = f.phase_goal()
			if not pg.is_empty() and (phases.is_empty() or phases[-1] != pg.name):
				phases.append(pg.name)
		# A slow beginner: acts about every 1.5 s, and only via DO IT FOR ME.
		if act_t > 1.5 and not f._help_step.is_empty() and f.can_do_step(f._help_step):
			act_t = 0.0
			f.coach_do_current()
		if OS.has_environment("SKY_DEBUG") and f.monitor._once.has("excursion") and not ids.has("EXC"):
			ids.append("EXC")
			print("    EXCURSION at t=%.0f pos=%s hdg=%.0f gs=%.0f step=%s help=%s landed=%s" % [t, f.fm.pos, f.fm.heading_deg, f.fm.gs_kt, id, f._help.keys(), f.landed])
		if f.sim_rate > 1 and not f.fm.on_ground and f.fm.agl_ft > 3000:
			for k in f.sim_rate - 1:
				f._sim_step(dt)
				t += dt
	var air_t: float = f.first_airborne_t - f.traffic_wait_t
	check(f.monitor.took_off and f.first_airborne_t > 0.0 and air_t <= (270.0 if plane == "SC-350" else 240.0), tag + "the beginner is in the air within 4 minutes of cold & dark (not counting traffic; the heavy gets 4.5)", "%.0f s + %.0f s waiting for traffic" % [air_t, f.traffic_wait_t])
	check(not f.monitor.penalties.any(func(p): return "paved" in str(p.text)), tag + "taxi stays on the paved surface", str(f.monitor.penalties) + " " + str(f.flight_log.events.filter(func(e): return "paved" in str(e.text) or "grass" in str(e.text)).map(func(e): return "%.0f s" % float(e.t))))
	check(f.landed, tag + "the beginner landed", "%.0f s, last step %s" % [t, last_id])
	check(f.monitor.crash_reason == "", tag + "no crash", f.monitor.crash_reason)
	check(f.finished and f.atc.state == ATC.S.SECURED and f.sys.cold_and_dark, tag + "parked at the gate at %s and shut down (cold & dark) - mission complete" % f.dest.name, "atc %s, %d steps shown, next %s" % [f.atc.state_name, ids.size(), f.shutdown_next()])
	check(ids.has("sd_eng1") and ids.has("sd_battery"), tag + "the coach walked through the shutdown (engines off ... battery off)")
	if not f.monitor.landing.is_empty():
		check(f.monitor.landing.on_runway, tag + "touched down on the runway", "%d fpm" % int(f.monitor.landing.fpm))
	var order_ok := true
	var maxi := -1
	for ph in phases:
		var k: int = f.PHASES.find(ph)
		if ph != "JOIN ROUTE" and k < maxi - 1:
			order_ok = false
		maxi = maxi if ph == "JOIN ROUTE" else maxi if k < maxi else k
	check(order_ok and "CLIMB" in phases and "GLIDE" in phases and "LAND" in phases, tag + "phase card moves forward: takeoff ... glide, land", " > ".join(phases))
	check(max_over < 5.0, tag + "never faster than the plane's top speed", "%.0f kt over" % max_over)
	check(not tail, tag + "no tail strike")
	# After-flight review.
	var rv: Dictionary = f.review()
	var names: Array = rv.scores.map(func(p): return p.name)
	var sane: bool = rv.scores.all(func(p): return int(p.score) >= 0 and int(p.score) <= 100)
	check(f.flight_log.samples.size() > 300 and names.has("TAKEOFF") and names.has("GLIDE") and names.has("LAND") and sane,
		tag + "flight review: track logged and per-phase scores", "%d samples, %s overall %d" % [f.flight_log.samples.size(), " ".join(rv.scores.map(func(p): return "%s=%d" % [p.name, p.score])), rv.overall])
	check(str(rv.tip.text) != "" and f.flight_log.events.any(func(e): return e.kind == "touchdown"), tag + "review has a tip and the touchdown marker", str(rv.tip))
	if plane == "" and mission == "M1_first_revenue":
		f.ui.open_review()
		await get_tree().process_frame
		check(f.ui.review_panel.visible and GameState.best_review("M1_first_revenue") >= 0, "review panel opens; best review saved for the menu")
	print("    coach steps shown: ", ids.size(), "  penalties: ", f.monitor.penalties)
	f.queue_free()
	get_tree().paused = false
	await get_tree().process_frame


## SkyCadet 2.0: the plane must look the same to the game with and without the art pack
## (same moving parts, update_from works), and the pack model must carry no code.
func test_premium_visual() -> void:
	print("premium SC-320: same moving parts with and without the art pack")
	var sp: Dictionary = GameState.aircraft_spec("SC-320")
	var counts := []
	for use_art in [false, true]:
		Art.enabled = use_art
		var v := AircraftVisual.new()
		v.spec_visual = sp.get("visual", {})
		v.deck = sp.get("flight_deck", {})
		add_child(v)
		var fm := FlightModel.new()
		fm.load_type(sp)
		fm.flaps_deg = 15.0
		fm.aileron = 0.5
		fm.spoilers = 1.0
		var sys := AircraftSystems.new()
		for i in 5:
			v.update_from(fm, sys, DT)
		counts.append([v._flaps.size(), v._ailerons.size(), v._spoilers.size(), v._elevators.size(), v._gear.size(), v._fans.size(), v._reversers.size(), v._rudder != null])
		if use_art and Art.available(str(sp.get("visual", {}).get("model", ""))):
			check(v.premium, "the pack model is used when it is installed")
			var moved := false
			for f in v._flaps:
				moved = moved or absf(f.rotation_degrees.x) > 1.0
			check(moved, "the premium flaps follow the flap lever")
		elif use_art:
			print("    (art pack not installed here: premium model not checked)")
		else:
			check(not v.premium, "without the pack the built-in plane is drawn")
		v.queue_free()
	Art.enabled = true
	check(counts[0] == counts[1], "same flaps, ailerons, spoilers, elevators, gear, fans, reversers and rudder", str(counts))


func test_aircraft_types() -> void:
	print("planes: data, V-speeds, SC-320 unchanged")
	check(GameState.aircraft_order.size() == 4, "4 planes in the hangar", str(GameState.aircraft_order))
	var base := FlightModel.new()
	var f320 := FlightModel.new()
	f320.load_type(GameState.aircraft_spec("SC-320"))
	var same := true
	for k in ["wing_area", "wing_span", "empty_mass", "max_thrust_per_engine", "gear_height", "tail_strike_pitch", "cd0", "vmo_kt", "gear_limit_kt", "pitch_rate_deg", "roll_rate_deg", "thrust_speed_lapse"]:
		if not is_equal_approx(float(base.get(k)), float(f320.get(k))):
			same = false
			print("    SC-320 differs: ", k, " ", base.get(k), " vs ", f320.get(k))
	check(same and base.flap_limits == f320.flap_limits, "SC-320 numbers unchanged by the data file")
	for id in GameState.aircraft_order:
		var sp: Dictionary = GameState.aircraft_spec(id)
		var fm := FlightModel.new()
		fm.load_type(sp)
		fm.fuel_kg = float(sp.fuel_capacity_kg) * 0.3
		fm.payload_kg = float(sp.seats) * 0.8 * 95.0
		var v := fm.v_speeds()
		check(v.vapp < fm.flap_limits[-1] - 15.0 and v.v2 < fm.flap_limits[2] - 15.0 and v.green_dot < fm.vmo_kt - 60.0,
			"[%s] V-speeds fit the flap limits" % id, "vr %d v2 %d vapp %d green dot %d" % [v.vr, v.v2, v.vapp, v.green_dot])


func test_aircraft_level_speed() -> void:
	print("planes: climb thrust in level flight stays below top speed")
	for id in GameState.aircraft_order:
		var f = await _spawn({"mode": "free", "id": "free", "start": "approach", "aircraft": id})
		f.set_physics_process(false)
		f.audio.enabled = false
		f.ap.appr_armed = false
		f.ap.alt_sel = f.fm.alt_ft
		f.ap.athr_on = false
		f.ap.ap_on = true
		f.sys.gear_down = false
		f.sys.flaps_lever = 0
		f.sys.throttle = 0.82
		f.speed_helper_off = true
		var dt := 1.0 / 60.0
		var vmax := 0.0
		for i in 60 * 240:
			f._sim_step(dt)
			vmax = maxf(vmax, f.fm.ias_kt)
		check(vmax < f.fm.vmo_kt and f.fm.ias_kt > f.fm.v_speeds().green_dot, "[%s] climb thrust, level: %.0f kt (top speed %.0f)" % [id, f.fm.ias_kt, f.fm.vmo_kt], "max %.0f" % vmax)
		f.queue_free()
		await get_tree().process_frame


func test_aircraft_beginner_flights() -> void:
	var ids := ["SC-T72", "SC-190", "SC-350"]
	if OS.has_environment("PLANE"):
		ids = [OS.get_environment("PLANE")]
	for id in ids:
		await _obedient_flight(id)


func test_roads_and_traffic() -> void:
	print("roads, cars and traffic liveries")
	var f = await _spawn({"mode": "free", "id": "free", "start": "gate_engines_running"})
	f.set_physics_process(false)
	f.audio.enabled = false
	var roads: Roads = f.world.roads
	check(roads.roads.size() > 20, "road network built", "%d roads" % roads.roads.size())
	# No road may touch the runway, taxiways, apron or the runway / approach-light corridor.
	var bad := 0
	for r in roads.roads:
		var ap: Airport = f.world.airports[r.airport]
		for p in r.pts:
			var l: Vector3 = ap.to_local(p)
			if ap.is_paved_local(l.x, l.z) or (absf(l.z) < 80.0 and absf(l.x) < 2500.0):
				bad += 1
	check(bad == 0, "roads stay clear of runway, taxiways, apron and approach corridor", "%d bad points" % bad)
	# Cars drive along their roads for a minute and stay on the road surface.
	for i in 3600:
		roads.update(1.0 / 60.0, f.world.airports["SKC"].global_position, false)
	var off := 0
	var checked := 0
	for i in roads.cars.size():
		var r: Dictionary = roads.roads[roads.cars[i].road]
		if r.airport != "SKC":
			continue
		checked += 1
		var tf: Transform3D = roads.car_pose(roads.cars[i])
		if not roads.on_road(tf.origin, 0.5):
			off += 1
	check(checked > 20 and off == 0, "cars stay on the roads after 60 s", "%d cars checked, %d off road" % [checked, off])
	# Other airliners never wear the player's colours.
	var ap: Airport = f.world.airports["SKC"]
	f.traffic._spawn_arrival(ap)
	f.traffic._spawn_departure(ap)
	var own := 0
	for tp in f.traffic.planes:
		if tp.visual.livery.name == "SkyCadet" or not tp.callsign.begins_with(tp.visual.livery.name):
			own += 1
	check(own == 0, "AI aircraft have their own airline livery and matching callsign")
	f.traffic._update_labels()
	var shown := 0
	for tp in f.traffic.planes:
		if tp.label.visible and tp.label.text != "":
			shown += 1
	check(shown >= 1, "traffic labels show name and distance", str(f.traffic.planes[0].label.text).replace("\n", " / "))
	f.queue_free()
	await get_tree().process_frame


func test_single_action_steps() -> void:
	print("guide steps ask for one thing at a time")
	var keys := ["s.battery", "s.apu_bleed", "s.apu_master", "s.fuel_pumps", "s.seatbelt_sign", "s.beacon", "s.nav_lights",
		"s.strobe", "s.landing_lights", "s.taxi_lights", "s.spoilers_armed", "s.autobrake", "s.transponder", "s.reverse",
		"s.flaps_lever", "ap.spd_sel", "ap.hdg_sel", "ap.alt_sel", "s.parking_brake", "s.gear_down"]
	var bad := []
	var no_hint := []
	for l in GameState.lessons:
		for i in l.steps.size():
			var st: Dictionary = l.steps[i]
			var c: String = st.get("cond", "")
			if c == "":
				continue
			var n := 0
			for k in keys:
				if k in c:
					n += 1
			if n > 1:
				bad.append("%s#%d" % [l.id, i])
			var h: String = st.get("highlight", "")
			if (h == "" or h in ["pfd", "nd", "ewd"]) and not st.has("eta") and not st.has("watch"):
				no_hint.append("%s#%d" % [l.id, i])
	check(bad.is_empty(), "no lesson step asks for two switches at once", str(bad))
	check(no_hint.is_empty(), "every lesson step has a hand gesture or a wait timer", str(no_hint))


func test_auto_takeoff_clearance() -> void:
	print("integration: waiting at the red lights for landing traffic")
	var f = await _spawn({"mode": "mission", "id": "M1_first_revenue"})
	f.set_physics_process(false)
	f.audio.enabled = false
	f.lesson_next()
	f._apply_start("runway_hold")
	f.atc.set_state(ATC.S.TAXI)
	var ap: Airport = f.world.airports["SKC"]
	f.traffic._spawn_arrival(ap)
	f.traffic.planes[0].along = -900.0       # close in: it must land first
	_sim(f, 0.5)
	check(ap.stop_bar_on("A1"), "red stop bar is on while waiting")
	f.atc.request()                           # "ready for departure"
	check(f.atc.takeoff_pending and f.atc.state == ATC.S.TAXI, "tower says wait (landing traffic)")
	var eta0: float = f.hold_eta
	check(eta0 > 5.0 and eta0 < 90.0, "a countdown is shown", "%.0f s" % eta0)
	var t := 0.0
	while t < 120.0 and f.atc.state != ATC.S.TAKEOFF:
		_sim(f, 0.5)
		f._update_help(0.5)
		t += 0.5
	check(f.atc.state == ATC.S.TAKEOFF, "cleared automatically - no second request needed", "after %.0f s (estimate was %.0f s)" % [t, eta0])
	check(t < 60.0, "the wait is short", "%.0f s" % t)
	check(not ap.stop_bar_on("A1"), "red stop bar switches off when cleared")
	# A far-away arrival lets the player go first.
	f.atc.set_state(ATC.S.TAXI)
	f.atc.takeoff_pending = false
	ap.set_stop_bar("A1", true)
	f.traffic._spawn_arrival(ap)
	f.atc.request()
	check(f.atc.state == ATC.S.TAKEOFF, "a plane still far out waits, so you go first")
	f.queue_free()
	await get_tree().process_frame


func test_history_and_timer() -> void:
	print("guide history (BACK) and wait timer")
	var f = await _spawn({"mode": "lesson", "id": "L2_start"})
	f.set_physics_process(false)
	f.audio.enabled = false
	for i in 3:
		f.lesson_next() if f.lesson.needs_next_button() else null
		_trainee_action(f, str(f.lesson.current().get("highlight", "")), str(f.lesson.current().get("cond", "")))
		_sim(f, 2.0)
		f._update_help(0.1)
	var n: int = f.ui.history.size()
	check(n >= 2, "earlier steps are remembered", "%d" % n)
	var live: String = f.ui.instr_text.text
	f.ui._browse(-1)
	check(f.ui.browse_index >= 0 and f.ui.instr_text.text != live and "EARLIER" in f.ui.instr_title.text, "BACK shows the previous instruction")
	f.ui._browse(99)
	check(f.ui.browse_index == -1 and f.ui.instr_text.text == live, "NOW returns to the current step")
	# APU wait shows a countdown.
	f.sys.battery = true
	f.sys.nav_lights = true
	f.sys.apu_master = true
	f.sys.apu_start = true
	_sim(f, 2.0)
	for i in 5:
		f._update_help(0.1)
	check(f.ui.timer_box.visible and "Wait" in f.ui.timer_label.text, "a timer counts down while the APU starts", f.ui.timer_label.text)
	f.queue_free()
	await get_tree().process_frame


func _trainee_action(f, h: String, cond: String) -> void:
	var sys: AircraftSystems = f.sys
	if f.eval_condition(cond):
		return
	match h:
		"btn.overhead": f.ui.open_panel("overhead")
		"btn.pedestal": f.ui.open_panel("pedestal")
		"ovh.battery": sys.battery = not sys.battery
		"ovh.nav": sys.nav_lights = true
		"ovh.apu_master": sys.apu_master = not sys.apu_master
		"ovh.apu_start": sys.apu_start = true
		"ovh.apu_bleed":
			if cond.begins_with("not"):
				sys.apu_bleed = false; sys.apu_master = false
			else:
				sys.apu_bleed = true
		"ovh.fuel_pumps": sys.fuel_pumps = true
		"ovh.seatbelt": sys.seatbelt_sign = true
		"ovh.beacon": sys.beacon = true
		"btn.atc": f.atc.request()
		"pbrake": sys.parking_brake = "s.parking_brake" in cond and not "not s.parking_brake" in cond
		"ped.eng_mode": sys.eng_mode_start = not sys.eng_mode_start
		"ped.eng1_start": f.press_engine_start(0)
		"ped.eng2_start": f.press_engine_start(1)
		"ped.eng1_fuel": sys.engines[0].fuel = true
		"ped.eng2_fuel": sys.engines[1].fuel = true


## Spawns a cruise at 8000 ft / 250 kt with the autopilot off and the autothrust on.
func _cruise_8000(assist: int):
	GameState.settings.assist = assist
	var f = await _spawn({"mode": "lesson", "id": "L5_cruise"})
	f.set_physics_process(false)
	f.audio.enabled = false
	f.ap.disengage()
	f.ap.spd_sel = 250
	f.ap.athr_on = true
	f.fm.place_in_air(Vector3(f.fm.pos.x, 8000.0 / FlightModel.M_TO_FT, f.fm.pos.z), 90.0, 250.0, 0.0)
	f.monitor.took_off = true
	f.ap.alt_sel = 8000
	f._hold_gamma = INF
	f._hold_alt = INF
	f._easy_alt = INF
	return f


func _stick(f, e: float, a: float = 0.0) -> void:
	f.ui.yoke.value = Vector2(a, e)
	f.ui.elevator = e
	f.ui.aileron = a


func test_steady_stick() -> void:
	print("steady stick: let go and the plane keeps flying straight")
	for assist in [0, 1]:
		var f = await _cruise_8000(assist)
		_stick(f, 0.0)
		var lo := 99999.0
		var hi := -99999.0
		for i in 60 * 60:
			f._sim_step(1.0 / 60.0)
			if OS.has_environment("SKY_DEBUG") and i % 120 == 0:
				print("t=%d alt=%.0f vs=%.0f hold=%s e=%.2f ias=%.0f ap=%s holdalt=%s g=%s easy=%s cmd=%.0f ealt=%s pitch=%.1f a=%.1f" % [i / 60, f.fm.alt_ft, f.fm.vs_fpm, f.path_hold_active, f.fm.elevator, f.fm.ias_kt, f.ap.ap_on, f._hold_alt, f._hold_gamma, f.easy_active, f.easy_vs_cmd, f._easy_alt, f.fm.pitch_deg, f.fm.alpha_deg])
			if i > 60 * 5:
				lo = minf(lo, f.fm.alt_ft)
				hi = maxf(hi, f.fm.alt_ft)
		check(hi - 8000.0 < 100.0 and 8000.0 - lo < 100.0, "hands-off at 8000 ft holds the height (%s)" % GameState.ASSIST_NAMES[assist], "%.0f..%.0f ft" % [lo, hi])
		check(absf(f.fm.roll_deg) < 3.0, "wings stay level hands-off", "%.1f deg" % f.fm.roll_deg)
		# A short pull, then let go: the plane settles into a steady climb without bouncing.
		f.ap.alt_sel = 12000
		_stick(f, 0.5)
		_sim(f, 2.0)
		_stick(f, 0.0)
		_sim(f, 3.0)
		var flips := 0
		var last := signf(f.fm.vs_fpm)
		var vs0: float = f.fm.vs_fpm
		for i in 60 * 20:
			f._sim_step(1.0 / 60.0)
			var sg := signf(f.fm.vs_fpm)
			if sg != last and absf(f.fm.vs_fpm) > 50.0:
				flips += 1
				last = sg
		if assist == 0:
			# Easy stick: let go = hold the height, so it levels off smoothly instead.
			check(flips <= 1 and absf(f.fm.vs_fpm) < 150.0, "Easy stick: after a short pull it levels off smoothly", "vs %.0f -> %.0f, flips %d" % [vs0, f.fm.vs_fpm, flips])
		else:
			check(flips <= 1 and f.fm.vs_fpm > 200.0, "after a short pull the climb stays steady", "vs %.0f -> %.0f, flips %d" % [vs0, f.fm.vs_fpm, flips])
		f.queue_free()
		await get_tree().process_frame
	# Pro: raw aircraft, no steady stick.
	var g = await _cruise_8000(2)
	_stick(g, 0.0)
	_sim(g, 2.0)
	check(not g.path_hold_active, "Pro flies the raw aircraft (no steady stick)")
	g.queue_free()
	await get_tree().process_frame
	GameState.settings.assist = 1


## A pilot who only does what the hint says: a short small drag the right way, then lets go.
func _follow_hint(f, t: float) -> void:
	var id: String = str(f.coach.current.get("id", ""))
	var inv: float = -1.0 if GameState.settings.get("invert_pitch", false) else 1.0
	var e := 0.0
	var a := 0.0
	if fmod(t, 4.0) < 0.8:
		if id.ends_with("_low"):
			e = 0.4 * inv
		elif id.ends_with("_high"):
			e = -0.4 * inv
		elif id.ends_with("_turn"):
			a = 0.35 * signf(f.turn_hint)
		elif id.ends_with("_level"):
			a = -0.3 * signf(f.fm.roll_deg)
	_stick(f, e, a)


func test_hand_fly_hints() -> void:
	print("simple hand-flying hints: height, direction, trip")
	var f = await _cruise_8000(1)
	var hold_i := -1
	for i in f.lesson.steps.size():
		if f.lesson.steps[i].get("coach_hints", false):
			hold_i = i
	f.lesson.jump_to(hold_i)
	# Start 600 ft too low and pointing the wrong way.
	f.fm.place_in_air(Vector3(f.fm.pos.x, 7400.0 / FlightModel.M_TO_FT, f.fm.pos.z), 90.0, 250.0, 0.0)
	f._hold_gamma = INF
	f._hold_alt = INF
	var seen := {}
	var passed_t := -1.0
	for i in 60 * 120:
		var t := i / 60.0
		f._sim_step(1.0 / 60.0)
		if i % 6 == 0:
			f._update_help(0.1)
			seen[str(f.coach.current.get("id", ""))] = true
		_follow_hint(f, t)
		if OS.has_environment("SKY_DEBUG") and i % 300 == 0:
			print("t=%d alt=%.0f vs=%.0f id=%s hh=%d hold=%s ha=%s g=%s e=%.2f" % [t, f.fm.alt_ft, f.fm.vs_fpm, f.coach.current.get("id", ""), f.height_hint, f.path_hold_active, f._hold_alt, f._hold_gamma, f.ui.elevator])
		if f.lesson.index > hold_i:
			passed_t = t
			break
	check(seen.has("h_low"), "too low: the coach says drag the stick a tiny bit", str(seen.keys()))
	check(passed_t > 0.0 and passed_t < 90.0, "following the hints holds 8000 ft for 15 s", "%.0f s, alt %.0f" % [passed_t, f.fm.alt_ft])
	f.queue_free()
	await get_tree().process_frame
	# Career flight in cruise: the turn hint points to the next waypoint, the trip line shows progress.
	var g = await _spawn({"mode": "mission", "id": "M1_first_revenue"})
	g.set_physics_process(false)
	g.audio.enabled = false
	g.monitor.took_off = true
	g.sys.set_airborne(0, false)
	g.sys.seatbelt_sign = true
	g.ap.alt_sel = 8000
	var wp: Vector3 = g.route[0].pos
	var brg := fposmod(rad_to_deg(atan2(wp.x - g.fm.pos.x, -(wp.z - g.fm.pos.z))), 360.0)
	g.fm.place_in_air(Vector3(g.fm.pos.x, 8000.0 / FlightModel.M_TO_FT, g.fm.pos.z), fposmod(brg - 60.0, 360.0), 250.0, 0.0)
	g.atc.set_state(ATC.S.DEPARTURE)
	g._hold_gamma = INF
	g._brief_open = false
	_stick(g, 0.0)
	for i in 30:
		g._sim_step(1.0 / 60.0)
	check(g.turn_hint == 1, "pointing 60 degrees left of the route: turn hint says RIGHT", str(g.turn_hint))
	for i in 10:
		g._update_help(0.1)
	check(str(g.coach.current.get("id", "")) == "h_turn", "coach shows the turn hint", str(g.coach.current.get("id", "")))
	check(g.hand_gesture_for(g.coach.current).get("dir", "") == "right", "the hand drags the stick to the right")
	# The hand shows the move once; the green ring stays on and points right.
	var plays := 0
	var was := false
	for i in 200:
		g._update_help(0.1)
		g.ui.hand._process(0.1)
		if g.ui.hand.playing and not was:
			plays += 1
		was = g.ui.hand.playing
	check(plays == 1, "the hand shows a new move only once", "%d times" % plays)
	check(g.ui.yoke.live and g.ui.yoke.ghost != Vector2.INF and g.ui.yoke.ghost.x > 0.05, "a live green ring shows where to hold the stick (right)", str(g.ui.yoke.ghost))
	# Thrust step: green mark at the target position on the lever.
	g._update_lever_targets({"highlight": "throttle", "target": 0.82})
	check(is_equal_approx(g.ui.controls["throttle"].target, 0.82), "green mark on the THRUST lever at CL")
	g._update_lever_targets({"highlight": "flaps"})
	check(g.ui.controls["throttle"].target == -INF, "the mark goes away when the step is done")
	# A pilot who only keeps the handle in the green ring turns onto the route and holds the height.
	for i in 60 * 110:
		g._sim_step(1.0 / 60.0)
		if i % 6 == 0:
			g._update_help(0.1)
		var gh: Vector2 = g._stick_target()
		if gh == Vector2.INF:
			gh = Vector2.ZERO
		_stick(g, YokePad._shape(gh.y), YokePad._shape(gh.x))
	var herr := wrapf(g.guidance.target_hdg - g.fm.track_deg, -180.0, 180.0)
	check(absf(herr) < 6.0 and absf(g.fm.alt_ft - 8000.0) < 300.0 and absf(g.fm.roll_deg) < 8.0,
		"following only the green ring: on the route, height held, wings level",
		"hdg err %.0f, alt %.0f, bank %.0f" % [herr, g.fm.alt_ft, g.fm.roll_deg])
	var tt: String = g.trip_text()
	check("km to" in tt and "going down" in tt, "trip line shows distance and when to go down", tt)
	var pg: Dictionary = g.phase_goal()
	check(pg.get("name", "") in ["CRUISE", "CLIMB"] and "/8" in g.phase_text(), "phase card shows one goal", str(pg))
	g.queue_free()
	await get_tree().process_frame


# ============================================================ v4.4
## A beginner who only keeps the handle in the green ring, sets the levers to the green marks
## and taps NEXT can finish every Flying School lesson.
func test_flying_school() -> void:
	print("Flying School: a ring-following beginner completes every school lesson")
	GameState.settings.assist = 0
	for l in GameState.lessons:
		if not l.get("school", false) or (OS.has_environment("ONLY_LESSON") and l.id != OS.get_environment("ONLY_LESSON")):
			continue
		var f = await _spawn({"mode": "lesson", "id": l.id})
		f.set_physics_process(false)
		f.audio.enabled = false
		f.audio.voice_enabled = false
		var dt := 1.0 / 60.0
		var t := 0.0
		var max_dev := 0.0
		var emerg := str(l.get("section", "")) == "emergency"
		var do_steps: bool = emerg or str(l.id) == "L8_shutdown"
		var min_ias := 999.0
		var max_hdg_err := 0.0
		var last_do := -10.0
		while t < (720.0 if emerg else 420.0) and not f.lesson.done and f.monitor.crash_reason == "":
			var step: Dictionary = f.lesson.current()
			if f.lesson.needs_next_button():
				if f.lesson.step_time > 0.5:
					f.lesson_next()
			var h := str(step.get("highlight", ""))
			if h == "pbrake" and f.lesson.step_time > 1.0 and str(l.id) != "L8_shutdown":
				f.sys.parking_brake = false
			# Landing & Emergencies: the beginner also taps DO IT FOR ME on every step that has it.
			if do_steps and step.has("do") and f.lesson.step_time > 1.5 and t - last_do > 2.0:
				last_do = t
				f.coach_do(str(step.do))
			if emerg and f.monitor.took_off and not f.fm.on_ground and f.fm.agl_ft > 50.0:
				min_ias = minf(min_ias, f.fm.ias_kt - f.v2)
				if l.id == "E3_engfail":
					max_hdg_err = maxf(max_hdg_err, absf(wrapf(f.fm.heading_deg - 90.0, -180.0, 180.0)))
			if step.has("target") and f.lesson.step_time > 1.0:
				# Follow the green mark (it moves for speed targets like "spd:hi").
				var mark: float = f.ui.controls["throttle"].target if str(step.target).begins_with("spd:") else float(step.target)
				if h == "throttle" and mark > -1.0 and absf(f.sys.throttle - mark) > 0.01:
					f.on_throttle_moved(mark)
				elif h == "speedbrake":
					f.sys.speedbrake = float(step.target)
			var ring: Vector2 = f._stick_target()
			if ring == Vector2.INF:
				ring = Vector2.ZERO
			var e := YokePad._shape(ring.y)
			var ai := YokePad._shape(ring.x)
			# A step that asks for a stick move (and the ring says "let go"): do what the hand shows.
			var gd := str(step.get("gesture", {}).get("dir", ""))
			if ring == Vector2.ZERO and h == "yoke" and f.lesson.step_time > 2.0:
				if gd == "nose_up":
					e = 0.35
				elif gd == "nose_down":
					e = -0.35
			_stick(f, e, ai)
			f._sim_step(dt)
			if int(t * 60.0) % 6 == 0:
				f._update_help(0.1)
			if OS.has_environment("SKY_DEBUG") and int(t * 60.0) % 300 == 0:
				print("    t=%3.0f step=%d alt=%5.0f vs=%5.0f hdg=%3.0f ias=%3.0f thr=%.2f xtk=%5.0f loc=%.2f gs=%d ring=%s cmd=%.0f/%.0f" % [t, f.lesson.index, f.fm.alt_ft, f.fm.vs_fpm, f.fm.heading_deg, f.fm.ias_kt, f.sys.throttle, f.xtk_m, f.loc_dev, f.glide_state, ring, f.guidance.vs_cmd_fpm, f.guidance.bank_cmd])
			t += dt
		check(f.lesson.done and f.monitor.crash_reason == "", "Flying School '%s' completed by following the ring" % l.title, "step %d/%d after %.0f s %s" % [f.lesson.index, f.lesson.steps.size(), t, f.monitor.crash_reason])
		match str(l.id):
			"E1_circuit":
				check(f.landed and f.wpt_passed >= 4, "circuit: flew the legs and landed back on the runway", "wpts %d landed %s" % [f.wpt_passed, f.landed])
			"E2_goaround":
				check(not f.landed and not f.sys.gear_down and f.fm.alt_ft > 2800.0, "go-around: climbed to 3000 ft, gear up, no landing", "%.0f ft" % f.fm.alt_ft)
			"E3_engfail":
				check(f.sys.engines[0].state == AircraftSystems.Eng.FAILED, "engine failure happened")
				check(min_ias > -5.0 and max_hdg_err < 15.0, "engine out: speed stayed above V2-5 and heading within 15 degrees", "min V2%+.0f kt, heading off %.0f" % [min_ias, max_hdg_err])
			"L8_shutdown":
				check(f.atc.state == ATC.S.SECURED and f.sys.cold_and_dark and f.at_gate, "park & shut down: at the gate, cold & dark", "atc %s next '%s'" % [f.atc.state_name, f.shutdown_next()])
				check(f.shutdown_faults.is_empty(), "park & shut down: done in the right order (no warnings)", str(f.shutdown_faults))
			"E4_crosswind":
				check(f.touchdown_on_runway and absf(f.touchdown_cl) < 5.0, "crosswind: touched down within 5 m of the centre line", "%.1f m" % f.touchdown_cl)
		get_tree().paused = false
		f.queue_free()
		await get_tree().process_frame
	GameState.settings.assist = 1


## Easy stick: the stick position is a climb rate / bank command; no over-climb, no porpoising.
func test_easy_stick() -> void:
	print("Easy stick: stick position = climb rate and bank")
	var f = await _cruise_8000(0)
	_stick(f, 1.0)
	var max_pitch := 0.0
	for i in 60 * 20:
		f._sim_step(1.0 / 60.0)
		max_pitch = maxf(max_pitch, f.fm.pitch_deg)
	check(absf(f.fm.vs_fpm - 2000.0) < 300.0, "full stick held: climbs at about 2000 ft/min (not more and more)", "%.0f fpm" % f.fm.vs_fpm)
	check(max_pitch < 18.0, "nose stays below 18 degrees", "%.1f" % max_pitch)
	_stick(f, 0.0)
	var alt_release: float = f.fm.alt_ft
	_sim(f, 25.0)
	check(absf(f.fm.vs_fpm) < 150.0 and f.fm.alt_ft - alt_release < 400.0, "let go: levels off smoothly", "%.0f fpm, +%.0f ft" % [f.fm.vs_fpm, f.fm.alt_ft - alt_release])
	_stick(f, 0.0, 1.0)
	_sim(f, 10.0)
	check(absf(f.fm.roll_deg - 25.0) < 4.0, "full right stick: 25 degree bank, no more", "%.1f" % f.fm.roll_deg)
	_stick(f, 0.0, 0.0)
	_sim(f, 8.0)
	check(absf(f.fm.roll_deg) < 3.0, "let go: wings level", "%.1f" % f.fm.roll_deg)
	# The green ring is a command: it doesn't move when the handle moves.
	f.ap.alt_sel = 10000
	_sim(f, 1.0)
	var r0: Vector2 = f._stick_target()
	_stick(f, 0.3)
	_sim(f, 0.5)
	var r1: Vector2 = f._stick_target()
	check(r0 != Vector2.INF and r0.y > 0.2 and r0.distance_to(r1) < 0.03, "the green ring stays still while the handle moves", "%s -> %s" % [r0, r1])
	# A pilot who keeps the handle in the ring captures the new height.
	for i in 60 * 120:
		var g: Vector2 = f._stick_target()
		if g == Vector2.INF:
			g = Vector2.ZERO
		_stick(f, YokePad._shape(g.y), YokePad._shape(g.x))
		f._sim_step(1.0 / 60.0)
	check(absf(f.fm.alt_ft - 10000.0) < 150.0 and absf(f.fm.vs_fpm) < 300.0, "following the ring climbs to 10000 ft and levels off", "%.0f ft, %.0f fpm" % [f.fm.alt_ft, f.fm.vs_fpm])
	# Overspeed protection.
	f.sys.throttle = 1.0
	f.ap.athr_on = false
	_stick(f, -1.0)
	var max_kt := 0.0
	for i in 60 * 40:
		f._sim_step(1.0 / 60.0)
		max_kt = maxf(max_kt, f.fm.ias_kt)
	check(max_kt < f.fm.vmo_kt + 4.0, "full thrust and full dive: speed stays under the limit", "%.0f kt (VMO %d)" % [max_kt, int(f.fm.vmo_kt)])
	check(f.monitor.crash_reason == "", "no crash")
	f.queue_free()
	await get_tree().process_frame
	GameState.settings.assist = 1


## Servicing checks (from the mechanical audit).
func test_servicing() -> void:
	print("servicing: engines, reverse, trim, takeoff guidance, autothrust, route")
	# Climb thrust in level flight no longer runs away past the maximum speed.
	var fm := new_fm()
	var sys := AircraftSystems.new()
	sys.set_airborne(0, false)
	sys.throttle = 0.82
	fm.gear_pos = 0.0
	fm.place_in_air(Vector3(0, 1500, 0), 90.0, 250.0, 0.0)
	var ap := Autopilot.new()
	ap.alt_sel = 1500 * FlightModel.M_TO_FT
	ap.engage(fm)
	for i in 60 * 240:
		var o := ap.update(1.0 / 60.0, fm, sys)
		fm.elevator = o.get("elevator", 0.0)
		fm.aileron = o.get("aileron", 0.0)
		sys.update(1.0 / 60.0, fm)
		fm.step(1.0 / 60.0)
	check(fm.ias_kt < fm.vmo_kt, "climb thrust, level flight at 5000 ft settles below VMO", "%.0f kt" % fm.ias_kt)
	# Auto-trim: after a pull and release the nose doesn't keep rising (Pro-style raw aircraft with auto-trim).
	var fm2 := new_fm()
	fm2.gear_pos = 0.0
	fm2.place_in_air(Vector3(0, 2000, 0), 90.0, 250.0, 0.0)
	var sys2 := AircraftSystems.new()
	sys2.set_airborne(0, false)
	sys2.throttle = 0.6
	fm2.elevator = 0.6
	for i in 90:
		sys2.update(1.0 / 60.0, fm2)
		fm2.step(1.0 / 60.0)
	fm2.elevator = 0.0
	var p0 := fm2.pitch_deg
	var pmax := p0
	for i in 60 * 10:
		sys2.update(1.0 / 60.0, fm2)
		fm2.step(1.0 / 60.0)
		pmax = maxf(pmax, fm2.pitch_deg)
	check(pmax - p0 < 3.0, "after a pull and release the nose doesn't keep rising", "%.1f -> max %.1f" % [p0, pmax])
	# Reverse thrust: ground spoilers and autobrake stay working; reverse stows by itself.
	var fm3 := new_fm()
	var sys3 := AircraftSystems.new()
	sys3.set_engines_running()
	sys3.parking_brake = false
	sys3.spoilers_armed = true
	sys3.autobrake = 2
	fm3.place_on_ground(Vector3.ZERO, 90.0)
	fm3.vel = Vector3(65, 0, 0)
	sys3.reverse = true
	sys3.throttle = 0.0
	var spoilers_ok := true
	for i in 60 * 30:
		sys3.update(1.0 / 60.0, fm3)
		fm3.step(1.0 / 60.0)
		if fm3.gs_kt > 45.0 and not sys3.ground_spoilers_deployed:
			spoilers_ok = false
	check(spoilers_ok, "reverse keeps the ground spoilers / autobrake working")
	check(not sys3.reverse and fm3.gs_kt < 30.0, "reverse stows itself when slow (never drives backwards)", "%s %.0f kt" % [sys3.reverse, fm3.gs_kt])
	check(fm3.vel.dot(Vector3(1, 0, 0)) >= 0.0, "the plane never rolls backwards")
	# Failed engine: fuel off secures it, then it can be restarted.
	var sys4 := AircraftSystems.new()
	sys4.set_engines_running()
	sys4.fail_engine(0)
	sys4.engines[0].fuel = false
	sys4.update(1.0 / 60.0, new_fm())
	check(sys4.engines[0].state == AircraftSystems.Eng.OFF, "failed engine: fuel off -> off, ready for a restart")
	# Takeoff guidance never asks for a tail strike.
	var f = await _spawn({"mode": "mission", "id": "M1_first_revenue"})
	f.set_physics_process(false)
	f.audio.enabled = false
	f._apply_start("runway")
	f.atc.set_state(ATC.S.TAKEOFF)
	f.sys.parking_brake = false
	f.sys.throttle = 1.0
	var max_fd := 0.0
	var max_pitch := 0.0
	var max_kt := 0.0
	var vs: Dictionary = f.fm.v_speeds()
	for i in 60 * 70:
		var fmx: FlightModel = f.fm
		if fmx.ias_kt > vs.vr - 3:
			var e := clampf((f.guidance.fd_pitch - fmx.pitch_deg) * 0.12 - rad_to_deg(fmx.q) * 0.05, -0.6, 0.6) if f.guidance.valid else 0.0
			_stick(f, e)
		if fmx.agl_ft > 50:
			f.sys.gear_down = false
		f._sim_step(1.0 / 60.0)
		if f.guidance.valid:
			max_fd = maxf(max_fd, f.guidance.fd_pitch)
		if fmx.on_ground:
			max_pitch = maxf(max_pitch, fmx.pitch_deg)
		if fmx.flaps_deg > 0.5 and not fmx.on_ground:
			max_kt = maxf(max_kt, fmx.ias_kt)
	check(max_fd <= 15.01, "takeoff guidance never asks for more than 15 degrees", "%.1f" % max_fd)
	check(not f.fm.tail_strike, "following the guidance on the runway: no tail strike", "max %.1f deg on the ground" % max_pitch)
	check(max_kt < f.fm.flap_limit_kt(5.0), "takeoff climb with flaps out stays below the flap speed", "%.0f kt" % max_kt)
	check(f.ap.athr_on and f.speed_helper_engaged, "speed helper switched autothrust on after takeoff (Normal)")
	f.queue_free()
	await get_tree().process_frame


func test_v45_planes() -> void:
	print("v4.5: mixed traffic, prop sound, wide 350 screens, plane unlocks")
	var f = await _spawn({"mode": "free", "id": "free", "start": "gate_engines_running", "aircraft": "SC-T72"})
	f.set_physics_process(false)
	var types := {}
	for i in 12:
		var ap: Airport = f.world.airports.values()[i % f.world.airports.size()]
		var p = f.traffic._new_plane(ap, "arrival")
		types[p.type_id] = true
		check(is_equal_approx(p.fm.gear_height, float(GameState.aircraft_spec(p.type_id).airframe.gear_height)), "AI %s uses its own gear height" % p.type_id) if i < 2 else null
		f.traffic._remove(p)
	check(types.size() >= 2, "traffic flies at least 2 different plane types", str(types.keys()))
	var parked := {}
	for code in f.world.airports:
		for c in f.world.airports[code].get_children():
			if c is AircraftVisual and c.has_meta("type_id"):
				parked[c.get_meta("type_id")] = true
	check(parked.size() >= 2, "parked planes at the gates are mixed types", str(parked.keys()))
	# Turboprop drone only for the prop plane.
	f.audio._process(0.0)
	check(f.sys.engine_kind == "turboprop" and f.audio.prop_hz > 50.0, "Prop 72: propeller sound running", "%.0f Hz" % f.audio.prop_hz)
	check(AudioManager.prop_blade_hz(100.0) > AudioManager.prop_blade_hz(25.0), "propeller pitch rises with power")
	f.queue_free()
	await get_tree().process_frame
	var j = await _spawn({"mode": "free", "id": "free", "start": "gate_engines_running", "aircraft": "SC-320"})
	j.set_physics_process(false)
	j.audio._process(0.0)
	check(j.audio.prop_hz == 0.0, "jets have no propeller sound")
	check(j.ui.wide_display_factor(Vector2(2340, 1080)) == 1.0, "320 keeps square displays")
	j.queue_free()
	await get_tree().process_frame
	var h = await _spawn({"mode": "free", "id": "free", "start": "gate_engines_running", "aircraft": "SC-350"})
	h.set_physics_process(false)
	check(h.ui.wide_display_factor(Vector2(2340, 1080)) > 1.2 and h.ui.wide_display_factor(Vector2(1600, 1200)) == 1.0, "Heavy 350: wide PFD/ND on long screens, square on short ones")
	h.queue_free()
	await get_tree().process_frame
	# Unlock rules.
	var saved_m: Dictionary = GameState.progress.missions.duplicate()
	var saved_l: Dictionary = GameState.progress.lessons.duplicate()
	var saved_u = GameState.settings.get("unlock_all_planes", false)
	GameState.progress.missions = {}
	GameState.progress.lessons = {}
	GameState.settings.unlock_all_planes = false
	check(GameState.plane_unlocked("SC-T72") and GameState.plane_unlocked("SC-320"), "Prop 72 and 320 always open")
	check(not GameState.plane_unlocked("SC-190") and not GameState.plane_unlocked("SC-350"), "190 and 350 locked for a new pilot")
	GameState.progress.missions = {"a": 1, "b": 1, "c": 1}
	check(GameState.plane_unlocked("SC-190") and not GameState.plane_unlocked("SC-350"), "3 passenger flights unlock the 190")
	GameState.progress.lessons = {"L7_landing": 2}
	check(GameState.plane_unlocked("SC-350"), "the Landing lesson unlocks the 350")
	GameState.progress.missions = {}
	GameState.progress.lessons = {}
	GameState.settings.unlock_all_planes = true
	check(GameState.plane_unlocked("SC-350"), "Unlock all planes setting works")
	GameState.progress.missions = saved_m
	GameState.progress.lessons = saved_l
	GameState.settings.unlock_all_planes = saved_u


func test_v45_goaround_route() -> void:
	print("v4.5: go-around on a flight brings you around the airport again; crosswind readout")
	var f = await _spawn({"mode": "free", "id": "free", "start": "final"})
	f.set_physics_process(false)
	f.audio.enabled = false
	f.audio.voice_enabled = false
	f.data = {"event": {"type": "go_around", "agl_ft": 600}}
	var dt := 1.0 / 60.0
	var t := 0.0
	var toga := false
	var max_alt := 0.0
	var legs := {}
	while t < 420.0 and not f.landed and f.monitor.crash_reason == "":
		if f.go_around_active and not toga:
			toga = true
			f.coach_do("toga")
		if toga and f.fm.agl_ft > 300 and f.sys.gear_down and not f.fm.on_ground:
			f.coach_do("gear_up")
		if toga and f.fm.agl_ft > 400 and f.sys.throttle > 0.9:
			f.coach_do("climb_thrust")
			f.coach_do("flaps_next_down")
		var ring: Vector2 = f._stick_target()
		if ring == Vector2.INF:
			ring = Vector2.ZERO
		_stick(f, YokePad._shape(ring.y), YokePad._shape(ring.x))
		f._sim_step(dt)
		if toga:
			max_alt = maxf(max_alt, f.fm.alt_ft)
			legs[f.circuit_leg()] = true
		t += dt
		if toga and legs.has("Downwind"):
			break
	check(toga and f.circuit_mode and f.route.size() == 6, "go-around call: TOGA and a circuit route back to the runway")
	check(not f.landed and f.monitor.crash_reason == "", "no landing straight after the go-around")
	check(legs.has("Crosswind") and legs.has("Downwind"), "the guide leads onto crosswind and downwind", str(legs.keys()))
	check(max_alt > 1300.0 and max_alt < 2300.0, "circuit height about 1500 ft", "%.0f ft" % max_alt)
	f.fm.wind_from_deg = 30.0
	f.fm.wind_kt = 15.0
	var xw: Dictionary = f.crosswind()
	check(absf(xw.cross_kt + 13.0) < 0.5 and xw.side == "left", "crosswind component: 15 kt from 030 on runway 09 = 13 kt from the left", "%.1f %s" % [xw.cross_kt, xw.side])
	f.queue_free()
	await get_tree().process_frame


func test_v45_places() -> void:
	print("v4.5: Gull Island, routes per plane, wet runway, time and weather")
	var f = await _spawn({"mode": "free", "id": "free", "start": "runway", "airport": "GUL", "time": "sunset", "weather": "low_cloud", "aircraft": "SC-T72"})
	f.set_physics_process(false)
	var gul: Airport = f.world.airports["GUL"]
	var o := gul.global_position
	check(is_equal_approx(gul.runway_length, 1600.0) and f.origin.code == "GUL", "Gull Island: 1600 m runway, free flight starts there")
	check(absf(f.world.ground_height(o.x, o.z)) < 1.0 and absf(f.world.ground_height(o.x + 750, o.z)) < 1.0, "island airfield is flat land")
	check(f.world.ground_height(o.x, o.z + 6000) < -1.0 and f.world.ground_height(o.x - 7000, o.z) < -1.0, "sea all around the island")
	check(f.world.surface_type(o.x, o.z) == "paved", "island runway is paved")
	check(f.world.time_h > 18.0 and f.clouds.cover >= 1.0 and f.clouds.base_m < 300.0, "free flight: sunset and low cloud picked on the menu", "%.1f h, base %.0f m" % [f.world.time_h, f.clouds.base_m])
	check(f.fm.on_ground and f.fm.pos.distance_to(f.origin.threshold) < 200.0, "lined up on the island runway")
	f.queue_free()
	await get_tree().process_frame
	# Missions made for a plane.
	var saved := str(GameState.settings.aircraft)
	GameState.settings.aircraft = "SC-350"
	check(not load("res://scripts/main_menu.gd").plane_fits(GameState.mission_by_id("M7_island_hop")), "the Heavy 350 can't fly to the island strip")
	GameState.settings.aircraft = "SC-T72"
	check(load("res://scripts/main_menu.gd").plane_fits(GameState.mission_by_id("M7_island_hop")) and load("res://scripts/main_menu.gd").plane_fits(GameState.mission_by_id("M1_first_revenue")), "the Prop 72 can")
	GameState.settings.aircraft = saved
	for mid in ["M9_heavy_night", "M10_low_cloud"]:
		var m = await _spawn({"mode": "mission", "id": mid})
		m.set_physics_process(false)
		var ok: bool = m.world.night_factor() > 0.9 if mid == "M9_heavy_night" else (m.clouds.base_m < 300.0 and m.fm.wet)
		check(ok and m.passengers <= int(m.spec.seats), "%s loads with its time and weather" % mid, "%d pax" % m.passengers)
		m.queue_free()
		await get_tree().process_frame
	# Wet runway: longer stop.
	var dist := []
	for wet in [false, true]:
		var fm := new_fm()
		fm.wet = wet
		fm.surface_type = func(_x: float, _z: float) -> String: return "paved"
		fm.place_on_ground(Vector3.ZERO, 90.0)
		fm.vel = FlightModel.heading_vector(deg_to_rad(90.0)) * 60.0
		fm.brake = 1.0
		var p0 := fm.pos
		for i in 60 * 60:
			fm.step(1.0 / 60.0)
			if fm.gs_kt < 1.0:
				break
		dist.append(fm.pos.distance_to(p0))
	check(dist[1] > dist[0] * 1.2, "wet runway: braking takes longer", "dry %.0f m, wet %.0f m" % [dist[0], dist[1]])
	# A beginner flies the Prop 72 out to the island.
	await _obedient_flight("SC-T72", "M7_island_hop")


# ============================================================ v4.6
## Puts a flight at the destination gate, engines running, just arrived (ATC: taxi-in).
func _at_dest_gate(f) -> void:
	if f._brief_open:
		f.lesson_next()   # close the mission briefing
	f.sys.set_cold_and_dark()
	f.sys.set_engines_running()
	f.sys.taxi_lights = true
	f.sys.transponder = true
	f.sys.parking_brake = false
	f.fm.place_on_ground(f.dest.gate, float(f.dest.get("gate_heading", 180.0)))
	f.landed = true
	f.monitor.took_off = true
	f.atc.set_state(ATC.S.TAXI_IN)


func test_v46_shutdown() -> void:
	print("v4.6: park, shut down and secure the plane after landing")
	# --- mission: parked is not the end any more; the coach walks through the shutdown.
	var f = await _spawn({"mode": "mission", "id": "M1_first_revenue"})
	f.set_physics_process(false)
	f.audio.enabled = false
	f.audio.voice_enabled = false
	_at_dest_gate(f)
	_sim(f, 0.2)
	check(f.atc.state == ATC.S.DONE, "at the gate and stopped: ATC gives parking", f.atc.state_name)
	f.sys.parking_brake = true
	_sim(f, 2.0)
	check(f.atc.state == ATC.S.SHUTDOWN and not f.finished, "parking brake set: shutdown starts, the mission is NOT finished yet", f.atc.state_name)
	check(f.can_finish() and f.finish_label() == "SKIP SHUTDOWN", "a SKIP SHUTDOWN button is offered", f.finish_label())
	check(f.phase_text().contains("SHUT DOWN"), "phase card shows the SHUT DOWN step", f.phase_text())
	f._update_help(0.2)
	f.coach.update(0.2)
	check(str(f.coach.current.get("id", "")).begins_with("sd_"), "the coach shows a shutdown step", str(f.coach.current.get("id", "")))
	# Mistake: beacon off while the engines still turn -> friendly warning.
	f.sys.beacon = false
	_sim(f, 0.5)
	check(f.shutdown_faults.has("beacon"), "beacon off with engines running: warning")
	f.sys.beacon = true
	var ids := []
	var t := 0.0
	var act := 0.0
	while t < 180.0 and not f.finished:
		f._sim_step(1.0 / 60.0)
		f._update_help(1.0 / 60.0)
		t += 1.0 / 60.0
		act += 1.0 / 60.0
		var id := str(f.coach.current.get("id", ""))
		if ids.is_empty() or ids[-1] != id:
			ids.append(id)
		if act > 1.0 and not f._help_step.is_empty() and f.can_do_step(f._help_step):
			act = 0.0
			f.coach_do_current()
	check(f.finished and f.atc.state == ATC.S.SECURED and f.sys.cold_and_dark, "DO IT FOR ME through the shutdown: cold & dark, then the mission finishes", "%.0f s, atc %s, next '%s', steps %s" % [t, f.atc.state_name, f.shutdown_next(), ids])
	var order := ["sd_apu_master", "sd_eng1", "sd_eng2", "sd_beacon", "sd_belts", "sd_apu_off", "sd_battery"]
	var last := -1
	var in_order := true
	for k in order:
		var i := ids.find(k)
		if i <= last:
			in_order = false
		last = i
	check(in_order, "steps in the real order: APU, engines, beacon, belts, ... APU off, battery last", str(ids))
	check(f.dest_ap._bridge_target > 0.5, "the jet bridge connected for the passengers")
	check(f.debrief_text.contains("cold & dark"), "debrief: parked and shut down line")
	var sd = f.review().scores.filter(func(p): return p.name == "SHUT DOWN")
	check(sd.size() == 1 and int(sd[0].score) == 75, "review: SHUT DOWN score (one warning = 75)", str(sd))
	get_tree().paused = false
	f.queue_free()
	await get_tree().process_frame
	# --- skip the shutdown: allowed, costs 5 points.
	f = await _spawn({"mode": "mission", "id": "M1_first_revenue"})
	f.set_physics_process(false)
	f.audio.enabled = false
	f.audio.voice_enabled = false
	_at_dest_gate(f)
	_sim(f, 1.0)
	f.sys.parking_brake = true
	_sim(f, 2.0)
	f.finish_flight(false)
	check(f.finished and f.debrief_text.contains("Did not shut down"), "SKIP SHUTDOWN: flight ends with 'did not shut down (-5)'")
	get_tree().paused = false
	f.queue_free()
	await get_tree().process_frame
	# --- free flight: the same park & shutdown ends the flight.
	f = await _spawn({"mode": "free"})
	f.set_physics_process(false)
	f.audio.enabled = false
	f.audio.voice_enabled = false
	_at_dest_gate(f)
	_sim(f, 1.0)
	check(f.finish_label() == "SKIP SHUTDOWN" or f.atc.state == ATC.S.DONE, "free flight: taxi-in to the gate works", f.atc.state_name)
	for a in ["pbrake_on", "apu_start", "eng_off:0", "eng_off:1"]:
		f.coach_do(a)
		_sim(f, 1.0)
	_sim(f, 12.0)
	for a in ["beacon_off", "belts_off", "pumps_off", "light_off:taxi", "light_off:nav", "light_off:strobe", "light_off:land", "xpdr_off", "apu_off"]:
		f.coach_do(a)
		_sim(f, 0.3)
	_sim(f, 2.0)
	f.coach_do("battery_off")
	_sim(f, 6.0)
	check(f.finished and f.atc.state == ATC.S.SECURED, "free flight: secured plane ends the flight", "%s faults %s" % [f.atc.state_name, f.shutdown_faults])
	check(f.shutdown_faults.is_empty(), "free flight: no warnings when done in order", str(f.shutdown_faults))
	get_tree().paused = false
	f.queue_free()
	await get_tree().process_frame
	# --- landing lesson: offers the taxi-in & shutdown lesson next.
	var l8 = GameState.lessons.filter(func(l): return l.id == "L8_shutdown")
	check(l8.size() == 1 and l8[0].get("school", false) and str(l8[0].start) == "rollout", "lesson 'Taxi In, Park & Shut Down' exists (rollout start, your plane)")


## Engine sound setting: LOUDER is louder and wider than SIMPLE, its pitch drags down slowly
## after a thrust cut, and the output never goes past the speaker-safe ceiling.
func test_v46_engine_sound() -> void:
	print("v4.6: engine sound Simple / Louder, speaker-safe")
	var res := {}
	for mode in [0, 1]:
		var a := AudioManager.new()
		a.sound_mode = mode
		var peak := 0.0
		var sum := 0.0
		var diff := 0.0
		var n := 0
		# Worst case: full thrust outside, fast on the runway, warning chimes on top.
		a.chime("warning")
		a.chime("stall")
		for i in int(AudioManager.MIX_RATE * 2.0):
			a.set_mix(100.0, 100.0, 1.0, false, false, 160.0, 160.0, true)
			var fr: Vector2 = a.next_frame()
			peak = maxf(peak, maxf(absf(fr.x), absf(fr.y)))
			sum += fr.x * fr.x
			diff += absf(fr.x - fr.y)
			n += 1
		res[mode] = {"peak": peak, "rms": sqrt(sum / n), "width": diff / n, "a": a}
	check(res[1].peak <= AudioManager.PEAK_CEILING + 0.001, "LOUDER never goes above the speaker-safe peak", "peak %.3f" % res[1].peak)
	check(res[0].peak <= 1.0, "SIMPLE stays within full scale", "peak %.3f" % res[0].peak)
	check(res[1].rms > res[0].rms * 1.15, "LOUDER is louder than SIMPLE", "rms %.3f vs %.3f" % [res[1].rms, res[0].rms])
	check(res[1].width > 0.01 and res[0].width < 0.0001, "LOUDER is wider (stereo), SIMPLE unchanged (mono)", "%.4f / %.4f" % [res[1].width, res[0].width])
	check(AudioManager.LOUDER_DB <= 0.0, "player volume never boosted above 0 dB")
	# The drag: cut the thrust from full to idle; the whine pitch slides down over seconds.
	var a1: AudioManager = res[1].a
	var hi := a1.whine_hz_s
	for i in int(AudioManager.MIX_RATE * 1.0):
		a1.set_mix(20.0, 60.0, 0.0, false, false, 160.0, 160.0, true)
		a1.next_frame()
	var target := 520.0 + 60.0 * 34.0
	var frac := (a1.whine_hz_s - target) / (hi - target)
	check(frac > 0.5 and frac < 0.8, "LOUDER: after a thrust cut the pitch drags down slowly (still high after 1 s)", "%.0f%% of the way still to go" % (frac * 100.0))
	check(AudioManager.SOUND_NAMES == ["Simple", "Louder"] and int(GameState.settings.get("engine_sound", -1)) == 0, "setting: Simple (default) / Louder")
	for m in res:
		res[m].a.free()


# ============================================================ v4.8
func test_v48_flight_deck() -> void:
	print("v4.8: real flight deck per plane, hardware sounds, crew and radio wording")
	var seen := {}
	for id in ["SC-320", "SC-T72", "SC-190", "SC-350"]:
		var f = await _spawn({"mode": "free", "id": "free", "start": "gate_engines_running", "aircraft": id})
		f.set_physics_process(false)
		var d: Dictionary = f.spec.get("flight_deck", {})
		check(not d.is_empty() and f.visual.deck == d, "%s has its own flight_deck block" % id)
		var meshes := 0
		for n in f.visual._deck.find_children("*", "MeshInstance3D", true, false):
			meshes += 1
		check(meshes >= 12 and meshes <= 70, "%s: the flight deck is built (glareshield, frames, controls)" % id, "%d meshes" % meshes)
		check(f.visual._compass != null and f.visual._wipers.size() == 2, "%s: standby compass and two wipers" % id)
		check(f.ui.controls["throttle"].kind == "thrust" and f.ui.yoke.control == str(d.control), "%s: %s and a real thrust quadrant" % [id, d.control])
		seen[str(d.control) + "/" + str(d.thrust_name)] = true
		# Default look: the horizon sits in the window band, above the panel.
		var pitch: float = f.camera.default_pitch()
		check(pitch < 0.0 and pitch > -0.3, "%s: default look puts the horizon in the windscreen" % id, "%.1f deg" % rad_to_deg(pitch))
		f.queue_free()
		await get_tree().process_frame
	check(seen.size() >= 3, "planes differ: sidestick/yoke and THRUST/POWER levers", str(seen.keys()))
	# Hardware sounds: one-shots mix on top, stay speaker-safe and silent when sound is off.
	var a := AudioManager.new()
	a.sound_mode = 1
	a.chime("click")
	a.sfx("touchdown", 1.0)
	a.sfx("gear_thunk")
	a.radio_key(1.0)
	var peak := 0.0
	var energy := 0.0
	for i in int(AudioManager.MIX_RATE * 0.5):
		a.set_mix(0.0, 0.0, 0.0, true, false, 0.0, 0.0, true)
		var fr: Vector2 = a.next_frame()
		peak = maxf(peak, absf(fr.x))
		energy += fr.x * fr.x
	check(energy > 1.0 and peak <= AudioManager.PEAK_CEILING + 0.001, "touchdown thump, switch click and radio key are heard and stay speaker-safe", "peak %.2f" % peak)
	check(a._oneshots.size() > 0 and a._oneshots.size() <= AudioManager.MAX_ONESHOTS, "the radio squelch tail is still to come")
	a.enabled = false
	var before: int = a._oneshots.size()
	a.sfx("bump")
	check(a._oneshots.size() == before, "no hardware sounds when the sound is off")
	a.free()
	var hits := [0]
	Lever.on_detent = func() -> void: hits[0] += 1
	var lv := Lever.new("THRUST")
	lv.detents = [{"v": 0.0, "label": "IDLE"}, {"v": 0.82, "label": "CL"}]
	lv.set_value(0.5, true)
	lv.set_value(0.82, true)
	lv.set_value(0.82, true)
	check(hits[0] == 1, "a lever dropping into a gate clunks once")
	Lever.on_detent = Callable()
	lv.free()
	var src := FileAccess.get_file_as_string("res://scripts/core/atc.gd")
	check(src.contains("report ready for taxi") and src.contains("hold position, you are not cleared to taxi") and not src.contains("call me when"), "ATC speaks like real ATC")
	check(int(GameState.settings.get("head_motion", -1)) == 1, "Head movement setting (default Normal)")


func test_v49_realism() -> void:
	print("v4.9: overhead, glance, rain on glass, sun visor, crew checklist, callouts, sounds, wheels, beams")
	var f = await _spawn({"mode": "free", "id": "free", "start": "gate_engines_running", "aircraft": "SC-320"})
	f.set_physics_process(false)
	var v: AircraftVisual = f.visual
	# Overhead lights follow the switches.
	f.sys.beacon = true
	v.update_from(f.fm, f.sys, 0.016)
	var lit := false
	for o in v._ovhd:
		if o[0] == "beacon":
			lit = o[2].albedo_color.r > 0.5
	check(v._ovhd.size() == 12 and lit, "3D overhead panel: the BCN light comes on with the beacon")
	f.sys.beacon = false
	v.update_from(f.fm, f.sys, 0.016)
	var off := true
	for o in v._ovhd:
		if o[0] == "beacon":
			off = o[2].albedo_color.r < 0.2
	check(off, "...and goes dark when it is switched off")
	# Sun visor.
	f.ui.controls["ovh.visor"].pressed.emit()
	v.update_from(f.fm, f.sys, 0.016)
	check(v.visor_down and v._visor_down_mesh.visible, "OVHD > SUN VISOR pulls the visor down")
	# Wheels roll and the struts move.
	f.fm.on_ground = true
	f.fm.vel = Vector3(0, 0, -20)
	var r0: float = v._axles[1][0].rotation.x
	for i in 10:
		v.update_from(f.fm, f.sys, 0.016)
	check(absf(v._axles[1][0].rotation.x - r0) > 0.01, "the wheels turn when the plane rolls")
	# Wings bend with g.
	f.fm.on_ground = false
	f.fm.g_load = 2.0
	v.update_from(f.fm, f.sys, 0.016)
	check(absf(v._wings[0][0].rotation.z - float(v._wings[0][2])) > 0.005, "the wings flex under load")
	f.fm.g_load = 1.0
	# Landing lights at night.
	v.night = 1.0
	f.sys.landing_lights = true
	v.update_from(f.fm, f.sys, 0.016)
	check(v._landing[0].light_energy > 12.0, "landing lights shine brighter at night", "%.1f" % v._landing[0].light_energy)
	# Glance: look out at the wing, let go - the view comes back.
	f.camera.look_yaw = 1.2
	f.camera.look_pitch = 0.1
	f.camera._glance_t = 0.0
	for i in 240:
		f.camera.update_camera(1.0 / 60.0)
	check(absf(f.camera.look_yaw) < 0.05, "after a glance the view drifts back to straight ahead", "%.2f rad" % f.camera.look_yaw)
	# Rain on the glass, cleared by the wipers.
	var ws: WindscreenFx = f.ui.windscreen
	ws.band = Rect2(0, 80, 1920, 600)
	for i in 60:
		ws.step(1.0 / 30.0, true, true)
	var n_before := ws.drops.size()
	check(n_before > 10, "rain drops gather on the windscreen", str(n_before))
	v.rain = true
	for i in 120:
		v._update_deck(f.fm, 1.0 / 30.0)
		ws.step(1.0 / 30.0, true, false)
	check(ws.drops.size() < n_before, "the wipers sweep the drops away", "%d -> %d" % [n_before, ws.drops.size()])
	ws.step(0.016, false, true)
	check(ws.drops.is_empty(), "no drops in the outside views")
	# Crew checklist: the FO calls, you can only answer CHECKED when it is really done.
	f.ui.checklist_index = 0
	f.ui.start_crew_read()
	check(f.ui.crew_label.text.begins_with("FO:") and f.ui.crew_label.text.ends_with("?"), "the first officer reads the checklist", f.ui.crew_label.text)
	var item: Array = CockpitUI.CHECKLISTS[0].items[0]
	var ok: bool = f.eval_condition(item[2])
	f.ui.crew_answer()
	check((f.ui._read_idx == 1) == ok, "CHECKED moves on only when the item is really done", f.ui.crew_label.text)
	f.queue_free()
	await get_tree().process_frame
	# Height callouts are words, like the real synthetic voice.
	var m := FlightMonitor.new()
	var fm := FlightModel.new()
	fm.on_ground = false
	fm.vel = Vector3(0, -3.5, -70)
	m._prev_agl_ft = 60.0
	fm.agl = 49.0 / 3.28084
	var says := m.callout(fm)
	check(says == "Fifty", "radio altimeter calls \"Fifty\"", says)
	# Each plane sounds different.
	var res := {}
	for id in ["SC-190", "SC-350"]:
		var a := AudioManager.new()
		a.profile = GameState.aircraft_spec(id).get("sound", {})
		a.set_mix(80.0, 90.0, 0.0, true, false, 140.0, 0.0, false)
		res[id] = a.m_whine
		a.free()
	check(res["SC-350"] < res["SC-190"], "the heavy jet has a deeper engine note than the regional jet", str(res))
	check(int(GameState.settings.get("panel_light", -1)) == 2 and int(GameState.settings.get("left_hand", -1)) == 0 and int(GameState.settings.get("glance_return", -1)) == 1, "new settings: panel lights, hand, look-around")
	# Left-handed layout puts the stick on the right.
	GameState.settings.left_hand = 1
	var g = await _spawn({"mode": "free", "id": "free", "start": "gate_engines_running", "aircraft": "SC-320"})
	g.set_physics_process(false)
	g.ui._layout()
	check(g.ui.yoke.position.x > g.ui.throttle.position.x, "left-handed: the stick moves to the right, thrust to the left")
	GameState.settings.left_hand = 0
	g.queue_free()
	await get_tree().process_frame


## Landing guide card: shown on approaches outside the lessons, per-plane numbers, ticks steps off.
func test_landing_guide() -> void:
	print("Landing guide card (free and passenger flights)")
	var f = await _spawn({"mode": "free", "id": "free", "start": "final", "aircraft": "SC-T72"})
	f.set_physics_process(false)
	for i in 30:
		f._sim_step(1.0 / 60.0)
	f.ui.refresh(1.0 / 60.0)
	check(LandingGuide.wanted(f) and f.ui.landing_guide.visible, "the guide is on screen on a free-flight final")
	var list: Array = LandingGuide.steps(f)
	check(list.size() == 11 and str(list[1][0]).contains("180"), "steps use this plane's own flap limits (T72 flaps 1 below 180 kt)", str(list[1][0]))
	f.sys.flaps_lever = 0
	f.sys.gear_down = false
	list = LandingGuide.steps(f)
	check(LandingGuide.current(list) == 0 and not list[3][1], "with flaps and gear up, 'slow down' is the step to do now")
	f.sys.flaps_lever = 4
	f.sys.gear_down = true
	f.sys.spoilers_armed = true
	list = LandingGuide.steps(f)
	check(list[1][1] and list[3][1] and list[5][1] and list[6][1], "flaps, gear and spoilers are ticked off")
	var top: float = f.ui.landing_guide.position.y + f.ui.landing_guide.size.y
	check(top <= f.ui.trip_label.position.y and f.ui.landing_guide.position.y >= 74.0, "the card sits above the phase card, below the top bar")
	f.ui.landing_guide.gui_input.emit(_tap())
	f.ui.refresh(1.0 / 60.0)
	check(f.ui.landing_guide.collapsed and not f.ui.landing_guide.body.visible, "a tap folds it to one line")
	GameState.settings.landing_guide = false
	f.ui.refresh(1.0 / 60.0)
	check(not f.ui.landing_guide.visible, "it can be switched off in Settings")
	GameState.settings.landing_guide = true
	f.queue_free()
	await get_tree().process_frame
	var l = await _spawn({"mode": "lesson", "id": "L7_landing"})
	l.set_physics_process(false)
	l.ui.refresh(1.0 / 60.0)
	check(not LandingGuide.wanted(l) and not l.ui.landing_guide.visible, "not shown in the lessons (the instructor guides those)")
	l.queue_free()
	await get_tree().process_frame


## Full Pilot: free / paid content, the shop page and Google Play purchase handling.
func test_full_pilot() -> void:
	print("Full Pilot unlock (free and paid content, shop, purchases)")
	var saved: bool = GameState.full_pilot
	var saved_plane = GameState.settings.get("aircraft", "SC-320")
	GameState.progress.full_pilot = false
	check(not GameState.premium_locked("lesson", "L1_cockpit") and not GameState.premium_locked("lesson", "L4_takeoff"), "free: the first four lessons")
	check(GameState.premium_locked("lesson", "S1_level") and GameState.premium_locked("lesson", "L7_landing") and GameState.premium_locked("lesson", "E3_engfail"), "paid: the other lessons")
	check(not GameState.premium_locked("mission", "M1_first_revenue") and GameState.premium_locked("mission", "M2_return_crosswind"), "free: the first passenger flight; paid: the rest")
	check(GameState.premium_locked("challenge", "C1_butter"), "paid: the challenges (the daily one stays free)")
	check(not GameState.premium_locked("plane", "SC-320") and GameState.premium_locked("plane", "SC-T72") and GameState.premium_locked("plane", "SC-350"), "free: the Cadet 320; paid: the other planes")
	check(not GameState.premium_locked("time", "day") and GameState.premium_locked("time", "night") and GameState.premium_locked("weather", "rain"), "free flight: day and clear are free")
	GameState.settings.aircraft = "SC-T72"
	GameState._free_plane()
	check(str(GameState.settings.aircraft) == "SC-320", "a free player who picked a paid plane before flies the Cadet 320")
	# The menu: locked cards open the Full Pilot page.
	var menu = load("res://scenes/main_menu.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	menu.show_lessons()
	await get_tree().process_frame
	var full_btns := 0
	for b in menu._content.find_children("*", "Button", true, false):
		if str(b.text).contains("FULL"):
			full_btns += 1
	check(full_btns == GameState.lessons.size() - 4, "Flight School: every paid lesson has a FULL PILOT button", str(full_btns))
	menu.show_shop()
	await get_tree().process_frame
	var buy = menu._content.find_child("Buy", true, false)
	check(buy != null and menu._content.find_child("Restore", true, false) != null, "the Full Pilot page has BUY and RESTORE PURCHASE")
	# Without Google Play (tests, debug APK) a debug build offers a test unlock.
	check(not Store.has_play and Store.can_test_unlock, "no Google Play here: debug builds offer a test unlock")
	Store.buy()
	check(GameState.full_pilot, "UNLOCK FOR TESTING unlocks everything")
	check(not GameState.premium_locked("lesson", "E3_engfail") and not GameState.premium_locked("plane", "SC-350"), "...and nothing is locked any more")
	await get_tree().process_frame
	check(menu._content.find_child("Buy", true, false) == null, "the page then says thank you instead of BUY")
	# Google Play answers (simulated): a purchase, a refund, a cancel.
	GameState.progress.full_pilot = false
	Store._on_purchases({"response_code": 0, "result_array": [{"product_ids": [Store.PRODUCT_ID], "purchase_state": 1, "is_acknowledged": true, "purchase_token": "t"}]}, false)
	check(GameState.full_pilot, "a completed Google Play purchase unlocks Full Pilot")
	Store._on_purchases({"response_code": 0, "result_array": []}, true)
	check(not GameState.full_pilot, "Google Play no longer lists it (refunded): locked again")
	Store._on_purchases({"response_code": 0, "result_array": [{"product_ids": [Store.PRODUCT_ID], "purchase_state": 2, "is_acknowledged": false, "purchase_token": "t"}]}, false)
	check(not GameState.full_pilot and Store.status.contains("pending"), "a pending payment does not unlock yet")
	Store._on_purchases({"response_code": 1}, false)
	check(not GameState.full_pilot and Store.status.contains("cancelled"), "cancelling the purchase changes nothing")
	menu.queue_free()
	await get_tree().process_frame
	GameState.progress.full_pilot = saved
	GameState.settings.aircraft = saved_plane
	Store.status = ""


func _tap() -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	return e


# ============================================================ v4.7
## High traffic: a row of planes waits at the holding point and takes off one by one,
## arrivals keep their spacing, and the planes never run into each other.
func test_v47_traffic_queue() -> void:
	print("v4.7: traffic levels, queues and spacing")
	GameState.settings.traffic = 2
	var f = await _spawn({"mode": "mission", "id": "M1_first_revenue"})
	f.set_physics_process(false)
	f.audio.enabled = false
	f.audio.voice_enabled = false
	if f._brief_open:
		f.lesson_next()
	_sim(f, 1.0)
	var deps: Array = f.traffic.planes.filter(func(p): return p.kind == "departure")
	var arrs: Array = f.traffic.planes.filter(func(p): return p.kind == "arrival")
	check(f.traffic.level == 2 and deps.size() >= 3 and arrs.size() >= 1, "high traffic: a row of %d planes waiting to take off and %d on final" % [deps.size(), arrs.size()])
	var min_gap := INF
	var took_off := {}
	var landed_ai := {}
	var max_ground := 0
	for i in 60 * 420:
		f._sim_step(1.0 / 60.0)
		if i % 30 != 0:
			continue
		var ground: Array = f.traffic.planes.filter(func(p): return p.height < 1.0)
		max_ground = maxi(max_ground, ground.size())
		for a in ground.size():
			for b in range(a + 1, ground.size()):
				min_gap = minf(min_gap, ground[a].fm.pos.distance_to(ground[b].fm.pos))
		for p in f.traffic.planes:
			if p.kind == "departure" and p.height > 30.0:
				took_off[p.callsign] = true
			if p.kind == "arrival" and p.phase == "rollout":
				landed_ai[p.callsign] = true
	check(took_off.size() >= 3, "planes take off one after another", "%d took off, %d landed" % [took_off.size(), landed_ai.size()])
	check(landed_ai.size() >= 1, "planes land in between", "%d landed" % landed_ai.size())
	check(min_gap > 45.0, "planes on the ground keep their distance (no bumping)", "closest %.0f m" % min_gap)
	check(f.monitor.crash_reason == "", "no accident while parked")
	get_tree().paused = false
	f.queue_free()
	await get_tree().process_frame
	# No traffic: nobody else around.
	GameState.settings.traffic = 0
	f = await _spawn({"mode": "free"})
	f.set_physics_process(false)
	f.audio.enabled = false
	_sim(f, 120.0)
	check(f.traffic.planes.is_empty(), "no traffic: the sky is empty")
	get_tree().paused = false
	f.queue_free()
	await get_tree().process_frame
	GameState.settings.traffic = 1


func test_v47_crash() -> void:
	print("v4.7: collisions, crash sequence and the accident report")
	GameState.settings.traffic = 2
	var f = await _spawn({"mode": "mission", "id": "M1_first_revenue"})
	f.set_physics_process(false)
	f.audio.enabled = false
	f.audio.voice_enabled = false
	if f._brief_open:
		f.lesson_next()
	_sim(f, 1.0)
	var kinds := {"Collided with SKY12 on the taxiway": "collision", "Mid-air collision with SKY3": "midair",
		"Gear-up landing": "belly", "Wingtip struck the runway": "wingtip", "Ditched in the water": "water",
		"Touched down at 1450 ft/min": "hard", "Flew into terrain": "terrain", "Flew into the ground at 2400 ft/min": "terrain"}
	var ok := true
	for r in kinds:
		ok = ok and f.classify_crash(r) == kinds[r]
	check(ok, "crash reasons are sorted into accident types")
	var info_ok := true
	for k in ["collision", "midair", "terrain", "offpaved", "hard", "belly", "wingtip", "water"]:
		var info: Dictionary = f.accident_info(k)
		info_ok = info_ok and str(info.get("why", "")) != "" and (info.get("avoid", []) as Array).size() >= 2 and not GameState.lesson_by_id(str(info.get("lesson", ""))).is_empty()
	check(info_ok, "every accident type explains why, how to avoid it, and links a real lesson")
	var p = f.traffic.planes.filter(func(q): return q.kind == "departure")[0]
	p.fm.pos = f.fm.pos + Vector3(4, 0, 0)
	p.fm.on_ground = true
	p.height = 0.0
	f._check_traffic()
	check(f.crash_kind == "collision" and f.crash_seq and not f.finished, "running into another plane on the ground is a collision", "%s: %s" % [f.crash_kind, f.monitor.crash_reason])
	check(not f.effects.crash_nodes.is_empty() and Engine.time_scale < 1.0 and f.camera.crash_orbit, "the crash plays out in slow motion with smoke and fire")
	check(p.phase == "wreck", "the other plane stops too")
	for i in 60 * 4:
		if f.finished:
			break
		f._sim_step(1.0 / 60.0)
	check(f.finished and Engine.time_scale == 1.0 and f.ui.debrief.visible, "after the crash sequence the accident report opens")
	var acc: Dictionary = f.accident_report()
	check(acc.title == "Ground collision" and acc.lesson == "L3_taxi" and (acc.avoid as Array).size() >= 2 and acc.facts.has("ias"), "the report names the accident, the state at impact and a lesson to practise", str(acc.keys()))
	f.play_crash_replay()
	check(f.replay.playing, "you can watch the crash again")
	f.replay.stop()
	f.ui.set_replay_mode(false)
	f.rewind(10.0)
	check(not f.finished and not f.crash_seq and f.crash_kind == "" and f.effects.crash_nodes.is_empty() and Engine.time_scale == 1.0, "rewind clears the wreck and lets you try again")
	check(f.traffic.planes.filter(func(q): return q.phase == "wreck").is_empty(), "the wrecked plane is removed on rewind")
	get_tree().paused = false
	Engine.time_scale = 1.0
	f.queue_free()
	await get_tree().process_frame
	GameState.settings.traffic = 1


func _menu_mouse(p: Vector2, down := false, motion := false) -> void:
	var e: InputEvent
	if motion:
		e = InputEventMouseMotion.new()
	else:
		e = InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
	e.position = p
	e.global_position = p
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if (down or motion) else 0
	get_tree().root.push_input(e, true)   # menu (canvas) coordinates, whatever the window size


## Swipe the finger up by `dist` px; returns how far the list moved during the drag.
func _menu_swipe(menu, p: Vector2, dist: float, steps := 20) -> int:
	var v0: int = menu._scroll.scroll_vertical
	_menu_mouse(p, true)
	await get_tree().process_frame
	var q := p
	for i in steps:
		q.y -= dist / steps
		_menu_mouse(q, true, true)
		await get_tree().process_frame
	var moved: int = menu._scroll.scroll_vertical - v0
	_menu_mouse(q, false)
	for i in 5:
		await get_tree().process_frame
	return moved


func test_menu_scroll() -> void:
	print("Main menu touch scrolling (drag anywhere, taps still work)")
	var menu = load("res://scenes/main_menu.tscn").instantiate()
	add_child(menu)
	for i in 3:
		await get_tree().process_frame
	menu.show_missions()
	for i in 5:
		await get_tree().process_frame
	var fired := []
	var btn: Button = null
	for b in menu._content.find_children("*", "Button", true, false):
		b.pressed.connect(func(): fired.append(b.text))
		var c: Vector2 = b.get_global_rect().get_center()
		if btn == null and menu._scroll_rect().has_point(c) and menu._scroll_rect().has_point(c - Vector2(0, 300)):
			btn = b
	check(btn != null, "a card button on screen to drag from")
	if btn == null:
		menu.queue_free()
		return
	var moved: int = await _menu_swipe(menu, btn.get_global_rect().get_center(), 300)
	check(moved > 250, "a drag that starts on a card button scrolls the list", str(moved))
	check(fired.is_empty(), "...and does not press the button", str(fired))
	var card: Control = null
	for c in menu._content.get_children():
		if c is PanelContainer and menu._scroll_rect().has_point(c.get_global_rect().position + Vector2(40, 40)):
			card = c
			break
	var before: int = menu._scroll.scroll_vertical
	if card:
		await _menu_swipe(menu, card.get_global_rect().position + Vector2(40, 40), 200)
	check(card != null and menu._scroll.scroll_vertical > before + 150, "a drag on the card text scrolls too", str(menu._scroll.scroll_vertical - before))
	# A flick keeps gliding after the finger lifts.
	var v0: int = menu._scroll.scroll_vertical
	await _menu_swipe(menu, Vector2(menu._scroll_rect().get_center().x, menu._scroll_rect().end.y - 100), 240, 4)
	var at_lift: int = menu._scroll.scroll_vertical
	for i in 20:
		await get_tree().process_frame
	check(menu._scroll.scroll_vertical > at_lift + 20 or menu._scroll.scroll_vertical >= menu._scroll.get_v_scroll_bar().max_value - menu._scroll.size.y - 1, "a flick glides on after the finger lifts", "%d -> %d" % [at_lift, menu._scroll.scroll_vertical])
	# A new page opens at the top; an option tap on Settings keeps the place.
	menu.show_settings()
	for i in 4:
		await get_tree().process_frame
	check(menu._scroll.scroll_vertical == 0, "a new page opens at the top", str(menu._scroll.scroll_vertical))
	menu._scroll.scroll_vertical = 600
	for i in 3:
		await get_tree().process_frame
	var cb: CheckButton = null
	for x in menu._content.find_children("*", "CheckButton", true, false):
		if menu._scroll_rect().has_point(x.get_global_rect().get_center()):
			cb = x
			break
	var saved_settings: Dictionary = GameState.settings.duplicate(true)
	if cb:
		var was := cb.button_pressed
		var p := cb.get_global_rect().get_center()
		_menu_mouse(p, true)
		await get_tree().process_frame
		_menu_mouse(p, false)
		for i in 5:
			await get_tree().process_frame
		check(GameState.settings != saved_settings, "a short tap on a Settings toggle still toggles it", str(was))
	else:
		check(false, "a Settings toggle on screen")
	check(absi(menu._scroll.scroll_vertical - 600) <= 2, "...and the page stays where it was", str(menu._scroll.scroll_vertical))
	GameState.settings = saved_settings
	# Lighter backdrop below High quality.
	check(not menu._sun.shadow_enabled or Quality.level() >= 2, "menu backdrop: no sun shadows below High quality")
	check(menu._scroll.get_v_scroll_bar().custom_minimum_size.x >= 20, "a finger-sized scrollbar")
	menu.queue_free()
	await get_tree().process_frame


## Fixes from the four-tester QA round (QA_REPORT.md): small checks for each one.
func test_qa_fixes() -> void:
	print("QA round fixes")
	# Reset progress wipes everything but keeps the Full Pilot purchase.
	var saved_p: Dictionary = GameState.progress.duplicate(true)
	var was_persist: bool = GameState.persist
	GameState.persist = false
	GameState.progress.xp = 900
	GameState.progress.hours = 3.5
	GameState.progress.flights = 4
	GameState.progress.reviews = {"M1_first_revenue": 90}
	GameState.progress.full_pilot = true
	GameState.reset_progress()
	check(GameState.progress.xp == 0 and GameState.progress.hours == 0.0 and GameState.progress.flights == 0 and GameState.progress.reviews.is_empty() and GameState.progress.full_pilot, "reset progress clears everything except Full Pilot")
	GameState.progress = saved_p
	GameState.persist = was_persist
	# The daily challenge keeps a challenge's own time of day.
	var d: Dictionary = GameState.daily_challenge()
	var base: Dictionary = {}
	for c in GameState.challenges:
		if "Daily: " + str(c.title) == str(d.title):
			base = c
	check(base.is_empty() or not base.has("time_h") or float(d.time_h) == float(base.time_h), "daily challenge keeps the challenge's own time of day")
	check(FlightScene_classify("Flew into the ground at 2400 ft/min") == "terrain", "an impact away from the runway is reported as flight into terrain")
	var f = await _spawn({"mode": "free", "id": "free", "start": "approach", "airport": "SKC", "time": "day", "weather": "clear"})
	f.set_physics_process(false)
	f.audio.enabled = false
	f.audio.voice_enabled = false
	# Beyond the rendered map there is open sea, no invisible hills.
	check(f.world.ground_height(World.MAX_X + 5000.0, 0.0) < 0.0 and f.world.ground_height(0.0, World.MIN_Z - 5000.0) < 0.0, "no terrain beyond the rendered map")
	# Bank protection on Normal: the stick can't roll past about 67 degrees.
	var was_assist: int = int(GameState.settings.get("assist", 1))
	GameState.settings.assist = 1
	f.ap.disengage()
	f.easy_active = false
	var max_bank := 0.0
	for i in 60 * 25:
		f.fm.aileron = 1.0
		f._protections()
		f.fm.step(1.0 / 60.0)
		max_bank = maxf(max_bank, absf(f.fm.roll_deg))
	check(max_bank < 75.0, "Normal assist limits the bank (max %.0f deg)" % max_bank)
	GameState.settings.assist = was_assist
	# Coach speeds respect each plane's flap limits.
	check(f._flap_spd(2, 180.0) <= f.fm.flap_limit_kt(FlightModel.flap_detent_deg(2)) - 12.0, "coach flap speeds stay below the flap limit")
	# A failed challenge can't show a perfect review.
	f.goal_failed = "Land within 3 km"
	check(int(f.review().overall) <= 50, "a failed challenge caps the review score")
	f.queue_free()
	await get_tree().process_frame


## Autoland: with the autopilot left on, every plane flares, touches down gently on the
## centre line and brakes to a stop on the runway, in calm air and in a gusty crosswind.
func test_autoland() -> void:
	print("Autoland")
	for plane in ["SC-320", "SC-T72", "SC-190", "SC-350"]:
		for wx in ["clear", "crosswind"]:
			var f = await _spawn({"mode": "free", "id": "free", "aircraft": plane, "start": "final", "airport": "SKC", "time": "day", "weather": wx})
			f.set_physics_process(false)
			f.set_process(false)
			f.audio.enabled = false
			f.audio.voice_enabled = false
			f.ap.appr_armed = true
			f.ap.engage(f.fm)
			f.ap.lateral_mode = "NAV"
			var modes := {}
			var t := 0.0
			var handed_over := false
			while t < 260.0 and f.monitor.crash_reason == "":
				f._sim_step(1.0 / 60.0)
				t += 1.0 / 60.0
				if f.ap.ap_on:
					modes[f.ap.vertical_mode] = true
				if OS.has_environment("AL_DBG") and f.fm.agl_ft < 120.0 and not f.fm.on_ground and int(t * 60.0) % 15 == 0:
					print("    al %s t=%.1f agl=%.0f vs=%.0f vst=%.0f pitch=%.1f ias=%.0f thr=%.2f el=%.2f mode=%s along=%.0f" % [plane, t, f.fm.agl_ft, f.fm.vs_fpm, f.ap.vs_target, f.fm.pitch_deg, f.fm.ias_kt, f.sys.throttle, f.fm.elevator, f.ap.vertical_mode, float(f.ils.get("along_m", 0.0))])
				if f.landed and not f.ap.ap_on:
					handed_over = true
				if handed_over and f.fm.on_ground and f.fm.gs_kt < 8.0:
					break
			var l: Dictionary = f.monitor.landing
			var pens: Array = f.monitor.penalties.map(func(p): return str(p.text))
			var tag := "%s %s" % [plane, wx]
			var info := "fpm=%.0f dist=%.0f cl=%.1f t=%.0f modes=%s pen=%s crash=%s" % [float(l.get("fpm", 0.0)), float(l.get("distance_m", 0.0)), float(l.get("centerline_m", 99.0)), t, modes.keys(), pens, f.monitor.crash_reason]
			check(f.landed and f.monitor.crash_reason == "", "autoland %s: lands, no crash" % tag, info)
			check(modes.has("FLARE") and modes.has("ROLLOUT"), "autoland %s: GS -> FLARE -> ROLLOUT" % tag, info)
			check(float(l.get("fpm", -9999.0)) > -420.0 and absf(float(l.get("centerline_m", 99.0))) < 6.0 and float(l.get("distance_m", 0.0)) > 150.0 and float(l.get("distance_m", 9999.0)) < 850.0, "autoland %s: gentle touchdown in the zone, on the centre line" % tag, info)
			check(handed_over and f.fm.gs_kt < 8.0 and not pens.any(func(p): return p.find("paved") >= 0 or p.find("TAIL") >= 0), "autoland %s: brakes to taxi speed on the runway, then hands over" % tag, info)
			f.queue_free()
			await get_tree().process_frame


func FlightScene_classify(reason: String) -> String:
	var scr: Script = load("res://scripts/flight.gd")
	return scr.classify_crash(reason)


# ------------------------------------------------------------------ SkyCadet 2.0: graphics levels and art packs

func test_graphics_levels() -> void:
	check(Graphics.level_for_gpu("Adreno (TM) 740", "Android") == 3, "Adreno 740 guesses Ultra")
	check(Graphics.level_for_gpu("Adreno (TM) 650", "Android") == 2, "Adreno 650 guesses High")
	check(Graphics.level_for_gpu("Mali-G52 MC2", "Android") == 1, "Mali-G52 guesses Medium")
	check(Graphics.level_for_gpu("PowerVR Rogue GE8320", "Android") == 0, "PowerVR guesses Lite")
	check(Graphics.level_for_gpu("llvmpipe (LLVM 15)", "Linux") == 2, "software rendering guesses High")
	var mk := func(gpu_ms: float, frame_ms: float) -> Array:
		var s: Array = []
		for i in 100:
			s.append([frame_ms, (60.0 if i < 20 else gpu_ms), 3.0])
		return s
	check(Graphics.pick_level(mk.call(8.0, 16.0), 3) == 3, "fast phone: Ultra")
	check(Graphics.pick_level(mk.call(15.0, 16.0), 3) == 2, "mid-range phone: High")
	check(Graphics.pick_level(mk.call(25.0, 33.0), 3) == 1, "slower phone: Medium")
	check(Graphics.pick_level(mk.call(40.0, 50.0), 3) == 0, "slow phone: Lite")
	check(Graphics.pick_level(mk.call(8.0, 16.0), 1) == 2, "never more than one level above the chip guess")
	check(Graphics.pick_level(mk.call(0.0, 25.0), 3) == 1, "no GPU timing: uses the frame time")
	check(Graphics.pick_level([], 2) == 2, "too few frames: keeps the guess")


func test_no_scripts_guard() -> void:
	var root := Node3D.new()
	var child := MeshInstance3D.new()
	root.add_child(child)
	check(Art.no_scripts(root), "a plain model passes")
	var s := GDScript.new()
	s.source_code = "extends MeshInstance3D\n"
	s.reload()
	child.set_script(s)
	check(not Art.no_scripts(root), "a model with a script is refused")
	root.free()


# ------------------------------------------------------------------ packs

func _blob(n: int, seed_v: int) -> PackedByteArray:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var b := PackedByteArray()
	b.resize(n)
	for i in n:
		b[i] = rng.randi() & 255
	return b


func _sha(b: PackedByteArray) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(b)
	return h.finish().hex_encode()


func _pump(srv: HttpTestServer, done: Callable, secs := 20.0) -> void:
	var t0 := Time.get_ticks_msec()
	while not done.call() and Time.get_ticks_msec() - t0 < secs * 1000.0:
		srv.poll()
		OS.delay_msec(1)


func _job(srv: HttpTestServer, path: String, file: String, data: PackedByteArray) -> PackJob:
	var j := PackJob.new()
	j.path = file
	j.expect_bytes = data.size()
	j.expect_sha = _sha(data)
	j.start(srv.url(path))
	_pump(srv, func() -> bool:
		j.poll()
		return j.finished)
	return j


func test_pack_job() -> void:
	var srv := HttpTestServer.new()
	check(srv.start(), "test server listens", "port %d" % srv.port)
	var data := _blob(1500 * 1024 + 7, 11)
	srv.files["a.pck"] = data
	var dir := "user://test_downloads/"
	DirAccess.make_dir_recursive_absolute(dir)
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + f)

	var j := _job(srv, "/a.pck", dir + "a.pck", data)
	check(j.error == "" and FileAccess.get_file_as_bytes(dir + "a.pck") == data, "full download, SHA-256 checked", j.error)

	srv.requests.clear()
	j = _job(srv, "/drop/a.pck", dir + "b.pck", data)
	var ranges: Array = srv.requests.map(func(r): return int(r.range))
	check(j.error == "" and FileAccess.get_file_as_bytes(dir + "b.pck") == data, "dropped connection: resumes and completes", j.error)
	check(srv.requests.size() == 2 and ranges[1] > 0, "the resume asks only for the missing part", str(ranges))

	j = _job(srv, "/bad/a.pck", dir + "c.pck", data)
	check(j.error.contains("damaged") and not FileAccess.file_exists(dir + "c.pck") and not FileAccess.file_exists(dir + "c.pck.part"),
		"a damaged file is refused and deleted", j.error)

	j = _job(srv, "/redirect/a.pck", dir + "d.pck", data)
	check(j.error == "" and FileAccess.file_exists(dir + "d.pck"), "follows a relative redirect on the same port", j.error)
	j = _job(srv, "/away/a.pck", dir + "e.pck", data)
	check(j.error == "" and FileAccess.file_exists(dir + "e.pck"), "follows an absolute redirect", j.error)

	j = _job(srv, "/missing.pck", dir + "f.pck", data)
	check(j.error.contains("404"), "a missing file reports the server's answer", j.error)

	# A stale partial file bigger than the real one: the server says 416, start again.
	var big := FileAccess.open(dir + "g.pck.part", FileAccess.WRITE)
	big.store_buffer(_blob(16, 3))
	big.close()
	var small := _blob(10, 5)
	srv.files["small.pck"] = small
	j = _job(srv, "/small.pck", dir + "g.pck", small)
	check(j.error == "" and FileAccess.get_file_as_bytes(dir + "g.pck") == small, "a partial file that no longer fits is thrown away", j.error)

	srv.files["m.json"] = '{"packs": []}'.to_utf8_buffer()
	j = PackJob.new()
	j.to_memory = true
	j.start(srv.url("/m.json?nocache=1"))
	_pump(srv, func() -> bool:
		j.poll()
		return j.finished)
	check(j.error == "" and j.body.get_string_from_utf8() == '{"packs": []}', "small files download into memory", j.error)

	srv.stop()
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + f)


func _test_pack(path: String) -> void:
	var p := PCKPacker.new()
	p.pck_start(path)
	var tmp := "user://unit_pack_tmp/"
	DirAccess.make_dir_recursive_absolute(tmp)
	var hello := FileAccess.open(tmp + "hello.txt", FileAccess.WRITE)
	hello.store_string("hello from a pack")
	hello.close()
	var idx := FileAccess.open(tmp + "pack_index.json", FileAccess.WRITE)
	idx.store_string('{"id": "unit_test", "files": []}')
	idx.close()
	p.add_file("res://dlc/unit_test/hello.txt", ProjectSettings.globalize_path(tmp + "hello.txt"))
	p.add_file("res://dlc/unit_test/pack_index.json", ProjectSettings.globalize_path(tmp + "pack_index.json"))
	p.flush()


func test_packs_flow() -> void:
	var srv := HttpTestServer.new()
	srv.start()
	var root := "user://test_packs/"
	DirAccess.make_dir_recursive_absolute(root)
	for f in DirAccess.get_files_at(root):
		DirAccess.remove_absolute(root + f)
	_test_pack("user://unit_test-sd-v1.pck")
	var pck := FileAccess.get_file_as_bytes("user://unit_test-sd-v1.pck")
	DirAccess.remove_absolute("user://unit_test-sd-v1.pck")
	srv.files["unit_test-sd-v1.pck"] = pck
	var manifest := {"format": 1, "packs": [
		{"id": "unit_test", "title": "Unit test", "version": 1, "full": false, "min_app": 1,
			"variants": {"sd": {"file": "unit_test-sd-v1.pck", "bytes": pck.size(), "sha256": _sha(pck)}}},
		{"id": "future", "title": "Future", "version": 1, "min_app": 99, "variants": {"sd": {"file": "x.pck", "bytes": 1}}},
	]}
	srv.files["manifest.json"] = JSON.stringify(manifest).to_utf8_buffer()

	var keep_root := Packs.root
	var keep_url := Packs.base_url
	Packs.use_root(root)
	Packs.base_url = srv.url("/")
	Packs.refresh_manifest()
	_pump(srv, func() -> bool:
		Packs._process(DT)
		return Packs.manifest_status != "loading")
	check(Packs.manifest_status == "ok" and Packs.manifest_pack("unit_test").size() > 0, "reads the manifest", Packs.manifest_status)
	check(FileAccess.file_exists(root + "manifest.json"), "keeps a copy of the manifest for offline use")
	check(Packs.download("future") != "", "a pack for a newer app is refused")
	check(Packs.info("future").too_new, "the Downloads list marks it")
	check(Packs.download("nope") != "", "an unknown pack is refused")

	check(Packs.info("unit_test").state == "remote", "not installed yet")
	var done := []
	var on_done := func(id: String, ok: bool, msg: String) -> void: done.append([id, ok, msg])
	Packs.pack_done.connect(on_done)
	check(Packs.download("unit_test", "sd") == "", "download starts")
	check(Packs.info("unit_test").state == "downloading", "shown as downloading")
	_pump(srv, func() -> bool:
		Packs._process(DT)
		return not Packs.busy())
	Packs.pack_done.disconnect(on_done)
	check(done.size() == 1 and done[0][1], "download finishes", str(done))
	check(Packs.is_installed("unit_test") and FileAccess.get_file_as_string("res://dlc/unit_test/hello.txt") == "hello from a pack",
		"the pack is mounted and its files can be read")
	check(Packs.info("unit_test").state == "installed" and Packs.installed_bytes() == pck.size(), "listed as installed with its size")

	var msg := Packs.remove("unit_test")
	check(msg.contains("next start") and Packs.info("unit_test").state == "restart", "removing a mounted pack waits for a restart", msg)
	check(FileAccess.file_exists(root + "unit_test-sd-v1.pck"), "the file stays until then")
	Packs._apply_pending()
	check(not FileAccess.file_exists(root + "unit_test-sd-v1.pck"), "the next start deletes it")

	var keep_variant := str(GameState.settings.art_variant)
	GameState.settings.art_variant = ""
	check(Packs.variant_for_level(0) == "sd" and Packs.variant_for_level(1) == "sd", "Lite and Medium get Standard art")
	check(Packs.variant_for_level(2) == "hd" and Packs.variant_for_level(3) == "hd", "High and Ultra get HD art")
	GameState.settings.art_variant = "sd"
	check(Packs.variant_for_level(3) == "sd", "the player's choice wins")
	GameState.settings.art_variant = keep_variant
	check(Packs.size_text(25 * 1048576) == "25 MB" and Packs.size_text(3 * 1073741824) == "3.0 GB", "sizes read as MB and GB")

	srv.stop()
	Packs.use_root(keep_root)
	Packs.base_url = keep_url
	for f in DirAccess.get_files_at(root):
		DirAccess.remove_absolute(root + f)
