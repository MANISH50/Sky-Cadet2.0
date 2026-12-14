extends "res://tests/run_tests.gd"
## QA lesson harness. PLAY=lesson:ID[:plane[:session]],...   (":session" puts the plane in the session = bypasses the SC-320 lock)
## Env: QA_DELAY=s (wait s seconds into each step before any action), QA_NODO=1 (never press DO IT FOR ME / coach_do),
## QA_DOIT_UI=1 (only press DO IT FOR ME when the UI actually shows it), QA_RELEASE=1 (never touch the stick),
## QA_SKIP=i[,j] (ignore those step indexes for QA_SKIP_T seconds), QA_TOGA=1 (keep throttle TOGA in the air when no target),
## QA_MAXT=s

var re_tok := RegEx.new()

func _ready() -> void:
	re_tok.compile("\\{[a-z_0-9]+\\}")
	GameState.persist = false
	GameState.settings.assist = int(OS.get_environment("ASSIST")) if OS.has_environment("ASSIST") else 0
	GameState.settings.traffic = 1
	if OS.has_environment("INVERT"):
		GameState.settings.invert_pitch = true
	GameState.progress.lessons = {}
	for item in OS.get_environment("PLAY").split(","):
		var p := item.split(":")
		var sess := {"mode": "lesson", "id": p[1]}
		if p.size() > 2 and p[2] != "":
			GameState.settings.aircraft = p[2]
			if p.size() > 3:
				sess["aircraft"] = p[2]
		await _obey(sess, float(OS.get_environment("QA_MAXT")) if OS.has_environment("QA_MAXT") else 1500.0)
		GameState.settings.aircraft = "SC-320"
	print("PROGRESS lessons=", GameState.progress.lessons, " xp=", GameState.progress.xp)
	var unl := []
	for i in GameState.lessons.size():
		if GameState.lesson_unlocked(i): unl.append(GameState.lessons[i].id)
	print("UNLOCKED ", unl)
	print("== %d passed, %d failed ==" % [passes, failures])
	get_tree().quit()


func _env_f(k: String, d: float) -> float:
	return float(OS.get_environment(k)) if OS.has_environment(k) else d


func _obey(sess: Dictionary, maxt: float) -> void:
	var t0 := Time.get_ticks_msec()
	var tag := "%s %s plane=%s" % [sess.mode, sess.id, GameState.settings.aircraft]
	print("PLAY ", tag)
	if sess.mode == "lesson" and GameState.lesson_by_id(str(sess.id)).is_empty():
		print("RESULT FAIL | %s: no lesson with this id (use the full id, e.g. L4_takeoff)" % tag)
		return
	var f = await _spawn(sess)
	print("  actual plane=", f.spec.get("id"), " ui_ctrls=", f.ui.controls.size())
	f.set_physics_process(false)
	f.audio.enabled = false
	f.audio.voice_enabled = false
	var delay := _env_f("QA_DELAY", 0.0)
	var nodo := OS.has_environment("QA_NODO")
	var doit_ui := OS.has_environment("QA_DOIT_UI")
	var release := OS.has_environment("QA_RELEASE")
	var skips: Array = []
	if OS.has_environment("QA_SKIP"):
		for s in OS.get_environment("QA_SKIP").split(","): skips.append(int(s))
	var skip_t := _env_f("QA_SKIP_T", 90.0)
	var dt := 1.0 / 60.0
	var t := 0.0
	var act_t := 0.0
	var last_idx := -2
	var step_t0 := 0.0
	var max_ias := 0.0
	var long_steps := []
	var issues := []
	var last_help := ""
	var recov := {}
	while t < maxt and not f.finished:
		if f.lesson:
			var step: Dictionary = f.lesson.current()
			var idx: int = f.lesson.index
			if idx != last_idx:
				if last_idx >= 0:
					var d := t - step_t0
					print("   step %2d done in %6.1fs" % [last_idx, d])
					if d > 60.0: long_steps.append("%d:%.0fs" % [last_idx, d])
				last_idx = idx
				step_t0 = t
				var shown: String = f.ui.instr_text.text
				var hl := str(step.get("highlight", ""))
				var tgt: Control = f.ui.highlight_target(hl)
				var hl_ok: bool = hl == "" or (tgt != null)
				var toks := re_tok.search_all(shown)
				print("   STEP %2d t=%6.1f alt=%5.0f agl=%5.0f vs=%5.0f ias=%3.0f gs=%3.0f hdg=%3.0f comf=%3.0f hl=%s%s | %s" % [idx, t, f.fm.alt_ft, f.fm.agl_ft, f.fm.vs_fpm, f.fm.ias_kt, f.fm.gs_kt, f.fm.heading_deg, f.monitor.comfort, hl, "" if hl_ok else " [HL MISSING]", shown.replace("\n", " / ").left(160)])
				if not hl_ok: issues.append("hl %s missing step %d" % [hl, idx])
				if toks.size() > 0: issues.append("unresolved token step %d: %s" % [idx, toks[0].get_string()])
				if not f.ui.controls.has(hl) and hl != "" and not hl.begins_with("ovh.") and not hl.begins_with("ped.") and not hl.begins_with("fcu."):
					issues.append("hl id '%s' not in controls (step %d)" % [hl, idx])
			var st: float = f.lesson.step_time
			var acting: bool = st >= delay and not (idx in skips and st < skip_t)
			if acting and f.lesson.needs_next_button() and st > 0.8 + delay:
				f.lesson_next()
			var h := str(step.get("highlight", ""))
			if acting and step.has("target") and st > 1.0:
				var mark: float = f.ui.controls["throttle"].target if str(step.target).begins_with("spd:") else float(step.target)
				if h == "throttle" and mark > -1.0 and absf(f.sys.throttle - mark) > 0.01:
					f.on_throttle_moved(mark)
				elif h == "speedbrake":
					f.sys.speedbrake = float(step.target)
			if OS.has_environment("QA_TOGA") and not f.fm.on_ground and not step.has("target") and f.sys.throttle < 1.0:
				f.on_throttle_moved(1.0)
			var ring: Vector2 = f._stick_target()
			var has_ring := ring != Vector2.INF
			if ring == Vector2.INF:
				ring = Vector2.ZERO
			var e := YokePad._shape(ring.y)
			var ai := YokePad._shape(ring.x)
			var gd := str(step.get("gesture", {}).get("dir", ""))
			if (ring == Vector2.ZERO or not step.has("coach_hints")) and not (OS.has_environment("QA_RING") and has_ring) and h == "yoke" and st > 2.0 and gd in ["nose_up", "nose_down"]:
				if gd == "nose_up": e = 0.35
				elif gd == "nose_down": e = -0.35
			if release or not acting:
				e = 0.0; ai = 0.0
			_stick(f, e, ai)
			# recovery overlays
			if f._help_key.begins_with("c:") and f._help_key != last_help:
				print("   COACH over lesson t=%.1f alt=%.0f vs=%.0f pitch=%.1f ias=%.0f: %s | %s" % [t, f.fm.alt_ft, f.fm.vs_fpm, f.fm.pitch_deg, f.fm.ias_kt, f._help_key, f.ui.instr_text.text.replace("\n"," / ").left(140)])
				recov[f._help_key] = recov.get(f._help_key, 0) + 1
			last_help = f._help_key
			var np: int = f.monitor.penalties.size()
			f._sim_step(dt)
			f._update_help(dt)
			if f.monitor.penalties.size() > np:
				print("   PENALTY t=%.1f step=%d: %s | pb=%s push=%s gs=%.1f atc=%s" % [t, idx, str(f.monitor.penalties[-1].text), f.sys.parking_brake, f.pushback_state, f.fm.gs_kt, f.atc.state_name])
			t += dt
			act_t += dt
			if OS.has_environment("QA_AIR") and int(t * 60.0) % int(float(OS.get_environment("QA_AIR")) * 60.0) == 0:
				print("    air t=%.0f alt=%.0f agl=%.0f vs=%.0f pitch=%.1f roll=%.1f ias=%.0f thr=%.2f el=%.2f ail=%.2f easy=%s gear=%s flap=%d comf=%.0f hdg=%.0f vsclean=%.0f spdsel=%.0f athr=%s flapdeg=%.1f evs=%.0f ap=%s/%s/%s fel=%.2f" % [t, f.fm.alt_ft, f.fm.agl_ft, f.fm.vs_fpm, f.fm.pitch_deg, f.fm.roll_deg, f.fm.ias_kt, f.sys.throttle, f.ui.elevator, f.ui.aileron, f.easy_active, f.sys.gear_down, f.sys.flaps_lever, f.monitor.comfort, f.fm.heading_deg, f.fm.v_speeds().vs_clean, f.ap.spd_sel, f.ap.athr_on, f.fm.flaps_deg, f.easy_vs_cmd, f.ap.ap_on, f.ap.lateral_mode, f.ap.vertical_mode, f.fm.elevator])
			if not f.fm.on_ground:
				max_ias = maxf(max_ias, f.fm.ias_kt - f.fm.vmo_kt)
			var can_act: bool = acting and not nodo and act_t > 1.5 and not f._help_step.is_empty() and f.can_do_step(f._help_step) and not (OS.has_environment("KEEP_AP") and str(f._help_step.get("do", "")) == "ap_off")
			if doit_ui:
				can_act = acting and f.ui.instr_doit.visible
			if can_act:
				act_t = 0.0
				f.coach_do_current()
			if f.sim_rate > 1 and not f.fm.on_ground and f.fm.agl_ft > 3000:
				for k in f.sim_rate - 1:
					f._sim_step(dt)
					t += dt
		else:
			f._sim_step(dt)
			f._update_help(dt)
			t += dt
	if last_idx >= 0 and not f.finished:
		long_steps.append("STALLED %d:%.0fs" % [last_idx, t - step_t0])
	var ok: bool = f.finished and f.monitor.crash_reason == ""
	var l: Dictionary = f.monitor.landing
	var land := "" if l.is_empty() else "fpm=%d (%s) cl=%.1fm dist=%.0fm ias=%d" % [int(l.fpm), l.rating, l.centerline_m, l.distance_m, int(l.ias_kt)]
	print("RESULT %s | %s assist=%d t=%.0f wall=%.0fs finished=%s crash='%s' score=%d %s stars_saved=%s landed=%s overspeed=%.0f long=%s land=[%s] pen=%s issues=%s recov=%s" % [
		"OK" if ok else "FAIL", tag, GameState.settings.assist, t, (Time.get_ticks_msec() - t0) / 1000.0, f.finished, f.monitor.crash_reason, f.monitor.score(), "comfort=%.0f" % f.monitor.comfort,
		GameState.progress.lessons.get(sess.id, "-"), f.landed, max_ias, long_steps, land,
		f.monitor.penalties.map(func(p): return "%s(-%d)" % [str(p.text), int(p.points)]), issues, recov])
	if f.debrief_text != "":
		print("   debrief: ", f.debrief_text.replace("\n", " | ").left(900))
	check(ok, tag)
	f.queue_free()
	get_tree().paused = false
	Engine.time_scale = 1.0
	await get_tree().process_frame
