extends "res://tests/run_tests.gd"
## QA free-flight / abuse harness.
## FREE=PLANE:START:AIRPORT:TIME:WEATHER:TRAFFIC[,...]   ABUSE=<name>   ASSIST=0/1/2   REAL=1 (use _physics_process)
## MAXT=seconds

var anomalies := []

func _ready() -> void:
	GameState.persist = false
	GameState.progress.full_pilot = true
	GameState.settings.assist = int(OS.get_environment("ASSIST")) if OS.has_environment("ASSIST") else 1
	for item in OS.get_environment("FREE").split(","):
		var p := item.split(":")
		var plane := p[0]
		var start := p[1] if p.size() > 1 else "gate_cold"
		GameState.settings.traffic = int(p[5]) if p.size() > 5 else 1
		var sess := {"mode": "free", "id": "free", "aircraft": plane, "start": start,
			"airport": p[2] if p.size() > 2 else "SKC", "time": p[3] if p.size() > 3 else "day",
			"weather": p[4] if p.size() > 4 else "clear"}
		await _obey(sess, float(OS.get_environment("MAXT")) if OS.has_environment("MAXT") else 3600.0)
	print("== %d passed, %d failed ==" % [passes, failures])
	get_tree().quit()


func _bad(v) -> bool:
	match typeof(v):
		TYPE_FLOAT: return is_nan(v) or is_inf(v)
		TYPE_VECTOR3: return not v.is_finite()
		TYPE_BASIS: return not v.is_finite()
	return false


func _note(t: float, s: String) -> void:
	if anomalies.size() < 40:
		anomalies.append("t=%.1f %s" % [t, s])
	print("   !! t=%.1f %s" % [t, s])


var st := {}
var rng := RandomNumberGenerator.new()

## Abuse hooks. Return true to override the obedient pilot's stick this step.
func _abuse(f, t: float) -> bool:
	var ab := OS.get_environment("ABUSE")
	if ab == "" or st.has("rw_done"):
		return false
	var air: bool = not f.fm.on_ground and f.monitor.took_off
	var high: bool = air and f.fm.agl_ft > 1200.0
	if not st.has("t0") and high and (t - st.get("air_t", t)) >= 0.0:
		if not st.has("air_t"):
			st["air_t"] = t
		if t - st.air_t > float(OS.get_environment("ABUSE_DELAY") if OS.has_environment("ABUSE_DELAY") else "20"):
			st["t0"] = t
			print("   >> ABUSE %s starts t=%.0f agl=%.0f ias=%.0f" % [ab, t, f.fm.agl_ft, f.fm.ias_kt])
	if ab == "gearup":
		if air and f.fm.gear_pos > 0.0 and f.sys.gear_down:
			f.sys.gear_down = false
		return false
	if ab == "ga":
		if not st.has("ga") and air and f.landing_phase and f.fm.agl_ft < float(OS.get_environment("GA_FT") if OS.has_environment("GA_FT") else "500"):
			st["ga"] = true
			print("   >> GA: coach_do toga at agl=%.0f ias=%.0f helper_off=%s" % [f.fm.agl_ft, f.fm.ias_kt, f.speed_helper_off])
			f.coach_do("toga")
		return false
	if ab == "noflaps":
		if air:
			f.sys.flaps_lever = 0
		return false
	if not st.has("t0"):
		return false
	var dt_ab: float = t - st.t0
	var dur := float(OS.get_environment("ABUSE_DUR") if OS.has_environment("ABUSE_DUR") else "30")
	if dt_ab > dur:
		if not st.has("ended"):
			st["ended"] = true
			print("   >> ABUSE %s ends t=%.0f agl=%.0f ias=%.0f vs=%.0f pitch=%.1f bank=%.1f stalled=%s ap=%s athr=%s" % [ab, t, f.fm.agl_ft, f.fm.ias_kt, f.fm.vs_fpm, f.fm.pitch_deg, f.fm.roll_deg, f.fm.stalled, f.ap.ap_on, f.ap.athr_on])
			if ab == "batoff": f.sys.battery = true
			if ab == "fueloff":
				f.sys.engines[0].fuel = true; f.sys.engines[1].fuel = true
		return false
	match ab:
		"stall":
			if f.ap.ap_on: f.toggle_ap()
			f.ap.athr_on = false
			f.sys.throttle = 0.0
			_stick(f, 1.0, 0.0)
			return true
		"dive":
			if f.ap.ap_on: f.toggle_ap()
			f.ap.athr_on = false
			f.sys.throttle = 1.0
			_stick(f, -1.0, 0.0)
			return true
		"bank":
			if f.ap.ap_on: f.toggle_ap()
			_stick(f, 0.0, 1.0)
			return true
		"engfail":
			if not st.has("did"):
				st["did"] = true
				f.sys.fail_engine(0)
			return false
		"fueloff":
			f.sys.engines[0].fuel = false
			f.sys.engines[1].fuel = false
			return false
		"batoff":
			f.sys.battery = false
			return false
		"apflip":
			if int(t * 60.0) % 3 == 0: f.toggle_ap()
			if int(t * 60.0) % 5 == 0: f.toggle_athr()
			if int(t * 60.0) % 7 == 0: f.ap.appr_armed = not f.ap.appr_armed
			if int(t * 60.0) % 11 == 0: f.ap.vertical_mode = ["ALT", "VS", "GS"][rng.randi() % 3]
			if int(t * 60.0) % 13 == 0: f.ap.lateral_mode = ["HDG", "NAV", "LOC"][rng.randi() % 3]
			return false
		"random":
			_stick(f, rng.randf_range(-1, 1), rng.randf_range(-1, 1))
			if rng.randf() < 0.02: f.toggle_gear()
			if rng.randf() < 0.02: f.sys.flaps_lever = rng.randi() % 5
			if rng.randf() < 0.02: f.on_throttle_moved(rng.randf())
			if rng.randf() < 0.01: f.toggle_ap()
			if rng.randf() < 0.01: f.toggle_athr()
			if rng.randf() < 0.01: f.sys.speedbrake = rng.randf()
			if rng.randf() < 0.005: f.cycle_sim_rate()
			if rng.randf() < 0.005: f.toggle_reverse()
			return true
		"rewind":
			if not st.has("rw") or t - st.rw > 15.0:
				st["rw"] = t
				var a0: float = f.fm.agl_ft
				f.rewind(10.0)
				print("   >> rewind at t=%.0f agl %.0f -> %.0f ias=%.0f" % [t, a0, f.fm.agl_ft, f.fm.ias_kt])
			return false
		"mapedge":
			if not st.has("did"):
				st["did"] = true
				if f.ap.ap_on: f.toggle_ap()
			# fly east-ish, hold heading 90 with AP, push the plane far away
			if not st.has("tp"):
				st["tp"] = true
				f.fm.pos.x += float(OS.get_environment("EDGE_M") if OS.has_environment("EDGE_M") else "150000")
				print("   >> teleported to x=%.0f z=%.0f gh=%.1f" % [f.fm.pos.x, f.fm.pos.z, f.fm.ground_height.call(f.fm.pos.x, f.fm.pos.z)])
			return false
		"longhaul":
			f.ap.alt_sel = float(OS.get_environment("LH_ALT") if OS.has_environment("LH_ALT") else "12000")
			if not f.ap.ap_on: f.ap.engage(f.fm)
			f.ap.lateral_mode = "HDG"
			f.ap.hdg_sel = float(OS.get_environment("LH_HDG") if OS.has_environment("LH_HDG") else "180")
			f.ap.athr_on = true
			f.ap.spd_sel = 250
			f.sim_rate = 8
			_stick(f, 0.0, 0.0)
			return true
		"high":
			f.ap.alt_sel = float(OS.get_environment("HIGH_ALT") if OS.has_environment("HIGH_ALT") else "7000")
			return false
		"fastgear":
			f.sys.gear_down = false
			f.fm.gear_pos = 0.0
			f.sys.flaps_lever = 0
			f.ap.athr_on = true
			f.ap.spd_sel = 205
			return false
		"crashdive":
			if f.ap.ap_on: f.toggle_ap()
			f.ap.athr_on = false
			f.sys.throttle = 1.0
			_stick(f, -1.0, 0.3)
			return true
	return false


func _obey(sess: Dictionary, maxt: float) -> void:
	st = {}
	anomalies = []
	rng.seed = int(OS.get_environment("SEED")) if OS.has_environment("SEED") else 1
	var tag := "%s %s %s %s %s %s tr=%d abuse=%s" % [sess.mode, sess.aircraft, sess.start, sess.airport, sess.time, sess.weather, GameState.settings.traffic, OS.get_environment("ABUSE")]
	print("PLAY ", tag)
	var f = await _spawn(sess)
	f.set_physics_process(false)
	f.audio.enabled = false
	f.audio.voice_enabled = false
	f.lesson_next()
	var real := OS.has_environment("REAL")
	var dt := 1.0 / 60.0
	var t := 0.0
	var act_t := 0.0
	var last := ""
	var last_t := 0.0
	var stuck := ""
	var max_ias := 0.0
	var min_pen := 0.0
	var crashed_at := -1.0
	var max_alt := 0.0
	var prev_landed := false
	while t < maxt and (not f.finished or (OS.has_environment("CRASH_RW") and f.monitor.crash_reason != "" and not st.has("rw_done"))):
		if f.finished:
			st["rw_done"] = true
			st["ended"] = true
			var rep0: Dictionary = f.accident_report()
			print("   accident(before rewind): kind=%s title=%s chain=%s" % [rep0.kind, rep0.title, rep0.chain])
			f.rewind(float(OS.get_environment("CRASH_RW")))
			print("   >> rewound after crash: finished=%s crash_seq=%s crash='%s' paused=%s timescale=%.2f agl=%.0f ias=%.0f cam=%s" % [f.finished, f.crash_seq, f.monitor.crash_reason, get_tree().paused, Engine.time_scale, f.fm.agl_ft, f.fm.ias_kt, f.camera.mode])
			crashed_at = -1.0
			continue
		var key := "C:" + str(f.coach.current.get("id", "")) + " " + str(f.coach.current.get("text", "")).left(60)
		var ring: Vector2 = f._stick_target()
		if ring == Vector2.INF:
			ring = Vector2.ZERO
		var overridden := _abuse(f, t)
		if not overridden:
			_stick(f, YokePad._shape(ring.y), YokePad._shape(ring.x))
		if key != last:
			if t - last_t > 120.0:
				stuck += " [%.0fs on %s]" % [t - last_t, last]
			if OS.has_environment("TRACE"):
				print("   t=%6.1f agl=%5.0f ias=%3.0f gs=%3.0f atc=%s %s" % [t, f.fm.agl_ft, f.fm.ias_kt, f.fm.gs_kt, f.atc.state_name, key])
			last = key
			last_t = t
		if real:
			f._physics_process(dt)
		else:
			f._sim_step(dt)
			f._update_help(dt)
		t += dt
		act_t += dt
		# ---- watchdog
		var fm = f.fm
		if _bad(fm.pos) or _bad(fm.vel) or _bad(fm.basis) or _bad(fm.ias_kt) or _bad(fm.alpha) or _bad(fm.fuel_kg):
			if not st.has("nan"):
				st["nan"] = true
				_note(t, "NaN/INF pos=%s vel=%s ias=%s alpha=%s" % [fm.pos, fm.vel, fm.ias_kt, fm.alpha])
		var gh: float = fm.ground_height.call(fm.pos.x, fm.pos.z)
		var pen: float = fm.pos.y - (gh + fm.gear_height)
		if pen < min_pen and not f.crash_seq:
			min_pen = pen
			if pen < -2.0 and not st.has("pen%d" % int(pen)):
				st["pen%d" % int(pen)] = true
				_note(t, "below ground by %.1f m (gh=%.1f on_ground=%s surface=%s gear=%.2f)" % [pen, gh, fm.on_ground, f.surface, fm.gear_pos])
		if fm.vel.length() > 400.0 and not st.has("fast"):
			st["fast"] = true
			_note(t, "physics speed %.0f m/s" % fm.vel.length())
		if absf(fm.q) > 3.0 or absf(fm.p) > 6.0:
			if not st.has("rate"):
				st["rate"] = true
				_note(t, "rotation rate exploding q=%.2f p=%.2f r=%.2f" % [fm.q, fm.p, fm.r])
		max_alt = maxf(max_alt, fm.alt_ft)
		if OS.has_environment("NEAR_DBG") and fm.on_ground and int(t * 60.0) % 60 == 0 and t > float(OS.get_environment("NEAR_DBG")):
			var best = null
			var bd := INF
			for q in f.traffic.planes:
				var dd: float = q.fm.pos.distance_to(fm.pos)
				if dd < bd:
					bd = dd
					best = q
			if best != null:
				var rel: Vector3 = best.fm.pos - fm.pos
				print("    near t=%.0f me(gs=%.1f hdg=%.0f brake=%.2f thr=%.2f pb=%s ahead=%.0f coach=%s help=%s) %s %s/%s d=%.0f rel=(%.0f,%.0f) its_hdg=%.0f spd=%.1f stopped=%s" % [t, fm.gs_kt, fm.heading_deg, fm.brake, f.sys.throttle, f.sys.parking_brake, f.traffic_ahead_m, f.coach.current.get("id", ""), f._help.keys(), best.callsign, best.kind, best.phase, bd, rel.x, rel.z, best.heading, best.speed, best.stopped])
		if f.landed and not prev_landed:
			print("   .. landed t=%.0f %s" % [t, str(f.monitor.landing)])
		prev_landed = f.landed
		if OS.has_environment("AIR_DBG") and not fm.on_ground and int(t * 60.0) % int(OS.get_environment("AIR_EVERY") if OS.has_environment("AIR_EVERY") else "300") == 0 and t > float(OS.get_environment("AIR_DBG")):
			print("    air t=%.0f agl=%.0f alt=%.0f vs=%.0f ias=%.0f pitch=%.1f bank=%.1f thr=%.2f athr=%s ap=%s gear=%s flap=%d coach=%s fuel=%.0f eng=%s/%s bat=%s x=%.0f z=%.0f lat=%s ri=%d/%d appr=%s ga=%s nb=%.0f" % [t, fm.agl_ft, fm.alt_ft, fm.vs_fpm, fm.ias_kt, fm.pitch_deg, fm.roll_deg, f.sys.throttle, f.ap.athr_on, f.ap.ap_on, f.sys.gear_down, f.sys.flaps_lever, f.coach.current.get("id", ""), fm.fuel_kg, f.sys.engine_state_name(0), f.sys.engine_state_name(1), f.sys.battery, fm.pos.x, fm.pos.z, f.ap.lateral_mode, f.route_index, f.route.size(), f.ap.appr_armed, f._ga_route, f.ap.nav_bearing])
		if not fm.on_ground:
			max_ias = maxf(max_ias, fm.ias_kt - fm.vmo_kt)
		if act_t > 1.5 and not f._help_step.is_empty() and f.can_do_step(f._help_step) and not (OS.get_environment("ABUSE") in ["gearup", "noflaps", "fastgear"] and not st.has("ended") and str(f._help_step.get("do", "")).find("gear") >= 0) and not (OS.has_environment("KEEP_AP") and str(f._help_step.get("do", "")) == "ap_off"):
			act_t = 0.0
			f.coach_do_current()
		if not real and f.sim_rate > 1 and not fm.on_ground and fm.agl_ft > 3000:
			for k in f.sim_rate - 1:
				f._sim_step(dt)
				t += dt
		if f.monitor.crash_reason != "" and crashed_at < 0.0:
			crashed_at = t
			print("   .. CRASH t=%.0f %s kind=%s" % [t, f.monitor.crash_reason, f.crash_kind])
	if t - last_t > 120.0:
		stuck += " [%.0fs on %s]" % [t - last_t, last]
	var ok: bool = f.finished and f.monitor.crash_reason == "" and anomalies.is_empty()
	print("RESULT %s | %s t=%.0f finished=%s crash=%s landed=%s atc=%s cold=%s pen=%s overspeed=%.0f maxalt=%.0f minpen=%.1f stuck=%s last=%s anomalies=%s" % [
		"OK" if ok else "FAIL", tag, t, f.finished, f.monitor.crash_reason, f.landed, f.atc.state_name,
		f.sys.cold_and_dark, f.monitor.penalties.map(func(p): return str(p.text)), max_ias, max_alt, min_pen, stuck, last, anomalies])
	if f.debrief_text != "":
		print("   debrief: ", f.debrief_text.replace("\n", " | ").left(700))
	if f.monitor.crash_reason != "":
		var rep: Dictionary = f.accident_report()
		print("   accident: kind=%s title=%s lesson=%s/%s why=%s avoid=%s chain=%s facts=%s" % [rep.kind, rep.title, rep.lesson, rep.lesson_title, str(rep.why).left(120), rep.avoid, rep.chain, rep.facts])
	if f.landed and f.monitor.crash_reason == "":
		var clip: Array = f.recorder.landing_clip()
		var air_n := 0
		var min_agl := 99999.0
		var max_agl := -1.0
		for ps in clip:
			if not ps.ground: air_n += 1
			min_agl = minf(min_agl, float(ps.agl))
			max_agl = maxf(max_agl, float(ps.agl))
		var tdi: int = f.recorder.touchdown_pose_index
		var tdp: Dictionary = f.recorder.poses[tdi] if tdi >= 0 and tdi < f.recorder.poses.size() else {}
		print("   replay: clip=%d airborne_poses=%d agl=%.0f..%.0f td_index=%d td_pose ground=%s ias=%s agl=%s" % [clip.size(), air_n, min_agl, max_agl, tdi, tdp.get("ground"), tdp.get("ias"), tdp.get("agl")])
		get_tree().paused = false
		f.play_replay()
		var rt := 0.0
		while f.replay.playing and rt < 300.0:
			f.replay._process(1.0 / 30.0)
			rt += 1.0 / 30.0
		print("   replay played %.1fs playing=%s" % [rt, f.replay.playing])
	check(ok, tag)
	f.queue_free()
	get_tree().paused = false
	Engine.time_scale = 1.0
	await get_tree().process_frame
