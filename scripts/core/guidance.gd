class_name Guidance
extends RefCounted
## Flight director: computes where the aircraft should be going right now (takeoff climb,
## the route, or the ILS glide path) and turns it into pitch/roll commands for the PFD
## flight-director bars and a list of points for the 3D "sky path" hoops.

var w                      # Flight scene
var valid := false
var mode := ""             # TAKEOFF, NAV, APPROACH
var fd_pitch := 0.0        # commanded pitch, degrees
var fd_roll := 0.0         # commanded bank, degrees
var path: Array[Vector3] = []
var on_path := true
var flare_cue := false
var lateral_error_m := 0.0
var vertical_error_m := 0.0
var target_hdg := -1.0     # where the plane should point now, degrees (-1 = none)

const GS_TAN := 0.0524078   # tan(3 degrees)


func update() -> void:
	var fm: FlightModel = w.fm
	valid = false
	flare_cue = false
	target_hdg = -1.0
	path.clear()
	if fm.on_ground:
		_takeoff(fm)
		return
	var dev: Dictionary = w.ils
	var st: String = w.atc_state
	# Keep steering to the centre line over the runway itself during the flare.
	var over_runway: bool = not dev.is_empty() and fm.agl_ft < 300.0 and float(dev.get("along_m", -1.0)) < float(w.dest.length) and absf(dev.cross_m) < 300.0
	var approach: bool = not dev.is_empty() and (dev.ahead or over_runway) and dev.dist_m < 30000.0 and absf(dev.cross_m) < 6000.0 \
		and (st == "APPROACH" or st == "LANDING" or dev.dist_m < 16000.0 or over_runway)
	if approach:
		_approach(fm, dev)
	else:
		_nav(fm)


func _takeoff(fm: FlightModel) -> void:
	if not (w.on_runway and w.sys.throttle > 0.7 and not w.monitor.took_off):
		mode = ""
		return
	mode = "TAKEOFF"
	valid = true
	fd_roll = 0.0
	fd_pitch = 15.0 if fm.ias_kt >= w.vr - 3.0 else 0.0
	var dir := FlightModel.heading_vector(deg_to_rad(90.0))
	var start := fm.pos
	start.y = fm.pos.y - fm.agl - fm.gear_height
	for i in 9:
		var d := 700.0 + i * 450.0
		var h := maxf(0.0, d - 900.0) * 0.1 + 12.0
		path.append(start + dir * d + Vector3.UP * h)
	on_path = true


func _approach(fm: FlightModel, dev: Dictionary) -> void:
	mode = "APPROACH"
	valid = true
	var thr: Vector3 = w.dest.threshold
	var dir := FlightModel.heading_vector(deg_to_rad(float(w.dest.heading)))
	var gs_alt: float = thr.y + GS_TAN * maxf(float(dev.dist_m), 0.0) + fm.gear_height
	var target_alt := gs_alt
	if gs_alt > fm.pos.y + 40.0:
		target_alt = fm.pos.y          # below the glide path: hold level until it comes down to us
	var cross: float = dev.cross_m
	var target_hdg: float = float(w.dest.heading) - clampf(cross * 0.03, -30.0, 30.0)
	var vs_t := -fm.gs_kt / FlightModel.MS_TO_KT * GS_TAN + clampf((target_alt - fm.pos.y) * 0.12, -4.0, 4.0)
	if gs_alt > fm.pos.y + 40.0:
		vs_t = clampf((target_alt - fm.pos.y) * 0.1, -3.0, 3.0)
	_commands(fm, target_hdg, vs_t)
	lateral_error_m = cross
	vertical_error_m = fm.pos.y - gs_alt
	on_path = absf(cross) < 35.0 and absf(vertical_error_m) < 30.0
	flare_cue = fm.agl_ft < 40.0 and fm.vs_fpm < -200.0
	# Hoops along the glide path ahead of the aircraft, down to the threshold.
	var d: float = float(dev.dist_m) - 500.0
	while d > 300.0 and path.size() < 10:
		var along := 300.0 - d
		path.append(thr + dir * along + Vector3.UP * (GS_TAN * d + fm.gear_height + 8.0))
		d -= 380.0


func _nav(fm: FlightModel) -> void:
	if w.route.is_empty():
		mode = ""
		return
	mode = "NAV"
	valid = true
	var wp: Vector3 = w.route[clampi(w.route_index, 0, w.route.size() - 1)].pos
	var to := Vector2(wp.x - fm.pos.x, wp.z - fm.pos.z)
	var target_hdg := fposmod(rad_to_deg(atan2(to.x, -to.y)), 360.0)
	var target_alt: float = float(w.ap.alt_sel) / FlightModel.M_TO_FT
	var vs_t := clampf((target_alt - fm.pos.y) * 0.08, -9.0, 10.0)
	_commands(fm, target_hdg, vs_t)
	var hdg_err := wrapf(target_hdg - fm.heading_deg, -180.0, 180.0)
	vertical_error_m = fm.pos.y - target_alt
	on_path = absf(hdg_err) < 12.0 and (absf(vertical_error_m) < 90.0 or signf(fm.vel.y) == signf(-vertical_error_m))
	# Hoops: a smooth path toward the waypoint, climbing/descending at a comfortable gradient.
	var dir2 := to.normalized() if to.length() > 1.0 else Vector2(sin(fm.heading), -cos(fm.heading))
	var dir := Vector3(dir2.x, 0.0, dir2.y)
	var alt := fm.pos.y
	for i in 8:
		var d := 500.0 + i * 500.0
		if d > to.length():
			break
		var gradient := 0.06 if target_alt > alt else -0.05
		var a := alt + clampf(target_alt - alt, -absf(gradient) * d, absf(gradient) * d)
		path.append(Vector3(fm.pos.x, 0.0, fm.pos.z) + dir * d + Vector3.UP * a)


func _commands(fm: FlightModel, target_hdg: float, vs_t: float) -> void:
	self.target_hdg = target_hdg
	var hdg_err := wrapf(target_hdg - fm.heading_deg, -180.0, 180.0)
	fd_roll = clampf(hdg_err * 1.6, -25.0, 25.0)
	var v := maxf(fm.tas, 30.0)
	var gamma_t := asin(clampf(vs_t / v, -0.3, 0.3))
	fd_pitch = clampf(rad_to_deg(gamma_t + fm.alpha), -10.0, 20.0)
