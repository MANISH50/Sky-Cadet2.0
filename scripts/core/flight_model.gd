class_name FlightModel
extends RefCounted
## Flight dynamics for the SC-320, a generic twin-jet airliner.
##
## Units are SI internally: metres, m/s, kg, newtons, radians.
## World axes: +Y up, heading 0 = north = -Z, heading 90 = east = +X.
## Aircraft body axes: -Z forward (nose), +Y up, +X right wing.
##
## The model is a force-based point mass with a body-frame rotational model:
## - lift/drag from angle of attack, flap/gear/spoiler configuration, ground effect, stall
## - thrust from the engines (supplied by AircraftSystems), with altitude and speed lapse
## - pitch is driven by the elevator plus static stability toward the trimmed angle of attack
## - yaw "weathervanes" into the relative wind, so banking produces a real coordinated turn
## - ground roll with nosewheel steering, rolling friction, wheel brakes and reverse thrust

const G := 9.80665
const RHO0 := 1.225
const MS_TO_KT := 1.943844
const M_TO_FT := 3.28084
const FLAP_DETENTS := [0, 1, 5, 15, 30]          # flap lever positions in degrees
const FLAP_DCL := {0: 0.0, 1: 0.25, 5: 0.5, 15: 0.75, 30: 1.0}
const FLAP_DCD := {0: 0.0, 1: 0.006, 5: 0.014, 15: 0.035, 30: 0.075}

# ---------------------------------------------------------------- airframe
var wing_area := 122.6
var wing_span := 34.1
var empty_mass := 42600.0
var max_thrust_per_engine := 108000.0
var wheelbase := 12.6
var gear_height := 3.3                 # fuselage centre above ground when sitting on the wheels
var tail_strike_pitch := deg_to_rad(11.5)
var cl0 := 0.2
var cl_alpha := 5.5                    # per radian
var cd0 := 0.022
var k_induced := 0.045
# Type data (see data/aircraft.json and load_type()). Defaults are the SC-320.
var type_id := "SC-320"
var type_name := "Cadet 320"
var engine_kind := "jet"               # jet or turboprop
var vmo_kt := 350.0
var gear_limit_kt := 250.0
var flap_limits := [350.0, 230.0, 215.0, 200.0, 185.0]   # per flap detent, knots
var pitch_rate_deg := 4.5              # full-stick pitch rate (deg/s) at full authority
var roll_rate_deg := 16.0              # full-stick roll rate (deg/s)
var pitch_lag := 3.0                   # how quickly the pitch rate follows the stick (1/s)
var roll_lag := 2.5
var thrust_speed_lapse := 0.0022       # thrust loss per m/s of airspeed
var cruise_fl := 100
var eye_height := 0.0                  # cockpit eye offset vs the SC-320 (m)

# ---------------------------------------------------------------- state
var pos := Vector3(0, 3.3, 0)
var vel := Vector3.ZERO
var basis := Basis.IDENTITY
var q := 0.0   # body pitch rate (rad/s, + nose up)
var p := 0.0   # body roll rate (rad/s, + right wing down)
var r := 0.0   # body yaw rate (rad/s, + nose right)
var on_ground := true
var fuel_kg := 8000.0
var payload_kg := 0.0
var alpha_trim := deg_to_rad(4.0)
var flaps_deg := 0.0
var gear_pos := 1.0       # 1 = down and locked, 0 = up
var spoilers := 0.0       # 0..1 deployed
var steer_angle := 0.0
var _prev_flap_dcl := -1.0
var _trim_goal := INF

# ---------------------------------------------------------------- pilot inputs
var elevator := 0.0   # -1 push .. +1 pull
var aileron := 0.0    # -1 left .. +1 right
var rudder := 0.0     # -1 left .. +1 right (also nosewheel tiller on the ground)
var brake := 0.0      # 0..1 toe brakes
var wet := false      # rain on the runway: the brakes grip less
var auto_trim := true

# ---------------------------------------------------------------- environment
var wind_from_deg := 270.0
var wind_kt := 0.0
var gust_kt := 0.0
var turbulence := 0.0      # 0..1
var ground_height := func(_x: float, _z: float) -> float: return 0.0
var surface_type := func(_x: float, _z: float) -> String: return "paved"

# ---------------------------------------------------------------- engines (set by AircraftSystems)
var engine_thrust_frac := [0.0, 0.0]   # -0.45..1, negative = reverse
var engine_fail_drag := [0.0, 0.0]

# ---------------------------------------------------------------- outputs (read by UI / scoring)
var alpha := 0.0
var beta := 0.0
var ias := 0.0          # indicated (equivalent) airspeed m/s
var tas := 0.0
var mach := 0.0
var g_load := 1.0
var stalled := false
var stall_warning := false
var thrust_total := 0.0
var lift_force := 0.0
var drag_force := 0.0
var touchdown_vs := 0.0       # m/s at last touchdown (negative)
var touchdown_event := false  # true for the one step where wheels touched down
var liftoff_event := false
var tail_strike := false
var belly_contact := false
var agl := 0.0
var sim_time := 0.0
var _noise := FastNoiseLite.new()
var _last_vel := Vector3.ZERO


func _init() -> void:
	_noise.seed = 7
	_noise.frequency = 0.35


# ======================================================================= derived values
var mass: float:
	get: return empty_mass + fuel_kg + payload_kg

var pitch: float:
	get: return basis.get_euler(EULER_ORDER_YXZ).x

var roll: float:  ## + right wing down
	get: return -basis.get_euler(EULER_ORDER_YXZ).z

var heading: float:  ## radians, 0..TAU, clockwise from north
	get: return fposmod(-basis.get_euler(EULER_ORDER_YXZ).y, TAU)

var heading_deg: float:
	get: return rad_to_deg(heading)

var pitch_deg: float:
	get: return rad_to_deg(pitch)

var roll_deg: float:
	get: return rad_to_deg(roll)

var ias_kt: float:
	get: return ias * MS_TO_KT

var gs_kt: float:
	get: return Vector2(vel.x, vel.z).length() * MS_TO_KT

var alt_ft: float:
	get: return pos.y * M_TO_FT

var agl_ft: float:
	get: return agl * M_TO_FT

var vs_fpm: float:
	get: return vel.y * M_TO_FT * 60.0

var alpha_deg: float:
	get: return rad_to_deg(alpha)

var track_deg: float:
	get: return fposmod(rad_to_deg(atan2(vel.x, -vel.z)), 360.0)


static func heading_vector(hdg_rad: float) -> Vector3:
	return Vector3(sin(hdg_rad), 0.0, -cos(hdg_rad))


static func density(alt_m: float) -> float:
	var h := clampf(alt_m, -500.0, 11000.0)
	var t := 288.15 - 0.0065 * h
	return RHO0 * pow(t / 288.15, 4.256)


static func speed_of_sound(alt_m: float) -> float:
	var h := clampf(alt_m, -500.0, 11000.0)
	return sqrt(1.4 * 287.05 * (288.15 - 0.0065 * h))


static func flap_detent_deg(index: int) -> float:
	return float(FLAP_DETENTS[clampi(index, 0, FLAP_DETENTS.size() - 1)])


func flap_dcl() -> float:
	return _interp_table(FLAP_DCL, flaps_deg)


func flap_dcd() -> float:
	return _interp_table(FLAP_DCD, flaps_deg)


func critical_alpha() -> float:
	return deg_to_rad(15.0 + 3.0 * clampf(flaps_deg / 30.0, 0.0, 1.0))


func cl_max() -> float:
	return cl0 + flap_dcl() + cl_alpha * critical_alpha()


## 1-g stall speed (indicated, m/s) for the current weight and a given flap setting.
func stall_speed(flap_deg: float = -1.0) -> float:
	var saved := flaps_deg
	if flap_deg >= 0.0:
		flaps_deg = flap_deg
	var clm := cl_max()
	flaps_deg = saved
	return sqrt(2.0 * mass * G / (RHO0 * wing_area * clm))


## Takeoff and landing reference speeds in knots, like a real performance calculation.
func v_speeds() -> Dictionary:
	var vs_to := stall_speed(5.0) * MS_TO_KT
	var vs_ldg := stall_speed(30.0) * MS_TO_KT
	var vr := roundf(vs_to * 1.17)
	return {
		"v1": vr - 3.0,
		"vr": vr,
		"v2": roundf(vs_to * 1.25),
		"vref": roundf(vs_ldg * 1.23),
		"vapp": roundf(vs_ldg * 1.23) + 5.0,
		"vs_clean": roundf(stall_speed(0.0) * MS_TO_KT),
		"green_dot": roundf(stall_speed(0.0) * MS_TO_KT * 1.28),
	}


## Maximum speed allowed for each flap setting (placard speeds, knots).
func flap_limit_kt(flap_deg: float) -> float:
	var i := 0
	for d in FLAP_DETENTS:
		if flap_deg > float(d) + 0.5:
			i += 1
	return float(flap_limits[clampi(i, 0, flap_limits.size() - 1)])


## Highest speed allowed right now (VMO, flap and gear limits), knots.
func max_speed_kt() -> float:
	var v := minf(vmo_kt, flap_limit_kt(flaps_deg))
	if gear_pos > 0.05:
		v = minf(v, gear_limit_kt)
	return v


## Angle of attack that gives exactly 1 g (along the flight path) at the current speed.
func alpha_1g() -> float:
	var qbar := 0.5 * density(pos.y) * tas * tas
	var gam := asin(clampf(vel.y / maxf(tas, 1.0), -0.9, 0.9))
	var cl_needed := mass * G * cos(gam) / maxf(qbar * wing_area, 1.0)
	return clampf((cl_needed - cl0 - flap_dcl()) / cl_alpha, deg_to_rad(-4.0), critical_alpha() - deg_to_rad(1.0))


## Loads an aircraft type from data/aircraft.json. Missing keys keep the SC-320 values.
func load_type(spec: Dictionary) -> void:
	if spec.is_empty():
		return
	type_id = str(spec.get("id", type_id))
	type_name = str(spec.get("name", type_name))
	var a: Dictionary = spec.get("airframe", {})
	wing_area = float(a.get("wing_area", wing_area))
	wing_span = float(a.get("wing_span", wing_span))
	empty_mass = float(a.get("empty_mass", empty_mass))
	max_thrust_per_engine = float(a.get("thrust_per_engine", max_thrust_per_engine))
	wheelbase = float(a.get("wheelbase", wheelbase))
	gear_height = float(a.get("gear_height", gear_height))
	tail_strike_pitch = deg_to_rad(float(a.get("tail_strike_deg", rad_to_deg(tail_strike_pitch))))
	cl0 = float(a.get("cl0", cl0))
	cl_alpha = float(a.get("cl_alpha", cl_alpha))
	cd0 = float(a.get("cd0", cd0))
	k_induced = float(a.get("k_induced", k_induced))
	var l: Dictionary = spec.get("limits", {})
	vmo_kt = float(l.get("vmo_kt", vmo_kt))
	gear_limit_kt = float(l.get("gear_kt", gear_limit_kt))
	if l.has("flaps_kt"):
		flap_limits = l.flaps_kt.duplicate()
	var h: Dictionary = spec.get("handling", {})
	pitch_rate_deg = float(h.get("pitch_rate", pitch_rate_deg))
	roll_rate_deg = float(h.get("roll_rate", roll_rate_deg))
	pitch_lag = float(h.get("pitch_lag", pitch_lag))
	roll_lag = float(h.get("roll_lag", roll_lag))
	var e: Dictionary = spec.get("engines", {})
	engine_kind = str(e.get("kind", engine_kind))
	thrust_speed_lapse = float(e.get("speed_lapse", thrust_speed_lapse))
	cruise_fl = int(spec.get("cruise_fl", cruise_fl))
	eye_height = float(spec.get("visual", {}).get("eye_height", 0.0))
	gear_height = float(a.get("gear_height", gear_height))
	pos.y = maxf(pos.y, gear_height)


func wind_vector() -> Vector3:
	# Wind is reported as the direction it blows FROM.
	var to_dir := heading_vector(deg_to_rad(wind_from_deg + 180.0))
	var h := maxf(agl, 0.0)
	var profile := clampf(0.55 + 0.45 * (h / 300.0), 0.55, 1.0)  # weaker near the ground
	var gust := 0.0
	if gust_kt > 0.0:
		gust = (_noise.get_noise_1d(sim_time * 0.6) * 0.5 + 0.5) * gust_kt
	return to_dir * (wind_kt + gust) / MS_TO_KT * profile


func set_heading_on_ground(hdg_rad: float, pitch_rad: float = 0.0) -> void:
	basis = Basis.from_euler(Vector3(pitch_rad, -hdg_rad, 0.0), EULER_ORDER_YXZ)


func place_on_ground(position: Vector3, hdg_deg: float) -> void:
	var gh: float = ground_height.call(position.x, position.z)
	pos = Vector3(position.x, gh + gear_height, position.z)
	vel = Vector3.ZERO
	q = 0.0; p = 0.0; r = 0.0
	set_heading_on_ground(deg_to_rad(hdg_deg))
	on_ground = true
	gear_pos = 1.0
	agl = 0.0


func place_in_air(position: Vector3, hdg_deg: float, speed_kt: float, flight_path_deg: float = 0.0) -> void:
	pos = position
	var spd := speed_kt / MS_TO_KT
	var dir := heading_vector(deg_to_rad(hdg_deg))
	var gam := deg_to_rad(flight_path_deg)
	vel = dir * spd * cos(gam) + Vector3.UP * spd * sin(gam)
	# Pitch so the wing is producing 1 g at this speed.
	var qbar := 0.5 * density(pos.y) * spd * spd
	var cl_needed := mass * G / maxf(qbar * wing_area, 1.0)
	var a := clampf((cl_needed - cl0 - flap_dcl()) / cl_alpha, deg_to_rad(-2.0), deg_to_rad(12.0))
	alpha_trim = a
	basis = Basis.from_euler(Vector3(gam + a, -deg_to_rad(hdg_deg), 0.0), EULER_ORDER_YXZ)
	q = 0.0; p = 0.0; r = 0.0
	on_ground = false
	tas = spd
	var gh: float = ground_height.call(pos.x, pos.z)
	agl = pos.y - gear_height - gh


# ======================================================================= simulation step
func step(dt: float) -> void:
	sim_time += dt
	touchdown_event = false
	liftoff_event = false
	basis = basis.orthonormalized()
	var fwd := -basis.z
	var up := basis.y
	var right := basis.x
	var rho := density(pos.y)
	var gh: float = ground_height.call(pos.x, pos.z)
	agl = pos.y - gear_height - gh

	var wind := wind_vector()
	var turb := Vector3.ZERO
	if turbulence > 0.0 and agl > 3.0:
		var t := sim_time
		turb = Vector3(_noise.get_noise_2d(t, 11.0), _noise.get_noise_2d(t, 47.0) * 1.6, _noise.get_noise_2d(t, 91.0)) * turbulence * 6.0
	var air := vel - wind - turb
	var v := air.length()
	tas = v
	var qbar := 0.5 * rho * v * v
	ias = sqrt(2.0 * qbar / RHO0)
	mach = v / speed_of_sound(pos.y)

	alpha = 0.0
	beta = 0.0
	if v > 2.0:
		alpha = atan2(-air.dot(up), air.dot(fwd))
		beta = asin(clampf(air.dot(right) / v, -1.0, 1.0))

	# ---------------------------------------------------- aerodynamic coefficients
	# Flap trim compensation (as fly-by-wire airliners do): when flaps move, the trimmed
	# angle of attack changes so the wing keeps the same lift instead of ballooning.
	var fdcl := flap_dcl()
	if _prev_flap_dcl >= 0.0 and auto_trim and not on_ground:
		alpha_trim = clampf(alpha_trim - (fdcl - _prev_flap_dcl) / cl_alpha, deg_to_rad(-4.0), deg_to_rad(13.0))
		if _trim_goal != INF:
			_trim_goal = clampf(_trim_goal - (fdcl - _prev_flap_dcl) / cl_alpha, deg_to_rad(-4.0), deg_to_rad(13.0))
	_prev_flap_dcl = fdcl
	var a_crit := critical_alpha()
	var cl := cl0 + flap_dcl() + cl_alpha * alpha
	stalled = false
	if alpha > a_crit:
		stalled = not on_ground
		var cl_peak := cl0 + flap_dcl() + cl_alpha * a_crit
		cl = cl_peak * maxf(0.5, 1.0 - (alpha - a_crit) * 3.5)
	elif alpha < deg_to_rad(-12.0):
		cl = (cl0 + flap_dcl() + cl_alpha * deg_to_rad(-12.0)) * 0.8
	stall_warning = alpha > a_crit - deg_to_rad(2.5) and not on_ground and v > 20.0
	cl *= 1.0 - 0.45 * spoilers
	var ge := 1.0
	if agl < wing_span:
		var hb := maxf(agl + 2.0, 0.5) / wing_span
		ge = clampf((16.0 * hb) * (16.0 * hb) / (1.0 + (16.0 * hb) * (16.0 * hb)), 0.35, 1.0)
		cl *= 1.0 + 0.08 * (1.0 - ge)
	var cd := cd0 + k_induced * cl * cl * ge + flap_dcd() + 0.018 * gear_pos + 0.06 * spoilers
	cd += engine_fail_drag[0] + engine_fail_drag[1]
	if stalled:
		cd += 0.12
	if mach > 0.78:
		cd += 2.0 * pow(mach - 0.78, 2.0)
	# Airframe drag rises steeply near the maximum operating speed (a soft "speed wall"), so
	# climb thrust in level flight settles just below VMO instead of running away.
	var over := ias * MS_TO_KT - (vmo_kt - 40.0)
	if over > 0.0:
		cd += 0.028 * pow(over / 30.0, 2.0)

	lift_force = cl * qbar * wing_area
	drag_force = cd * qbar * wing_area
	var force := Vector3.ZERO
	if v > 1.0:
		var vd := air / v
		var lift_dir := right.cross(vd).normalized()
		force += lift_dir * lift_force - vd * drag_force
		force += -right * beta * qbar * wing_area * 0.55

	# ---------------------------------------------------- thrust
	var lapse := pow(rho / RHO0, 0.75) * clampf(1.0 - thrust_speed_lapse * v, 0.3, 1.0)
	var t0: float = engine_thrust_frac[0] * max_thrust_per_engine * lapse
	var t1: float = engine_thrust_frac[1] * max_thrust_per_engine * lapse
	thrust_total = t0 + t1
	force += fwd * thrust_total

	var m := mass
	force += Vector3.DOWN * m * G

	# ---------------------------------------------------- rotation
	var auth := clampf(qbar / 3200.0, 0.0, 1.0)
	var stab := clampf(qbar / 2200.0, 0.0, 1.0)
	if on_ground:
		_ground_rotation(dt, auth, v, gh, t0, t1)
	else:
		_air_rotation(dt, auth, stab, t0, t1)

	# ---------------------------------------------------- ground forces
	if on_ground:
		var horiz := Vector3(vel.x, 0.0, vel.z)
		var fwd_h := Vector3(fwd.x, 0.0, fwd.z).normalized()
		var right_h := Vector3(right.x, 0.0, right.z).normalized()
		var normal := maxf(0.0, m * G - lift_force * up.y)
		var surf: String = surface_type.call(pos.x, pos.z)
		var mu_roll := 0.015 if surf == "paved" else 0.07
		var mu_brake := 0.45 * clampf(brake, 0.0, 1.0) * (0.6 if wet and surf == "paved" else 1.0)
		var speed_fwd := horiz.dot(fwd_h)
		var fric := (mu_roll + mu_brake) * normal
		var fric_acc := fric / m
		var other_acc := force.dot(fwd_h) / m
		if absf(speed_fwd) < 0.3 and absf(other_acc) <= fric_acc:
			# Static friction holds the aircraft still (e.g. parking brake set).
			force -= fwd_h * force.dot(fwd_h)
			vel -= fwd_h * speed_fwd
		else:
			force -= fwd_h * signf(speed_fwd if absf(speed_fwd) > 0.01 else other_acc) * fric
		# Tyres resist sideways motion.
		var side_speed := horiz.dot(right_h)
		vel -= right_h * side_speed * minf(1.0, dt * 6.0)

	var acc := force / m
	var v_before := vel
	vel += acc * dt
	pos += vel * dt

	# ---------------------------------------------------- ground contact
	gh = ground_height.call(pos.x, pos.z)
	var wheel_h := gear_height if gear_pos > 0.95 else 1.9
	var contact_y := gh + wheel_h
	belly_contact = false
	if pos.y <= contact_y:
		if not on_ground:
			touchdown_vs = vel.y
			touchdown_event = true
			if gear_pos < 0.95:
				belly_contact = true
		pos.y = contact_y
		if vel.y < 0.0:
			vel.y = 0.0
		on_ground = true
	elif on_ground and (pos.y > contact_y + 0.3 or vel.y > 0.2):
		on_ground = false
		liftoff_event = true
		# Trim for the climb-out angle of attack so the nose doesn't drop after liftoff
		# (also clears any trim left over from a touch-and-go).
		alpha_trim = clampf(alpha, deg_to_rad(-3.0), deg_to_rad(12.0))
	agl = pos.y - gear_height - gh
	# Load factor felt by the occupants: real acceleration (including the ground reaction), filtered.
	var felt := ((vel - v_before) / dt + Vector3.UP * G).dot(up) / G
	g_load = lerpf(g_load, felt, minf(1.0, dt / 0.15))
	if on_ground and pitch > tail_strike_pitch:
		tail_strike = true


func _air_rotation(dt: float, auth: float, stab: float, t0: float, t1: float) -> void:
	if auto_trim and not stalled:
		# Auto-trim (like fly-by-wire "flight path stability"): while the stick is held, the trim
		# follows the angle of attack, but never further than about 0.6 g from straight flight;
		# when the stick is let go it settles on 1 g, so the flight path stays where it was put
		# instead of the nose creeping up or down.
		var a1 := alpha_1g()
		var qs := maxf(0.5 * density(pos.y) * tas * tas * wing_area, 1.0)
		var margin := 0.6 * mass * G / qs / cl_alpha
		if absf(elevator) > 0.04:
			alpha_trim = lerpf(alpha_trim, clampf(alpha, a1 - margin, a1 + margin), dt * 0.6)
			_trim_goal = INF
		else:
			# Let go: trim for 1 g at the speed we have now, then keep that speed (a stable airliner).
			if _trim_goal == INF:
				_trim_goal = a1
			alpha_trim = lerpf(alpha_trim, _trim_goal, dt * 0.8)
		alpha_trim = clampf(alpha_trim, deg_to_rad(-4.0), deg_to_rad(13.0))
	# Softer stick at high speed: the same drag gives a similar climb rate at any speed.
	var spd_scale := clampf(200.0 / maxf(ias * MS_TO_KT, 1.0), 0.75, 1.0)
	var q_target := elevator * deg_to_rad(pitch_rate_deg) * maxf(auth, 0.18) * spd_scale
	q_target += (alpha_trim - alpha) * 1.1 * stab
	if stalled:
		q_target -= deg_to_rad(2.5)   # nose drops in a stall
	q = lerpf(q, q_target, minf(1.0, dt * pitch_lag))

	var p_target := aileron * deg_to_rad(roll_rate_deg) * maxf(auth, 0.2)
	# Slight roll stability toward wings level beyond 33 degrees of bank (spiral stability of an airliner).
	var rl := roll
	if absf(rl) > deg_to_rad(33.0):
		p_target -= signf(rl) * deg_to_rad(3.0)
	p = lerpf(p, p_target, minf(1.0, dt * roll_lag))

	var r_target := beta * 2.2 * stab + rudder * deg_to_rad(3.5) * auth
	r_target += (t0 - t1) / max_thrust_per_engine * deg_to_rad(2.4)
	r = lerpf(r, r_target, minf(1.0, dt * 2.0))

	# Rotate in the body frame: pitch about +X, yaw about -Y (nose right), roll about -Z (right wing down).
	basis = basis * Basis.from_euler(Vector3(q * dt, -r * dt, -p * dt), EULER_ORDER_YXZ)


func _ground_rotation(dt: float, auth: float, v: float, gh: float, t0: float, t1: float) -> void:
	var e := basis.get_euler(EULER_ORDER_YXZ)
	var pit := e.x
	var hdg := -e.y
	# Nose wheel steering: large angle at taxi speed, small at takeoff speed, plus rudder at speed.
	var gs := Vector2(vel.x, vel.z).length()
	# The usable tiller angle shrinks quickly with speed (70 deg at walking pace, 8 deg by 40 kt).
	var max_steer := lerpf(deg_to_rad(70.0), deg_to_rad(8.0), sqrt(clampf(gs / 20.0, 0.0, 1.0)))
	# Progressive tiller: small deflections give fine control, full deflection a tight turn.
	steer_angle = lerpf(steer_angle, rudder * absf(rudder) * max_steer, minf(1.0, dt * 4.0))
	var fwd_speed := Vector3(vel.x, 0, vel.z).dot(heading_vector(hdg))
	var yaw_rate := 0.0
	if pit < deg_to_rad(1.0):
		yaw_rate = fwd_speed * tan(steer_angle) / wheelbase
		# The tyres can't turn harder than about 0.3 g sideways: beyond that they slide.
		var max_rate := 0.3 * G / maxf(absf(fwd_speed), 0.5)
		yaw_rate = clampf(yaw_rate, -max_rate, max_rate)
	yaw_rate += rudder * deg_to_rad(3.0) * auth * 0.5
	yaw_rate += (t0 - t1) / max_thrust_per_engine * deg_to_rad(1.2)
	# Crosswind weathervaning at speed.
	yaw_rate += beta * 0.6 * auth
	hdg += yaw_rate * dt
	r = yaw_rate

	# Pitch: rotation needs airflow over the elevator.
	var weight_ratio := clampf(lift_force / (mass * G), 0.0, 1.2)
	var q_cmd := elevator * deg_to_rad(3.5) * auth
	if pit > 0.0:
		q_cmd -= deg_to_rad(2.0) * (1.0 - clampf(weight_ratio, 0.0, 1.0)) * (1.0 if elevator < 0.6 * auth else 0.3)
	q = lerpf(q, q_cmd, minf(1.0, dt * 4.0))
	pit = maxf(0.0, pit + q * dt)
	if pit <= 0.0 and q < 0.0:
		q = 0.0
	p = 0.0
	basis = Basis.from_euler(Vector3(pit, -hdg, 0.0), EULER_ORDER_YXZ)
	# Keep horizontal velocity aligned with the wheels when rolling slowly.
	if gs > 0.05:
		var dir := heading_vector(hdg)
		var horiz := Vector3(vel.x, 0, vel.z)
		var along := horiz.dot(dir)
		var aligned := dir * along
		vel.x = lerpf(vel.x, aligned.x, minf(1.0, dt * 5.0))
		vel.z = lerpf(vel.z, aligned.z, minf(1.0, dt * 5.0))


static func _interp_table(table: Dictionary, x: float) -> float:
	var keys := table.keys()
	keys.sort()
	if x <= keys[0]:
		return table[keys[0]]
	for i in range(1, keys.size()):
		if x <= keys[i]:
			var k0: float = keys[i - 1]
			var k1: float = keys[i]
			return lerpf(table[keys[i - 1]], table[keys[i]], (x - k0) / (k1 - k0))
	return table[keys[keys.size() - 1]]
