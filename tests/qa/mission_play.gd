extends "res://tests/run_tests.gd"
## Throwaway play-through harness: PLAY=lesson:L1_cockpit,mission:M2_return_crosswind,free:SC-T72:gate_cold,...

func _ready() -> void:
	GameState.persist = false
	GameState.settings.assist = int(OS.get_environment("ASSIST")) if OS.has_environment("ASSIST") else 1
	GameState.settings.traffic = int(OS.get_environment("TRAFFIC")) if OS.has_environment("TRAFFIC") else 1
	for item in OS.get_environment("PLAY").split(","):
		var p := item.split(":")
		match p[0]:
			"obedient":
				await _obedient_flight(p[2] if p.size() > 2 else "", p[1])
			"lesson":
				if p.size() > 2:
					GameState.settings.aircraft = p[2]
				await _obey({"mode": "lesson", "id": p[1]}, 1200.0)
				GameState.settings.aircraft = "SC-320"
			"mission":
				var s := {"mode": "mission", "id": p[1]}
				if p.size() > 2: s["aircraft"] = p[2]
				await _obey(s, 3600.0)
			"challenge":
				if p.size() > 2:
					GameState.settings.aircraft = p[2]
				await _obey({"mode": "challenge", "id": p[1]}, 1200.0)
				GameState.settings.aircraft = "SC-320"
			"daily":
				var dc := GameState.daily_challenge()
				print("DAILY ", dc)
				await _obey({"mode": "challenge", "id": str(dc.id), "daily": true}, 1200.0)
			"free":
				await _obey({"mode": "free", "id": "free", "aircraft": p[1], "start": p[2]}, 3600.0)
	print("== %d passed, %d failed ==" % [passes, failures])
	get_tree().quit()


func _obey(sess: Dictionary, maxt: float) -> void:
	var tag := "%s %s %s" % [sess.mode, sess.id, sess.get("aircraft", sess.get("start", ""))]
	print("PLAY ", tag)
	var f = await _spawn(sess)
	f.set_physics_process(false)
	f.audio.enabled = false
	f.audio.voice_enabled = false
	f.lesson_next()
	if OS.has_environment("EVENT_GA"):
		f.data = f.data.duplicate(true)
		f.data["event"] = {"type": "go_around", "agl_ft": float(OS.get_environment("EVENT_GA"))}
	if OS.has_environment("EVENT_ENG"):
		f.data = f.data.duplicate(true)
		f.data["failure"] = {"type": "engine", "engine": 1, "agl_ft": float(OS.get_environment("EVENT_ENG"))}
	var clock := [0.0]
	f.atc.transmission.connect(func(st, tx, pil): print("  ATC t=%.0f %s%s: %s" % [clock[0], "PILOT" if pil else "", st, tx]))
	f.monitor.alert.connect(func(tx, lv, _v): print("  ALERT t=%.0f L%d %s agl=%.0f ias=%.0f" % [clock[0], lv, tx, f.fm.agl_ft, f.fm.ias_kt]))
	var npen := 0
	var bad := OS.get_environment("BAD")
	var bad_t0 := -1.0
	var dt := 1.0 / 60.0
	var t := 0.0
	var act_t := 0.0
	var last := ""
	var last_t := 0.0
	var stuck := ""
	var max_ias := 0.0
	var errs := []
	var lg_next := 0.0
	var stop_agl := float(OS.get_environment("STOP_AGL")) if OS.has_environment("STOP_AGL") else 1e9
	while t < maxt and not f.finished and f.fm.agl_ft < stop_agl:
		var key := ""
		if f.lesson:
			var step: Dictionary = f.lesson.current()
			key = "L%d:%s" % [f.lesson.index, str(step.get("text", "")).left(70)]
			if f.lesson.needs_next_button() and f.lesson.step_time > 0.8:
				f.lesson_next()
			var h := str(step.get("highlight", ""))
			if step.has("target") and f.lesson.step_time > 1.0:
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
			var gd := str(step.get("gesture", {}).get("dir", ""))
			if (ring == Vector2.ZERO or not step.has("coach_hints")) and h == "yoke" and f.lesson.step_time > 2.0 and gd in ["nose_up", "nose_down"]:
				if gd == "nose_up": e = 0.35
				elif gd == "nose_down": e = -0.35
			_stick(f, e, ai)
		else:
			key = "C:" + str(f.coach.current.get("id", "")) + " " + str(f.coach.current.get("text", "")).left(60)
		if key != last:
			if t - last_t > 120.0:
				stuck += " [%.0fs on %s]" % [t - last_t, last]
			if OS.has_environment("TRACE"):
				print("   t=%6.1f agl=%5.0f ias=%3.0f gs=%3.0f atc=%s %s" % [t, f.fm.agl_ft, f.fm.ias_kt, f.fm.gs_kt, f.atc.state_name, key])
			last = key
			last_t = t
		clock[0] = t
		if f.monitor.penalties.size() > npen:
			for i in range(npen, f.monitor.penalties.size()):
				print("  PEN t=%.0f -%d %s | agl=%.0f ias=%.0f gs=%.0f atc=%s coach=%s" % [t, f.monitor.penalties[i].points, f.monitor.penalties[i].text, f.fm.agl_ft, f.fm.ias_kt, f.fm.gs_kt, f.atc.state_name, f.coach.current.get("id", "")])
			npen = f.monitor.penalties.size()
		if bad != "":
			bad_t0 = _bad(f, bad, t, bad_t0)
		f._sim_step(dt)
		f._update_help(dt)
		t += dt
		act_t += dt
		if OS.has_environment("GND_DBG") and f.fm.on_ground and int(t * 60.0) % 120 == 0 and t > float(OS.get_environment("GND_DBG")):
			print("    gnd t=%.0f gs=%.1f thr=%.2f brake=%.2f pb=%s hold=%s dist_hold=%.0f surf=%s help=%s coach=%s ahead=%.0f" % [t, f.fm.gs_kt, f.sys.throttle, f.fm.brake, f.sys.parking_brake, f.at_hold_point, f.dist_hold_m, f.surface, f._help.keys(), f.coach.current.get("id", ""), f.traffic_ahead_m])
		if OS.has_environment("AIR_DBG") and not f.fm.on_ground and int(t * 60.0) % int(OS.get_environment("AIR_EVERY") if OS.has_environment("AIR_EVERY") else "90") == 0 and t > float(OS.get_environment("AIR_DBG")):
			print("    air t=%.0f agl=%.0f vs=%.0f ias=%.0f pitch=%.1f thr=%.2f athr=%s ap=%s gear=%s flap=%d ga=%s/%s gmode=%s fdp=%.1f el=%.2f help=%s coach=%s lp=%s dist=%.0f rp=%d/%d loc=%.1f hdg=%.0f roll=%.1f rud=%.2f" % [t, f.fm.agl_ft, f.fm.vs_fpm, f.fm.ias_kt, f.fm.pitch_deg, f.sys.throttle, f.ap.athr_on, f.ap.ap_on, f.sys.gear_down, f.sys.flaps_lever, f.go_around_active, f.atc_go_around, f.guidance.mode, f.guidance.fd_pitch, f.fm.elevator, f._help.keys(), f.coach.current.get("id", ""), f.landing_phase, f.dist_to_dest_m, f.route_progress, f.route_len, f.loc_dev, f.fm.heading_deg, f.fm.roll_deg, f.fm.rudder])
		if OS.has_environment("ROLL_DBG") and f.fm.on_ground and (f.landed or OS.has_environment("ROLL_ALL")) and f.fm.gs_kt > 2.0 and int(t * 60.0) % 15 == 0:
			print("    roll vr=%.0f ias=%.0f t=%.1f gs=%.0f cross=%.1f hdg=%.1f rud=%.2f steer=%.1f brake=%.2f surf=%s help=%s coach=%s" % [f.vr, f.fm.ias_kt, t, f.fm.gs_kt, f.runway_cross, f.fm.heading_deg, f.fm.rudder, rad_to_deg(f.fm.steer_angle), f.fm.brake, f.surface, f._help.keys(), f.coach.current.get("id", "")])
		if OS.has_environment("LG_DBG") and t >= lg_next:
			lg_next = t + 30.0
			f.ui.landing_guide.step(f, 600.0)
			if f.ui.landing_guide.visible:
				var lgt: String = f.ui.landing_guide.title.text + " || " + f.ui.landing_guide.body.text
				var re := RegEx.new()
				re.compile("\\[[^\\]]*\\]")
				print("    LG t=%.0f agl=%.0f rp=%d/%d gmode=%s :: %s" % [t, f.fm.agl_ft, f.route_progress, f.route_len, f.guidance.mode, re.sub(lgt, "", true).replace("\n", " / ").left(330)])
		if not f.fm.on_ground:
			max_ias = maxf(max_ias, f.fm.ias_kt - f.fm.vmo_kt)
		if act_t > 1.5 and not f._help_step.is_empty() and f.can_do_step(f._help_step) and not _bad_block(f, bad) and not (OS.has_environment("KEEP_AP") and str(f._help_step.get("do", "")) == "ap_off"):
			act_t = 0.0
			f.coach_do_current()
		if f.sim_rate > 1 and not f.fm.on_ground and f.fm.agl_ft > 3000:
			for k in f.sim_rate - 1:
				f._sim_step(dt)
				t += dt
		if f.monitor.crash_reason != "" and not f.finished:
			# let the crash sequence finish
			pass
	if t - last_t > 120.0:
		stuck += " [%.0fs on %s]" % [t - last_t, last]
	var ok: bool = f.finished and f.monitor.crash_reason == ""
	if OS.has_environment("STOP_AIR") and false: pass
	print("RESULT %s | %s t=%.0f finished=%s crash=%s landed=%s atc=%s cold=%s pen=%s overspeed=%.0f stuck=%s last=%s" % [
		"OK" if ok else "FAIL", tag, t, f.finished, f.monitor.crash_reason, f.landed, f.atc.state_name,
		f.sys.cold_and_dark, f.monitor.penalties.map(func(p): return str(p.text)), max_ias, stuck, last])
	if f.debrief_text != "":
		print("   debrief: ", f.debrief_text.replace("\n", " | ").left(600))
	var l: Dictionary = f.monitor.landing
	print("METRICS %s | score=%d comfort=%.0f landing=%s secured=%s at_gate=%s ft=%.0f" % [tag, f.monitor.score(), f.monitor.comfort, JSON.stringify(l), f.secured(), f.at_gate, f.monitor.flight_time])
	if f.finished:
		var rv = f.review()
		print("REVIEW %s | overall=%d %s" % [tag, rv.overall, rv.scores.map(func(p): return "%s=%d" % [p.name, int(p.score)])])
	var pg = GameState.progress
	print("PROGRESS | xp=%d flights=%d landings=%d missions=%s challenges=%s reviews=%s log0=%s badges=%s daily_done=%s" % [pg.xp, pg.flights, pg.landings, pg.missions, pg.challenges, pg.get("reviews", {}), pg.logbook[0] if pg.logbook.size() > 0 else "", pg.badges.keys(), pg.get("daily_done", "")])
	var unl := []
	for i in GameState.missions.size():
		unl.append("%s:%s" % [GameState.missions[i].id.left(3), GameState.mission_unlocked(i)])
	print("UNLOCK | ", " ".join(unl))
	check(ok, tag)
	f.queue_free()
	get_tree().paused = false
	Engine.time_scale = 1.0
	await get_tree().process_frame


## Bad-pilot hooks. BAD=nogear:<agl> (gear stays up until agl), noatc, goaround:<agl>, long, nostop
func _bad_block(f, bad: String) -> bool:
	if bad == "":
		return false
	var cid := str(f.coach.current.get("id", ""))
	var act := str(f._help_step.get("do", ""))
	if bad.begins_with("nogear") and act == "gear_down" and f.fm.agl_ft > float(bad.get_slice(":", 1)):
		return true
	if bad == "notoclr" and f.atc.state <= ATC.S.TAXI and (act == "atc" and f.at_hold_point):
		return true
	if bad == "long" and f.landing_phase and not f.fm.on_ground and f.fm.agl_ft < 60.0 and f.runway_position().along_m < 1300.0:
		return true
	if bad == "nogo" and (cid.begins_with("s_ga") or f.go_around_active):
		f.go_around_active = false
		return true
	if bad == "noatc" and act == "atc":
		return true
	if bad.begins_with("noatcland") and act == "atc" and f.atc.state >= ATC.S.DEPARTURE and f.atc.state <= ATC.S.APPROACH:
		return true
	if bad == "noshutdown" and f.atc.state >= ATC.S.DONE:
		return true
	return false


func _bad(f, bad: String, t: float, t0: float) -> float:
	var kind := bad.get_slice(":", 0)
	var arg := bad.get_slice(":", 1)
	match kind:
		"nogear":
			if not f.fm.on_ground and f.fm.agl_ft > float(arg) and f.sys.gear_down and f.monitor.took_off and f.fm.vs_fpm < 0 and f.landing_phase:
				f.sys.gear_down = false
			elif not f.fm.on_ground and f.fm.agl_ft <= float(arg) and not f.sys.gear_down and f.landing_phase and t0 < 0:
				print("  BAD t=%.0f gear down at agl=%.0f ias=%.0f" % [t, f.fm.agl_ft, f.fm.ias_kt])
				f.sys.gear_down = true
				return t
		"goaround":
			if t0 < 0 and f.landing_phase and not f.fm.on_ground and f.fm.agl_ft < float(arg) and f.monitor.took_off:
				print("  BAD t=%.0f pilot go-around at agl=%.0f" % [t, f.fm.agl_ft])
				_press_ga(f)
				return t
		"notoclr":
			if f.atc.state == ATC.S.TAXI and f.at_hold_point and f.fm.gs_kt < 1 and t0 < 0 and str(f.coach.current.get("id", "")) == "s_atc_ready":
				print("  BAD t=%.0f lining up and taking off WITHOUT clearance" % t)
				f.sys.parking_brake = false
				f.coach_do("lineup")
				return t
			if t0 > 0 and f.fm.on_ground and not f.monitor.took_off and not f._help.has("lineup") and t - t0 > 3.0:
				f.sys.parking_brake = false
				if f.sys.throttle < 0.9:
					print("  BAD t=%.0f TOGA without clearance" % t)
					f.coach_do("toga")
			if t0 > 0 and f.fm.on_ground and not f.monitor.took_off and f.fm.ias_kt >= f.vr and not f._help.has("rotate"):
				f.coach_do("rotate")
		"long":
			# float: keep some thrust and a nose-up push in the flare until 1300 m past the threshold
			if f.landing_phase and not f.fm.on_ground and f.fm.agl_ft < 60.0 and f.runway_position().along_m < 1300.0:
				f.ap.disengage()
				f.ap.athr_on = false
				f.sys.throttle = 0.30
				f._help.clear()
				var want := -60.0 if f.fm.agl_ft < 15 else -300.0
				_stick(f, clampf((want - f.fm.vs_fpm) * 0.002, -0.4, 0.5), 0.0)
			elif f.landing_phase and f.fm.on_ground and f.fm.gs_kt > 20:
				_stick(f, 0.0, 0.0)
	return t0


func _press_ga(f) -> void:
	f.ap.athr_on = false
	f.on_throttle_moved(1.0)
