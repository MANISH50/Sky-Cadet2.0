class_name ReplayPlayer
extends Node
## Instant landing replay with cinematic cameras: chase, tower and wheel cams, slow motion
## around touchdown and a live data overlay.

signal ended

var w
var clip: Array = []
var playing := false
var _t := 0.0
var _t0 := 0.0
var _t_end := 0.0
var _touch_t := -1.0
var _fm := FlightModel.new()
var _sys := AircraftSystems.new()
var _overlay: PanelContainer
var _label: Label
var _cam_name := ""


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func start(p_clip: Array, touchdown_index_in_clip: int) -> bool:
	if p_clip.size() < 30:
		return false
	clip = p_clip
	_t0 = float(clip[0].t)
	_t_end = float(clip[clip.size() - 1].t)
	_touch_t = float(clip[touchdown_index_in_clip].t) if touchdown_index_in_clip >= 0 and touchdown_index_in_clip < clip.size() else -1.0
	_t = _t0
	_sys.set_engines_running()
	playing = true
	w.camera.set_mode("WIDE")
	w.camera.fov = 55.0
	_build_overlay()
	return true


func _build_overlay() -> void:
	_overlay = PanelContainer.new()
	_overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	w.ui.root.add_child(_overlay)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 24)
	_overlay.add_child(hb)
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 28)
	_label.custom_minimum_size = Vector2(900, 0)
	hb.add_child(_label)
	var b := Button.new()
	b.text = "Close replay"
	b.custom_minimum_size = Vector2(240, 70)
	b.pressed.connect(stop)
	hb.add_child(b)
	_overlay.position = Vector2(30, 90)


func stop() -> void:
	if not playing:
		return
	playing = false
	if _overlay:
		_overlay.queue_free()
	w.visual.update_from(w.fm, w.sys, 0.0)
	w.camera.set_mode("WIDE")
	ended.emit()


func _process(dt: float) -> void:
	if not playing:
		return
	var slow := _touch_t >= 0.0 and absf(_t - _touch_t) < 3.0
	_t += dt * (0.35 if slow else 1.0)
	if _t >= _t_end:
		stop()
		return
	var i := _index_at(_t)
	var a: Dictionary = clip[i]
	var b: Dictionary = clip[mini(i + 1, clip.size() - 1)]
	var span := maxf(float(b.t) - float(a.t), 0.0001)
	var k := clampf((_t - float(a.t)) / span, 0.0, 1.0)
	_fm.pos = (a.pos as Vector3).lerp(b.pos, k)
	_fm.basis = Basis((a.q as Quaternion).slerp(b.q, k))
	_fm.flaps_deg = lerpf(a.flaps, b.flaps, k)
	_fm.gear_pos = lerpf(a.gear, b.gear, k)
	_fm.spoilers = lerpf(a.spoilers, b.spoilers, k)
	_fm.aileron = a.ail
	_fm.elevator = a.elev
	_fm.rudder = a.rud
	_fm.steer_angle = a.steer
	_fm.on_ground = a.ground
	_sys.reverse = a.rev
	_sys.battery = true
	_sys.beacon = a.lights[0]
	_sys.strobe = a.lights[1]
	_sys.nav_lights = a.lights[2]
	_sys.landing_lights = a.lights[3]
	_sys.taxi_lights = a.lights[4]
	for e in 2:
		_sys.engines[e].n1 = a.n1[e]
	w.visual.update_from(_fm, _sys, dt)
	_update_camera()
	var info := "REPLAY   %s cam   IAS %d kt   V/S %d fpm   RA %d ft" % [_cam_name, int(a.ias), int(a.vs), int(maxf(a.agl, 0.0))]
	if _touch_t >= 0.0:
		var to := _t - _touch_t
		if to < 0.0:
			info += "\nTouchdown in %.1f s" % -to
		else:
			var l: Dictionary = w.monitor.landing
			info += "\nTOUCHDOWN  %d fpm  ·  %s  ·  %.1f m from centre line" % [int(l.get("fpm", 0.0)), str(l.get("rating", "")), float(l.get("centerline_m", 0.0))]
	if slow:
		info += "   (slow motion)"
	_label.text = info


func _index_at(t: float) -> int:
	var lo := 0
	var hi := clip.size() - 1
	while lo < hi:
		var mid := (lo + hi + 1) / 2
		if float(clip[mid].t) <= t:
			lo = mid
		else:
			hi = mid - 1
	return lo


func _update_camera() -> void:
	var cam: Camera3D = w.camera
	var tf := Transform3D(_fm.basis, _fm.pos)
	var to := _t - _touch_t if _touch_t >= 0.0 else -999.0
	if _touch_t >= 0.0 and to > -2.5 and to < 4.0:
		_cam_name = "Wheel"
		cam.fov = 70.0
		var eye := tf * Vector3(6.5, -2.4, 6.0)
		cam.global_position = eye
		cam.look_at(tf * Vector3(3.8, -3.0, -6.0), tf.basis.y)
	elif _touch_t >= 0.0 and to > -16.0 and to <= -2.5:
		_cam_name = "Tower"
		cam.fov = 35.0
		var thr: Vector3 = w.dest.threshold
		cam.global_position = thr + Vector3(450.0, 22.0, 140.0)
		cam.look_at(_fm.pos, Vector3.UP)
	else:
		_cam_name = "Chase"
		cam.fov = 55.0
		var side := tf.origin - tf.basis.z * -45.0 + tf.basis.x * 22.0 + Vector3.UP * 9.0
		cam.global_position = side
		cam.look_at(tf.origin, Vector3.UP)
	var gh: float = w.fm.ground_height.call(cam.global_position.x, cam.global_position.z)
	if cam.global_position.y < gh + 1.0:
		cam.global_position.y = gh + 1.0
