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
var spec := {}              # the plane flown (data/aircraft.json)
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

# v3 coach
var coach: Coach
var _brief_open := false
var _help := {}              # active "do it for me" helpers -> seconds left
var _help_key := ""          # id of the step currently on screen
var _help_idle := 0.0
var _help_since_demo := 99.0
var _help_demos := 0
var _demo_targets := {}       # controls the hand already demonstrated for the current step
var _help_step := {}
var _shown_recovery := false
var _lineup_i := 0
var first_airborne_t := -1.0
var traffic_wait_t := 0.0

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
		from = str(data.get("from", "SKC"))
		to = str(data.get("to", "SKC"))
		passengers = 0
		for k in weather:
			if data.has(k):
				weather[k] = float(data[k])   # landing & emergency lessons set their own wind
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
		# Optional surprises: a go-around call or an engine failure, like a real check ride.
		if GameState.settings.get("surprises", false) and not data.has("failure") and not data.has("event"):
			data = data.duplicate(true)
			var rng := RandomNumberGenerator.new()
			rng.randomize()
			if rng.randf() < 0.5:
				data["event"] = {"type": "go_around", "agl_ft": rng.randf_range(300.0, 700.0)}
			else:
				data["failure"] = {"type": "engine", "engine": rng.randi_range(0, 1), "agl_ft": rng.randf_range(1500.0, 4000.0)}
			surprise = str(data.get("event", data.get("failure", {})).get("type", ""))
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
		# Free flight: airport, time of day and weather picked on the menu.
		from = str(session.get("airport", "SKC"))
		to = from
		var fw := free_weather(str(session.get("time", "day")), str(session.get("weather", "clear")))
		for k in weather:
			if fw.has(k):
				weather[k] = float(fw[k])
		data = fw

	Quality.apply_viewport(get_viewport())
	world = World.new()
	add_child(world)
	world.build(weather.time_h, weather.visibility_m)
	origin_ap = world.airports[from]
	dest_ap = world.airports[to]
	origin = origin_ap.info()
	dest = dest_ap.info()

	# Which plane: the chosen one, except the main lessons (they show the SC-320 cockpit).
	var plane_id: String = str(session.get("aircraft", ""))
	if plane_id == "":
		plane_id = "SC-320" if mode == "lesson" and not data.get("school", false) else str(GameState.settings.get("aircraft", "SC-320"))
		if mode == "lesson" and data.has("aircraft"):
			plane_id = str(data.aircraft)
	spec = GameState.aircraft_spec(plane_id)
	if mode != "lesson" and spec.get("id", "SC-320") != "SC-320" and not data.has("planes"):
		# Missions are written for the 180-seat SC-320: scale passengers and fuel to this plane.
		passengers = int(round(passengers * float(spec.get("seats", 180)) / 180.0))
		fuel = minf(fuel * float(spec.engines.get("fuel_flow", 1.0)) * 1.1, float(spec.get("fuel_capacity_kg", 19000)))
	passengers = mini(passengers, int(spec.get("seats", 180)))
	fuel = minf(fuel, float(spec.get("fuel_capacity_kg", 19000)))
	fm = FlightModel.new()
	fm.ground_height = func(x: float, z: float) -> float: return maxf(world.ground_height(x, z), -2.5)
	fm.surface_type = func(x: float, z: float) -> String: return world.surface_type(x, z)
	fm.load_type(spec)
	fm.payload_kg = passengers * PAX_MASS
	fm.fuel_kg = fuel
	fm.wind_from_deg = weather.wind_from
	fm.wind_kt = weather.wind_kt
	fm.gust_kt = weather.gust_kt
	fm.turbulence = weather.turbulence
	for code in world.airports:
		world.airports[code].point_windsock(fm.wind_from_deg, fm.wind_kt)

	sys = AircraftSystems.new()
	sys.load_type(spec)
	sys.message.connect(_on_sys_message)
	ap = Autopilot.new()
	ap.flare_ft = float(spec.get("flare_ft", 40.0))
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
	visual.spec_visual = spec.get("visual", {})
	visual.deck = spec.get("flight_deck", {})
	add_child(visual)
	effects = Effects.new()
	add_child(effects)
	effects.setup(self)
	traffic = Traffic.new()
	add_child(traffic)
	traffic.setup(self)
	traffic.level = int(GameState.settings.get("traffic", 1)) if mode in ["mission", "free"] else 1
	# Lessons that start in the air: no other planes (no TCAS alerts or radio chatter in the way).
	if mode == "lesson" and not str(data.get("start", "")).begins_with("gate") and not str(data.get("start", "")).begins_with("runway") and str(data.get("start", "")) != "rollout":
		traffic.level = 0
		# Flying School skill lessons in the air: no radio calls about a route they don't fly.
		atc_quiet = bool(data.get("school", false)) and str(data.get("start", "")).begins_with("airborne")
	traffic.conflicts = mode == "mission" or (mode == "free" and traffic.level == 2)
	clouds = Clouds.new()
	add_child(clouds)
	var cloud_cfg: Dictionary = data.get("clouds", {}).duplicate()
	cloud_cfg["rain"] = data.get("rain", false)
	cloud_cfg["storm"] = data.get("storm", false)
	clouds.setup(self, cloud_cfg)
	effects.wet = bool(cloud_cfg.rain)
	fm.wet = bool(cloud_cfg.rain)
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
	camera.head_motion = [0.0, 0.6, 1.0][clampi(int(GameState.settings.get("head_motion", 1)), 0, 2)]
	camera.glance_return = int(GameState.settings.get("glance_return", 1)) == 1
	camera.set_mode("COCKPIT")
	camera.current = true

	ui = CockpitUI.new()
	add_child(ui)
	ui.setup(self)
	audio = AudioManager.new()
	audio.w = self
	add_child(audio)
	Lever.on_detent = audio.sfx.bind("detent", 1.0)
	audio.profile = spec.get("sound", audio.profile)
	apply_settings()

	_apply_start(start)
	if data.has("alt_sel"):
		ap.alt_sel = float(data.alt_sel)
	if data.has("atc"):
		atc.set_state(ATC.STATE_NAMES.find(str(data.atc)))
	if dest_ap != origin_ap:
		dest_ap.set_bridge(false, true)
	fuel_start = fm.fuel_kg
	_build_route()
	if start in ["approach", "final", "approach_hand", "final_far"]:
		route_index = route.size() - 1   # already being vectored to the runway
	_set_approach(dest)
	_prev_ias = fm.ias_kt
	visual.update_from(fm, sys, 0.0)
	camera.update_camera(0.0)

	coach = Coach.new()
	coach.setup(self)
	coach.recover_only = mode == "lesson"
	_brief_open = mode != "lesson"
	if mode == "lesson":
		lesson = LessonRunner.new()
		lesson.setup(data, [sys, fm, self, ap])
		lesson.step_changed.connect(_on_lesson_step)
		lesson.finished.connect(func(): finish_flight(true))
		lesson.start()
	elif mode == "mission":
		_post_message("MISSION: " + str(data.title).to_upper(), 0)
		ui.show_instruction(data.title, "[b]%s → %s[/b]  ·  %d passengers  ·  fuel %d kg\n%s\n\n[color=#8fd3ff]The COACH will tell you every step. Tap GOT IT to start.[/color]" % [origin.name, dest.name, passengers, int(fuel), data.brief], 1, 1, true)
	elif mode == "challenge":
		ui.show_instruction(str(data.title), "%s\n\n[color=#ffd35a][b]GOAL:[/b] %s[/color]" % [data.brief, data.goal_text], 1, 1, true)
	else:
		ui.show_instruction("Free Flight", "Fly anywhere you like. You start at %s (%s). Cadet International (SKC), Harbor Field (HBF, 50 nm east) and Gull Island (GUL, out at sea to the south-east) are all open. The magenta route on the ND leads back to the ILS for runway 09." % [origin.name, origin.code], 1, 1, true)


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
		"runway_hold", "runway", "airborne_climb", "approach", "final", "airborne_level", "airborne_route", "approach_hand", "final_far", "rollout":
			origin_ap.set_bridge(false, true)
	match start:
		"rollout":
			# Just landed: rolling down the destination runway at taxi speed, everything still on.
			dest_ap.set_bridge(false, true)
			sys.set_cold_and_dark()
			sys.set_engines_running()
			sys.flaps_lever = 4
			fm.flaps_deg = 30.0
			sys.transponder = true
			sys.strobe = true
			sys.landing_lights = true
			sys.seatbelt_sign = true
			sys.spoilers_armed = true
			sys.autobrake = 2
			sys.parking_brake = false
			var dir_r := FlightModel.heading_vector(deg_to_rad(float(dest.heading)))
			var thr_r: Vector3 = dest.threshold
			fm.place_on_ground(thr_r + dir_r * minf(1100.0, float(dest.length) * 0.5), float(dest.heading))
			fm.vel = dir_r * (float(data.get("start_kt", 30.0)) / FlightModel.MS_TO_KT)
			monitor.took_off = true
			landed = true
			atc.set_state(ATC.S.LANDED)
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
		"airborne_level", "airborne_route":
			# Flying School: cruising, clean, autothrust holding the speed.
			var alt := float(data.get("start_alt", 5000.0))
			var kt := float(data.get("start_kt", minf(250.0, fm.vmo_kt - 40.0)))
			var hdg := float(data.get("start_hdg", 90.0))
			sys.set_airborne(0, false)
			sys.throttle = 0.55
			sys.seatbelt_sign = true
			fm.flaps_deg = 0.0
			fm.gear_pos = 0.0
			var p: Vector3 = origin.origin + Vector3(18000, alt / FlightModel.M_TO_FT, 0)
			if start == "airborne_route":
				# Off to the side of the route leg (the pink line), pointing away from it.
				var a: Vector3 = origin.threshold + FlightModel.heading_vector(deg_to_rad(float(origin.heading))) * (float(origin.length) + 7000.0)
				var b: Vector3 = dest.threshold - FlightModel.heading_vector(deg_to_rad(float(dest.heading))) * 18000.0
				var leg := Vector3(b.x - a.x, 0, b.z - a.z)
				var to_mid := leg.length() * 0.5     # the CRUISE waypoint is half-way
				leg = leg.normalized()
				var left := Vector3(leg.z, 0, -leg.x)
				p = a + leg * maxf(to_mid - 16000.0, 3000.0) + left * float(data.get("start_off_m", 2000.0))
				p.y = alt / FlightModel.M_TO_FT
				hdg = fposmod(rad_to_deg(atan2(leg.x, -leg.z)) + float(data.get("start_hdg_off", -30.0)), 360.0)
			fm.place_in_air(p, hdg, kt, 0.0)
			atc.set_state(ATC.S.DEPARTURE)
			ap.alt_sel = roundf(alt)
			ap.spd_sel = roundf(kt)
			ap.hdg_sel = roundf(hdg)
			ap.athr_on = bool(data.get("athr", true))
			if not ap.athr_on:
				sys.throttle = float(data.get("start_thrust", 0.55))
			monitor.took_off = true
		"approach_hand":
			# Flying School: 16 km out at 3000 ft, left of the runway centre line, 30 degrees to it.
			sys.set_airborne(1, false)
			sys.seatbelt_sign = true
			sys.landing_lights = true
			fm.flaps_deg = 1.0
			fm.gear_pos = 0.0
			var thr2: Vector3 = dest.threshold
			var dir2 := FlightModel.heading_vector(deg_to_rad(float(dest.heading)))
			var left2 := Vector3(dir2.z, 0, -dir2.x)
			var p2: Vector3 = thr2 - dir2 * 16000.0 + left2 * 3500.0
			p2.y = 914.0
			# Start below the flaps-1 limit too (the Cadet Prop 72's is only 185 kt).
			var spd2 := minf(minf(200.0, fm.vmo_kt - 50.0), fm.flap_limit_kt(1.0) - 12.0)
			fm.place_in_air(p2, float(dest.heading) + 30.0, spd2, 0.0)
			ap.alt_sel = 3000
			ap.spd_sel = roundf(spd2)
			ap.hdg_sel = roundf(float(dest.heading) + 30.0)
			ap.athr_on = true
			atc.set_state(ATC.S.APPROACH)
			monitor.took_off = true
		"final_far":
			# Flying School: 12 km out on the centre line and the glide path, ready to land.
			sys.set_airborne(4, true)
			sys.spoilers_armed = true
			sys.autobrake = 2
			sys.seatbelt_sign = true
			fm.flaps_deg = 30.0
			fm.gear_pos = 1.0
			var vs3 := fm.v_speeds()
			var thr3: Vector3 = dest.threshold
			var dist3 := 12000.0
			var h3 := tan(deg_to_rad(3.0)) * (dist3 + 300.0) + fm.gear_height
			fm.place_in_air(thr3 + Vector3(-dist3, h3, 0), float(dest.heading), vs3.vapp, -3.0)
			ap.spd_sel = vs3.vapp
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
	circuit_mode = str(data.get("route", "")) == "circuit"
	if circuit_mode:
		_build_circuit(o_thr, dir, left)
		return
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


## A left-hand circuit (traffic pattern) at 1500 ft around the departure runway:
## upwind -> crosswind -> downwind -> base -> final, then land on the same runway.
const CIRCUIT_WIDTH := 3500.0
const CIRCUIT_FINAL := 7000.0
func _build_circuit(thr: Vector3, dir: Vector3, left: Vector3, length := -1.0) -> void:
	if length < 0.0:
		length = float(origin.length)
	var up15 := 1500.0 / FlightModel.M_TO_FT
	route.append({"name": "UPWIND", "pos": thr + dir * (length + 1500.0) + Vector3.UP * 1000.0 / FlightModel.M_TO_FT, "leg": "Upwind"})
	route.append({"name": "XWIND", "pos": thr + dir * (length + 2500.0) + left * CIRCUIT_WIDTH + Vector3.UP * up15, "leg": "Crosswind"})
	route.append({"name": "DWND", "pos": thr - dir * 2000.0 + left * CIRCUIT_WIDTH + Vector3.UP * up15, "leg": "Downwind"})
	route.append({"name": "BASE", "pos": thr - dir * CIRCUIT_FINAL + left * CIRCUIT_WIDTH + Vector3.UP * up15, "leg": "Downwind"})
	route.append({"name": "FINAL", "pos": thr - dir * CIRCUIT_FINAL + Vector3.UP * (Guidance.GS_TAN * (CIRCUIT_FINAL + 300.0) + fm.gear_height), "leg": "Base"})
	route.append({"name": "RW09", "pos": thr, "leg": "Final"})


## After a go-around on a flight: fly a circuit back around to the same runway.
var _ga_route := false
func _go_around_route() -> void:
	_ga_route = true
	route.clear()
	var dir := FlightModel.heading_vector(deg_to_rad(float(dest.heading)))
	var left := Vector3(dir.z, 0, -dir.x)
	_build_circuit(dest.threshold, dir, left, float(dest.length))
	circuit_mode = true
	route_index = 1
	ap.alt_sel = go_around_alt_ft()
	# The autopilot drops the old approach (LOC/GS) and flies the new circuit.
	if ap.ap_on:
		ap.back_to_nav()
	else:
		ap.loc_captured = false
		ap.gs_captured = false
		ap.appr_armed = false
	coach_say_once("go_around_route", "Go-around! Climb straight ahead, then the pink line takes you around the airport for another try.")


## Height to climb to after a go-around on a flight: the circuit height, 1500 ft above the field.
func go_around_alt_ft() -> float:
	return 1500.0 + roundf(float(dest.threshold.y) * FlightModel.M_TO_FT / 100.0) * 100.0


func coach_say_once(key: String, text: String) -> void:
	if _said.has(key):
		return
	_said[key] = true
	if ui:
		ui.toast(text)
	audio.say(text)


var _said := {}


## The guide may show the ILS approach. In a circuit only once turned onto base and close
## to the centre line (otherwise it would turn in from the downwind leg).
func approach_ok(dev: Dictionary) -> bool:
	# Just took off from the destination runway (lessons): climb away, don't follow the glide path.
	if monitor.took_off and not landing_phase and route_index == 0 and fm.vs_fpm > -1000.0 and str(origin.get("code", "")) == str(dest.get("code", "")):
		return false
	if not circuit_mode:
		return true
	return route_index >= route.size() - 2 and absf(float(dev.get("cross_m", 0.0))) < 1800.0


## Name of the circuit leg being flown ("" when not flying a circuit).
func circuit_leg() -> String:
	if not circuit_mode or route.is_empty():
		return ""
	if not monitor.took_off:
		return "Takeoff"
	if guidance.mode == "APPROACH":
		return "Final"
	return str(route[clampi(route_index, 0, route.size() - 1)].get("leg", ""))


## Wind across the destination runway: {cross_kt (+ = from the right), head_kt, side}.
func crosswind() -> Dictionary:
	var rel := deg_to_rad(fm.wind_from_deg - float(dest.get("heading", 90.0)))
	var c := fm.wind_kt * sin(rel)
	return {"cross_kt": c, "head_kt": fm.wind_kt * cos(rel), "side": "right" if c > 0.0 else "left"}


## Lesson check line for the circuit: which leg, height and speed.
func check_leg() -> String:
	var leg := circuit_leg()
	var h := int(round(fm.alt_ft / 10.0) * 10)
	var ok := absf(fm.alt_ft - 1500.0) < 200.0
	if leg in ["Takeoff", "Upwind", "Final"]:
		return "Leg: [b]%s[/b]  ·  %d ft  ·  %d kt" % [leg, h, int(fm.ias_kt)]
	return "Leg: [b]%s[/b]  ·  %d ft %s  ·  %d kt" % [leg, h, "(good)" if ok else "(target 1500)", int(fm.ias_kt)]


## Lesson check line for the crosswind landing.
func check_xwind() -> String:
	var xw := crosswind()
	var crab := wrapf(fm.heading_deg - float(dest.heading), -180.0, 180.0)
	return "Wind %d kt from the %s  ·  nose %d° %s of the runway  ·  %s" % [int(absf(xw.cross_kt)), xw.side, int(absf(crab)), "right" if crab > 0.0 else "left", check_loc()]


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
	visual.rain = effects.wet and sys.battery and fm.alt_ft < 9000.0 and (fm.gs_kt > 1.0 or sys.engines[0].n1 > 10.0)
	visual.update_from(fm, sys, delta)
	if Engine.get_physics_frames() % 10 == 0:
		visual.set_fcu(ap, sys.battery)
	camera.update_camera(delta)
	effects.update(delta)
	world.roads.update(delta, camera.global_position)
	clouds.update(delta, camera)
	sky_path.refresh(guidance_on, dest, fm.gear_height)
	for code in world.airports:
		world.airports[code].update_papi(camera.global_position)
	_update_help(delta)
	ui.refresh(delta)


func _sim_step(dt: float) -> void:
	_last_dt = dt
	if crash_seq:
		_crash_step(dt)
		return
	# ---------------------------------------------------------------- pilot + autopilot
	var pilot_e := ui.elevator
	var pilot_a := ui.aileron
	if ap.ap_on and (absf(pilot_e) > 0.3 or absf(pilot_a) > 0.3):
		ap.disengage()
		audio.chime("ap_off")
		_post_message("AP OFF - PILOT OVERRIDE", 1)
		ui.toast("Autopilot off - you have control")
	var eng_out: bool = sys.engines[0].state == AircraftSystems.Eng.FAILED or sys.engines[1].state == AircraftSystems.Eng.FAILED
	ap.thr_limit = 1.0 if eng_out else 0.82
	_auto_retard()
	var out := ap.update(dt, fm, sys) if (ap.ap_on or ap.athr_on) else {}
	fm.elevator = out.get("elevator", pilot_e)
	fm.aileron = out.get("aileron", pilot_a)
	fm.rudder = out.get("rudder", ui.rudder) if absf(ui.rudder) < 0.08 else ui.rudder
	if out.has("throttle") and not sys.reverse:
		sys.throttle = out.throttle
	fm.brake = maxf(ui.toe_brake, float(out.get("brake", 0.0)))
	if ap.autoland_done:
		ap.autoland_done = false
		audio.chime("ap_off")
		_post_message("AUTOLAND COMPLETE - AP OFF", 1)
		ui.toast("Autoland done - autopilot off. You have control: slow down and leave the runway.")
	fm.auto_trim = GameState.settings.auto_trim and assist_level != 2
	sys.pitch_trim = trim_input
	_apply_assists()
	_coach_assist(dt)
	# ---------------------------------------------------------------- simulate
	sys.update(dt, fm)
	if not _update_pushback(dt):
		fm.step(dt)
	monitor.update(dt)
	flight_log.record(self, monitor.flight_time)
	if not atc_quiet:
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
	ils = Autopilot.ils_deviation_for({"threshold": target_apt.threshold, "heading": target_apt.heading, "length": target_apt.length}, fm.pos, fm.gear_height)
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
	_check_traffic()
	guidance.update()
	_update_fly_hints()
	recorder.record(dt, self)
	if atc.takeoff_pending:
		traffic_wait_t += dt
	if fm.liftoff_event and first_airborne_t < 0.0:
		first_airborne_t = monitor.flight_time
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
	_shutdown_watch(dt)
	_cabin_calls(dt)
	for m in _messages:
		m.t -= dt
	_messages = _messages.filter(func(m): return m.t > 0.0)
	_update_master_lights()
	if (mode == "mission" or mode == "free") and atc.state == ATC.S.SECURED and not finished:
		_secured_t += dt
		if _secured_t > 4.0:
			finish_flight(true)


# ===================================================================== traffic safety
var traffic_ahead_m := INF      # another plane straight ahead on the ground (m), INF = none
var traffic_ahead_name := ""
var tcas := ""                  # "", "TRAFFIC" (advisory), "CLIMB" / "DESCEND" (resolution)
var tcas_name := ""
var atc_go_around := false      # ATC told the player to go around (runway blocked)
var crash_kind := ""            # collision, midair, terrain, hard, belly, water, wingtip, stall

## Collisions with other planes, the queue ahead on the taxiway and TCAS traffic alerts.
func _check_traffic() -> void:
	traffic_ahead_m = INF
	traffic_ahead_name = ""
	if traffic == null or monitor.crash_reason != "":
		return
	var my_r := 17.0 * float(spec.get("visual", {}).get("scale", 1.0))
	var fwd := FlightModel.heading_vector(deg_to_rad(fm.heading_deg))
	var new_tcas := ""
	var who := ""
	for p in traffic.planes:
		var rel: Vector3 = p.fm.pos - fm.pos
		var hz := Vector2(rel.x, rel.z).length()
		var dv := absf(rel.y)
		if hz < (my_r + p.radius) * 0.7 and dv < 10.0:
			var where := "runway" if on_runway else "taxiway"
			if fm.on_ground and p.fm.on_ground:
				crash_kind = "collision"
				if OS.get_environment("SKY_DEBUG") != "": print("DBG COLL atc=%s gs=%.0f landed=%s :: %s" % [atc_state, fm.gs_kt, landed, traffic.debug_dump(p.airport.code)])
				monitor._crash("Collided with %s on the %s" % [p.callsign, where])
			else:
				crash_kind = "midair"
				monitor._crash("Mid-air collision with %s" % p.callsign)
			return
		if fm.on_ground and p.height < 1.0:
			var flat := Vector3(rel.x, 0.0, rel.z)
			var ahead := flat.dot(fwd)
			if ahead > 0.0 and (flat - fwd * ahead).length() < my_r + p.radius * 0.5 + 6.0 and ahead < traffic_ahead_m:
				traffic_ahead_m = ahead
				traffic_ahead_name = p.callsign
		elif not fm.on_ground and fm.agl_ft > 100.0 and p.height > 20.0:
			var kind := ""
			if hz < 900.0 and dv < 100.0:
				if fm.pos.y >= p.fm.pos.y:
					kind = "CLIMB"
				elif fm.agl_ft > 1000.0:
					kind = "DESCEND"
				else:
					kind = "TRAFFIC"
			elif hz < 2500.0 and dv < 185.0:
				kind = "TRAFFIC"
			if kind != "" and (new_tcas == "" or new_tcas == "TRAFFIC"):
				new_tcas = kind
				who = p.callsign
	if new_tcas != tcas:
		if new_tcas == "TRAFFIC" and tcas == "":
			audio.say("Traffic, traffic", true)
			_post_message("TCAS: TRAFFIC - %s" % who, 1)
			flight_log.add_event(self, monitor.flight_time, "note", "TCAS traffic: " + who)
		elif new_tcas in ["CLIMB", "DESCEND"]:
			audio.say("%s, %s" % [new_tcas.to_lower(), new_tcas.to_lower()], true)
			audio.chime("caution")
			_post_message("TCAS RA: %s" % new_tcas, 2)
			ui.show_callout(new_tcas)
			_vibrate(200)
			flight_log.add_event(self, monitor.flight_time, "note", "TCAS %s: %s" % [new_tcas.to_lower(), who])
		elif new_tcas == "" and tcas in ["CLIMB", "DESCEND"]:
			audio.say("Clear of conflict", true)
			_help.erase("tcas")
		tcas = new_tcas
		tcas_name = who
	if go_around_active or fm.on_ground:
		atc_go_around = false


## The player was told to go around (ATC).
func order_go_around(text: String) -> void:
	atc_go_around = true
	traffic.player_priority = true   # one go-around is enough: the other planes wait next time
	audio.say_atc("Go around, I say again, go around")
	_post_message("ATC: GO AROUND", 2)
	ui.show_callout("GO AROUND")
	_vibrate(250)
	flight_log.add_event(self, monitor.flight_time, "goaround", text)


# ===================================================================== park & shut down
## After parking at the gate: the switches that make the plane "cold & dark", in order.
const SHUTDOWN_ITEMS := [
	["Parking brake", "SET", "s.parking_brake"],
	["APU", "STARTED (power for the cabin)", "s.apu_running or not s.any_engine_running"],
	["Engine 1 fuel", "CUTOFF", "not s.eng1_fuel"],
	["Engine 2 fuel", "CUTOFF", "not s.eng2_fuel"],
	["Engines", "STOPPED (N1 zero)", "s.engines_stopped"],
	["Beacon", "OFF", "not s.beacon"],
	["Seat belt sign", "OFF", "not s.seatbelt_sign"],
	["Fuel pumps", "OFF", "not s.fuel_pumps"],
	["Outside lights", "OFF", "not s.outside_lights_on"],
	["Transponder", "STBY", "not s.transponder"],
	["APU master", "OFF", "not s.apu_master"],
	["Battery", "OFF", "not s.battery"],
]
const AFTER_PHASES := ["SLOW DOWN", "TAXI IN", "PARK", "SHUT DOWN", "SECURED"]
var shutdown_faults: Array = []   # mistakes while shutting down (friendly warnings)
var _sd_prev := {}
var _secured_t := 0.0
var _bridge_on := false
var debrief_text := ""        # last debrief body (tests)


## Parked at the gate and working through the shutdown (or already secured).
var shutting_down: bool:
	get: return atc.state >= ATC.S.SHUTDOWN


## Parked at the gate with everything switched off.
func secured() -> bool:
	return landed and fm.on_ground and fm.gs_kt < 0.5 and sys.cold_and_dark


## The next shutdown item still to do ("" when all done).
func shutdown_next() -> String:
	for it in SHUTDOWN_ITEMS:
		if not eval_condition(it[2]):
			return "%s %s" % [it[0], it[1]]
	return ""


## Shutdown items not done (for the debrief).
func shutdown_missed() -> Array:
	var out := []
	for it in SHUTDOWN_ITEMS:
		if it[0] != "APU" and not eval_condition(it[2]):
			out.append("%s %s" % [it[0], it[1]])
	return out


## The cabin crew talks to the flight deck: a chime and a short line, like the interphone.
var _cabin := {}
var _taxi_time := 0.0

func cabin_call(text: String) -> void:
	audio.chime("cabin")
	ui.toast("CABIN: " + text)


func _cabin_calls(dt: float) -> void:
	if mode != "mission" or not fm.on_ground or monitor.took_off:
		return
	if sys.beacon and not _cabin.has("boarded"):
		_cabin["boarded"] = true
		cabin_call("Boarding complete, all doors closed.")
	if fm.gs_kt > 3.0:
		_taxi_time += dt
	if _taxi_time > 20.0 and not _cabin.has("secure"):
		_cabin["secure"] = true
		cabin_call("Cabin secure for take-off.")


## Watches the shutdown for mistakes and connects the jet bridge when the passengers can leave.
func _shutdown_watch(_dt: float) -> void:
	if not landed or not fm.on_ground:
		_sd_prev = {}
		return
	if shutting_down and not _bridge_on and not sys.seatbelt_sign and sys.engines_stopped and dest_ap:
		_bridge_on = true
		dest_ap.set_bridge(true)
		cabin_call("Doors disarmed. The jet bridge is connecting - the passengers are leaving.")
	var now := {"f0": sys.eng1_fuel, "f1": sys.eng2_fuel, "bcn": sys.beacon, "bat": sys.battery}
	if not _sd_prev.is_empty():
		for k in ["f0", "f1"]:
			if _sd_prev[k] and not now[k]:
				if fm.gs_kt > 2.0:
					_sd_fault("moving", "Engine off while still rolling - stop and set the PARK BRK first.")
				elif not sys.parking_brake:
					_sd_fault("brake", "Set the PARK BRK before you switch the engines off.")
		if _sd_prev.bcn and not now.bcn and sys.max_n1 >= 5.0:
			_sd_fault("beacon", "Beacon off too early! The engines are still turning. Keep the red BEACON on until N1 shows 0, so the ground crew stays away.")
		if _sd_prev.bat and not now.bat and (sys.apu_running or sys.any_engine_running):
			_sd_fault("battery", "Battery off with %s still running. Switch the APU off first - the battery is always last." % ("an engine" if sys.any_engine_running else "the APU"))
	_sd_prev = now


func _sd_fault(key: String, text: String) -> void:
	if key in shutdown_faults:
		return
	shutdown_faults.append(key)
	ui.toast(text)
	_post_message(text.get_slice(".", 0).to_upper(), 1)
	audio.chime("caution")
	flight_log.add_event(self, monitor.flight_time, "note", text.get_slice(" - ", 0).get_slice(".", 0))


## Shutdown score for the after-flight review ({} when the plane never parked).
func shutdown_score() -> Dictionary:
	if not landed or atc.state < ATC.S.SHUTDOWN:
		return {}
	var sc := 100 - 25 * shutdown_faults.size()
	if atc.state != ATC.S.SECURED:
		sc -= 40
	sc = clampi(sc, 0, 100)
	return {"score": sc, "worst": "shutdown" if sc < 95 else ""}


## Phase card after landing: slow down -> taxi in -> park -> shut down -> secured.
func after_landing_goal() -> Dictionary:
	if mode == "lesson" or dest.is_empty() or not landed or not fm.on_ground:
		return {}
	var i := 0
	var goal := ""
	if atc.state == ATC.S.SECURED:
		i = 4
		goal = "Cold & dark - the plane is secured. Well done, Captain!"
	elif atc.state == ATC.S.SHUTDOWN:
		i = 3
		goal = "Shut down: " + shutdown_next()
	elif atc.state == ATC.S.DONE or (at_gate and atc.state >= ATC.S.TAXI_IN):
		i = 2
		goal = "Stop at the gate and set PARK BRK" if fm.gs_kt > 0.5 or not sys.parking_brake else "Parked"
	elif on_runway and fm.gs_kt > 25.0:
		i = 0
		goal = "Slow down: reverse thrust and brakes"
	else:
		i = 1
		goal = "Taxi to stand %s - follow the green line" % str(dest.get("stand", ""))
		if atc.state == ATC.S.LANDED:
			goal = "Ask ATC for taxi to the gate"
	return {"idx": i, "name": AFTER_PHASES[i], "goal": goal}


## Cross-track distance from the pink line (m, + = right of it) and the course to steer.
var xtk_m := 0.0
var leg_course := -1.0
var nav_course := -1.0

## Start of the current route leg (the previous waypoint, or the runway end for the first one).
func leg_start() -> Vector3:
	if route_index > 0:
		return route[route_index - 1].pos
	return origin.threshold + FlightModel.heading_vector(deg_to_rad(rwy_hdg)) * float(origin.length)


func _update_route() -> void:
	if route.is_empty() or fm.on_ground:
		ap.nav_bearing = -1.0
		nav_course = -1.0
		xtk_m = 0.0
		return
	route_index = clampi(route_index, 0, route.size() - 1)
	var wp: Vector3 = route[route_index].pos
	var a := leg_start()
	var leg := Vector2(wp.x - a.x, wp.z - a.z)
	var d := Vector2(wp.x - fm.pos.x, wp.z - fm.pos.z)
	if leg.length() < 100.0:
		leg = d
	var ld := leg.normalized()
	var along_to_go := d.dot(ld)
	# Passed when close, or once abeam (no circling back to a missed waypoint).
	var pass_m := 1200.0 if circuit_mode else 3000.0
	if (d.length() < pass_m or along_to_go < 0.0) and route_index < route.size() - 1:
		route_index += 1
		wpt_passed += 1
		_post_message("WPT " + route[route_index].name, 0)
		_update_route()
		return
	# Follow the line between the waypoints: cross-track error turns into an intercept angle (max 30).
	xtk_m = d.x * ld.y - d.y * ld.x
	leg_course = fposmod(rad_to_deg(atan2(ld.x, -ld.y)), 360.0)
	var brg := fposmod(rad_to_deg(atan2(d.x, -d.y)), 360.0)
	if d.length() < 6000.0 and absf(xtk_m) < 1500.0:
		nav_course = brg
	else:
		nav_course = fposmod(leg_course - clampf(xtk_m * 0.02, -30.0, 30.0), 360.0)
	ap.nav_bearing = nav_course


## Autothrust "RETARD": thrust to idle in the flare and autothrust off, so the plane doesn't
## float and the ground spoilers / reversers can work after touchdown.
var _low_since_callouts := false
var _auto_retarded := false

func _auto_retard() -> void:
	if fm.on_ground:
		return
	# (In an autoland the autopilot's flare manages the thrust itself.)
	if ap.athr_on and monitor.took_off and fm.agl_ft < 30.0 and fm.vs_fpm < 0.0 and near_runway_approach and not ap.autolanding():
		_auto_retarded = true
		ap.athr_on = false
		sys.throttle = 0.0
		# Only the planes that really call it (Airbus-style autothrust) say "Retard".
		if bool(spec.get("flight_deck", {}).get("retard", true)):
			ui.show_callout("Retard")
			audio.say("Retard", true)
	# Go-around: TOGA while low on the approach. The guide then climbs straight ahead instead
	# of showing the glide path, until safely up high.
	if not fm.on_ground and landing_phase and fm.agl_ft < 1500.0 and sys.throttle > 0.95 and not ap.athr_on and fm.vs_fpm > -1500.0 and not go_around_active:
		go_around_active = true
		ui.show_callout("GO AROUND")
	# A new go-around (also a second one): fly the circuit again from the start.
	if go_around_active and (not _ga_route or route_index >= route.size() - 1) and mode != "lesson":
		_go_around_route()
	if ga_toga_pending and (fm.on_ground or sys.throttle > 0.95 or not go_around_active):
		ga_toga_pending = false
	if go_around_active and (fm.on_ground or fm.agl_ft > 2600.0 or (fm.alt_ft > ap.alt_sel - 200.0 and fm.agl_ft > 1000.0)):
		go_around_active = false
	# After a go-around, the height callouts work again on the next approach.
	if fm.agl_ft < 600.0 and monitor.took_off:
		_low_since_callouts = true
	elif fm.agl_ft > 1500.0 and _low_since_callouts:
		_low_since_callouts = false
		monitor.reset_callouts()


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
	# Rolled past the chosen runway exit (a long, gentle rollout)? Take the next exit ahead
	# instead of turning around across the grass.
	if _taxi_phase == "in" and taxi_index == 0 and taxi_route.size() > 0 and on_runway:
		var ex := dest_ap.to_local(taxi_route[0]).x
		if dest_ap.to_local(fm.pos).x > ex + 20.0 and ex < dest_ap.runway_length / 2.0 - 60.0:
			_taxi_phase = ""
	if taxi_route.is_empty():
		return
	while taxi_index < taxi_route.size() - 1:
		var p: Vector3 = taxi_route[taxi_index]
		if Vector2(p.x - fm.pos.x, p.z - fm.pos.z).length() < 14.0:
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
		ui.show_callout("FO: Positive rate")
		audio.say("Positive rate")
		return
	if not fm.on_ground or sys.throttle < 0.75 or monitor.took_off:
		return
	var v: Dictionary = fm.v_speeds()
	for c in [["100", 100.0, "One hundred knots"], ["v1", v.v1, "V one"], ["vr", v.vr, "Rotate"]]:
		if fm.ias_kt >= float(c[1]) and not _to_calls.has(c[0]):
			_to_calls[c[0]] = true
			ui.show_callout("FO: " + c[2])   # the first officer's calls, as a subtitle
			audio.say(c[2], true)


func _check_failure() -> void:
	var f: Dictionary = data.get("failure", {}) if (mode == "mission" or mode == "challenge" or mode == "lesson") else {}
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
		ui.add_atc(origin.name + " Tower", "%s, roger MAYDAY. Fly the published route, climb %d feet, cleared ILS %s when ready. Emergency services standing by." % [atc.callsign, atc.cruise_fl * 100, str(dest.get("runway_name", "09"))], false)
		audio.say_atc("Roger mayday. Emergency services standing by.")


func _check_event() -> void:
	var ev: Dictionary = data.get("event", {})
	if ev.is_empty() or _event_done:
		return
	if ev.type == "go_around" and not fm.on_ground and monitor.took_off and landing_phase and fm.agl_ft < float(ev.agl_ft):
		_event_done = true
		var d := dest
		ui.add_atc(d.name + " Tower", "%s, GO AROUND, I say again GO AROUND, vehicle on the runway. Climb straight ahead to %d feet." % [atc.callsign, int(maxf(2000.0, ap.alt_sel)) if mode == "lesson" else int(go_around_alt_ft())], false)
		audio.say_atc("Go around, I say again, go around")
		_post_message("GO AROUND", 2)
		ui.show_callout("GO AROUND")
		go_around_active = true
		ga_toga_pending = mode != "lesson"   # the coach shows TOGA (lessons have their own steps)
		_vibrate(250)


func _vibrate(ms: int) -> void:
	if GameState.settings.get("haptics", true):
		Input.vibrate_handheld(ms)


## Beginner assists: auto-rudder, runway centre-line hold, stall protection, bank limit and
## a gentle flare. Normal and Pro fly the raw aircraft.
func _apply_assists() -> void:
	monitor.tolerance = [1.3, 1.0, 0.85][assist_level]
	_speed_helper()
	if not _easy_stick():
		_path_hold()
	_protections()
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
		var hdg_err := wrapf(fm.heading_deg - rwy_hdg, -180.0, 180.0)
		fm.rudder = clampf(-float(rp.cross_m) * 0.03 - hdg_err * 0.12, -1.0, 1.0)


# ===================================================================== Easy stick (Beginner)
## The stick position IS the command: up/down = how fast to climb or descend (full = 2000 ft/min),
## left/right = how much to bank (full = 25 degrees). Stick in the middle = hold this height with
## the wings level (on a landing approach: keep the current descent). Holding the stick can no
## longer make the nose keep rising, so over-climbing and porpoising are gone.
const EASY_VS_FPM := 2000.0
const EASY_BANK := 25.0
var easy_active := false
var easy_vs_cmd := 0.0       # commanded vertical speed, fpm
var easy_bank_cmd := 0.0     # commanded bank, degrees
var _easy_alt := INF         # height held with the stick centred
var _easy_vs_hold := INF     # descent held with the stick centred on approach

var easy_stick_on: bool:
	get: return assist_level == 0 and GameState.settings.get("easy_stick", true)


func _easy_stick() -> bool:
	easy_active = false
	if not easy_stick_on or fm.on_ground or ap.ap_on or not monitor.took_off or fm.agl_ft < 50.0 or fm.stalled:
		_easy_alt = INF
		_easy_vs_hold = INF
		return false
	easy_active = true
	path_hold_active = false
	var on_approach := sys.gear_down and fm.flaps_deg > 10.0
	# Vertical.
	if absf(ui.elevator) >= 0.05:
		easy_vs_cmd = clampf(ui.elevator, -1.0, 1.0) * EASY_VS_FPM
		_easy_alt = INF
		_easy_vs_hold = INF
	else:
		if on_approach:
			if _easy_vs_hold == INF:
				_easy_vs_hold = clampf(fm.vs_fpm, -1200.0, 0.0)
			easy_vs_cmd = _easy_vs_hold
		else:
			if _easy_alt != INF and absf(_easy_alt - fm.alt_ft) > 1500.0:
				_easy_alt = INF     # stale (after a rewind or a jump): take the height we have now
			if _easy_alt == INF:
				# Let go: level off smoothly a little above/below where we are now.
				_easy_alt = fm.alt_ft + fm.vs_fpm * 0.08
				if ap.alt_sel > 0.0 and absf(ap.alt_sel - _easy_alt) < 300.0:
					_easy_alt = ap.alt_sel
			easy_vs_cmd = clampf((_easy_alt - fm.alt_ft) * 3.0, -1500.0, 1500.0)
			path_hold_active = true
	# Lateral.
	if absf(ui.aileron) >= 0.05:
		easy_bank_cmd = clampf(ui.aileron, -1.0, 1.0) * EASY_BANK
	else:
		easy_bank_cmd = 0.0
	# Protections: no climbing when too slow, nose up when too fast.
	# 1.18 x the stall speed for the flaps set now (the old 'clean x 1.2 + flap degrees' was
	# above the speed helper's own speed with flaps 15, so the stick could never climb).
	var slow := fm.stall_speed(fm.flaps_deg) * FlightModel.MS_TO_KT * 1.18
	if fm.ias_kt < slow:
		easy_vs_cmd = minf(easy_vs_cmd, -300.0 * clampf((slow - fm.ias_kt) / 10.0, 0.0, 1.0))
	var over := fm.ias_kt - (fm.max_speed_kt() - 8.0)
	if over > 0.0:
		easy_vs_cmd = maxf(easy_vs_cmd, over * 150.0)
	easy_vs_cmd = clampf(easy_vs_cmd, -2500.0, 2500.0)
	# Fly it (same laws as the autopilot).
	var v := maxf(fm.tas, 30.0)
	var gamma_t := asin(clampf(easy_vs_cmd / 196.85 / v, -0.3, 0.3))
	var gam := asin(clampf(fm.vel.y / v, -0.9, 0.9))
	fm.elevator = clampf((gamma_t - gam) * 14.0 - fm.q * 2.5, -0.8, 0.8)
	fm.aileron = clampf((easy_bank_cmd - fm.roll_deg) * 0.07 - rad_to_deg(fm.p) * 0.03, -0.8, 0.8)
	return true


## Pitch, bank and speed protections (Beginner and Normal): keep the nose between +20 and -15 degrees,
## the bank below 67 degrees,
## and lift it gently when going too fast.
func _protections() -> void:
	if assist_level == 2 or fm.on_ground or ap.ap_on:
		return
	if fm.pitch_deg > 20.0 and fm.elevator > 0.0:
		fm.elevator = minf(fm.elevator, (20.0 - fm.pitch_deg) * 0.15)
	elif fm.pitch_deg < -15.0 and fm.elevator < 0.0:
		fm.elevator = maxf(fm.elevator, (-15.0 - fm.pitch_deg) * 0.15)
	# Bank protection (like a real fly-by-wire jet): no more than about 67 degrees of bank.
	if fm.roll_deg > 67.0 and fm.aileron > 0.0:
		fm.aileron = minf(fm.aileron, (67.0 - fm.roll_deg) * 0.05)
	elif fm.roll_deg < -67.0 and fm.aileron < 0.0:
		fm.aileron = maxf(fm.aileron, (-67.0 - fm.roll_deg) * 0.05)
	# In a steep turn the wing lifts less: hold the nose up so the plane doesn't spiral down.
	# If it still sinks fast (a spiral dive), roll the wings level first, then pull.
	if absf(fm.roll_deg) > 30.0 and fm.vs_fpm < -800.0:
		fm.elevator = maxf(fm.elevator, clampf((-fm.vs_fpm - 800.0) / 3000.0, 0.0, 0.5))
	if absf(fm.roll_deg) > 10.0 and fm.vs_fpm < -2000.0 and fm.ias_kt > fm.v_speeds().vapp:
		fm.aileron = clampf(-fm.roll_deg * 0.05, -0.8, 0.8)
		if absf(fm.roll_deg) < 30.0:
			fm.elevator = maxf(fm.elevator, 0.35)
	if not easy_active and monitor.took_off and fm.agl_ft > 100.0:
		var over := fm.ias_kt - (fm.max_speed_kt() - 4.0)
		if over > 0.0:
			fm.elevator = maxf(fm.elevator, clampf(over * 0.03, 0.0, 0.3))


# ===================================================================== speed helper
## After takeoff (gear up, 400 ft) the autothrust is switched on and set to a sensible speed for
## each part of the flight, so the plane can't run away into an overspeed. Moving the thrust
## lever turns it off.
var speed_helper_off := false
var speed_helper_engaged := false
var _helper_flaps := -1.0
var _helper_landing := false

var speed_helper_on: bool:
	get:
		if not speed_helper_off and lesson == null and spec.get("ui_theme", {}).get("auto_athr", false):
			return true      # the Heavy 350 always arms autothrust after takeoff
		if assist_level == 2 or speed_helper_off or not GameState.settings.get("speed_helper", true):
			return false
		if lesson != null:
			return bool(data.get("speed_helper", false))
		return true


## Cruise speed the helper uses: 250 kt, or less for slower planes.
var helper_cruise_kt: float:
	get:
		if lesson != null and data.has("helper_kt_above_vapp"):
			return roundf(vapp + float(data.helper_kt_above_vapp))   # circuits are flown slowly
		return minf(250.0, fm.vmo_kt - 40.0)


func _speed_helper() -> void:
	if not speed_helper_on:
		speed_helper_engaged = false
		return
	if not speed_helper_engaged:
		if fm.on_ground or not monitor.took_off or fm.agl_ft < 400.0 or sys.gear_down or ap.athr_on:
			return
		speed_helper_engaged = true
		ap.athr_on = true
		ap.spd_sel = minf(helper_cruise_kt, fm.flap_limit_kt(fm.flaps_deg) - 10.0)
		_helper_flaps = fm.flaps_deg
		_helper_landing = landing_phase
		ui.toast("Speed helper ON - it sets the thrust for you")
		_post_message("A/THR ON - SPEED HELPER", 0)
		return
	if not ap.athr_on:
		# Switched off with the A/THR button (moving the thrust lever is handled in on_throttle_moved).
		if not fm.on_ground and not _auto_retarded:
			speed_helper_off = true
		speed_helper_engaged = false
		return
	# Adjust the speed only when the situation changes (the coach / FCU can still set it).
	var lim := fm.flap_limit_kt(sys.flaps_deg_target) - 10.0
	if absf(sys.flaps_deg_target - _helper_flaps) > 0.5:
		_helper_flaps = sys.flaps_deg_target
		if sys.flaps_deg_target >= 29.0:
			ap.spd_sel = roundf(vapp)
		elif sys.flaps_deg_target < 0.5 and not landing_phase:
			ap.spd_sel = helper_cruise_kt
		else:
			ap.spd_sel = minf(ap.spd_sel, lim)
	if landing_phase and not _helper_landing:
		_helper_landing = true
		ap.spd_sel = minf(ap.spd_sel, minf(210.0, helper_cruise_kt))
	ap.spd_sel = minf(ap.spd_sel, minf(lim, fm.vmo_kt - 20.0))


## Steady stick (Beginner and Normal): like a fly-by-wire airliner, when the stick is let go
## the plane keeps flying the way it was going - level flight stays level, a climb stays a
## steady climb - and small bank angles level out. No more chasing the nose up and down.
var path_hold_active := false
var _hold_gamma := INF      # held flight-path angle, degrees
var _hold_alt := INF        # held altitude, ft (level flight)

func _path_hold() -> void:
	path_hold_active = false
	if assist_level == 2 or fm.on_ground or ap.ap_on or not monitor.took_off or fm.agl_ft < 50.0 \
			or fm.stalled or not GameState.settings.get("steady_stick", true):
		_hold_gamma = INF
		_hold_alt = INF
		return
	var hv := Vector2(fm.vel.x, fm.vel.z).length()
	var gamma := rad_to_deg(atan2(fm.vel.y, maxf(hv, 1.0)))
	if absf(ui.elevator) >= 0.05:
		_hold_gamma = INF
		_hold_alt = INF
	else:
		if _hold_gamma == INF:
			# Just let go: keep this climb/descent, or this height if nearly level.
			_hold_gamma = clampf(gamma, -6.0, 10.0)
			if absf(fm.vs_fpm) < 150.0:
				_hold_alt = fm.alt_ft
		# Level off by itself at the selected height (FCU ALT) when climbing or descending to it.
		if _hold_alt == INF and ap.alt_sel > 0.0 and absf(ap.alt_sel - fm.alt_ft) < 250.0:
			_hold_alt = ap.alt_sel
		var g_cmd := _hold_gamma
		if _hold_alt != INF:
			var vs_t := clampf((_hold_alt - fm.alt_ft) * 3.0, -900.0, 900.0)
			g_cmd = rad_to_deg(asin(clampf(vs_t / FlightModel.M_TO_FT / 60.0 / maxf(fm.tas, 30.0), -0.2, 0.2)))
		# Same climb-angle law as the autopilot (scripts/core/autopilot.gd), a little softer.
		var v := maxf(fm.tas, 30.0)
		var gam := asin(clampf(fm.vel.y / v, -0.9, 0.9))
		fm.elevator = clampf((deg_to_rad(g_cmd) - gam) * 14.0 - fm.q * 2.5, -0.6, 0.6)
		path_hold_active = true
	# Wings: small bank angles level out when the stick is centred sideways.
	if absf(ui.aileron) < 0.05 and absf(fm.roll_deg) < 6.0:
		fm.aileron = clampf(-fm.roll_deg * 0.06 - rad_to_deg(fm.p) * 0.03, -0.3, 0.3)


# ===================================================================== simple flying hints
## Hand-flying help for the coach. height_hint: 1 too low, -1 too high, 2 / -2 already
## correcting (climbing / descending back), 0 fine. turn_hint: 1 turn right, -1 turn left,
## 2 / -2 already turning the right way, 3 = pointing the right way but the wings are tilted.
var height_hint := 0
var turn_hint := 0
var _h_state := 0
var _t_state := 0

## The current lesson step wants the coach's live hand-flying hints.
var lesson_hand_hints: bool:
	get: return lesson != null and bool(lesson.current().get("coach_hints", false))

var hand_flying: bool:
	get: return not fm.on_ground and not ap.ap_on and monitor.took_off and fm.agl_ft > 400.0 and guidance_on


func _update_fly_hints() -> void:
	if not hand_flying or not guidance.valid or guidance.mode == "TAKEOFF":
		height_hint = 0
		turn_hint = 0
		_h_state = 0
		_t_state = 0
		return
	var appr := guidance.mode == "APPROACH"
	# Height.
	var err := -guidance.vertical_error_m * FlightModel.M_TO_FT if appr else ap.alt_sel - fm.alt_ft
	var on := 120.0 if appr else 300.0
	var off := 50.0 if appr else 120.0
	if absf(err) > on:
		_h_state = int(signf(err))
	elif absf(err) < off:
		_h_state = 0
	height_hint = _h_state
	if appr:
		if (_h_state == 1 and fm.vs_fpm > -200.0) or (_h_state == -1 and fm.vs_fpm < -1200.0):
			height_hint *= 2
	else:
		# "Correcting" only when the climb/descent is fast enough to get there in about a minute.
		var need := clampf(absf(err) * 0.8, 250.0, 800.0)
		if (_h_state == 1 and fm.vs_fpm > need) or (_h_state == -1 and fm.vs_fpm < -need):
			height_hint *= 2
	# Direction.
	if guidance.target_hdg < 0.0:
		turn_hint = 0
		return
	var herr := wrapf(guidance.target_hdg - fm.heading_deg, -180.0, 180.0)
	if absf(herr) > (8.0 if appr else 12.0):
		_t_state = int(signf(herr))
	elif absf(herr) < 4.0:
		_t_state = 0
	turn_hint = _t_state
	if _t_state != 0 and signf(fm.roll_deg) == signf(_t_state) and absf(fm.roll_deg) > 8.0:
		turn_hint *= 2
	elif _t_state == 0 and absf(fm.roll_deg) > 8.0:
		turn_hint = 3


## Plain words for the PFD command line: what the green guide wants right now.
func command_text() -> String:
	if not guidance_on or not guidance.valid or fm.on_ground or ap.ap_on or not monitor.took_off or guidance.mode == "TAKEOFF":
		return ""
	var parts := []
	var vs := guidance.vs_cmd_fpm
	var appr := guidance.mode == "APPROACH"
	if vs > 300.0:
		parts.append("CLIMB %d" % int(roundf(vs / 100.0) * 100.0))
	elif vs < -300.0:
		parts.append(("GLIDE DOWN %d" if appr else "GO DOWN %d") % int(roundf(-vs / 100.0) * 100.0))
	else:
		parts.append("HOLD HEIGHT")
	var b := guidance.bank_cmd
	if b > 5.0:
		parts.append("TURN RIGHT")
	elif b < -5.0:
		parts.append("TURN LEFT")
	else:
		parts.append("STRAIGHT")
	return "  ·  ".join(parts)


## Landing judgment on the approach: -1 too low, 0 on the glide path, 1 too high, 2 = not on approach.
var glide_state: int:
	get:
		if guidance.mode != "APPROACH" or fm.on_ground:
			return 2
		var e := guidance.vertical_error_m * FlightModel.M_TO_FT
		var tol := clampf(fm.agl_ft * 0.06, 25.0, 120.0)
		if e > tol:
			return 1
		if e < -tol:
			return -1
		return 0


## Stable-approach check (500 ft): "" when everything is right, otherwise what is wrong.
var unstable_reason: String:
	get:
		if fm.on_ground or not landing_phase:
			return ""
		if not sys.gear_down:
			return "the wheels are not down"
		if sys.flaps_lever < 3:
			return "flaps are not set for landing"
		if fm.ias_kt > vapp + 20.0:
			return "too fast"
		if fm.ias_kt < vapp - 8.0:
			return "too slow"
		if guidance.mode == "APPROACH" and absf(guidance.vertical_error_m * FlightModel.M_TO_FT) > 120.0:
			return "too high" if guidance.vertical_error_m > 0.0 else "too low"
		return ""

var unstable_fix: String:
	get:
		match unstable_reason:
			"the wheels are not down": return "Tap GEAR now."
			"flaps are not set for landing": return "Drag FLAPS down to 30."
			"too fast": return "Slide THRUST down a little."
			"too slow": return "Slide THRUST up a little."
			"too high": return "Move the handle into the green ring to go down a bit faster."
			"too low": return "Move the handle into the green ring to level off a little."
		return ""


## Distance (km) until it is time to start going down; 0 once the descent has started.
var tod_km: float:
	get:
		if route.is_empty() or not monitor.took_off or landing_phase:
			return 0.0
		var tod_m: float = (maxf(fm.alt_ft - 3000.0, 0.0) / 1000.0 * 3.0 + 10.0) * 1852.0
		return maxf(0.0, (dist_to_go_m - tod_m) / 1000.0)


## Seconds until the descent starts, at the current ground speed.
func eta_tod() -> float:
	return tod_km * 1000.0 / maxf(fm.gs_kt / FlightModel.MS_TO_KT, 30.0)


## One plain line: where we are in the trip.
func trip_text() -> String:
	if mode == "lesson" or route.is_empty() or dest.is_empty():
		return ""
	var km := dist_to_go_m / 1000.0
	if fm.on_ground and not monitor.took_off:
		return ""
	if fm.on_ground:
		return "Landed at %s - well done!" % dest.name if landed else ""
	if landing_phase:
		if guidance.mode == "APPROACH":
			return "LANDING  ·  follow the green rings to runway %s  ·  %.0f km to go" % [dest.runway_name, km]
		return "GOING DOWN  ·  %.0f km to %s  ·  target height %d ft" % [km, dest.name, int(ap.alt_sel)]
	var tk := tod_km
	var phase := "CLIMB" if fm.alt_ft < atc.cruise_fl * 100.0 - 400.0 and fm.vs_fpm > 300.0 else "CRUISE"
	return "%s  ·  %.0f km to %s  ·  start going down in %.0f km" % [phase, km, dest.name, tk]


const PHASES := ["TAKEOFF", "CLIMB", "JOIN ROUTE", "CRUISE", "GO DOWN", "LINE UP", "GLIDE", "LAND"]
var _last_phase := ""


## One goal at a time: {idx, name, goal} for the mission phase card ({} outside missions/free flight).
func phase_goal() -> Dictionary:
	if mode == "lesson" or route.is_empty() or dest.is_empty() or landed:
		return {}
	var i := 0
	var goal := ""
	var side := "RIGHT" if xtk_m > 0.0 else "LEFT"
	if fm.on_ground and not monitor.took_off:
		i = 0
		goal = "Take off: full thrust, lift the nose at %d kt" % int(vr)
	elif fm.on_ground:
		i = 7
		goal = "Slow down: reverse thrust and brakes"
	elif not landing_phase:
		var cruise_ft := atc.cruise_fl * 100.0
		if fm.agl_ft < 1500.0 and fm.vs_fpm > 0.0:
			i = 0
			goal = "Climb straight ahead, wheels up, then flaps up"
		elif absf(xtk_m) > 1500.0:
			i = 2
			goal = "Turn onto the pink line - %.1f km %s of it" % [absf(xtk_m) / 1000.0, side]
		elif tod_km <= 0.0 and fm.vs_fpm < -300.0:
			i = 4
			goal = "Go down to %d ft - %d now" % [int(ap.alt_sel), int(round(fm.alt_ft / 10.0) * 10)]
		elif fm.alt_ft < cruise_ft - 400.0:
			i = 1
			goal = "Climb to %d ft - %d now" % [int(cruise_ft), int(round(fm.alt_ft / 10.0) * 10)]
		else:
			i = 3
			goal = "Fly the pink line - start going down in %.0f km" % tod_km
	elif guidance.mode != "APPROACH":
		i = 4
		goal = "Go down to %d ft - %d now" % [int(ap.alt_sel), int(round(fm.alt_ft / 10.0) * 10)]
	elif absf(loc_dev) > 0.6 and fm.agl_ft > 1000.0:
		i = 5
		goal = "Line up with runway %s - turn %s" % [dest.runway_name, "LEFT" if loc_dev > 0.0 else "RIGHT"]
	elif fm.agl_ft > 60.0:
		i = 6
		goal = ["Follow the glide path - TOO LOW, less down", "Follow the glide path - ON PATH",
			"Follow the glide path - TOO HIGH, more down", "Follow the glide path"][clampi(glide_state + 1, 0, 3)]
	else:
		i = 7
		goal = "Flare: lift the nose a little, thrust to idle"
	return {"idx": i, "name": PHASES[i], "goal": goal}


## Phase card text; toasts "Next: ..." when the phase moves on.
func phase_text() -> String:
	var g := phase_goal()
	var n := PHASES.size()
	var names: Array = PHASES
	if g.is_empty():
		g = after_landing_goal()
		n = AFTER_PHASES.size()
		names = AFTER_PHASES
	if g.is_empty():
		return trip_text()
	if g.name != _last_phase:
		if _last_phase != "" and ui:
			ui.toast("Next: " + g.goal.get_slice(" - ", 0))
		_last_phase = g.name
	var chips := ""
	for k in n:
		chips += ("[%s]" % names[k]) if k == g.idx else ("●" if k < g.idx else "○")
		chips += " "
	return "%s\n%d/%d  %s" % [chips.strip_edges(), int(g.idx) + 1, n, g.goal]


# ===================================================================== coach & hand hints
var coach_on: bool:
	get: return GameState.settings.get("coach", true)


## Per-frame: choose what to show (recovery > lesson step > coach step), drive hand hints.
func _update_help(delta: float) -> void:
	if finished or replay.playing:
		ui.hand.stop()
		return
	if not coach_on:
		ui.yoke.alarm = false
		ui.set_doit(false)
		if mode != "lesson" and not _brief_open and ui.instructor.visible and _help_key.begins_with("c:"):
			ui.hide_instruction()
			ui.set_live_highlight("")
			_help_key = ""
		return
	if not _brief_open:
		coach.update(delta)
	var cur: Dictionary = coach.current
	var step := {}
	var key := ""
	if coach.is_recovery():
		step = cur
		key = "c:" + str(cur.id)
	elif lesson and lesson_hand_hints and not cur.is_empty():
		# Hand-flying lesson step: show the live height / direction hint, keep the step's timer.
		step = cur.duplicate()
		step["eta"] = lesson.current().get("eta", "")
		key = "c:" + str(cur.id)
	elif lesson:
		step = lesson.current()
		key = "l:%d" % lesson.index
	elif not _brief_open and not cur.is_empty():
		step = cur
		key = "c:" + str(cur.id)
	if key != _help_key:
		_show_help_step(key, step)
	ui.yoke.alarm = coach.is_recovery() and str(step.get("highlight", "")) == "yoke"
	_auto_close_panels(step)
	# Hand demonstration when the player hesitates.
	_help_idle += delta
	_help_since_demo += delta
	_update_timer(step)
	_update_check(step, delta)
	var rg := _recovery_ghost(step)
	ui.yoke.live = false
	if step.get("kind", "") != "recover":
		var st := _stick_target()
		if st != Vector2.INF:
			rg = st
			ui.yoke.live = true
	ui.yoke.ghost = rg
	ui.yoke.steady = path_hold_active
	ui.yoke.easy = easy_active
	ui.yoke.easy_vs = easy_vs_cmd
	ui.yoke.easy_bank = easy_bank_cmd
	_update_lever_targets(step)
	if step.is_empty() or not GameState.settings.get("hand_hints", true) or ui.browse_index >= 0:
		return
	var gest := hand_gesture_for(step)
	var urgent: bool = step.get("kind", "") == "recover"
	# Out of control: show the fix straight away and keep showing it until recovered.
	var delay: float = 0.0 if urgent else float(GameState.settings.get("hint_delay", 2.0))
	if step.get("lesson", false):
		delay = 1.0
	# The hand shows each new move ONCE (once per control: opening a panel, then the switch in it).
	# After that the green marks stay on: the ring on the stick pad and the mark on the levers.
	if not gest.is_empty() and _help_idle >= delay and not ui.hand.playing:
		var tgt: Control = ui.highlight_target(str(step.get("highlight", "")))
		if tgt and not _demo_targets.has(tgt.get_instance_id()):
			# Inside a closed panel, first show the tap that opens it.
			if tgt != ui.controls.get(str(step.get("highlight", ""))) and tgt is TouchButton:
				gest = {"type": "tap"}
			ui.hand.play(tgt, gest)
			_demo_targets[tgt.get_instance_id()] = true
			_help_since_demo = 0.0
			_help_demos += 1
	# Still stuck well after the demonstration: offer DO IT FOR ME.
	ui.set_doit(_help_demos >= 1 and _help_since_demo > HandHint.DURATION + 6.0 and _help_idle > delay + 8.0 and can_do_step(step))


var _eta_expr: Expression
var _eta_src := ""
var _eta_start := 0.0
var _eta_last := -1.0


## Wait timer: evaluates the step's "eta" (seconds to go) and shows a countdown bar.
func _update_timer(step: Dictionary) -> void:
	var src: String = str(step.get("eta", ""))
	if src == "":
		ui.set_timer(-1.0, 0.0)
		return
	if src != _eta_src:
		_eta_src = src
		_eta_expr = Expression.new()
		if _eta_expr.parse(src, ["s", "f", "w", "ap"]) != OK:
			_eta_expr = null
		_eta_start = 0.0
		_eta_last = -1.0
	if _eta_expr == null:
		return
	var v = _eta_expr.execute([sys, fm, self, ap], null, false)
	if _eta_expr.has_execute_failed() or typeof(v) not in [TYPE_FLOAT, TYPE_INT]:
		ui.set_timer(-1.0, 0.0)
		return
	var eta := float(v)
	if eta < 0.0:
		ui.set_timer(-1.0, 0.0)
		return
	# A countdown should never jump back up: keep it moving down smoothly.
	if _eta_last >= 0.0 and eta > _eta_last and not step.has("timer_label"):
		eta = _eta_last
	_eta_last = maxf(eta - get_physics_process_delta_time() * 0.0, 0.0)
	_eta_start = maxf(_eta_start, eta)
	ui.set_timer(eta, 1.0 - eta / maxf(_eta_start, 0.1), str(step.get("timer_label", "Wait")))


## Where the stick should go to recover (shown as a target ring on the stick pad).
func _recovery_ghost(step: Dictionary) -> Vector2:
	if str(step.get("highlight", "")) != "yoke":
		return Vector2.INF
	# Screen y on the stick pad: down = nose up (unless pitch is inverted).
	var py := -1.0 if GameState.settings.get("invert_pitch", false) else 1.0
	if step.get("kind", "") != "recover":
		# Hand-flying hints: a small nudge in the right direction.
		var d := str(step.get("gesture", {}).get("dir", ""))
		match d:
			"nose_up": return Vector2(0, 0.3 * py)
			"nose_down": return Vector2(0, -0.3 * py)
			"turn": return Vector2(0.35 * signf(turn_hint), 0)
			"level": return Vector2(-0.3 * signf(fm.roll_deg), 0)
		return Vector2.INF
	var g := Vector2.ZERO
	g.x = clampf(-fm.roll_deg / 60.0, -0.8, 0.8) if absf(fm.roll_deg) > 10.0 else 0.0
	var pitch_err := 3.0 - fm.pitch_deg
	if fm.stall_warning:
		pitch_err = -6.0
	g.y = clampf(pitch_err / 25.0, -0.7, 0.7) * py
	return g


## Live green ring on the stick pad: where to hold the handle right now to follow the green
## path (flight director). In the middle = on the path, let go. INF = no ring.
func _stick_target() -> Vector2:
	if not guidance.valid or not guidance_on or ap.ap_on or not GameState.settings.get("coach", true):
		return Vector2.INF
	var rotating: bool = fm.on_ground and guidance.mode == "TAKEOFF" and fm.ias_kt >= vr - 3.0
	if not (hand_flying or rotating or (not fm.on_ground and fm.agl_ft > 20.0 and not ap.ap_on and monitor.took_off)):
		return Vector2.INF
	var py := -1.0 if GameState.settings.get("invert_pitch", false) else 1.0
	if easy_active and not fm.on_ground:
		# Easy stick: the ring shows the COMMAND (how fast to climb / how much to bank), not the
		# error, so it stays still while the handle moves to it. Middle = let go.
		var vs := guidance.vs_cmd_fpm
		var appr := sys.gear_down and fm.flaps_deg > 10.0
		if not appr and absf(vs) < 250.0:
			vs = 0.0
		var bank := guidance.bank_cmd
		if absf(bank) < 4.0:
			bank = 0.0
		return Vector2(_unshape(bank / EASY_BANK), _unshape(vs / EASY_VS_FPM) * py)
	var e := clampf((guidance.fd_pitch - fm.pitch_deg) * 0.12 - rad_to_deg(fm.q) * 0.04, -0.7, 0.7)
	var a := clampf((guidance.fd_roll - fm.roll_deg) * 0.04 - rad_to_deg(fm.p) * 0.02, -0.7, 0.7)
	if fm.on_ground:
		a = 0.0
	return Vector2(_unshape(a), _unshape(e) * py)


## Inverse of the stick pad's response curve (YokePad._shape and its sensitivity): where to hold
## the handle to get a wanted output.
static func _unshape(v: float) -> float:
	var sens := maxf(float(GameState.settings.get("sensitivity", 1.0)), 0.2)
	var x := clampf(absf(v) / sens, 0.0, 1.0)
	if x < 0.01:
		return 0.0
	var a := (-0.45 + sqrt(0.2025 + 2.2 * x)) / 1.1
	return signf(v) * clampf(0.04 + 0.96 * a, 0.0, 0.9)


## Green "go here" mark on the THRUST / FLAPS / STEER levers for the current step.
func _update_lever_targets(step: Dictionary) -> void:
	var h := str(step.get("highlight", ""))
	for k in ["throttle", "flaps", "rudder", "speedbrake"]:
		var lv = ui.controls.get(k)
		if lv is Lever:
			var t := -INF
			if k == h:
				if step.has("target") and str(step.target).begins_with("spd:"):
					t = thrust_mark_for(s4_speed(str(step.target).get_slice(":", 1)))
				elif step.has("target"):
					t = float(step.target)
				elif str(step.get("gesture", {}).get("dir", "")) == "steer":
					t = 0.5 * steer_hint
			(lv as Lever).target = t


## How far to drag for a recovery: more when further from level.
func _recovery_amount(step: Dictionary) -> float:
	var d: String = str(step.get("gesture", {}).get("dir", ""))
	if d == "left" or d == "right":
		return clampf(absf(fm.roll_deg) / 60.0, 0.35, 1.0)
	return clampf(absf(fm.pitch_deg - 3.0) / 25.0, 0.35, 1.0)


func _show_help_step(key: String, step: Dictionary) -> void:
	var was_recovery := _shown_recovery
	# "Done" tick when the previous step was completed (not just replaced by something urgent).
	if not _help_step.is_empty() and _help_step.get("kind", "step") in ["step", ""] and str(_help_step.get("cond", _help_step.get("when", ""))) != "":
		var prev_done := false
		if _help_key.begins_with("c:") and _help_step.has("_expr"):
			prev_done = not coach._true(_help_step)
		elif _help_key.begins_with("l:"):
			prev_done = not key.begins_with("c:")
		if prev_done:
			ui.done_tick()
			audio.chime("click")
	_help_key = key
	_help_step = step
	if _help.has("spd_hold") and not str(step.get("do", "")).begins_with("spd_hold"):
		_help.erase("spd_hold")   # a new step: stop flying the thrust lever for the player
	_help_idle = 0.0
	_help_since_demo = 99.0
	_help_demos = 0
	_demo_targets.clear()
	ui.hand.stop()
	ui.set_doit(false)
	# Any coach step shown over a lesson step: put the lesson step back afterwards.
	_shown_recovery = key.begins_with("c:") and (step.get("kind", "") == "recover" or lesson != null)
	if key.begins_with("l:"):
		if was_recovery:
			_on_lesson_step(lesson.index, step)   # put the lesson step back after a recovery
		return
	if step.is_empty():
		if mode != "lesson":
			ui.hide_instruction()
			ui.set_live_highlight("")
		return
	var tokens := lesson_tokens()
	tokens["steer"] = "RIGHT" if steer_hint > 0 else "LEFT"
	var text := LessonRunner.format_text(str(step.text), tokens)
	if step.kind == "recover":
		text = "[color=#ff8a7a][b]%s[/b][/color]" % text
		_vibrate(120)
		audio.chime("caution")
	var header := "COACH" if mode != "lesson" or step.kind == "recover" else "FLIGHT INSTRUCTOR"
	var tokens2 := tokens
	tokens2["traffic"] = traffic.blocking_name(origin.code) if traffic else "Another plane"
	text = LessonRunner.format_text(text, tokens2)
	ui.show_instruction("", text, 0, 0, false, str(step.get("why", "")), header, step.kind == "recover", str(step.get("highlight", "")))


## The hand gesture for a step: explicit "gesture", otherwise derived from the control type.
func hand_gesture_for(step: Dictionary) -> Dictionary:
	var h: String = step.get("highlight", "")
	if h == "" or h in ["pfd", "nd", "ewd"]:
		return {}
	var g: Dictionary = step.get("gesture", {}).duplicate()
	if g.is_empty():
		var c: Control = ui.controls.get(h)
		if c is TouchButton:
			g = {"type": "hold" if (c as TouchButton).style == "hold" else "tap"}
		elif c is YokePad:
			g = {"type": "drag", "dir": "down"}
			# A green ring on the stick pad: show the move towards the ring, never the opposite way.
			var gh: Vector2 = ui.yoke.ghost
			if ui.yoke.live and gh != Vector2.INF:
				if gh.length() < 0.08:
					return {}   # ring in the middle: let go
				g["dir"] = ("up" if gh.y < 0.0 else "down") if absf(gh.y) >= absf(gh.x) else ("left" if gh.x < 0.0 else "right")
		elif c is Lever:
			g = {"type": "drag", "dir": ("right" if (c as Lever).horizontal else "up")}
		else:
			g = {"type": "tap"}
	# The stick hand moves as far as the green ring is (the ring is the real target).
	if h == "yoke" and g.get("type", "") == "drag" and ui.yoke.live and ui.yoke.ghost != Vector2.INF and ui.yoke.ghost.length() >= 0.08:
		g["amount"] = clampf(ui.yoke.ghost.length(), 0.15, 1.0)
	if g.get("dir", "") == "steer":
		g["dir"] = "right" if steer_hint > 0 else "left"
	# Live directions for hand-flying hints.
	var inv: bool = GameState.settings.get("invert_pitch", false)
	# Lesson texts say "drag the stick DOWN/UP" for the normal setting: flip the hand too.
	if inv and h == "yoke" and step.get("gesture", {}).has("dir"):
		match str(g.get("dir", "")):
			"up": g["dir"] = "nose_down"
			"down": g["dir"] = "nose_up"
	match str(g.get("dir", "")):
		"nose_up": g["dir"] = "up" if inv else "down"
		"nose_down": g["dir"] = "down" if inv else "up"
		"turn": g["dir"] = "right" if turn_hint > 0 else "left"
		"level": g["dir"] = "right" if fm.roll_deg < 0.0 else "left"
	if step.get("kind", "") == "recover" and h == "yoke":
		g["amount"] = _recovery_amount(step)
	return g


func can_do_step(step: Dictionary) -> bool:
	if step.has("do"):
		return true
	var c: Control = ui.controls.get(str(step.get("highlight", "")))
	return c is TouchButton


## "Do it for me": performs the step on screen (presses the button / flies the move).
func coach_do_current() -> void:
	var step := _help_step
	if step.is_empty():
		return
	ui.hand.stop()
	ui.set_doit(false)
	# Keep DO IT FOR ME available: steps that need more than one action (tap twice, keep
	# taxiing) offer it again after a short wait if the step is still not done.
	_help_demos = maxi(_help_demos, 1)
	_help_since_demo = 0.0
	_help_idle = 0.0
	if step.has("do"):
		coach_do(str(step.do))
	else:
		var c: Control = ui.controls.get(str(step.get("highlight", "")))
		if c is TouchButton:
			var b: TouchButton = c
			if b.style == "hold":
				coach_do("brake")
			else:
				b.pressed.emit()
	audio.chime("click")


## A speed for flap setting `idx` on this plane: the usual airliner number, but always
## safely below the plane's flap limit (the Prop 72 flies slower than the jets).
func _flap_spd(idx: int, usual: float) -> float:
	return roundf(minf(usual, fm.flap_limit_kt(FlightModel.flap_detent_deg(idx)) - 12.0))


func coach_do(action: String) -> void:
	var arg := action.get_slice(":", 1)
	match action.get_slice(":", 0):
		"throttle_idle":
			ap.athr_on = false
			sys.reverse = false
			sys.throttle = 0.0
		"toga":
			ap.athr_on = false
			sys.throttle = 1.0
			_help.erase("flare")
			_help.erase("taxi")
			_help.erase("lineup")
		"new_circuit":
			# Far too high on final: a fresh circuit down to circuit height, speed helper on.
			_go_around_route()
			ap.back_to_nav()
			speed_helper_off = false
			if sys.throttle > 0.9:
				sys.throttle = 0.6
		"climb_thrust":
			ap.athr_on = false
			sys.throttle = 0.82
		"thrust_up_safe":
			# Too slow with the thrust back: on the approach let autothrust hold the approach
			# speed; otherwise climb thrust.
			if landing_phase and not go_around_active:
				speed_helper_off = false
				ap.athr_on = true
				ap.spd_sel = appr_kt
			else:
				ap.athr_on = false
				sys.throttle = 0.82
		"eng_out_climb":
			# One engine out: full power on the good one, pitch for V2 + 10, wings level.
			ap.athr_on = false
			sys.throttle = 1.0
			_help["v2climb"] = 8.0
		"eng_fuel_on":
			for i in 2:
				if sys.engines[i].state == AircraftSystems.Eng.OFF:
					sys.engines[i].fuel = true
		"thrust_low":
			ap.athr_on = false
			sys.reverse = false
			sys.throttle = 0.0
		"brake":
			_help["brake"] = 3.0
		"keep_straight":
			_help["straight"] = 5.0
		"spdbrk_out":
			sys.speedbrake = 0.5
		"spdbrk_in":
			sys.speedbrake = 0.0
		"slow_down":
			ap.athr_on = false
			sys.reverse = false
			sys.throttle = 0.0
			_help["brake"] = 5.0
		"taxi":
			_help["taxi"] = 6.0
		"lineup":
			sys.parking_brake = false
			if not _help.has("lineup"):
				_lineup_i = 0
			_help["lineup"] = 30.0
		"recover":
			_help["recover"] = 4.0
		"rotate":
			_help["rotate"] = 6.0
		"flare":
			ap.disengage()
			# Above the flare height keep flying the glide path (and the speed); idle and flare at 40 ft.
			if fm.agl_ft < flare_ft():
				ap.athr_on = false
				sys.throttle = 0.0
			_help["flare"] = 8.0 + maxf(0.0, fm.agl_ft - flare_ft()) / 10.0
		"fly":
			_help["fly"] = 6.0
		"pull":
			_help["pull"] = 2.0
		"tcas":
			ap.disengage()
			_help["tcas"] = 6.0
		"atc":
			atc.request()
		"simrate":
			if fm.on_ground or fm.agl_ft > 1500.0:
				sim_rate = 4
		"gear_up":
			if not fm.on_ground:
				sys.gear_down = false
		"gear_down":
			sys.gear_down = true
		"flaps5":
			sys.flaps_lever = 2
		"flaps0":
			sys.flaps_lever = 0
			if ap.athr_on:
				ap.spd_sel = minf(250.0, fm.vmo_kt - 20.0)
		"flaps_next":
			sys.flaps_lever = mini(4, sys.flaps_lever + 1)
		"flaps_next_down":
			sys.flaps_lever = maxi(0, sys.flaps_lever - 1)
		"flaps1_spd200":
			sys.flaps_lever = maxi(sys.flaps_lever, 1)
			ap.spd_sel = minf(ap.spd_sel, _flap_spd(1, 200.0))
		"flaps5_spd180":
			sys.flaps_lever = maxi(sys.flaps_lever, 2)
			ap.spd_sel = minf(ap.spd_sel, _flap_spd(2, 180.0))
		"flaps_full_vapp":
			# Landing speed, and as much flap as the speed allows right now (full flap once slow enough;
			# DO IT FOR ME offers it again if the step is not done yet).
			ap.spd_sel = roundf(vapp)
			var fl := sys.flaps_lever
			while fl < 4 and fm.ias_kt < fm.flap_limit_kt(FlightModel.flap_detent_deg(fl + 1)) - 3.0:
				fl += 1
			sys.flaps_lever = fl
		"ap_on":
			ap.alt_sel = maxf(roundf(fm.alt_ft / 1000.0) * 1000.0, atc.cruise_fl * 100.0) if not landing_phase else 3000.0
			ap.spd_sel = 250.0 if sys.flaps_lever == 0 else 200.0
			ap.athr_on = true
			ap.lateral_mode = "NAV"
			ap.engage(fm)
			ap.lateral_mode = "NAV"
		"athr_on":
			ap.athr_on = true
			if ap.spd_sel < 120:
				ap.spd_sel = roundf(fm.ias_kt)
		"nav_on":
			ap.lateral_mode = "NAV"
		"ap_off":
			ap.disengage()
			audio.chime("ap_off")
		"alt3000":
			ap.alt_sel = 3000
		"appr":
			ap.appr_armed = true
		"spd180":
			ap.spd_sel = _flap_spd(2, 180.0)
		"spd_appr":
			ap.spd_sel = appr_kt
		"spd_vapp":
			ap.spd_sel = roundf(vapp)
		"set_alt":
			ap.alt_sel = float(arg)
		"set_spd":
			ap.spd_sel = float(arg)
		"set_spd_flap":
			# The usual flap speed for this plane (200 kt for flaps 1, 180 for flaps 2, lower on the Prop 72).
			var fi := int(arg)
			ap.spd_sel = minf(ap.spd_sel, _flap_spd(fi, 200.0 if fi <= 1 else 180.0))
		"set_hdg":
			ap.hdg_sel = float(arg)
		"rev_on":
			if fm.on_ground:
				sys.reverse = true
				sys.rev_amount = 0.85
				sys.throttle = 0.0
				ap.athr_on = false
		"rev_off":
			sys.reverse = false
			sys.throttle = 0.0
		"pbrake_on":
			sys.parking_brake = true
		"apu_master_on":
			sys.battery = true
			sys.apu_master = true
		"apu_start":
			sys.battery = true
			sys.apu_master = true
			sys.apu_start = true
		"eng_off":
			sys.engines[int(arg)].fuel = false
		"beacon_off":
			sys.beacon = false
		"belts_off":
			if sys.seatbelt_sign:
				toggle_seatbelts()
		"pumps_off":
			sys.fuel_pumps = false
		"light_off":
			match arg:
				"taxi": sys.taxi_lights = false
				"land": sys.landing_lights = false
				"strobe": sys.strobe = false
				"nav": sys.nav_lights = false
		"xpdr_off":
			sys.transponder = false
		"apu_off":
			sys.apu_master = false
		"battery_off":
			sys.battery = false
		"tap":
			var c: Control = ui.controls.get(arg)
			if c is TouchButton:
				(c as TouchButton).pressed.emit()
		"spd_hold":
			# Fly the thrust lever to a speed for a while (Speed Control lesson).
			ap.athr_on = false
			_spd_hold_kt = s4_speed(arg)
			_help["spd_hold"] = 30.0


## Runs the active "do it for me" helpers: they briefly fly or drive the aircraft.
const FLARE_FT := 40.0   # DO IT FOR ME flare: thrust to idle and round out below this height
var _flare_latched := false


## Height to start the DO IT FOR ME flare: 40 ft, higher when coming down fast (about 4.5 s
## before the wheels would touch), so a steep final still gets a gentle touchdown.
func flare_ft() -> float:
	return maxf(FLARE_FT, -minf(fm.vs_fpm, 0.0) / 60.0 * 4.5)
var _spd_hold_kt := 0.0

func _coach_assist(dt: float) -> void:
	if _help.is_empty():
		return
	for k in _help.keys():
		_help[k] -= dt
		if _help[k] <= 0.0:
			_help.erase(k)
	# The player taking the stick cancels flying help.
	if absf(ui.elevator) > 0.35 or absf(ui.aileron) > 0.35:
		for k in ["recover", "rotate", "fly", "flare"]:
			_help.erase(k)
	var level := clampf(-fm.roll_deg * 0.05 - rad_to_deg(fm.p) * 0.02, -0.6, 0.6)
	if _help.has("brake"):
		fm.brake = 1.0
	# Keep straight on the runway (also while the rotate help lifts off: an engine may have failed).
	if fm.on_ground and (_help.has("straight") or (_help.has("rotate") and on_runway and absf(ui.rudder) < 0.08)):
		var hdg_err := wrapf(fm.heading_deg - rwy_hdg, -180.0, 180.0)
		fm.rudder = clampf(-runway_cross * 0.03 - hdg_err * 0.12, -1.0, 1.0)
	if _help.has("taxi") or _help.has("lineup"):
		_auto_taxi(_help.has("lineup"))
	if _help.has("recover"):
		var tgt := 3.0
		if fm.stall_warning:
			tgt = -3.0
			sys.throttle = 1.0
		elif fm.ias_kt > 320.0:
			sys.throttle = 0.0
		fm.aileron = level
		fm.elevator = clampf((tgt - fm.pitch_deg) * 0.1 - rad_to_deg(fm.q) * 0.05, -0.6, 0.6)
	if _help.has("rotate"):
		fm.elevator = clampf((rotate_pitch - fm.pitch_deg) * 0.12 - rad_to_deg(fm.q) * 0.05, -0.2, 0.7)
	if _help.has("fly") and guidance.valid and not fm.on_ground:
		fm.elevator = clampf((guidance.fd_pitch - fm.pitch_deg) * 0.12 - rad_to_deg(fm.q) * 0.05, -0.6, 0.6)
		fm.aileron = clampf((guidance.fd_roll - fm.roll_deg) * 0.05, -0.6, 0.6)
	if not _help.has("flare") or fm.on_ground:
		_flare_latched = false
	if _help.has("flare"):
		if fm.on_ground:
			_help.erase("flare")
			_help["straight"] = 6.0   # then keep it on the centre line (a crabbed touchdown in a crosswind)
		elif not _flare_latched and fm.agl_ft > flare_ft() and guidance.valid:
			fm.elevator = clampf((guidance.fd_pitch - fm.pitch_deg) * 0.12 - rad_to_deg(fm.q) * 0.05, -0.6, 0.6)
			fm.aileron = clampf((guidance.fd_roll - fm.roll_deg) * 0.05, -0.6, 0.6)
		else:
			_flare_latched = true
			if ap.athr_on or sys.throttle > 0.0:
				ap.athr_on = false
				sys.throttle = 0.0
			fm.aileron = clampf((guidance.fd_roll - fm.roll_deg) * 0.05, -0.4, 0.4) if guidance.valid else level
			fm.elevator = clampf((-150.0 - fm.vs_fpm) / 600.0, -0.3, 0.8)
	if _help.has("spd_hold"):
		var want_t := sys.throttle + (_spd_hold_kt - (fm.ias_kt + speed_trend_kt * 10.0)) * 0.004
		sys.throttle = clampf(move_toward(sys.throttle, want_t, 0.3 * dt), 0.0, 1.0)
	if _help.has("v2climb") and not fm.on_ground:
		# Pitch for speed: faster than V2 + 10 -> climb more, slower -> lower the nose.
		var want_vs := clampf((fm.ias_kt - (v2 + 10.0)) * 80.0, -200.0, 1500.0)
		fm.elevator = clampf((want_vs - fm.vs_fpm) / 2500.0 - rad_to_deg(fm.q) * 0.05, -0.4, 0.6)
		fm.aileron = clampf((guidance.fd_roll - fm.roll_deg) * 0.05, -0.5, 0.5) if guidance.valid and fm.agl_ft > 400.0 else clampf(-fm.roll_deg * 0.05, -0.5, 0.5)
	if _help.has("pull"):
		fm.elevator = 0.7
	if _help.has("tcas"):
		# TCAS resolution: a firm climb (or descent) of about 1500 ft/min, wings level.
		var want := 1500.0 if tcas == "CLIMB" else -1500.0
		fm.aileron = level
		fm.elevator = clampf((want - fm.vs_fpm) / 2500.0, -0.5, 0.7)
		if tcas == "CLIMB":
			sys.throttle = maxf(sys.throttle, 0.9)


## Drives along the taxi route (or onto the runway centre line) at a gentle speed.
func _auto_taxi(lineup: bool) -> void:
	if not fm.on_ground:
		_help.erase("taxi")
		_help.erase("lineup")
		return
	var pts := _steer_path(lineup)
	if pts.is_empty():
		_help.erase("taxi")
		_help.erase("lineup")
		return
	if sys.throttle > 0.7 or (not lineup and landed and at_gate and (sys.parking_brake or pts.size() == 1 and fm.gs_kt < 1.0 and Vector2(pts[0].x - fm.pos.x, pts[0].z - fm.pos.z).length() < 10.0)):
		# Parked at the gate (or the player took over): stop driving, thrust to idle.
		_help.erase("taxi")
		_help.erase("lineup")
		if landed and at_gate:
			sys.throttle = 0.0
		return
	sys.parking_brake = false
	sys.reverse = false
	ap.athr_on = false
	var p: Vector3 = pts[0]
	var to := Vector2(p.x - fm.pos.x, p.z - fm.pos.z)
	var desired := fposmod(rad_to_deg(atan2(to.x, -to.y)), 360.0)
	# Hold the taxi line itself (long planes swing wide out of corners): steer back onto the segment.
	if not lineup and taxi_index > 0 and taxi_index <= taxi_route.size() - 1 and to.length() > 40.0:
		var a0: Vector3 = taxi_route[taxi_index - 1]
		var seg := Vector2(p.x - a0.x, p.z - a0.z)
		if seg.length() > 30.0:
			var sd := seg.normalized()
			var rel := Vector2(fm.pos.x - a0.x, fm.pos.z - a0.z)
			var off := rel.x * sd.y - rel.y * sd.x
			var seg_hdg := fposmod(rad_to_deg(atan2(sd.x, -sd.y)), 360.0)
			desired = fposmod(seg_hdg + clampf(off * 2.5, -30.0, 30.0), 360.0)
	elif lineup and pts.size() == 1:
		# Final line-up: steer onto the runway centre line (runway x axis, z = 0).
		var r0: Vector3 = origin_ap.to_global(Vector3(-3000, 0, 0))
		var r1: Vector3 = origin_ap.to_global(Vector3(3000, 0, 0))
		var rd := Vector2(r1.x - r0.x, r1.z - r0.z).normalized()
		var rr := Vector2(fm.pos.x - r0.x, fm.pos.z - r0.z)
		var roff := rr.x * rd.y - rr.y * rd.x
		desired = fposmod(rad_to_deg(atan2(rd.x, -rd.y)) + clampf(roff * 3.0, -25.0, 25.0), 360.0)
	var err := wrapf(desired - fm.heading_deg, -180.0, 180.0)
	fm.rudder = clampf(err * 0.04, -1.0, 1.0)
	var last := pts.size() == 1
	var target_kt := 24.0
	# Slow down well before each turn (and the end), then speed up on the straights.
	if absf(err) > 25.0 or (last and to.length() < 70.0):
		target_kt = 8.0
	elif to.length() < 110.0:
		target_kt = lerpf(9.0, 24.0, clampf((to.length() - 30.0) / 80.0, 0.0, 1.0))
	if last and to.length() < 8.0 and not lineup:
		target_kt = 0.0
	if lineup and last:
		target_kt = 15.0
	if not lineup and at_hold_point and atc.state == ATC.S.TAXI:
		target_kt = 0.0
	# Queue: stop well behind the plane in front.
	if traffic_ahead_m < 110.0 and OS.get_environment("SKY_DEBUG") != "" and randf() < 0.01:
		print("DBG AHEAD %.0f %s :: %s" % [traffic_ahead_m, traffic_ahead_name, traffic.debug_dump(dest.code if landed else origin.code)])
	if traffic_ahead_m < 110.0:
		target_kt = 0.0 if traffic_ahead_m < 85.0 else minf(target_kt, 6.0)
	if fm.gs_kt < target_kt - 2.0:
		sys.throttle = 0.32
	else:
		sys.throttle = 0.0
	if fm.gs_kt > target_kt + 2.0:
		fm.brake = maxf(fm.brake, clampf((fm.gs_kt - target_kt) * 0.15, 0.3, 1.0))
	if target_kt == 0.0:
		fm.brake = 1.0
		if fm.gs_kt < 0.5:
			_help.erase("taxi")
			_help.erase("lineup")
	if lineup and lined_up and absf(runway_position().cross_m) < 1.5 and absf(wrapf(fm.heading_deg - rwy_hdg, -180, 180)) < 1.5 and last:
		_help.erase("lineup")
		fm.rudder = 0.0


## Points still to drive: the taxi route, or the turn from the holding point onto the runway.
func _steer_path(lineup: bool) -> Array:
	if lineup or (atc.state == ATC.S.TAKEOFF and not lined_up and fm.ias_kt < 40.0):
		var pts := []
		var lx: float = origin_ap.to_local(fm.pos).x
		var hl: float = origin_ap.runway_length / 2.0   # the island strip is shorter than 3000 m
		for lp in [Vector3(-hl + 50.0, 0, 28), Vector3(-hl + 82.0, 0, 2), Vector3(maxf(lx + 160.0, -hl + 200.0), 0, 0)]:
			pts.append(origin_ap.to_global(lp))
		# Remember which line-up points have been reached (never turn back).
		while _lineup_i < pts.size() - 1 and Vector2(pts[_lineup_i].x - fm.pos.x, pts[_lineup_i].z - fm.pos.z).length() < 14.0:
			_lineup_i += 1
		# Already on the runway heading east: only the last point is left.
		if on_runway and absf(wrapf(fm.heading_deg - rwy_hdg, -180, 180)) < 45.0:
			_lineup_i = pts.size() - 1
		return pts.slice(_lineup_i)
	if taxi_route.is_empty():
		return []
	return taxi_route.slice(taxi_index)


## Close a panel that hides the windscreen while taxiing, unless the step needs it.
func _auto_close_panels(step: Dictionary) -> void:
	var p: String = ui.panel
	if p == "" or not fm.on_ground or fm.gs_kt < 8.0:
		return
	var need := {"overhead": "ovh.", "pedestal": "ped.", "fcu": "fcu.", "atc": "btn.atc", "checklist": "---"}
	if str(step.get("highlight", "")).begins_with(need.get(p, "---")):
		return
	ui.open_panel("")
	ui.toast("Panel closed so you can see outside")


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
			traffic.place_tug(fm, _push_t / 3.0)
			if _push_t >= 3.0:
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
			var ds := 3.2 * dt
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
			traffic.place_tug(fm, 1.0 - _push_t / 2.0)
			if _push_t >= 2.0:
				pushback_state = "done"
				traffic.tug.visible = false
				# Lessons teach the engine start next; don't let the plane creep away meanwhile.
				if mode == "lesson" and not sys.parking_brake:
					sys.parking_brake = true
					ui.toast("Ground crew: parking brake set for you")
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
	flight_log.trim(monitor.flight_time - seconds)
	if keep:
		monitor.penalize("rewind%d" % recorder.rewinds_used, "Used rewind", 2, true)
	if finished or crash_seq:
		finished = false
		get_tree().paused = false
		ui.hide_debrief()
	if crash_seq or crash_kind != "" or not effects.crash_nodes.is_empty():
		crash_seq = false
		crash_kind = ""
		crash_facts = {}
		Engine.time_scale = 1.0
		effects.clear_crash()
		camera.crash_orbit = false
		camera.impact_shake = 0.0
		camera.set_mode(_cam_before)
		ui.crash_flash_clear()
		for p in traffic.planes.duplicate():
			if p.phase == "wreck":
				traffic._remove(p)
	camera.reset_head()
	sim_rate = 1
	_messages.clear()
	# Forget what the assists and the coach were holding before the jump back in time.
	_hold_gamma = INF
	_hold_alt = INF
	_easy_alt = INF
	_help.clear()
	_help_key = "-"
	monitor.reset_callouts()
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


# ===================================================================== accidents
var crash_seq := false         # the few seconds of slow motion after an impact
var crash_facts := {}          # the aircraft state at the moment of impact
var _crash_t := 0.0
var _cam_before := "COCKPIT"
const CRASH_SEQ_S := 2.6       # sim seconds of the crash sequence (slow motion: ~6 s real)
static var _accidents := {}


func _on_crash(reason: String) -> void:
	if finished or crash_seq:
		return
	if crash_kind == "":
		crash_kind = classify_crash(reason)
	crash_facts = {
		"ias": fm.ias_kt, "vs": fm.vs_fpm, "agl": fm.agl_ft, "pitch": fm.pitch_deg, "bank": fm.roll_deg,
		"gear": "DOWN" if sys.gear_down else "UP", "flaps": FlightModel.flap_detent_deg(sys.flaps_lever),
		"thrust": int(sys.throttle * 100.0), "g": monitor.max_g, "time": monitor.flight_time,
		"rwy_km": fm.pos.distance_to(dest.threshold) / 1000.0 if not dest.is_empty() else 0.0,
	}
	flight_log.add_event(self, monitor.flight_time, "crash", reason)
	# The other plane in a collision stops where it is.
	for p in traffic.planes:
		if p.callsign in reason:
			p.phase = "wreck"
			p.speed = 0.0
	crash_seq = true
	_crash_t = 0.0
	_cam_before = camera.mode
	ap.disengage()
	ap.athr_on = false
	sys.throttle = 0.0
	sys.reverse = false
	for e in sys.engines:
		if e.state == AircraftSystems.Eng.RUNNING:
			e.state = AircraftSystems.Eng.FAILED
	effects.crash(fm.pos, crash_kind)
	audio.chime("impact")
	audio.chime("warning")
	_vibrate(800)
	ui.crash_flash(reason)
	help_stop()
	camera.set_mode("ORBIT")
	camera.orbit_dist = 95.0
	camera.orbit_pitch = deg_to_rad(16.0)
	camera.crash_orbit = true
	camera.impact_shake = 1.0
	Engine.time_scale = 0.45


func help_stop() -> void:
	_help.clear()
	ui.hand.stop()


## Slow motion after the impact: the wreck slides (or falls) to a stop, then the report opens.
func _crash_step(dt: float) -> void:
	_crash_t += dt
	var gh: float = fm.ground_height.call(fm.pos.x, fm.pos.z)
	if fm.pos.y > gh + fm.gear_height + 0.5:
		fm.vel += Vector3(0, -9.8, 0) * dt
		fm.vel *= 1.0 - 0.15 * dt
	else:
		fm.pos.y = gh + fm.gear_height
		fm.vel.y = 0.0
		fm.vel = fm.vel.move_toward(Vector3.ZERO, 28.0 * dt)
	fm.pos += fm.vel * dt
	visual.update_from(fm, sys, dt)
	effects.update_crash(dt)
	traffic.update(dt)
	if _crash_t >= CRASH_SEQ_S:
		Engine.time_scale = 1.0
		finish_flight(false)


static func classify_crash(reason: String) -> String:
	var r := reason.to_lower()
	if "mid-air" in r:
		return "midair"
	if "collided" in r:
		return "collision"
	if "gear-up" in r:
		return "belly"
	if "wingtip" in r:
		return "wingtip"
	if "water" in r:
		return "water"
	if "flew into" in r:
		return "terrain"
	if "ft/min" in r:
		return "hard"
	if "terrain" in r:
		return "terrain"
	return "terrain"


static func accident_info(kind: String) -> Dictionary:
	if _accidents.is_empty():
		var f := FileAccess.open("res://data/accidents.json", FileAccess.READ)
		if f:
			var d = JSON.parse_string(f.get_as_text())
			if d is Dictionary:
				_accidents = d
	return _accidents.get(kind, _accidents.get("terrain", {}))


## The accident report: what happened, the state at impact, the chain of events, why, and
## how to avoid it - plus the lesson to practise.
func accident_report() -> Dictionary:
	var kind := crash_kind
	if kind == "terrain" and not monitor.took_off:
		kind = "offpaved"
	var info := accident_info(kind)
	var chain := []
	var t_end: float = float(crash_facts.get("time", monitor.flight_time))
	# Snapshots before the impact.
	for back in [30.0, 15.0, 5.0]:
		var best: Dictionary = {}
		for smp in flight_log.samples:
			if float(smp.t) <= t_end - back:
				best = smp
		if not best.is_empty():
			chain.append({"t": -back, "text": "%d ft above ground, %d kt, %+d ft/min, bank %d°" % [int(best.agl), int(best.ias), int(roundf(float(best.vs) / 50.0) * 50), int(best.bank)]})
	for e in flight_log.events:
		if float(e.t) >= t_end - 60.0 and str(e.kind) not in ["liftoff", "crash"]:
			chain.append({"t": float(e.t) - t_end, "text": str(e.text)})
	chain.sort_custom(func(a, b): return float(a.t) < float(b.t))
	var lesson_id := str(info.get("lesson", ""))
	var lesson_title := ""
	for l in GameState.lessons:
		if l.id == lesson_id:
			lesson_title = str(l.title)
	return {"kind": kind, "title": str(info.get("title", "Accident")), "reason": monitor.crash_reason, "facts": crash_facts,
		"chain": chain.slice(maxi(0, chain.size() - 8)), "why": str(info.get("why", "")), "avoid": info.get("avoid", []),
		"lesson": lesson_id, "lesson_title": lesson_title, "case": "SC-%04d" % (absi(hash(str(Time.get_ticks_msec()))) % 10000)}


## Watch the last 20 seconds before the crash from outside.
func play_crash_replay() -> void:
	var n: int = recorder.poses.size()
	var clip: Array = recorder.poses.slice(maxi(0, n - int(20.0 / Recorder.POSE_INTERVAL)))
	ui.set_replay_mode(true)
	if not replay.start(clip, clip.size() - 1):
		ui.set_replay_mode(false)
		return
	if not replay.ended.is_connected(_on_replay_ended):
		replay.ended.connect(_on_replay_ended)


func _on_lesson_step(index: int, step: Dictionary) -> void:
	if step.has("on_start") and not _started_steps.has(index):
		_started_steps[index] = true
		for a in str(step.on_start).split(";"):
			coach_do(a.strip_edges())
	var text := LessonRunner.format_text(str(step.get("text", "")), lesson_tokens())
	ui.show_instruction(str(data.title), text, index + 1, lesson.steps.size(), lesson.needs_next_button(), str(step.get("why", "")), "FLIGHT INSTRUCTOR", false, str(step.get("highlight", "")))
	var say := str(step.get("say", ""))
	if say != "":
		audio.say(say)
	audio.chime("click")


var _started_steps := {}
var _check_expr: Expression
var _check_src := ""
var _check_t := 0.0


## Live "how am I doing" line for lesson steps with a "check" expression (returns a String).
func _update_check(step: Dictionary, delta: float) -> void:
	var src: String = str(step.get("check", "")) if _help_key.begins_with("l:") or lesson_hand_hints else ""
	if src == "":
		ui.set_check("")
		_check_src = ""
		return
	_check_t -= delta
	if src == _check_src and _check_t > 0.0:
		return
	_check_t = 0.25
	if src != _check_src:
		_check_src = src
		_check_expr = Expression.new()
		if _check_expr.parse(src, ["s", "f", "w", "ap"]) != OK:
			_check_expr = null
	if _check_expr == null:
		return
	var v = _check_expr.execute([sys, fm, self, ap], null, false)
	ui.set_check("" if _check_expr.has_execute_failed() else str(v))


# ---- Flying School helpers for lesson conditions and live check lines
var _held := {}
var wpt_passed := 0

## Seconds that a condition has been true without a break (call once per sim step from a lesson condition).
## Speed Control lesson speeds for the plane flown: a cruise speed well below its top speed,
## and 40 knots slower.
var s4_hi: float:
	get: return roundf(minf(250.0, fm.vmo_kt - 45.0) / 5.0) * 5.0
var s4_lo: float:
	get: return s4_hi - 40.0


func s4_speed(which: String) -> float:
	return s4_lo if which == "lo" else s4_hi


## Where the green mark on the thrust lever should sit to reach a speed: the lever position
## now, moved by how far the speed in 10 s (trend arrow) is from the wanted speed.
var _thrust_mark := -1.0
func thrust_mark_for(want_kt: float) -> float:
	var t := clampf(sys.throttle + (want_kt - (fm.ias_kt + speed_trend_kt * 10.0)) * 0.006, 0.05, 0.95)
	_thrust_mark = t if _thrust_mark < 0.0 else lerpf(_thrust_mark, t, 0.05)
	return snappedf(_thrust_mark, 0.02)


func held(key: String, cond: bool) -> float:
	_held[key] = float(_held.get(key, 0.0)) + _last_dt if cond else 0.0
	return _held[key]


func held_peek(key: String) -> float:
	return float(_held.get(key, 0.0))


## How far the heading is from a wanted heading, degrees (always positive).
func hdg_off(target: float) -> float:
	return absf(wrapf(target - fm.heading_deg, -180.0, 180.0))


## Heading the current lesson step wants the green guide to fly (-1 = follow the route).
var lesson_hdg: float:
	get: return float(lesson.current().get("fd_hdg", data.get("fd_hdg", -1.0))) if lesson else -1.0

var stick_free: bool:
	get: return absf(ui.elevator) < 0.05 and absf(ui.aileron) < 0.05


static func _ok(good: bool) -> String:
	return "  [color=#7dff9a]✓ good[/color]" if good else ""


func check_alt(target: float, tol: float) -> String:
	var d := fm.alt_ft - target
	var hint := ""
	if d < -tol:
		hint = "  - go UP"
	elif d > tol:
		hint = "  - go DOWN"
	return "Height [b]%d[/b] ft  (want %d)%s%s" % [int(roundf(fm.alt_ft / 10.0) * 10.0), int(target), hint, _ok(absf(d) <= tol)]


func check_hdg(target: float, tol: float) -> String:
	var e := wrapf(target - fm.heading_deg, -180.0, 180.0)
	var hint := ""
	if e > tol:
		hint = "  - turn RIGHT"
	elif e < -tol:
		hint = "  - turn LEFT"
	return "Heading [b]%03d[/b]  (want %03d)%s%s" % [int(roundf(fm.heading_deg)) % 360, int(target), hint, _ok(absf(e) <= tol)]


func check_spd(target: float, tol: float) -> String:
	var d := fm.ias_kt - target
	var hint := ""
	if d < -tol:
		hint = "  - more THRUST"
	elif d > tol:
		hint = "  - less THRUST"
	return "Speed [b]%d[/b] kt  (want %d)%s%s" % [int(roundf(fm.ias_kt)), int(target), hint, _ok(absf(d) <= tol)]


func check_vs() -> String:
	return "Climbing [b]%d[/b] ft/min" % int(roundf(fm.vs_fpm / 50.0) * 50.0) if fm.vs_fpm >= 0.0 else "Going down [b]%d[/b] ft/min" % int(roundf(-fm.vs_fpm / 50.0) * 50.0)


func check_lane() -> String:
	var km := absf(xtk_m) / 1000.0
	if km < 0.5:
		return "On the pink line (%.1f km)%s" % [km, _ok(true)]
	return "[b]%.1f km %s[/b] of the pink line  - turn %s" % [km, "RIGHT" if xtk_m > 0.0 else "LEFT", "LEFT" if xtk_m > 0.0 else "RIGHT"]


func check_loc() -> String:
	var dots := float(ils.get("loc_deg", 0.0)) / 0.8
	if absf(dots) < 1.0:
		return "Lined up with the runway%s" % _ok(true)
	return "Runway is to the [b]%s[/b]  (%.1f dots)" % ["LEFT" if dots > 0.0 else "RIGHT", absf(dots)]


func check_gs() -> String:
	match glide_state:
		0: return "ON the glide path%s   %d ft" % [_ok(true), int(fm.agl_ft)]
		1: return "[b]TOO HIGH[/b] - go down a bit faster   %d ft" % int(fm.agl_ft)
		-1: return "[b]TOO LOW[/b] - go down slower   %d ft" % int(fm.agl_ft)
	return ""


## Words in lesson and coach texts to swap for this plane's own control names, and the
## stick directions for the invert-pitch setting. Two-pass replace, so swaps don't chain.
var _deck_words_cache: Dictionary = {}
var _deck_words_inv := false
func deck_words() -> Dictionary:
	var inv: bool = GameState.settings.get("invert_pitch", false)
	if not _deck_words_cache.is_empty() and inv == _deck_words_inv:
		return _deck_words_cache
	var deck: Dictionary = spec.get("flight_deck", {})
	var d := {}
	var handle := "yoke" if str(deck.get("control", "sidestick")) == "yoke" else "stick"
	if inv:
		d["stick DOWN"] = handle + " UP"
		d["stick UP"] = handle + " DOWN"
	var name := str(deck.get("thrust_name", "THRUST"))
	if name != "THRUST":
		d["THRUST"] = name
	var lab: Array = deck.get("thrust_labels", ["IDLE", "CL", "FLX", "TOGA"])
	if lab.size() >= 4:
		if str(lab[1]) != "CL":
			d["CL"] = str(lab[1])
		if str(lab[3]) != "TOGA":
			d["TOGA"] = str(lab[3])
		if str(lab[0]) != "IDLE":
			d["idle"] = "idle (%s)" % str(lab[0])
	if handle == "yoke":
		d["stick"] = "yoke"
	_deck_words_cache = d
	_deck_words_inv = inv
	return d


func lesson_tokens() -> Dictionary:
	var v := fm.v_speeds()
	return {"v1": int(v.v1), "vr": int(v.vr), "v2": int(v.v2), "vapp": int(v.vapp), "vref": int(v.vref),
		"f_speed": int(v.v2 + 15), "s_speed": int(v.green_dot - 10),
		"f1_spd": int(_flap_spd(1, 200.0)), "f2_spd": int(_flap_spd(2, 180.0)),
		"_words": deck_words(),
		"s4_hi": int(s4_hi), "s4_lo": int(s4_lo), "s4_hi_lo": int(s4_hi - 15), "s4_hi_hi": int(s4_hi + 15),
		"target_alt": int(ap.alt_sel), "turn": "RIGHT" if turn_hint > 0 else "LEFT",
		"level": "RIGHT" if fm.roll_deg < 0.0 else "LEFT", "dest": str(dest.get("name", "")) if dest else "",
		"nose_up": "UP" if GameState.settings.get("invert_pitch", false) else "DOWN",
		"nose_down": "DOWN" if GameState.settings.get("invert_pitch", false) else "UP",
		"unstable": unstable_reason, "unstable_fix": unstable_fix,
		"plane": fm.type_name, "appr_kt": int(appr_kt), "ahead": traffic_ahead_name if traffic_ahead_name != "" else "the plane ahead"}


# ===================================================================== UI actions
func lesson_next() -> void:
	if lesson:
		lesson.next_pressed()
	else:
		ui.hide_instruction()
		_brief_open = false
		_help_key = ""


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
		if speed_helper_on:
			speed_helper_off = true
			ui.toast("Speed helper off - you set the thrust now")
	_help.erase("spd_hold")
	sys.throttle = v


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
	sys.throttle = 0.0
	if sys.reverse:
		sys.rev_amount = 0.85
		ap.athr_on = false


func toggle_ap() -> void:
	if ap.ap_on:
		ap.disengage()
		audio.chime("ap_off")
	elif not fm.on_ground:
		ap.engage(fm)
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


## Text for the finish button: finishing early skips the taxi-in or the shutdown.
func finish_label() -> String:
	if atc.state >= ATC.S.DONE:
		return "SKIP SHUTDOWN"
	return "FINISH HERE"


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
	crash_seq = false
	Engine.time_scale = 1.0
	var crashed := monitor.crash_reason != ""
	var score := monitor.score()
	var title := ""
	var next_id := ""
	var after_id := ""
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
		# Landing lessons end on the runway: offer the taxi-in & shutdown lesson next.
		if title == "LESSON COMPLETE" and str(data.id) in ["L7_landing", "E1_circuit", "E2_goaround", "E4_crosswind"]:
			after_id = "L8_shutdown"
			lines.append("[color=#8fd3ff]» Next step after every landing: taxi to the gate, park and shut down. Try 'Taxi In, Park & Shut Down'.[/color]")
	elif mode == "challenge":
		var ok := success and not crashed
		title = "CHALLENGE COMPLETE" if ok else "CHALLENGE FAILED"
		if not ok:
			score = 0
			goal_failed = str(data.get("goal_text", ""))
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
			title = "FLIGHT COMPLETE" if atc.state >= ATC.S.DONE else "LANDED"
			if atc.state < ATC.S.DONE:
				score = maxi(0, score - 5)
				lines.append("[color=#ffb347]Did not taxi to the gate (-5)[/color]")
			elif atc.state == ATC.S.SECURED:
				score = mini(100, score + 5)
				lines.append("[color=#7dff9a]Parked and shut down - the plane is cold & dark (+5)[/color]")
			else:
				score = maxi(0, score - 5)
				lines.append("[color=#ffb347]Did not shut down the plane (-5). Still on: %s[/color]" % ", ".join(shutdown_missed()))
			for k in shutdown_faults:
				lines.append("[color=#ffb347]Shutdown: %s[/color]" % {"moving": "an engine was switched off while still rolling", "brake": "engines off before the parking brake was set",
					"beacon": "beacon off while the engines were still turning", "battery": "battery off before the APU / engines"}.get(k, k))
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
			# Double XP once a day for the daily challenge; replays earn normal XP.
			var first_daily: bool = data.get("daily", false) and str(GameState.progress.get("daily_done", "")) != Time.get_date_string_from_system()
			xp = score * 2 if first_daily else score
		if assist_level == 2:
			xp = int(xp * 1.25)
	if not monitor.landing.is_empty():
		var l := monitor.landing
		lines.append("Touchdown: [b]%d fpm[/b] (%s)  ·  %.0f m from the centre line  ·  %.0f m past the threshold  ·  %d kt" % [int(l.fpm), l.rating, l.centerline_m, l.distance_m, int(l.ias_kt)])
	lines.append("Max G %.2f  ·  Passenger comfort %d%%  ·  Flight time %s  ·  Fuel used %d kg  ·  Assist: %s" % [monitor.max_g, int(monitor.comfort), _fmt_time(monitor.flight_time), int(fuel_start - fm.fuel_kg), GameState.ASSIST_NAMES[assist_level]])
	if monitor.penalties.is_empty() and not crashed and goal_failed == "":
		lines.append("[color=#7dff9a]No procedural errors - textbook flying![/color]")
	elif monitor.penalties.is_empty() and goal_failed != "":
		lines.append("[color=#ffb347]Clean flying, but the challenge goal was not met.[/color]")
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
	var rv := review()
	# No flight review after a crash (the accident report explains it) or a lesson that never flew.
	if not rv.scores.is_empty() and not crashed and (monitor.took_off or landed):
		lines.append("[b]Flight review: %d / 100[/b]  ·  %s" % [rv.overall, "  ".join(rv.scores.map(func(p): return "%s %d" % [str(p.name).capitalize(), int(p.score)]))])
		if str(rv.tip.text) != "":
			lines.append("[color=#8fffb0]» Tip%s: %s[/color]" % [(" (" + str(rv.tip.phase).capitalize() + ")") if str(rv.tip.phase) != "" else "", rv.tip.text])
		if mode != "free" and not crashed:
			GameState.record_review(str(data.get("id", "")), int(rv.overall))
	lines.append("")
	lines.append("Pilot rank: [b]%s[/b]  ·  %d XP" % [GameState.rank_name(), GameState.progress.xp])
	debrief_text = "\n".join(lines)
	var accident := accident_report() if crashed else {}
	ui.show_debrief({"accident": accident, "title": title, "failed": crashed or (score == 0), "score": score, "stars": stars, "xp": xp,
		"body": "\n".join(lines), "next_id": next_id, "after_id": after_id if after_id != next_id else "", "replay": landed and recorder.poses.size() > 60,
		"rewind": recorder.can_rewind() and (crashed or score == 0), "review": flight_log.samples.size() > 20})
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
	# An engine failed during the flight (shutting it down afterwards turns FAILED into OFF).
	var failed_engine: bool = sys.engines[0].get("dead", false) or sys.engines[1].get("dead", false)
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


## Free-flight weather presets: time of day x weather.
static func free_weather(time_key: String, weather_key: String) -> Dictionary:
	var d := {"time_h": {"day": 10.0, "sunset": 18.6, "night": 23.0}.get(time_key, 10.0)}
	match weather_key:
		"rain":
			d.merge({"wind_from": 110, "wind_kt": 10, "gust_kt": 5, "turbulence": 0.25, "visibility_m": 6000,
				"clouds": {"base_ft": 1800, "top_ft": 6000, "cover": 0.8}, "rain": true})
		"low_cloud":
			d.merge({"wind_from": 100, "wind_kt": 8, "gust_kt": 3, "turbulence": 0.15, "visibility_m": 5000,
				"clouds": {"base_ft": 800, "top_ft": 2500, "cover": 1.0}})
		"crosswind":
			d.merge({"wind_from": 20, "wind_kt": 18, "gust_kt": 6, "turbulence": 0.3})
		_:
			d.merge({"wind_from": 90, "wind_kt": 5})
	return d


## After-flight review: {scores, overall, tip}.
func review() -> Dictionary:
	var sc: Array = flight_log.phase_scores(self)
	var rv := {"scores": sc, "overall": flight_log.overall(sc), "tip": flight_log.tip(sc)}
	if goal_failed != "":
		# A failed challenge can't read as a perfect flight.
		rv.overall = mini(int(rv.overall), 50)
		rv.tip = {"phase": "", "text": "Goal not met: %s. Try again!" % goal_failed}
	return rv


var goal_failed := ""   # set by the debrief when a challenge goal was missed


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

## After takeoff: speed at which the coach asks for flaps in (lower for planes with low flap limits).
var flaps_up_kt: float:
	get: return minf(175.0, fm.flap_limit_kt(fm.flaps_deg) - 15.0)

## Approach: highest speed at which the next flap step may come out (this plane's placard - 5 kt).
var flap_next_kt: float:
	get:
		var lev := clampi(int(sys.flaps_lever) + 1, 0, fm.flap_limits.size() - 1)
		return float(fm.flap_limits[lev]) - 5.0

## Approach: speed to fly before the next flap step (at most 180 kt, Vapp with full flaps).
## Lowest safe speed right now: below this the coach asks for thrust.
var min_safe_kt: float:
	get:
		var s := fm.stall_speed(fm.flaps_deg) * FlightModel.MS_TO_KT * 1.25
		return maxf(s, vapp - 8.0) if landing_phase and fm.flaps_deg > 25.0 else s


## An engine is not running in flight (failed, or its fuel lever was switched off).
var engine_out: bool:
	get:
		return monitor.took_off and not fm.on_ground and not (sys.engine_running(0) and sys.engine_running(1))


var appr_kt: float:
	get:
		if int(sys.flaps_lever) >= fm.flap_limits.size() - 1:
			return roundf(vapp)
		return maxf(roundf(vapp), minf(180.0, flap_next_kt - 3.0))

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

var takeoff_pending: bool:
	get: return atc.takeoff_pending

var hold_eta: float:
	get: return traffic.runway_free_eta(origin.code) if traffic else 0.0


# ---- time-to-go estimates for the wait timers (seconds; 0 = done)
## Seconds until the engine fans have spun down after the fuel is cut.
func eta_spin() -> float:
	return maxf(0.0, (sys.max_n1 - 5.0) / 3.0)


func eta_apu() -> float:
	return maxf(0.0, (95.0 - sys.apu_n) / 12.0)


func eta_n2(i: int, target: float) -> float:
	return maxf(0.0, (target - float(sys.engines[i].n2)) / 4.0)


func eta_running(i: int) -> float:
	var e: Dictionary = sys.engines[i]
	if e.state == AircraftSystems.Eng.RUNNING:
		return 0.0
	return maxf((60.0 - float(e.n2)) / 6.0, (20.0 - float(e.n1)) / 3.0) + 0.5


func eta_push() -> float:
	match pushback_state:
		"approaching": return 3.0 - _push_t + 2.0
		"pushing": return maxf(1.0, (42.0 - _push_dist) / 3.2 + 6.0)
		"disconnect": return 2.0 - _push_t
	return 0.0


func eta_speed(target_kt: float) -> float:
	var rate := speed_trend_kt
	var diff := target_kt - fm.ias_kt if fm.ias_kt < target_kt or rate > 0.0 else fm.gs_kt - target_kt
	if target_kt < fm.gs_kt:
		return maxf(0.0, (fm.gs_kt - target_kt) / maxf(-rate, 1.5))
	return maxf(0.0, diff / maxf(rate, 1.0))


func eta_alt(target_ft: float) -> float:
	var vs := fm.vs_fpm
	var d := target_ft - fm.alt_ft
	if absf(d) < 100.0:
		return 0.0
	if signf(d) != signf(vs) or absf(vs) < 100.0:
		return -1.0
	return d / vs * 60.0


func eta_agl(target_ft: float) -> float:
	var vs := fm.vs_fpm
	var d := target_ft - fm.agl_ft
	if signf(d) != signf(vs) or absf(vs) < 100.0:
		return -1.0
	return d / vs * 60.0


func eta_heading(target: float) -> float:
	var err := absf(wrapf(target - fm.heading_deg, -180.0, 180.0))
	return err / 2.5


func hold_time_peek(target_ft: float, tol_ft: float) -> float:
	return float(_hold_timers.get("%d_%d" % [int(target_ft), int(tol_ft)], 0.0))

## Speed the coach is aiming for on approach (autothrust speed, or 200 kt by hand).
var target_speed: float:
	get: return ap.spd_sel if ap.athr_on else 200.0

var helping: bool:
	get: return _help.has("taxi") or _help.has("lineup")

var took_off: bool:
	get: return monitor.took_off

var go_around_active := false
var ga_toga_pending := false    # the tower called a go-around: TOGA not set yet
var surprise := ""          # mission surprise picked at start ("" = none)
var flight_log := FlightLog.new()   # after-flight review
var atc_quiet := false      # Flying School air lessons: ATC stays silent
var circuit_mode := false   # flying a circuit (lesson E1, or back around after a go-around)

var landing_phase: bool:
	get:
		if not monitor.took_off:
			return false
		if atc.state == ATC.S.APPROACH or atc.state == ATC.S.LANDING:
			return true
		return dist_to_go_m < 25000.0 and route_index >= route.size() - 2

var taxiing: bool:
	get:
		if not fm.on_ground:
			return false
		if not monitor.took_off and atc.state == ATC.S.TAXI and not at_hold_point:
			return true
		return landed and atc.state == ATC.S.TAXI_IN and not at_gate

var at_target: bool:
	get: return at_hold_point or (landed and at_gate)

## Nose-up angle to rotate to on the runway: safely below the tail-strike angle.
var rotate_pitch: float:
	get: return minf(10.0, rad_to_deg(fm.tail_strike_pitch) - 2.0)

## Heading of the runway in use (departure runway before landing, arrival runway after).
var rwy_hdg: float:
	get: return float((dest if landed else origin).get("heading", 90.0))

var runway_cross: float:
	get: return float(runway_position().cross_m)

## -1 = steer left, +1 = steer right, 0 = fine (towards the next taxi / line-up point).
var steer_hint: int:
	get:
		if fm.on_ground and on_runway and fm.gs_kt > 15.0 and (sys.throttle > 0.7 or landed):
			var desired := rwy_hdg - clampf(runway_cross * 1.5, -15.0, 15.0)
			var e := wrapf(desired - fm.heading_deg, -180.0, 180.0)
			if absf(e) < 1.0:
				return 0
			return 1 if e > 0.0 else -1
		if not fm.on_ground or fm.gs_kt < 0.5 and not taxiing:
			return 0
		var pts := _steer_path(false)
		if pts.is_empty():
			return 0
		var p: Vector3 = pts[0]
		var to := Vector2(p.x - fm.pos.x, p.z - fm.pos.z)
		if to.length() < 10.0:
			return 0
		var err := wrapf(fposmod(rad_to_deg(atan2(to.x, -to.y)), 360.0) - fm.heading_deg, -180.0, 180.0)
		if absf(err) < 15.0:
			return 0
		return 1 if err > 0.0 else -1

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
		return origin_ap.is_on_runway_local(l.x, l.z) and absf(l.z) < 6.0 and absf(wrapf(fm.heading_deg - rwy_hdg, -180, 180)) < 6.0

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

## Distance still to fly along the route to the runway threshold (never less than the
## straight line). On downwind / base routes the airport is close while the flight is
## still long: the descent and the approach set-up use this one.
var dist_to_go_m: float:
	get:
		var d := dist_to_dest_m
		if route.is_empty() or route_index >= route.size() or not monitor.took_off:
			return d
		var p := Vector2(fm.pos.x, fm.pos.z)
		var sum := 0.0
		for i in range(route_index, route.size()):
			var q: Vector3 = route[i].pos
			sum += p.distance_to(Vector2(q.x, q.z))
			p = Vector2(q.x, q.z)
		var th: Vector3 = dest.threshold
		sum += p.distance_to(Vector2(th.x, th.z))
		return maxf(sum, d)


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
			phase = "DESCENT" if dist_to_go_m > 20000 else "APPROACH"
		else:
			phase = "CRUISE"
	var trip: String = origin.code if origin.code == dest.code else "%s → %s" % [origin.code, dest.code]
	var s := "%s   ·   %s   ·   PAX %d   ·   Comfort %d%%   ·   FOB %.1f t" % [trip, phase, passengers, int(monitor.comfort), fm.fuel_kg / 1000.0]
	return s
