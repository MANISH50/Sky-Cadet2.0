class_name AircraftSystems
extends RefCounted
## Cockpit switches and aircraft systems: electrics, APU, bleed air, engines, lights,
## flaps, landing gear, spoilers, brakes and transponder. Every switch a trainee
## touches lives here so lessons and checklists can check it.

signal message(text: String, level: int)   # level: 0 memo, 1 caution (amber), 2 warning (red)

enum Eng { OFF, CRANKING, LIGHT_OFF, RUNNING, FAILED }

# ---------------------------------------------------------------- electrics / APU / air
var battery := false
var apu_master := false
var apu_start := false
var apu_n := 0.0           # APU speed %
var apu_bleed := false
var fuel_pumps := false
var eng_mode_start := false   # engine mode selector: NORM / IGN-START

# ---------------------------------------------------------------- lights & signs
var beacon := false
var nav_lights := false
var strobe := false
var landing_lights := false
var taxi_lights := false
var seatbelt_sign := false
var transponder := false     # STBY / TA-RA

# ---------------------------------------------------------------- engines
var engines := [_new_engine(), _new_engine()]
var throttle := 0.0          # 0 idle .. 1 TOGA
var reverse := false
var rev_amount := 0.85       # reverse thrust setting while reverse is selected (the lever stays at idle)
var engine_kind := "jet"     # jet or turboprop (set from the aircraft type)
var spool_scale := 1.0       # engine spool speed vs the SC-320
var fuel_flow_scale := 1.0

# ---------------------------------------------------------------- flight controls & gear
var flaps_lever := 0          # index into FlightModel.FLAP_DETENTS
var gear_down := true
var spoilers_armed := false
var speedbrake := 0.0         # 0..1 manual speedbrake lever
var parking_brake := true
var autobrake := 0            # 0 OFF, 1 LO, 2 MED, 3 MAX
var pitch_trim := 0.0

# ---------------------------------------------------------------- status
var ground_spoilers_deployed := false
var autobrake_active := false
var master_warning := false
var master_caution := false
var fuel_flow_kgh := [0.0, 0.0]

const THROTTLE_DETENTS := {"IDLE": 0.0, "CL": 0.82, "FLX": 0.92, "TOGA": 1.0}


static func _new_engine() -> Dictionary:
	return {"state": Eng.OFF, "n1": 0.0, "n2": 0.0, "egt": 20.0, "start": false, "fuel": false, "hot_start": false, "crank_t": 0.0}


# ---------------------------------------------------------------- derived (used by lesson conditions)
var apu_running: bool:
	get: return apu_n >= 95.0

var bleed_pressure: bool:
	get: return (apu_running and apu_bleed) or engine_running(0) or engine_running(1)

var elec_power: bool:
	get: return battery

var both_engines_running: bool:
	get: return engine_running(0) and engine_running(1)

var any_engine_running: bool:
	get: return engine_running(0) or engine_running(1)

var flaps_deg_target: float:
	get: return FlightModel.flap_detent_deg(flaps_lever)

## Highest N1 of the two engines (%): the fans keep turning for a while after the fuel is cut.
var max_n1: float:
	get: return maxf(engines[0].n1, engines[1].n1)

## Both engines shut down and the fans (almost) stopped.
var engines_stopped: bool:
	get: return engines[0].state == Eng.OFF and engines[1].state == Eng.OFF and max_n1 < 5.0

## Engines shut down but the fans are still spinning down.
var engines_spinning: bool:
	get: return not eng1_fuel and not eng2_fuel and not any_engine_running and max_n1 >= 5.0

var outside_lights_on: bool:
	get: return nav_lights or strobe or landing_lights or taxi_lights

## Everything off: the plane is "cold & dark" and safe to leave.
var cold_and_dark: bool:
	get: return parking_brake and engines_stopped and not eng1_fuel and not eng2_fuel and not beacon \
		and not seatbelt_sign and not fuel_pumps and not outside_lights_on and not transponder \
		and not apu_master and not battery

## An engine has failed (it is not a normal engine start: the coach must not offer one).
var engine_failed: bool:
	get: return engines[0].state == Eng.FAILED or engines[1].state == Eng.FAILED

var eng1_running: bool:
	get: return engine_running(0)

var eng2_running: bool:
	get: return engine_running(1)

var eng1_n2: float:
	get: return engines[0].n2

var eng2_n2: float:
	get: return engines[1].n2

var eng1_fuel: bool:
	get: return engines[0].fuel

var eng2_fuel: bool:
	get: return engines[1].fuel

var eng1_start: bool:
	get: return engines[0].start or (engines[0].state != Eng.OFF and engines[0].state != Eng.FAILED)

var eng2_start: bool:
	get: return engines[1].start or (engines[1].state != Eng.OFF and engines[1].state != Eng.FAILED)


## Applies the engine part of an aircraft type (data/aircraft.json).
func load_type(spec: Dictionary) -> void:
	var e: Dictionary = spec.get("engines", {})
	engine_kind = str(e.get("kind", engine_kind))
	spool_scale = float(e.get("spool", spool_scale))
	fuel_flow_scale = float(e.get("fuel_flow", fuel_flow_scale))


func engine_running(i: int) -> bool:
	return engines[i].state == Eng.RUNNING


func set_cold_and_dark() -> void:
	battery = false; apu_master = false; apu_start = false; apu_n = 0.0; apu_bleed = false
	fuel_pumps = false; eng_mode_start = false
	beacon = false; nav_lights = false; strobe = false; landing_lights = false; taxi_lights = false
	seatbelt_sign = false; transponder = false
	engines = [_new_engine(), _new_engine()]
	throttle = 0.0; reverse = false; flaps_lever = 0; gear_down = true
	spoilers_armed = false; speedbrake = 0.0; parking_brake = true; autobrake = 0


func set_engines_running() -> void:
	battery = true; apu_master = false; apu_n = 0.0; apu_bleed = false; fuel_pumps = true
	beacon = true; nav_lights = true; seatbelt_sign = true
	for e in engines:
		e.state = Eng.RUNNING; e.n1 = 20.0; e.n2 = 60.0; e.egt = 400.0; e.fuel = true; e.start = false


## A configured, airborne aircraft (used by lessons that start in flight).
func set_airborne(flaps_index: int, gear: bool) -> void:
	set_engines_running()
	strobe = true; landing_lights = true; transponder = true; parking_brake = false
	flaps_lever = flaps_index; gear_down = gear
	for e in engines:
		e.n1 = 60.0; e.n2 = 85.0; e.egt = 520.0


# ---------------------------------------------------------------- update
func update(dt: float, fm: FlightModel) -> void:
	# Reversers stow by themselves in the air and once nearly stopped (no driving backwards).
	if reverse and (not fm.on_ground or fm.gs_kt < 25.0):
		reverse = false
		message.emit("REVERSE STOWED", 0)
	if reverse:
		throttle = 0.0
	_update_apu(dt)
	for i in 2:
		_update_engine(i, dt, fm)
	# Engines -> flight model.
	for i in 2:
		var e: Dictionary = engines[i]
		var frac := 0.0
		if e.state == Eng.RUNNING:
			var n := clampf((e.n1 - 20.0) / 80.0, 0.0, 1.0)
			frac = 0.06 + 0.94 * pow(n, 1.4)
			if reverse and fm.on_ground:
				frac = -0.45 * n - 0.03
				if fm.gs_kt < 40.0:
					frac *= clampf((fm.gs_kt - 20.0) / 20.0, 0.0, 1.0)
		elif e.state == Eng.FAILED:
			frac = 0.0
		fm.engine_thrust_frac[i] = frac
		fm.engine_fail_drag[i] = 0.004 if e.state == Eng.FAILED else 0.0
		var ff := 0.0
		if e.state == Eng.RUNNING or e.state == Eng.LIGHT_OFF:
			ff = (280.0 + 2900.0 * pow(clampf((e.n1 - 20.0) / 80.0, 0.0, 1.0), 1.6)) * fuel_flow_scale
			ff *= lerpf(1.0, 0.55, clampf(fm.pos.y / 10000.0, 0.0, 1.0))
		fuel_flow_kgh[i] = ff
		fm.fuel_kg = maxf(0.0, fm.fuel_kg - ff / 3600.0 * dt)
	if apu_running:
		fm.fuel_kg = maxf(0.0, fm.fuel_kg - 120.0 / 3600.0 * dt)
	if fm.fuel_kg <= 0.0:
		for e in engines:
			if e.state == Eng.RUNNING or e.state == Eng.LIGHT_OFF:
				e.state = Eng.FAILED
				message.emit("ENG FLAMEOUT - FUEL EXHAUSTED", 2)

	# Flaps move at about 1.5 degrees per second, gear takes ~9 s.
	fm.flaps_deg = move_toward(fm.flaps_deg, flaps_deg_target, 1.6 * dt)
	var hydraulics := any_engine_running
	if hydraulics or fm.on_ground:
		fm.gear_pos = move_toward(fm.gear_pos, 1.0 if gear_down else 0.0, dt / 9.0)
	if fm.on_ground and not gear_down:
		gear_down = true   # weight-on-wheels lock prevents gear retraction on the ground

	# Ground spoilers deploy automatically on touchdown if armed and thrust at idle.
	if spoilers_armed and fm.on_ground and throttle < 0.08 and fm.gs_kt > 40.0:
		ground_spoilers_deployed = true
	if (throttle > 0.3 and not reverse) or fm.gs_kt < 20.0:
		ground_spoilers_deployed = false
	var spoiler_target := 1.0 if ground_spoilers_deployed else speedbrake
	fm.spoilers = move_toward(fm.spoilers, spoiler_target, dt * 1.2)

	# Brakes: parking brake, autobrake, plus the pilot's toe brakes (set by the UI into fm.brake).
	var ab := 0.0
	autobrake_active = false
	if autobrake > 0 and fm.on_ground and ground_spoilers_deployed:
		ab = [0.0, 0.35, 0.6, 1.0][autobrake]
		autobrake_active = true
	if parking_brake:
		ab = 1.0
	fm.brake = maxf(fm.brake, ab)
	fm.alpha_trim = fm.alpha_trim + pitch_trim * deg_to_rad(0.8) * dt
	pitch_trim = 0.0


func _update_apu(dt: float) -> void:
	if not battery or not apu_master:
		apu_n = move_toward(apu_n, 0.0, 6.0 * dt)
		apu_start = false
		return
	if apu_start or apu_n > 0.0:
		apu_n = move_toward(apu_n, 100.0, 12.0 * dt)   # ~8 s start (time-compressed for play)
	if apu_running:
		apu_start = false


func _update_engine(i: int, dt: float, fm: FlightModel) -> void:
	var e: Dictionary = engines[i]
	var target_n1 := 20.0 + throttle * 80.0
	if reverse and fm.on_ground:
		target_n1 = 20.0 + rev_amount * 60.0
	match e.state:
		Eng.OFF:
			# In flight the air keeps a stopped engine turning (windmilling).
			var wm := 0.0 if fm.on_ground else clampf(fm.ias_kt / 9.0, 0.0, 25.0)
			e.n1 = move_toward(e.n1, wm * 0.4, 3.0 * dt)
			e.n2 = move_toward(e.n2, wm, 3.0 * dt)
			e.egt = move_toward(e.egt, 20.0, 15.0 * dt)
			# Fuel switched back on in flight: a windmilling engine relights by itself
			# (not one that failed - that one needs the normal start).
			if not fm.on_ground and e.fuel and e.n2 >= 12.0 and not e.get("dead", false):
				e.state = Eng.LIGHT_OFF
				e.hot_start = false
				message.emit("ENG %d RELIGHT" % (i + 1), 0)
				return
			if e.start and eng_mode_start and bleed_pressure and battery:
				e.state = Eng.CRANKING
				e.crank_t = 0.0
				# Fuel already on when the starter engages: it lights too early (hot start).
				e.hot_start = e.fuel
				message.emit("ENG %d START - STARTER ENGAGED" % (i + 1), 0)
		Eng.CRANKING:
			if not (bleed_pressure and e.start):
				e.state = Eng.OFF
				message.emit("ENG %d START ABORTED - NO BLEED AIR" % (i + 1), 1)
				return
			e.crank_t += dt
			if e.crank_t > 90.0 and not e.fuel:
				# Starter time limit: give the starter motor a rest.
				e.state = Eng.OFF
				e.start = false
				message.emit("ENG %d START ABORTED - STARTER TIME LIMIT" % (i + 1), 1)
				return
			e.n2 = move_toward(e.n2, 26.0, 4.0 * dt)
			e.n1 = move_toward(e.n1, 5.0, 1.2 * dt)
			if e.fuel:
				if e.n2 < 19.5:
					e.hot_start = true
				if e.hot_start:
					message.emit("ENG %d HOT START - FUEL TOO EARLY" % (i + 1), 1)
				e.state = Eng.LIGHT_OFF
				message.emit("ENG %d LIGHT OFF" % (i + 1), 0)
		Eng.LIGHT_OFF:
			if not e.fuel:
				e.state = Eng.OFF
				return
			e.n2 = move_toward(e.n2, 60.0, 6.0 * dt)
			e.n1 = move_toward(e.n1, 20.0, 3.0 * dt)
			var peak := 720.0 if e.hot_start else 590.0
			e.egt = move_toward(e.egt, peak if e.n2 < 45.0 else 420.0, 110.0 * dt)
			if e.n2 >= 59.5 and e.n1 >= 19.5:
				e.state = Eng.RUNNING
				e.start = false
				message.emit("ENG %d AVAIL" % (i + 1), 0)
		Eng.RUNNING:
			if not e.fuel:
				e.state = Eng.OFF
				message.emit("ENG %d SHUT DOWN" % (i + 1), 0)
				return
			# Spool-up is slow from idle, quicker once spooled (real turbofan behaviour).
			var rate := (6.0 + 10.0 * clampf((e.n1 - 20.0) / 40.0, 0.0, 1.0)) * spool_scale
			e.n1 = move_toward(e.n1, target_n1, rate * dt)
			e.n2 = 60.0 + (e.n1 - 20.0) * 0.48
			e.egt = move_toward(e.egt, 400.0 + (e.n1 - 20.0) * 5.2, 40.0 * dt)
		Eng.FAILED:
			# Fuel lever OFF secures the failed engine; it can then be restarted like a normal start.
			if not e.fuel:
				e.state = Eng.OFF
				e.hot_start = false
				message.emit("ENG %d SECURED - RESTART AVAILABLE" % (i + 1), 0)
				return
			e.n1 = move_toward(e.n1, 8.0, 5.0 * dt)
			e.n2 = move_toward(e.n2, 12.0, 5.0 * dt)
			e.egt = move_toward(e.egt, 150.0, 20.0 * dt)


func fail_engine(i: int) -> void:
	if engines[i].state == Eng.RUNNING:
		engines[i].state = Eng.FAILED
		engines[i]["dead"] = true
		message.emit("ENG %d FAIL" % (i + 1), 2)


func cycle_autobrake() -> void:
	autobrake = (autobrake + 1) % 4


func autobrake_name() -> String:
	return ["OFF", "LO", "MED", "MAX"][autobrake]


func throttle_detent_name() -> String:
	if reverse:
		return "REV"
	if throttle >= 0.985:
		return "TOGA"
	if absf(throttle - 0.92) < 0.025:
		return "FLX"
	if absf(throttle - 0.82) < 0.025:
		return "CL"
	if throttle <= 0.02:
		return "IDLE"
	return "MAN"


func engine_state_name(i: int) -> String:
	return ["OFF", "CRANK", "LIGHT-OFF", "RUN", "FAIL"][engines[i].state]
