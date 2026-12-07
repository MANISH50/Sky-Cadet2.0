class_name Autopilot
extends RefCounted
## Flight Control Unit (FCU) style autopilot and autothrust.
## Lateral modes: HDG, LOC.  Vertical modes: ALT (with automatic level-off), VS, GS.

var ap_on := false
var athr_on := false:
	set(v):
		if v and not athr_on:
			_spd_int = 0.0      # fresh start: no stale integrator surge
		athr_on = v
var hdg_sel := 90.0      # degrees
var alt_sel := 5000.0    # feet
var spd_sel := 250.0     # knots
var vs_sel := 0.0        # feet per minute (0 = level change / managed)
var appr_armed := false
var lateral_mode := "HDG"
var vertical_mode := "ALT"
var loc_captured := false
var gs_captured := false
var nav_bearing := -1.0   # course to fly for the route (leg + intercept), set by the flight scene (-1 = none)
var thr_limit := 0.82     # autothrust never commands more than climb thrust (set to 1.0 with an engine out)
var vs_target := 0.0      # last commanded vertical speed (fpm), for displays
var gear_height := 3.3

var _spd_int := 0.0
var _approach: Dictionary = {}   # runway data for LOC/GS, set by the flight scene


func set_approach(data: Dictionary) -> void:
	_approach = data


func engage(fm: FlightModel) -> void:
	ap_on = true
	hdg_sel = roundf(fm.heading_deg)
	if vertical_mode != "GS":
		vertical_mode = "ALT"
	_spd_int = 0.0


## Leave the approach (LOC/GS) and fly the route again: used for a new circuit.
func back_to_nav() -> void:
	loc_captured = false
	gs_captured = false
	appr_armed = false
	lateral_mode = "NAV"
	if vertical_mode == "GS":
		vertical_mode = "ALT"


func disengage() -> void:
	ap_on = false
	loc_captured = false
	gs_captured = false
	appr_armed = false
	lateral_mode = "HDG"
	if vertical_mode == "GS":
		vertical_mode = "ALT"


## Returns overrides for {elevator, aileron, rudder, throttle}; keys absent if not controlled.
func update(dt: float, fm: FlightModel, sys: AircraftSystems) -> Dictionary:
	var out := {}
	gear_height = fm.gear_height
	if athr_on and fm.on_ground:
		athr_on = false     # autothrust is for flying; on the ground the pilot sets thrust
	if athr_on:
		# Speed protection: never chase a speed above the flap / gear / VMO limit.
		var err := minf(spd_sel, fm.max_speed_kt() - 8.0) - fm.ias_kt
		var base := 0.42 + 0.25 * clampf(fm.pos.y / 9000.0, 0.0, 1.0)
		var raw := base + err * 0.04 + _spd_int
		# Anti-windup: only integrate while the thrust is not already at a limit.
		if (raw < thr_limit or err < 0.0) and (raw > 0.0 or err > 0.0):
			_spd_int = clampf(_spd_int + err * dt * 0.02, -0.4, 0.4)
		out["throttle"] = clampf(base + err * 0.04 + _spd_int, 0.0, thr_limit)
	if not ap_on:
		return out
	if fm.on_ground:
		disengage()
		return out

	# ------------------------------------------------ lateral
	var target_hdg := hdg_sel
	if lateral_mode == "NAV":
		if nav_bearing >= 0.0:
			target_hdg = nav_bearing
		hdg_sel = roundf(target_hdg)
	if appr_armed and not _approach.is_empty():
		var dev: Dictionary = ils_deviation(fm.pos)
		if not loc_captured and absf(dev.loc_deg) < 2.5 and dev.dist_m < 40000.0 and dev.ahead:
			loc_captured = true
			lateral_mode = "LOC"
		if loc_captured:
			var course: float = _approach.heading
			var cross_m: float = dev.cross_m
			target_hdg = course - clampf(cross_m * 0.035, -25.0, 25.0)
			# The glideslope is usable inside ~15 nm and is captured once on the localizer.
			# From below as usual, or from above (a late turn onto final): then it dives gently onto the path.
			if not gs_captured and dev.gs_deg > -0.2 and dev.gs_deg < 1.6 and dev.dist_m > 3000.0 * clampf(dev.gs_deg, 0.2, 1.6) and dev.dist_m < 28000.0 and absf(dev.loc_deg) < 1.0:
				gs_captured = true
				vertical_mode = "GS"
	# NAV and LOC steer the track over the ground (so wind can't push the plane off the line).
	var cur := fm.heading_deg
	if (lateral_mode == "NAV" or loc_captured) and fm.gs_kt > 60.0:
		cur = fm.track_deg
	var hdg_err := wrapf(target_hdg - cur, -180.0, 180.0)
	var bank_t := clampf(hdg_err * 1.6, -25.0, 25.0)
	var aileron := clampf((bank_t - fm.roll_deg) * 0.08 - rad_to_deg(fm.p) * 0.03, -1.0, 1.0)
	out["aileron"] = aileron

	# ------------------------------------------------ vertical
	var alt_ft := fm.alt_ft
	var vs_target_fpm := 0.0
	match vertical_mode:
		"ALT":
			# One smooth law: the climb rate eases off steadily as the selected height comes near.
			var e := alt_sel - alt_ft
			var climb_rate := 1800.0 if e > 0 else 1600.0
			if vs_sel != 0.0:
				climb_rate = absf(vs_sel)
			vs_target_fpm = clampf(e * 2.0, -climb_rate, climb_rate)
		"VS":
			vs_target_fpm = vs_sel
			# Capture the selected height when the climb/descent reaches it.
			var e2 := alt_sel - alt_ft
			if signf(e2) == signf(vs_sel) and absf(e2) * 2.0 < absf(vs_sel):
				vertical_mode = "ALT"
				vs_sel = 0.0
		"GS":
			var dev: Dictionary = ils_deviation(fm.pos)
			var gs_fpm := -fm.gs_kt * 101.27 * tan(deg_to_rad(3.0))   # ground speed (fpm) * slope
			vs_target_fpm = gs_fpm + clampf(-dev.gs_deg * 1400.0, -450.0, 700.0)   # gentle when diving onto it from above
	if not athr_on:
		# Without autothrust, protect the airspeed by limiting the climb rate.
		var vs_t := fm.v_speeds()
		if fm.ias_kt < vs_t.vs_clean * 1.15 + fm.flaps_deg and vs_target_fpm > 0.0:
			vs_target_fpm = 0.0
	var v := maxf(fm.tas, 30.0)
	var gamma_t := asin(clampf(vs_target_fpm / 196.85 / v, -0.3, 0.3))
	var gamma := asin(clampf(fm.vel.y / v, -0.9, 0.9))
	var elev := clampf((gamma_t - gamma) * 9.0 - fm.q * 2.0, -0.8, 0.8)
	out["elevator"] = elev
	vs_target = vs_target_fpm
	return out




## ILS geometry relative to the runway threshold.
## Returns loc_deg (+ = aircraft right of course), gs_deg (+ = above glideslope), dist_m, cross_m.
func ils_deviation(pos: Vector3) -> Dictionary:
	if _approach.is_empty():
		return {"loc_deg": 0.0, "gs_deg": 0.0, "dist_m": 0.0, "cross_m": 0.0, "ahead": false}
	return ils_deviation_for(_approach, pos, gear_height)


## gear_h: height of the aircraft reference point above its wheels; the glideslope is flown by the wheels.
static func ils_deviation_for(appr: Dictionary, pos: Vector3, gear_h := 0.0) -> Dictionary:
	var thr: Vector3 = appr.threshold
	var hdg := deg_to_rad(float(appr.heading))
	var dir := FlightModel.heading_vector(hdg)
	var right := Vector3(cos(hdg), 0.0, sin(hdg))
	var rel := pos - thr
	var along := rel.dot(dir)          # negative before the threshold
	var cross := rel.dot(right)
	var dist := -along + 300.0         # glideslope antenna ~300 m past the threshold
	var loc_deg := rad_to_deg(atan2(cross, maxf(-along + float(appr.length), 1.0)))
	var gs_angle := rad_to_deg(atan2(rel.y - gear_h, maxf(dist, 1.0)))
	return {
		"loc_deg": loc_deg,
		"gs_deg": gs_angle - 3.0,
		"dist_m": dist,
		"cross_m": cross,
		"along_m": along,
		"ahead": along < 0.0,
	}
