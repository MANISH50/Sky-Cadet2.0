class_name FlightMonitor
extends RefCounted
## Watches the flight like an examiner: raises cockpit warnings (master warning / caution,
## GPWS, stall, overspeed, configuration), tracks passenger comfort, records penalties and
## grades the landing.

signal alert(text: String, level: int, voice: String)   # level 1 caution, 2 warning
signal crashed(reason: String)

var penalties: Array = []         # [{text, points}]
var comfort := 100.0
var max_g := 1.0
var min_g := 1.0
var landing := {}                 # filled at first touchdown on a runway
var crash_reason := ""
var active := {}                  # currently active alert ids
var flight_time := 0.0
var airborne_time := 0.0
var took_off := false
var tolerance := 1.0     # landing grading: 1.3 for Beginner, 0.85 for Pro
var w
var _once := {}
var _callouts_done := {}
var _prev_agl_ft := 0.0
var _comfort_events := 0


func penalize(id: String, text: String, points: int, repeatable := false) -> void:
	if crash_reason != "":
		return   # after a crash the accident report tells the story; no procedure points
	if not repeatable and _once.has(id):
		return
	_once[id] = true
	penalties.append({"text": text, "points": points})


func total_penalty() -> int:
	var t := 0
	for p in penalties:
		t += int(p.points)
	return t


func _set_alert(id: String, on: bool, text: String, level: int, voice: String = "") -> void:
	if on and not active.has(id):
		active[id] = {"text": text, "level": level}
		alert.emit(text, level, voice)
	elif not on and active.has(id):
		active.erase(id)


func update(dt: float) -> void:
	var fm: FlightModel = w.fm
	var sys: AircraftSystems = w.sys
	flight_time += dt
	if not fm.on_ground:
		airborne_time += dt
	if crash_reason != "":
		return
	# Max/min G count in the air only: the touchdown bump is graded by sink rate instead.
	if not fm.on_ground and fm.agl_ft > 5.0:
		max_g = maxf(max_g, fm.g_load)
		min_g = minf(min_g, fm.g_load)
	var vs = fm.v_speeds()

	# ---------------------------------------------------------------- warnings
	_set_alert("stall", fm.stall_warning, "STALL", 2, "Stall, stall")
	if fm.stalled:
		penalize("stall", "Aerodynamic stall", 15)
	_set_alert("overspeed", fm.ias_kt > fm.vmo_kt + 4.0, "OVERSPEED", 2, "Overspeed")
	if fm.ias_kt > fm.vmo_kt + 4.0:
		penalize("vmo", "Exceeded maximum operating speed", 10)
	var flap_lim := fm.flap_limit_kt(fm.flaps_deg)
	var flap_os := fm.flaps_deg > 0.5 and fm.ias_kt > flap_lim + 4.0
	_set_alert("flapspd", flap_os, "FLAPS OVERSPEED", 2, "Overspeed")
	if flap_os:
		penalize("flapspd", "Flap placard speed exceeded", 8)
	var gear_os := fm.gear_pos > 0.05 and fm.ias_kt > fm.gear_limit_kt + 4.0 and not fm.on_ground
	_set_alert("gearspd", gear_os, "GEAR OVERSPEED", 2, "Overspeed")
	if gear_os:
		penalize("gearspd", "Gear extended above limit speed", 8)
	var gear_warn := not fm.on_ground and fm.gear_pos < 0.99 and fm.agl_ft < 750.0 and sys.throttle < 0.25 and fm.vs_fpm < 0.0
	_set_alert("gear", gear_warn, "L/G GEAR NOT DOWN", 2, "Too low, gear")
	var sink := not fm.on_ground and fm.agl_ft < 2500.0 and fm.agl_ft > 50.0 and fm.vs_fpm < -(1200.0 + fm.agl_ft * 0.8)
	_set_alert("sink", sink, "GPWS SINK RATE", 2, "Sink rate, pull up")
	if sink:
		penalize("sink", "GPWS sink rate warning", 8)
	var terrain: bool = not fm.on_ground and fm.agl_ft < 1000.0 and fm.agl_ft > 30.0 and fm.vs_fpm < -400.0 and not w.near_runway_approach and fm.gear_pos < 0.5
	_set_alert("terrain", terrain, "TERRAIN PULL UP", 2, "Terrain, terrain, pull up")
	var bank := absf(fm.roll_deg) > 35.0 and not fm.on_ground
	_set_alert("bank", bank, "BANK ANGLE", 1, "Bank angle, bank angle")
	if absf(fm.roll_deg) > 45.0 and not fm.on_ground:
		penalize("bank", "Excessive bank angle", 5)
	var to_config := fm.on_ground and sys.throttle > 0.75 and not sys.reverse and (sys.flaps_lever == 0 or sys.parking_brake or sys.speedbrake > 0.1)
	_set_alert("config", to_config, "CONFIG: T.O. CONFIG", 2, "Config")
	_set_alert("pbrake", fm.on_ground and sys.parking_brake and sys.throttle > 0.3, "PARK BRAKE ON", 1)
	_set_alert("fuel", fm.fuel_kg < 900.0 and sys.any_engine_running, "FUEL LOW LEVEL", 1)
	_set_alert("spdbrk", not fm.on_ground and sys.speedbrake > 0.1 and sys.throttle > 0.5, "SPEEDBRAKE STILL OUT", 1)
	var eng_fail: bool = sys.engines[0].state == AircraftSystems.Eng.FAILED or sys.engines[1].state == AircraftSystems.Eng.FAILED
	_set_alert("engfail", eng_fail, "ENG FAIL", 2, "Engine failure")
	var edge := minf(minf(fm.pos.x - World.MIN_X, World.MAX_X - fm.pos.x), minf(fm.pos.z - World.MIN_Z, World.MAX_Z - fm.pos.z))
	_set_alert("mapedge", not fm.on_ground and edge < 4000.0, "MAP EDGE - TURN BACK", 1)

	# ---------------------------------------------------------------- procedure checks
	if fm.on_ground and fm.gs_kt > 30.0 and not w.on_runway:
		penalize("taxispd", "Taxi speed above 30 knots", 5)
	if not fm.on_ground and fm.agl_ft < 2000.0 and not sys.seatbelt_sign and w.has_passengers:
		penalize("belts", "Seat belt sign off during takeoff/landing", 5)
	if not fm.on_ground and fm.agl_ft < 2000.0 and fm.alt_ft < 10000 and not sys.landing_lights:
		penalize("lights", "Landing lights off below 10 000 ft", 2)
	if fm.on_ground and fm.gs_kt > 40.0 and not sys.strobe and w.on_runway:
		penalize("strobe", "Strobe lights off on the runway", 2)
	if not fm.on_ground and not sys.transponder:
		penalize("xpdr", "Transponder left in standby", 3)
	if fm.tail_strike:
		penalize("tail", "TAIL STRIKE - over-rotation", 25)
	if fm.on_ground and w.surface == "grass" and fm.gs_kt > 15.0:
		penalize("excursion", "Left the paved surface", 30)
	if sys.engines[0].hot_start or sys.engines[1].hot_start:
		penalize("hot", "Hot start - fuel introduced too early", 5)

	# ---------------------------------------------------------------- comfort
	var discomfort := 0.0
	discomfort += maxf(0.0, absf(fm.g_load - 1.0) - 0.2) * 30.0
	discomfort += maxf(0.0, absf(fm.roll_deg) - 30.0) * 0.6
	if not fm.on_ground:
		discomfort += maxf(0.0, -fm.vs_fpm - 3000.0) * 0.004
		discomfort += maxf(0.0, absf(fm.pitch_deg) - 18.0) * 0.5
	if discomfort > 0.0:
		comfort = maxf(0.0, comfort - discomfort * dt)
	else:
		comfort = minf(100.0, comfort + dt * 0.08)

	# ---------------------------------------------------------------- takeoff / touchdown
	if fm.liftoff_event and not took_off:
		took_off = true
	if fm.touchdown_event:
		_on_touchdown(fm, sys)

	# ---------------------------------------------------------------- crash detection
	if w.surface == "water" and fm.on_ground:
		_crash("Ditched in the water")   # first: a ditching with the gear up is still a ditching
	elif fm.belly_contact and fm.gs_kt > 30.0:
		_crash("Gear-up landing - the aircraft slid to a stop on its belly")
	elif fm.on_ground and not w.surface_ok:
		_crash("The aircraft hit the terrain")
	elif fm.on_ground and absf(fm.roll_deg) > 10.0:
		_crash("Wingtip struck the ground")
	_prev_agl_ft = fm.agl_ft


func _on_touchdown(fm: FlightModel, sys: AircraftSystems) -> void:
	var fpm := fm.touchdown_vs * FlightModel.M_TO_FT * 60.0
	if fpm < -1000.0:
		if w.surface == "water":
			_crash("Ditched in the water")
		elif not w.on_runway:
			_crash("Flew into the ground at %d ft/min" % int(-fpm))
		elif fm.gear_pos < 0.95:
			_crash("Gear-up impact on the runway at %d ft/min" % int(-fpm))
		else:
			_crash("Touched down at %d ft/min - structural failure" % int(-fpm))
		return
	if not landing.is_empty() or not took_off and airborne_time < 5.0:
		return
	var rwy: Dictionary = w.runway_position()
	landing = {
		"fpm": fpm,
		"g": max_g,
		"centerline_m": absf(rwy.cross_m),
		"distance_m": rwy.along_m,
		"ias_kt": fm.ias_kt,
		"pitch_deg": fm.pitch_deg,
		"on_runway": w.on_runway,
	}
	var a := absf(fpm) / tolerance
	var rating := "Butter!"
	if a > 600.0:
		rating = "Very hard - maintenance inspection required"
		penalize("hard", "Hard landing (%d fpm)" % int(fpm), 30)
		comfort = maxf(0.0, comfort - 40.0)
	elif a > 360.0:
		rating = "Hard"
		penalize("firm", "Firm landing (%d fpm)" % int(fpm), 12)
		comfort = maxf(0.0, comfort - 15.0)
	elif a > 180.0:
		rating = "Good"
	elif a > 90.0:
		rating = "Smooth"
	landing["rating"] = rating
	if not w.on_runway:
		penalize("offrwy", "Touched down off the runway", 40)
	elif absf(rwy.cross_m) > 10.0:
		penalize("cl", "Touchdown %.0f m off the centreline" % absf(rwy.cross_m), 8)
	if rwy.along_m < 0.0:
		penalize("short", "Landed short of the threshold", 25)
	elif rwy.along_m > 1000.0:
		penalize("long", "Long landing - beyond the touchdown zone", 10)
	if fm.pitch_deg < -0.5:
		penalize("nose", "Nose-wheel-first landing", 15)


## Specific, actionable advice for the debrief, based on what went wrong.
func tips() -> Array:
	var t := []
	if not landing.is_empty():
		var fpm: float = landing.fpm
		if fpm < -360.0:
			t.append("Hard landing: at 30 ft pull the thrust to idle and raise the nose 2-3 degrees, then hold it - let the aircraft settle.")
		elif fpm > -60.0 and float(landing.distance_m) > 800.0:
			t.append("You floated in the flare: once the nose is up 2-3 degrees, stop pulling and let it touch down.")
		if float(landing.centerline_m) > 8.0:
			t.append("Off the centre line: line up early on final and make small rudder corrections in the flare.")
		if float(landing.distance_m) > 900.0:
			t.append("Long landing: aim at the big white aiming-point blocks 300 m past the threshold and fly the glide path (2 white, 2 red PAPI).")
		if float(landing.distance_m) < 100.0:
			t.append("Very short touchdown: stay on the glide path all the way - don't duck under it close to the runway.")
	var tip_for := {
		"taxispd": "Keep taxi speed below 20 kt (10 kt in turns); jets accelerate at idle, so brake gently and often.",
		"stall": "Stall: if you hear STALL, push the nose down and add thrust - never keep pulling.",
		"flapspd": "Flap overspeed: check the speed tape red-and-black limit before selecting each flap setting.",
		"gearspd": "Lower the gear below 250 kt.",
		"sink": "SINK RATE: keep the descent below about 1000 ft/min close to the ground.",
		"belts": "Seat-belt sign ON for takeoff, landing and turbulence.",
		"lights": "Landing lights ON below 10 000 ft.",
		"xpdr": "Set the transponder to TA/RA before entering the runway.",
		"tail": "Tail strike: rotate smoothly at about 3 degrees per second and stop at 10 degrees (follow the green ring).",
		"excursion": "Stay on the paved surface: slow down before turns and follow the yellow line.",
		"hot": "Hot start: wait until N2 passes 20% before moving the fuel lever to RUN.",
	}
	for id in tip_for:
		if _once.has(id):
			t.append(tip_for[id])
	if comfort < 70.0:
		t.append("Passengers were uncomfortable: keep the bank at 25 degrees or less and make gentle pitch changes.")
	return t.slice(0, 4)


func _crash(reason: String) -> void:
	if crash_reason != "":
		return
	crash_reason = reason
	crashed.emit(reason)


## Radio altimeter callouts during approach (call from the flight scene each frame).
func callout(fm: FlightModel) -> String:
	if fm.on_ground or fm.vs_fpm > -100.0:
		return ""
	var h := fm.agl_ft
	for c in [2500, 1000, 500, 400, 300, 200, 100, 50, 40, 30, 20, 10]:
		if _prev_agl_ft > c and h <= c and not _callouts_done.has(c):
			_callouts_done[c] = true
			# Spoken like the real synthetic voice: words, not digits.
			return {2500: "Twenty five hundred", 1000: "One thousand", 500: "Five hundred",
				400: "Four hundred", 300: "Three hundred", 200: "Minimums", 100: "One hundred",
				50: "Fifty", 40: "Forty", 30: "Thirty", 20: "Twenty", 10: "Ten"}[c]
	return ""


func reset_callouts() -> void:
	_callouts_done.clear()


func score() -> int:
	var s := 100 - total_penalty()
	s -= int((100.0 - comfort) * 0.25)
	if crash_reason != "":
		return 0
	return clampi(s, 0, 100)


static func stars_for(score_value: int) -> int:
	if score_value >= 85:
		return 3
	if score_value >= 65:
		return 2
	if score_value >= 40:
		return 1
	return 0
