extends Node3D
## The flight scene. Builds the world, aircraft, cameras, cockpit UI and sound, runs the
## simulation at a fixed 60 Hz (with optional time acceleration), and ties together
## systems, autopilot, ATC, the examiner (FlightMonitor) and lessons/missions.
## Its properties are also the "w" variable used by lesson and checklist conditions.

const DT := 1.0 / 60.0
const PAX_MASS := 100.0   # passenger + baggage, kg

var world: World
var fm: FlightModel
var sys: AircraftSystems
var ap: Autopilot
var atc: ATC
var monitor: FlightMonitor
var lesson: LessonRunner
var visual: AircraftVisual
var camera: CameraRig
var ui: CockpitUI
var audio: AudioManager

var mode := "free"
var data := {}              # lesson or mission definition
var origin := {}
var dest := {}
var origin_ap: Airport
var dest_ap: Airport
var passengers := 0
var sim_rate := 1
var trim_input := 0.0
var pa_done := false
var landed := false
var finished := false
var master_warning := false
var master_caution := false
var speed_trend_kt := 0.0
var ils := {}
var ils_name := "09"
var route: Array = []        # [{name, pos}]
var route_index := 0
var taxi_route: Array = []
var taxi_index := 0
var fuel_start := 0.0

var _messages: Array = []    # transient ECAM memos {text, level, t}
var _silenced := {}
var _hold_timers := {}
var _last_dt := DT
var _prev_ias := 0.0
var _to_calls := {}
var _failure_done := false
var _guide: MultiMeshInstance3D
var _taxi_phase := ""
var _approach_set_for := ""
var _event_done := false

# v2 systems
var guidance: Guidance
var sky_path: SkyPath
var recorder: Recorder
var replay: ReplayPlayer
var effects: Effects
var clouds: Clouds
var traffic: Traffic
var pushback_state := ""     # "", approaching, connected, pushing, disconnect, done
var _push_t := 0.0
var _push_dist := 0.0
var _stall_buzz := 0.0
var new_badges: Array = []


# ===================================================================== setup
func _ready() -> void:
	var session: Dictionary = GameState.session
	if session.is_empty():
		session = {"mode": "free", "id": "free", "start": "gate_cold"}
	mode = session.mode
	var weather := {"time_h": 10.0, "wind_from": 90.0, "wind_kt": 5.0, "gust_kt": 0.0, "turbulence": 0.0, "visibility_m": 40000.0}
	var from := "SKC"
	var to := "SKC"
	var start: String = session.get("start", "gate_cold")
	var fuel := 6000.0
	if mode == "lesson":
		data = GameState.lesson_by_id(session.id)
		start = data.get("start", "gate_cold")
		passengers = 0
	elif mode == "mission":
		data = GameState.mission_by_id(session.id)
		from = data.from
		to = data.to
		start = data.start
		passengers = int(data.passengers)
		fuel = float(data.fuel_kg)
		for k in weather:
			if data.has(k):
				weather[k] = float(data[k])
	elif mode == "challenge":
		data = GameState.daily_challenge() if session.get("daily", false) else GameState.challenge_by_id(session.id)
		start = data.start
		passengers = 150
		fuel = 5000.0
		for k in weather:
			if data.has(k):
				weather[k] = float(data[k])
	else:
		passengers = 120

	Quality.apply_viewport(get_viewport())
	world = World.new()
	add_child(world)
	world.build(weather.time_h, weather.visibility_m)
	origin_ap = world.airports[from]
	dest_ap = world.airports[to]
	origin = origin_ap.info()
	dest = dest_ap.info()

	fm = FlightModel.new()
	fm.ground_height = func(x: float, z: float) -> float: return maxf(world.ground_height(x, z), -1.5)
	fm.surface_type = func(x: float, z: float) -> String: return world.surface_type(x, z)
	fm.payload_kg = passengers * PAX_MASS
	fm.fuel_kg = fuel
	fm.wind_from_deg = weather.wind_from
	fm.wind_kt = weather.wind_kt
	fm.gust_kt = weather.gust_kt
	fm.turbulence = weather.turbulence
	for code in world.airports:
		world.airports[code].point_windsock(fm.wind_from_deg, fm.wind_kt)

	sys = AircraftSystems.new()
	sys.message.connect(_on_sys_message)
	ap = Autopilot.new()
	atc = ATC.new()
	atc.w = self
	atc.cruise_fl = int(data.get("cruise_fl", 100))
	atc.transmission.connect(_on_atc)
	atc.violation.connect(func(t, pts): monitor.penalize("atc_" + t, t, pts))
	monitor = FlightMonitor.new()
	monitor.w = self
	monitor.alert.connect(_on_alert)
	monitor.crashed.connect(_on_crash)

	visual = AircraftVisual.new()
	add_child(visual)
	effects = Effects.new()
	add_child(effects)
	effects.setup(self)
	traffic = Traffic.new()
	add_child(traffic)
	traffic.setup(self)
	traffic.conflicts = mode == "mission"
	clouds = Clouds.new()
	add_child(clouds)
	var cloud_cfg: Dictionary = data.get("clouds", {}).duplicate()
	cloud_cfg["rain"] = data.get("rain", false)
	cloud_cfg["storm"] = data.get("storm", false)
	clouds.setup(self, cloud_cfg)
	effects.wet = bool(cloud_cfg.rain)
	effects.humid = bool(cloud_cfg.rain) or weather.visibility_m < 8000.0 or float(cloud_cfg.get("cover", 0.0)) > 0.5
	guidance = Guidance.new()
	guidance.w = self
	sky_path = SkyPath.new()
	sky_path.guidance = guidance
	add_child(sky_path)
	recorder = Recorder.new()
	replay = ReplayPlayer.new()
	replay.w = self
	add_child(replay)
	camera = CameraRig.new()
	add_child(camera)
	camera.target = visual
	camera.fm = fm
	camera.set_mode("COCKPIT")
	camera.current = true

	ui = CockpitUI.new()
	add_child(ui)
	ui.setup(self)
	audio = AudioManager.new()
	audio.w = self
	add_child(audio)
	apply_settings()

	_apply_start(start)
	if data.has("atc"):
		atc.set_state(ATC.STATE_NAMES.find(str(data.atc)))
	if dest_ap != origin_ap:
		dest_ap.set_bridge(false, true)
	fuel_start = fm.fuel_kg
	_build_route()
	if start == "approach" or start == "final":
		route_index = route.size() - 1   # already being vectored to the runway
	_set_approach(dest)
	_prev_ias = fm.ias_kt
	visual.update_from(fm, sys, 0.0)
	camera.update_camera(0.0)

	if mode == "lesson":
		lesson = LessonRunner.new()
		lesson.setup(data, [sys, fm, self, ap])
		lesson.step_changed.connect(_on_lesson_step)
		lesson.finished.connect(func(): finish_flight(true))
		lesson.start()
	elif mode == "mission":
		_post_message("MISSION: " + str(data.title).to_upper(), 0)
		ui.show_instruction(data.title, "[b]%s → %s[/b]  ·  %d passengers  ·  fuel %d kg\n%s\n\n[color=#8fd3ff]Use the CHECKLIST and ATC buttons. Your examiner is watching![/color]" % [origin.name, dest.name, passengers, int(fuel), data.brief], 1, 1, true)
	elif mode == "challenge":
		ui.show_instruction(str(data.title), "%s\n\n[color=#ffd35a][b]GOAL:[/b] %s[/color]" % [data.brief, data.goal_text], 1, 1, true)
	else:
		ui.show_instruction("Free Flight", "Fly anywhere you like. Cadet International (SKC) is here; Harbor Field (HBF) is 50 nm east. The magenta route on the ND leads back to the ILS for runway 09.", 1, 1, true)


func _apply_start(start: String) -> void:
	var gate: Vector3 = origin.gate
	match start:
		"gate_cold":
			sys.set_cold_and_dark()
			fm.place_on_ground(gate, origin.gate_heading)
			origin_ap.set_bridge(true, true)
			atc.set_state(ATC.S.PARKED)
		"gate_engines_running":
			# Already pushed back from the stand, engines started, facing the taxiway.
			sys.set_cold_and_dark()
			sys.set_engines_running()
			fm.place_on_ground(origin.push_end, origin.push_heading)
			origin_ap.set_bridge(false, true)
			pushback_state = "done"
			atc.set_state(ATC.S.STARTUP)
		"runway_hold", "runway", "airborne_climb", "approach", "final":
			origin_ap.set_bridge(false, true)
	match start:
		"runway_hold":
			sys.set_cold_and_dark()
			sys.set_engines_running()
			sys.flaps_lever = 2
			sys.transponder = true
			sys.autobrake = 3
			sys.spoilers_armed = true
			sys.strobe = true
			sys.landing_lights = true
			sys.taxi_lights = true
			fm.place_on_ground(origin.hold, 0.0)
			atc.set_state(ATC.S.TAXI)
		"runway":
			sys.set_cold_and_dark()
			sys.set_engines_running()
			sys.flaps_lever = 2
			sys.transponder = true
			sys.autobrake = 3
			sys.spoilers_armed = true
			sys.strobe = true
			sys.landing_lights = true
			sys.parking_brake = true
			var thr: Vector3 = origin.threshold
			fm.place_on_ground(thr + Vector3(60, 0, 0), 90.0)
			atc.set_state(ATC.S.TAKEOFF)
		"airborne_climb":
			sys.set_airborne(0, false)
			sys.throttle = 0.82
			sys.seatbelt_sign = true
			fm.flaps_deg = 0.0
			fm.gear_pos = 0.0
			fm.place_in_air(origin.origin + Vector3(7000, 914, 0), 90.0, 220.0, 4.0)
			atc.set_state(ATC.S.DEPARTURE)
			ap.alt_sel = 3000
			ap.spd_sel = 220
			ap.hdg_sel = 90
			monitor.took_off = true
		"approach":
			sys.set_airborne(0, false)
			sys.throttle = 0.5
			sys.seatbelt_sign = false
			sys.landing_lights = false
			fm.flaps_deg = 0.0
			fm.gear_pos = 0.0
			var thr: Vector3 = dest.threshold
			fm.place_in_air(thr + Vector3(-21000, 914, 4500), 60.0, 220.0, 0.0)
			ap.alt_sel = 3000
			ap.spd_sel = 220
			ap.hdg_sel = 60
			ap.athr_on = true
			ap.engage(fm)
			ap.hdg_sel = 60
			atc.set_state(ATC.S.APPROACH)
			monitor.took_off = true
		"final":
			sys.set_airborne(4, true)
			sys.spoilers_armed = true
			sys.autobrake = 2
			sys.throttle = 0.4
			sys.seatbelt_sign = true
			fm.flaps_deg = 30.0
			fm.gear_pos = 1.0
			var vs := fm.v_speeds()
			var thr: Vector3 = dest.threshold
			var dist := 7400.0
			var h := tan(deg_to_rad(3.0)) * (dist + 300.0) + fm.gear_height
			fm.place_in_air(thr + Vector3(-dist, h, 0), 90.0, vs.vapp, -3.0)
			ap.spd_sel = vs.vapp
			ap.athr_on = true
			ap.alt_sel = 3000
			atc.set_state(ATC.S.LANDING)
			monitor.took_off = true
	sys.update(0.0, fm)


func _build_route() -> void:
	route.clear()
	route_index = 0
	var dir := FlightModel.heading_vector(deg_to_rad(90.0))
	var left := Vector3(dir.z, 0, -dir.x)
	var o_thr: Vector3 = origin.threshold
	var d_thr: Vector3 = dest.threshold
	var cruise := atc.cruise_fl * 100.0 / FlightModel.M_TO_FT
	var dep := o_thr + dir * (float(origin.length) + 7000.0) + Vector3.UP * 1500.0
	var if_pt := d_thr - dir * 18000.0 + Vector3.UP * 914.0
	route.append({"name": "DEP", "pos": dep})
	if (if_pt - dep).dot(dir) > 15000.0:
		var mid := dep.lerp(if_pt, 0.5)
		mid.y = cruise
		route.append({"name": "CRUISE", "pos": mid})
		route.append({"name": "IF09", "pos": if_pt})
	else:
		route.append({"name": "DWND", "pos": d_thr + dir * 3000.0 + left * 9000.0 + Vector3.UP * minf(cruise, 1500.0)})
		route.append({"name": "BASE", "pos": if_pt + left * 9000.0 + Vector3.UP * 0.0})
		route.append({"name": "IF09", "pos": if_pt})
	route.append({"name": "RW09", "pos": d_thr})
	# Skip waypoints already behind an airborne start.
	if not fm.on_ground:
		# Start with the first waypoint that lies ahead of the aircraft.
		route_index = 0
		for i in route.size():
			var to_wp: Vector3 = route[i].pos - fm.pos
			if Vector2(to_wp.x, to_wp.z).dot(Vector2(fm.vel.x, fm.vel.z)) > 0.0:
				route_index = i
				break


func _set_approach(apt: Dictionary) -> void:
	ap.set_approach({"threshold": apt.threshold, "heading": apt.heading, "length": apt.length})
	_approach_set_for = apt.code


# ===================================================================== main loop
func _physics_process(delta: float) -> void:
	if finished:
		return
	var steps := sim_rate
	if not fm.on_ground and fm.agl_ft < 1500.0 and sim_rate > 1:
		sim_rate = 1
		steps = 1
		_post_message("SIM RATE x1 BELOW 1500 FT", 1)
	for i in steps:
		_sim_step(DT)
		if finished:
			break
	visual.night = world.night_factor()
	visual.update_from(fm, sys, delta)
	if Engine.get_physics_frames() % 10 == 0:
		visual.set_fcu(ap, sys.battery)
	camera.update_camera(delta)
	effects.update(delta)
	clouds.update(delta, camera)
	sky_path.refresh(guidance_on, dest, fm.gear_height)
	for code in world.airports:
		world.airports[code].update_papi(camera.global_position)
	ui.refresh(delta)


func _sim_step(dt: float) -> void:
	_last_dt = dt
	# ---------------------------------------------------------------- pilot + autopilot
	var pilot_e := ui.elevator
	var pilot_a := ui.aileron
	if ap.ap_on and (absf(pilot_e) > 0.55 or absf(pilot_a) > 0.55):
		ap.disengage()
		audio.chime("ap_off")
		_post_message("AP OFF - PILOT OVERRIDE", 1)
	var out := ap.update(dt, fm, sys) if (ap.ap_on or ap.athr_on) else {}
	fm.elevator = out.get("elevator", pilot_e)
	fm.aileron = out.get("aileron", pilot_a)
	fm.rudder = ui.rudder
	if out.has("throttle") and not sys.reverse:
		sys.throttle = out.throttle
	fm.brake = ui.toe_brake
	fm.auto_trim = GameState.settings.auto_trim and assist_level != 2
	sys.pitch_trim = trim_input
	_apply_assists()
	# ---------------------------------------------------------------- simulate
	sys.update(dt, fm)
	if not _update_pushback(dt):
		fm.step(dt)
	monitor.update(dt)
	atc.update(dt)
	if lesson:
		lesson.update(dt)
	speed_trend_kt = lerpf(speed_trend_kt, clampf((fm.ias_kt - _prev_ias) / dt, -15.0, 15.0), minf(1.0, dt * 2.0))
	_prev_ias = fm.ias_kt
	# ---------------------------------------------------------------- navigation
	_update_route()
	_update_taxi()
	var target_apt := dest
	if not monitor.took_off and not landed:
		target_apt = origin
	ils = Autopilot.ils_deviation_for({"threshold": target_apt.threshold, "heading": target_apt.heading, "length": target_apt.length}, fm.pos)
	if _approach_set_for != dest.code:
		_set_approach(dest)
	# ---------------------------------------------------------------- events
	if fm.touchdown_event and monitor.took_off and not monitor.landing.is_empty():
		landed = true
		_announce_landing()
	_takeoff_callouts()
	var co := monitor.callout(fm)
	if co != "":
		ui.show_callout(co)
		audio.say(co, true)
	_check_failure()
	_check_event()
	traffic.update(dt)
	guidance.update()
	recorder.record(dt, self)
	if fm.touchdown_event:
		effects.on_touchdown(fm.touchdown_vs * FlightModel.M_TO_FT * 60.0)
		_vibrate(int(clampf(absf(fm.touchdown_vs) * 90.0, 40.0, 450.0)))
	if fm.stall_warning:
		_stall_buzz -= dt
		if _stall_buzz <= 0.0:
			_stall_buzz = 0.35
			_vibrate(60)
	if mode == "challenge" and not finished and eval_condition(str(data.end)):
		finish_flight(eval_condition(str(data.goal)))
		return
	if atc.state == ATC.S.DONE and landed:
		dest_ap.set_bridge(true)
	for m in _messages:
		m.t -= dt
	_messages = _messages.filter(func(m): return m.t > 0.0)
	_update_master_lights()
	if mode == "mission" and atc.state == ATC.S.DONE and sys.parking_brake and fm.gs_kt < 0.5:
		finish_flight(true)


func _update_route() -> void:
	if route.is_empty() or fm.on_ground:
		ap.nav_bearing = -1.0
		return
	route_index = clampi(route_index, 0, route.size() - 1)
	var wp: Vector3 = route[route_index].pos
	var d := Vector2(wp.x - fm.pos.x, wp.z - fm.pos.z)
	if d.length() < 2500.0 and route_index < route.size() - 1:
		route_index += 1
		_post_message("WPT " + route[route_index].name, 0)
	ap.nav_bearing = fposmod(rad_to_deg(atan2(d.x, -d.y)), 360.0)


func _update_taxi() -> void:
	var want := ""
	if fm.on_ground and not monitor.took_off and atc.state >= ATC.S.STARTUP and atc.state <= ATC.S.TAXI and not on_runway:
		want = "out"
	elif fm.on_ground and landed and fm.gs_kt < 60.0:
		want = "in"
	if want != _taxi_phase:
		_taxi_phase = want
		taxi_route.clear()
		taxi_index = 0
		if want == "out":
			for p in origin_ap.taxi_route_out():
				taxi_route.append(origin_ap.to_global(p))
		elif want == "in":
			var l := dest_ap.to_local(fm.pos)
			var exit_x := dest_ap.runway_length / 2.0 - 50.0
			for cx in [-dest_ap.runway_length / 2.0 + 50.0, 0.0, dest_ap.runway_length / 2.0 - 50.0]:
				if cx > l.x + 60.0:
					exit_x = cx
					break
			for p in [Vector3(exit_x, 0, 0), Vector3(exit_x, 0, dest_ap.taxi_offset), Vector3(dest_ap.apron_center.x, 0, dest_ap.taxi_offset), dest_ap.gate_position()]:
				taxi_route.append(dest_ap.to_global(p))
		_rebuild_guidance()
	if taxi_route.is_empty():
		return
	while taxi_index < taxi_route.size() - 1:
		var p: Vector3 = taxi_route[taxi_index]
		if Vector2(p.x - fm.pos.x, p.z - fm.pos.z).length() < 35.0:
			taxi_index += 1
			_rebuild_guidance()
		else:
			break


func _rebuild_guidance() -> void:
	if _guide:
		_guide.queue_free()
		_guide = null
	if taxi_route.is_empty() or not GameState.settings.show_guidance:
		return
	var t := []
	var prev := fm.pos
	prev.y = 0.0
	for i in range(taxi_index, taxi_route.size()):
		var p: Vector3 = taxi_route[i]
		var seg := p - prev
		seg.y = 0.0
		var len := seg.length()
		if len < 1.0:
			prev = p
			continue
		var dir := seg / len
		var yaw := atan2(dir.x, dir.z)
		var d := 15.0
		while d < len:
			var pos := prev + dir * d
			pos.y = world.ground_height(pos.x, pos.z) + 0.25
			t.append(Transform3D(Basis(Vector3.UP, yaw), pos))
			d += 18.0
		prev = p
	if t.is_empty():
		return
	var mesh := PrismMesh.new()
	mesh.size = Vector3(3.0, 3.6, 0.1)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = t.size()
	for i in t.size():
		# Lay the prism flat, pointing along the route.
		mm.set_instance_transform(i, t[i] * Transform3D(Basis(Vector3.RIGHT, PI / 2.0), Vector3.ZERO))
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.1, 1.0, 0.3, 0.85)
	mat.emission_enabled = true
	mat.emission = Color(0.1, 1.0, 0.3)
	mat.emission_energy_multiplier = 1.5
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_guide = MultiMeshInstance3D.new()
	_guide.multimesh = mm
	_guide.material_override = mat
	add_child(_guide)


func _takeoff_callouts() -> void:
	if not fm.on_ground and monitor.took_off and fm.vs_fpm > 300 and fm.agl_ft > 30 and not _to_calls.has("pos"):
		_to_calls["pos"] = true
		ui.show_callout("Positive rate")
		audio.say("Positive rate")
		return
	if not fm.on_ground or sys.throttle < 0.75 or monitor.took_off:
		return
	var v: Dictionary = fm.v_speeds()
	for c in [["100", 100.0, "One hundred knots"], ["v1", v.v1, "V one"], ["vr", v.vr, "Rotate"]]:
		if fm.ias_kt >= float(c[1]) and not _to_calls.has(c[0]):
			_to_calls[c[0]] = true
			ui.show_callout(c[2])
			audio.say(c[2], true)


func _check_failure() -> void:
	var f: Dictionary = data.get("failure", {}) if (mode == "mission" or mode == "challenge") else {}
	if f.is_empty() or _failure_done:
		return
	if f.type == "engine_v1" and fm.on_ground and fm.ias_kt >= fm.v_speeds().v1 and sys.throttle > 0.7:
		_failure_done = true
		sys.fail_engine(int(f.engine))
		_vibrate(300)
		return
	if f.type == "engine" and monitor.took_off and fm.agl_ft > float(f.agl_ft):
		_failure_done = true
		sys.fail_engine(int(f.engine))
		atc.cruise_fl = 50
		ui.add_atc("", "MAYDAY MAYDAY MAYDAY, %s, engine failure, returning to %s." % [atc.callsign, dest.name], true)
		ui.add_atc(origin.name + " Tower", "%s, roger MAYDAY. Fly the published route, climb 3000 feet, cleared ILS 09 when ready. Emergency services standing by." % atc.callsign, false)
		audio.say_atc("Roger mayday. Emergency services standing by.")


func _check_event() -> void:
	var ev: Dictionary = data.get("event", {}) if mode == "challenge" else {}
	if ev.is_empty() or _event_done:
		return
	if ev.type == "go_around" and not fm.on_ground and fm.agl_ft < float(ev.agl_ft):
		_event_done = true
		var d := dest
		ui.add_atc(d.name + " Tower", "%s, GO AROUND, I say again GO AROUND, vehicle on the runway. Climb straight ahead to 2000 feet." % atc.callsign, false)
		audio.say_atc("Go around, I say again, go around")
		_post_message("GO AROUND", 2)
		_vibrate(250)


func _vibrate(ms: int) -> void:
	if GameState.settings.get("haptics", true):
		Input.vibrate_handheld(ms)


## Beginner assists: auto-rudder, runway centre-line hold, stall protection, bank limit and
## a gentle flare. Normal and Pro fly the raw aircraft.
func _apply_assists() -> void:
	monitor.tolerance = [1.3, 1.0, 0.85][assist_level]
	if assist_level != 0 or (ap.ap_on and not fm.on_ground):
		return
	if not fm.on_ground:
		var crit := fm.critical_alpha()
		if fm.alpha > crit - deg_to_rad(3.0) and fm.elevator > -0.15:
			fm.elevator = minf(fm.elevator, -0.15)
		if absf(fm.roll_deg) > 33.0 and signf(fm.aileron) != -signf(fm.roll_deg):
			fm.aileron = -signf(fm.roll_deg) * 0.3
		if absf(ui.rudder) < 0.08:
			var asym: float = fm.engine_thrust_frac[0] - fm.engine_thrust_frac[1]
			fm.rudder = clampf(-asym * 0.7 + fm.beta * 3.0, -1.0, 1.0)
		if fm.agl_ft < 30.0 and fm.vs_fpm < -350.0 and monitor.took_off:
			fm.elevator = minf(1.0, fm.elevator + 0.2)
	elif on_runway and fm.gs_kt > 30.0 and absf(ui.rudder) < 0.08:
		var rp := runway_position()
		var hdg_err := wrapf(fm.heading_deg - 90.0, -180.0, 180.0)
		fm.rudder = clampf(-float(rp.cross_m) * 0.03 - hdg_err * 0.12, -0.6, 0.6)


# ===================================================================== pushback
func begin_pushback() -> void:
	if pushback_state != "" or not at_stand:
		return
	pushback_state = "approaching"
	_push_t = 0.0
	_push_dist = 0.0
	origin_ap.set_bridge(false)
	_post_message("JET BRIDGE RETRACTING - TUG CONNECTING", 0)


## Drives the pushback. Returns true while the tug moves the aircraft (physics skipped).
func _update_pushback(dt: float) -> bool:
	match pushback_state:
		"approaching":
			_push_t += dt
			traffic.place_tug(fm, _push_t / 8.0)
			if _push_t >= 8.0:
				pushback_state = "connected"
				ui.add_atc("Ground crew", "Tug connected, bridge is clear. Release the parking brake for pushback.", false)
				audio.say_atc("Tug connected. Release parking brake.")
		"connected":
			traffic.place_tug(fm, 1.0)
			if not sys.parking_brake:
				pushback_state = "pushing"
				ui.add_atc("Ground crew", "Brakes released, pushing back.", false)
		"pushing":
			traffic.place_tug(fm, 1.0)
			if sys.parking_brake:
				return true
			var ds := 1.6 * dt
			_push_dist += ds
			var h := fm.heading_deg
			if _push_dist > 42.0:
				h = minf(270.0, h + 3.0 * ds)
			var p := fm.pos - FlightModel.heading_vector(deg_to_rad(h)) * ds
			fm.pos = p
			fm.vel = Vector3.ZERO
			fm.set_heading_on_ground(deg_to_rad(h))
			if h >= 269.9:
				pushback_state = "disconnect"
				_push_t = 0.0
				ui.add_atc("Ground crew", "Pushback complete, set the parking brake. Disconnecting, have a good flight!", false)
				audio.say_atc("Pushback complete. Set parking brake.")
			return true
		"disconnect":
			_push_t += dt
			traffic.place_tug(fm, 1.0 - _push_t / 8.0)
			if _push_t >= 8.0:
				pushback_state = "done"
				traffic.tug.visible = false
	return false


# ===================================================================== rewind & replay
func rewind(seconds := 10.0) -> void:
	if replay.playing:
		return
	if not recorder.can_rewind():
		_post_message("NOTHING TO REWIND YET", 1)
		return
	var keep := mode == "mission"
	recorder.rewind(self, seconds, keep)
	if keep:
		monitor.penalize("rewind%d" % recorder.rewinds_used, "Used rewind", 2, true)
	if finished:
		finished = false
		get_tree().paused = false
		ui.hide_debrief()
	sim_rate = 1
	_messages.clear()
	_post_message("REWOUND %d SECONDS" % int(seconds), 0)
	visual.update_from(fm, sys, 0.0)
	audio.chime("click")


func play_replay() -> void:
	var clip := recorder.landing_clip()
	var td := -1
	if recorder.touchdown_pose_index >= 0:
		var first: int = recorder.poses.find(clip[0]) if not clip.is_empty() else 0
		td = recorder.touchdown_pose_index - first
	ui.set_replay_mode(true)
	if not replay.start(clip, td):
		ui.set_replay_mode(false)
		return
	if not replay.ended.is_connected(_on_replay_ended):
		replay.ended.connect(_on_replay_ended)


func _on_replay_ended() -> void:
	ui.set_replay_mode(false)


func _announce_landing() -> void:
	var l := monitor.landing
	_post_message("TOUCHDOWN %d FPM - %s" % [int(l.fpm), str(l.rating).to_upper()], 0)
	ui.show_callout("%d fpm  %s" % [int(l.fpm), l.rating])


func _update_master_lights() -> void:
	master_warning = false
	master_caution = false
	for id in monitor.active:
		if _silenced.has(id):
			continue
		if monitor.active[id].level >= 2:
			master_warning = true
		else:
			master_caution = true
	for id in _silenced.keys():
		if not monitor.active.has(id):
			_silenced.erase(id)


# ===================================================================== signals
func _on_atc(station: String, text: String, is_pilot: bool) -> void:
	ui.add_atc(station, text, is_pilot)
	if not is_pilot:
		audio.say_atc(text)


func _on_alert(text: String, level: int, voice: String) -> void:
	audio.chime("warning" if level >= 2 else "caution")
	if voice != "":
		audio.say(voice, true)
	if text == "STALL":
		audio.chime("stall")


func _on_sys_message(text: String, level: int) -> void:
	_post_message(text, level)


func _post_message(text: String, level: int) -> void:
	_messages.push_front({"text": text, "level": level, "t": 8.0})
	if _messages.size() > 6:
		_messages.resize(6)


func _on_crash(reason: String) -> void:
	audio.chime("warning")
	finish_flight(false)


func _on_lesson_step(index: int, step: Dictionary) -> void:
	var text := LessonRunner.format_text(str(step.get("text", "")), lesson_tokens())
	ui.show_instruction(str(data.title), text, index + 1, lesson.steps.size(), lesson.needs_next_button(), str(step.get("why", "")))
	ui.highlight.target_id = str(step.get("highlight", ""))
	var say := str(step.get("say", ""))
	if say != "":
		audio.say(say)
	audio.chime("click")


func lesson_tokens() -> Dictionary:
	var v := fm.v_speeds()
	return {"v1": int(v.v1), "vr": int(v.vr), "v2": int(v.v2), "vapp": int(v.vapp), "vref": int(v.vref),
		"f_speed": int(v.v2 + 15), "s_speed": int(v.green_dot - 10)}


# ===================================================================== UI actions
func lesson_next() -> void:
	if lesson:
		lesson.next_pressed()
	else:
		ui.hide_instruction()


func cycle_camera() -> void:
	camera.cycle()


func cycle_sim_rate() -> void:
	var rates := [1, 2, 4, 8]
	sim_rate = rates[(rates.find(sim_rate) + 1) % rates.size()]
	if not fm.on_ground and fm.agl_ft < 1500.0:
		sim_rate = 1
		_post_message("SIM RATE ONLY ABOVE 1500 FT", 1)


func on_throttle_moved(v: float) -> void:
	if ap.athr_on:
		ap.athr_on = false
		audio.chime("caution")
		_post_message("A/THR OFF", 1)
	sys.throttle = v
	if v > 0.1 and sys.reverse:
		pass


func toggle_gear() -> void:
	if fm.on_ground:
		_post_message("GEAR LEVER LOCKED ON GROUND", 1)
		return
	sys.gear_down = not sys.gear_down
	audio.chime("click")


func toggle_reverse() -> void:
	if not sys.reverse and (not fm.on_ground or sys.throttle > 0.1):
		_post_message("REV: ON GROUND, THRUST IDLE ONLY", 1)
		return
	sys.reverse = not sys.reverse
	if sys.reverse:
		sys.throttle = 0.85
		ap.athr_on = false
	else:
		sys.throttle = 0.0


func toggle_ap() -> void:
	if ap.ap_on:
		ap.disengage()
		audio.chime("ap_off")
	elif not fm.on_ground:
		ap.engage(fm)
		if ap.lateral_mode == "NAV":
			pass
	else:
		_post_message("AP NOT AVAILABLE ON GROUND", 1)


func toggle_athr() -> void:
	ap.athr_on = not ap.athr_on
	if ap.athr_on and ap.spd_sel < 100:
		ap.spd_sel = roundf(fm.ias_kt)


func press_engine_start(i: int) -> void:
	var e: Dictionary = sys.engines[i]
	if e.state == AircraftSystems.Eng.OFF:
		e.start = not e.start
		if e.start and not sys.eng_mode_start:
			_post_message("SET ENG MODE IGN/START FIRST", 1)
		elif e.start and not sys.bleed_pressure:
			_post_message("NO BLEED AIR - APU BLEED ON", 1)


func toggle_seatbelts() -> void:
	sys.seatbelt_sign = not sys.seatbelt_sign
	audio.chime("cabin")


func make_pa() -> void:
	if pa_done:
		return
	pa_done = true
	monitor.comfort = minf(100.0, monitor.comfort + 5.0)
	audio.chime("cabin")
	audio.say("Ladies and gentlemen, good day from the flight deck. Welcome aboard SkyCadet flight two one four to %s. Please keep your seat belts fastened while seated. Enjoy the flight." % dest.name)
	_post_message("PA ANNOUNCEMENT MADE", 0)


func silence_alerts() -> void:
	for id in monitor.active:
		_silenced[id] = true


func apply_settings() -> void:
	audio.voice_enabled = GameState.settings.voice
	audio.enabled = GameState.settings.sound
	fm.auto_trim = GameState.settings.auto_trim
	_rebuild_guidance()


func restart() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	get_tree().reload_current_scene()


func can_finish() -> bool:
	return not finished and mode != "lesson" and landed and fm.on_ground and fm.gs_kt < 5.0


func eval_condition(expr: String) -> bool:
	var e := Expression.new()
	if e.parse(expr, ["s", "f", "w", "ap"]) != OK:
		return false
	var r = e.execute([sys, fm, self, ap], null, false)
	return not e.has_execute_failed() and bool(r)


# ===================================================================== debrief
func finish_flight(success: bool) -> void:
	if finished:
		return
	finished = true
	var crashed := monitor.crash_reason != ""
	var score := monitor.score()
	var title := ""
	var next_id := ""
	var lines: PackedStringArray = []
	if mode == "lesson":
		if crashed or not success:
			title = "LESSON FAILED"
			score = 0
		else:
			title = "LESSON COMPLETE"
			var idx := -1
			for i in GameState.lessons.size():
				if GameState.lessons[i].id == data.id:
					idx = i
			if idx >= 0 and idx + 1 < GameState.lessons.size():
				next_id = GameState.lessons[idx + 1].id
		lines.append("[b]%s[/b]" % data.title)
	elif mode == "challenge":
		var ok := success and not crashed
		title = "CHALLENGE COMPLETE" if ok else "CHALLENGE FAILED"
		if not ok:
			score = 0
		lines.append("[b]%s[/b]   Goal: %s  %s" % [data.title, data.goal_text, "[color=#7dff9a]ACHIEVED[/color]" if ok else "[color=#ff6b5b]NOT MET[/color]"])
	else:
		var at_dest := landed and dest_ap.is_on_runway_local(dest_ap.to_local(fm.pos).x, dest_ap.to_local(fm.pos).z) or at_gate
		if crashed:
			title = "CRASH"
			score = 0
		elif not landed:
			title = "FLIGHT ENDED"
			score = 0
		else:
			title = "FLIGHT COMPLETE" if atc.state == ATC.S.DONE else "LANDED"
			if atc.state != ATC.S.DONE:
				score = maxi(0, score - 5)
				lines.append("[color=#ffb347]Did not taxi to the gate (-5)[/color]")
			if not at_dest and landed and fm.pos.distance_to(dest.threshold) > 6000.0:
				score = maxi(0, score - 30)
				lines.append("[color=#ff6b5b]Landed away from the destination (-30)[/color]")
	if crashed:
		lines.append("[color=#ff6b5b][b]%s[/b][/color]" % monitor.crash_reason)
	var stars := FlightMonitor.stars_for(score)
	var xp := 0
	if score > 0:
		xp = score if mode == "lesson" else int(score * (1.5 + passengers / 100.0))
		if mode == "challenge":
			xp = score * 2 if data.get("daily", false) else score
		if assist_level == 2:
			xp = int(xp * 1.25)
	if not monitor.landing.is_empty():
		var l := monitor.landing
		lines.append("Touchdown: [b]%d fpm[/b] (%s)  ·  %.0f m from the centre line  ·  %.0f m past the threshold  ·  %d kt" % [int(l.fpm), l.rating, l.centerline_m, l.distance_m, int(l.ias_kt)])
	lines.append("Max G %.2f  ·  Passenger comfort %d%%  ·  Flight time %s  ·  Fuel used %d kg  ·  Assist: %s" % [monitor.max_g, int(monitor.comfort), _fmt_time(monitor.flight_time), int(fuel_start - fm.fuel_kg), GameState.ASSIST_NAMES[assist_level]])
	if monitor.penalties.is_empty():
		lines.append("[color=#7dff9a]No procedural errors - textbook flying![/color]")
	else:
		lines.append("[b]Examiner's notes:[/b]")
		for p in monitor.penalties:
			lines.append("  • %s  [color=#ffb347](-%d)[/color]" % [p.text, p.points])
	var tips: Array = monitor.tips()
	if not tips.is_empty():
		lines.append("[b]Instructor tips:[/b]")
		for t in tips:
			lines.append("  [color=#8fd3ff]» %s[/color]" % t)
	if mode != "free" and not crashed:
		GameState.record_result(mode, data.id, stars, xp, monitor.flight_time, landed, float(monitor.landing.get("fpm", 0.0)))
		if mode == "challenge" and data.get("daily", false) and score > 0:
			GameState.progress.daily_done = Time.get_date_string_from_system()
			GameState.save_progress()
	if not crashed:
		_award_badges(score > 0)
	for b in new_badges:
		lines.append("[color=#ffd35a][b]NEW BADGE:[/b] %s[/color] - %s" % [GameState.BADGES[b].title, GameState.BADGES[b].desc])
	lines.append("")
	lines.append("Pilot rank: [b]%s[/b]  ·  %d XP" % [GameState.rank_name(), GameState.progress.xp])
	ui.show_debrief({"title": title, "failed": crashed or (score == 0), "score": score, "stars": stars, "xp": xp,
		"body": "\n".join(lines), "next_id": next_id, "replay": landed and recorder.poses.size() > 60,
		"rewind": recorder.can_rewind() and (crashed or score == 0)})
	audio.say("Flight complete." if not crashed else "")
	get_tree().paused = true


func _award_badges(ok: bool) -> void:
	new_badges.clear()
	var want := []
	var fpm: float = float(monitor.landing.get("fpm", -9999.0))
	if landed:
		want.append("first_solo")
		if fpm > -100.0:
			want.append("butter")
		if world.night_factor() > 0.6:
			want.append("night_owl")
	if mode == "mission" and landed and ok:
		want.append("first_pax")
		if monitor.penalties.is_empty():
			want.append("perfect")
		if recorder.rewinds_used == 0:
			want.append("no_rewind")
	var failed_engine: bool = sys.engines[0].state == AircraftSystems.Eng.FAILED or sys.engines[1].state == AircraftSystems.Eng.FAILED
	if failed_engine and ok and (landed or mode == "challenge"):
		want.append("engine_out")
	if mode == "challenge" and ok:
		if data.has("badge"):
			want.append(str(data.badge))
		if data.get("daily", false):
			want.append("daily")
	if GameState.progress.landings >= 10:
		want.append("landings_10")
	var all_done := true
	var all_three := true
	for l in GameState.lessons:
		var st := int(GameState.progress.lessons.get(l.id, 0))
		all_done = all_done and st > 0
		all_three = all_three and st >= 3
	if all_done:
		want.append("graduate")
	if all_three:
		want.append("honours")
	if GameState.progress.xp >= 4500:
		want.append("captain")
	for b in want:
		if GameState.award_badge(b):
			new_badges.append(b)


func _fmt_time(t: float) -> String:
	return "%d:%02d" % [int(t / 60.0), int(t) % 60]


# ===================================================================== properties for lessons / UI ("w")
var panel: String:
	get: return ui.panel if ui else ""

var cam: String:
	get: return camera.mode if camera else ""

var atc_state: String:
	get: return atc.state_name

var v1: float:
	get: return fm.v_speeds().v1

var vr: float:
	get: return fm.v_speeds().vr

var v2: float:
	get: return fm.v_speeds().v2

var vapp: float:
	get: return fm.v_speeds().vapp

var assist_level: int:
	get: return clampi(int(GameState.settings.get("assist", 0)), 0, 2)

var guidance_on: bool:
	get: return GameState.settings.get("flight_guidance", true) and assist_level != 2

var at_stand: bool:
	get:
		var g: Vector3 = origin.gate
		return not monitor.took_off and Vector2(g.x - fm.pos.x, g.z - fm.pos.z).length() < 12.0

var elapsed: float:
	get: return monitor.flight_time

var penalty_points: int:
	get: return monitor.total_penalty()

var touchdown_fpm: float:
	get: return float(monitor.landing.get("fpm", -9999.0))

var touchdown_cl: float:
	get: return float(monitor.landing.get("centerline_m", 999.0))

var touchdown_on_runway: bool:
	get: return bool(monitor.landing.get("on_runway", false))

var stop_distance_m: float:
	get:
		if monitor.landing.is_empty():
			return 99999.0
		return float(runway_position().along_m) - float(monitor.landing.distance_m)

var has_passengers: bool:
	get: return passengers > 0

var phase_takeoff: bool:
	get: return not monitor.took_off or (fm.agl_ft < 1500.0 and fm.vs_fpm > 0.0)

var surface: String:
	get: return world.surface_type(fm.pos.x, fm.pos.z)

var surface_ok: bool:
	get:
		var s := surface
		return s == "paved" or s == "grass" or fm.gs_kt < 3.0

var on_runway: bool:
	get:
		for code in world.airports:
			var a: Airport = world.airports[code]
			var l := a.to_local(fm.pos)
			if a.is_on_runway_local(l.x, l.z):
				return true
		return false

var lined_up: bool:
	get:
		var l := origin_ap.to_local(fm.pos)
		return origin_ap.is_on_runway_local(l.x, l.z) and absf(l.z) < 6.0 and absf(wrapf(fm.heading_deg - 90.0, -180, 180)) < 6.0

var dist_hold_m: float:
	get:
		var h: Vector3 = origin.hold
		return Vector2(h.x - fm.pos.x, h.z - fm.pos.z).length()

var at_hold_point: bool:
	get: return dist_hold_m < 40.0

var at_gate: bool:
	get:
		var g: Vector3 = dest.gate if (landed or monitor.took_off) else origin.gate
		return Vector2(g.x - fm.pos.x, g.z - fm.pos.z).length() < 25.0

var near_runway_approach: bool:
	get:
		for code in world.airports:
			var a: Airport = world.airports[code]
			var l := a.to_local(fm.pos)
			if l.x > -16000.0 and l.x < a.runway_length and absf(l.z) < 2500.0:
				return true
		return false

var dist_to_dest_m: float:
	get:
		var t: Vector3 = dest.threshold
		return Vector2(t.x - fm.pos.x, t.z - fm.pos.z).length()

var route_progress: int:
	get: return route_index

var route_len: int:
	get: return route.size()

var loc_dev: float:
	get: return float(ils.get("loc_deg", 99.0))


func hold_time(target_ft: float, tol_ft: float) -> float:
	var key := "%d_%d" % [int(target_ft), int(tol_ft)]
	if absf(fm.alt_ft - target_ft) <= tol_ft and not fm.on_ground:
		_hold_timers[key] = float(_hold_timers.get(key, 0.0)) + _last_dt
	else:
		_hold_timers[key] = 0.0
	return _hold_timers[key]


## Runway-relative position at the closest airport (for landing grading).
func runway_position() -> Dictionary:
	var best := {}
	var bd := INF
	for code in world.airports:
		var a: Airport = world.airports[code]
		var l := a.to_local(fm.pos)
		var d := absf(l.z) + maxf(0.0, absf(l.x) - a.runway_length / 2.0)
		if d < bd:
			bd = d
			best = {"along_m": l.x + a.runway_length / 2.0, "cross_m": l.z}
	return best


func runways() -> Array:
	var out := []
	for code in world.airports:
		var a: Airport = world.airports[code]
		out.append([a.to_global(Vector3(-a.runway_length / 2.0, 0, 0)), a.to_global(Vector3(a.runway_length / 2.0, 0, 0)), code + " 09"])
	return out


func guidance_points() -> Array:
	if fm.on_ground:
		if taxi_route.is_empty():
			return []
		return taxi_route.slice(taxi_index)
	var pts := []
	for i in range(route_index, route.size()):
		pts.append(route[i].pos)
	return pts


func next_waypoint_info() -> Dictionary:
	if fm.on_ground or route.is_empty():
		if not taxi_route.is_empty() and fm.on_ground:
			var p: Vector3 = taxi_route[min(taxi_index, taxi_route.size() - 1)]
			return {"name": "TAXI", "dist_nm": Vector2(p.x - fm.pos.x, p.z - fm.pos.z).length() / 1852.0}
		return {}
	var wp: Dictionary = route[route_index]
	return {"name": wp.name, "dist_nm": Vector2(wp.pos.x - fm.pos.x, wp.pos.z - fm.pos.z).length() / 1852.0}


func ecam_messages() -> Array:
	var out := []
	for id in monitor.active:
		out.append({"text": monitor.active[id].text, "level": monitor.active[id].level})
	out.sort_custom(func(a, b): return a.level > b.level)
	for m in _messages:
		out.append(m)
	if ap.ap_on:
		out.append({"text": "AP1 ON  " + ap.lateral_mode + " / " + ap.vertical_mode, "level": 0})
	return out


func active_alerts() -> Array:
	var out := []
	for id in monitor.active:
		if not _silenced.has(id):
			out.append(monitor.active[id])
	out.sort_custom(func(a, b): return a.level > b.level)
	return out


func status_text() -> String:
	if mode == "lesson":
		return ""
	var phase := "PARKED"
	if fm.on_ground:
		if fm.gs_kt > 40:
			phase = "TAKEOFF ROLL" if not monitor.took_off else "LANDING ROLL"
		elif fm.gs_kt > 1:
			phase = "TAXI"
		elif landed:
			phase = "ARRIVED"
	else:
		if fm.vs_fpm > 500:
			phase = "CLIMB"
		elif fm.vs_fpm < -500:
			phase = "DESCENT" if dist_to_dest_m > 20000 else "APPROACH"
		else:
			phase = "CRUISE"
	var s := "%s → %s   ·   %s   ·   PAX %d   ·   Comfort %d%%   ·   FOB %.1f t" % [origin.code, dest.code, phase, passengers, int(monitor.comfort), fm.fuel_kg / 1000.0]
	return s
