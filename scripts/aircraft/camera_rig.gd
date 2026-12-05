class_name CameraRig
extends Camera3D
## Four views: COCKPIT (pilot's eye, drag to look around), WIDE (chase cam),
## ORBIT ("360": drag to orbit, pinch/wheel to zoom) and TOP (overhead, pinch to zoom).

const MODES := ["COCKPIT", "WIDE", "ORBIT", "TOP"]
const MODE_LABELS := {"COCKPIT": "Cockpit", "WIDE": "Wide", "ORBIT": "360°", "TOP": "Top"}

var mode := "COCKPIT"
var target: Node3D
var fm: FlightModel
var look_yaw := 0.0
var look_pitch := deg_to_rad(-6.0)
var orbit_yaw := deg_to_rad(210.0)
var orbit_pitch := deg_to_rad(12.0)
var orbit_dist := 70.0
var top_height := 150.0
var _chase_pos := Vector3.ZERO
var _touches := {}
var _pinch_start := 0.0
var _shake := Vector3.ZERO
var _t := 0.0
var impact_shake := 0.0      # 1 = crash impact, decays quickly
var crash_orbit := false     # slow automatic circle around the crash site


func _ready() -> void:
	near = 0.1
	far = 120000.0


func cycle() -> String:
	var i := MODES.find(mode)
	set_mode(MODES[(i + 1) % MODES.size()])
	return mode


func set_mode(m: String) -> void:
	mode = m
	if mode == "COCKPIT":
		cull_mask = 0xFFFFF & ~AircraftVisual.LAYER_EXTERIOR
		fov = 68.0
	else:
		cull_mask = 0xFFFFF & ~AircraftVisual.LAYER_COCKPIT
		fov = 80.0 if mode == "WIDE" else 60.0
	if target:
		_chase_pos = target.global_position + target.global_transform.basis.z * 60.0 + Vector3.UP * 14.0


func reset_look() -> void:
	look_yaw = 0.0
	look_pitch = deg_to_rad(-6.0)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = event.position
			if event.double_tap and mode == "COCKPIT":
				reset_look()
		else:
			_touches.erase(event.index)
		if _touches.size() == 2:
			var pts: Array = _touches.values()
			_pinch_start = (pts[0] as Vector2).distance_to(pts[1])
	elif event is InputEventScreenDrag:
		if not _touches.has(event.index):
			return
		_touches[event.index] = event.position
		if _touches.size() >= 2:
			var pts: Array = _touches.values()
			var d := (pts[0] as Vector2).distance_to(pts[1])
			if _pinch_start > 1.0:
				_zoom(_pinch_start / d)
			_pinch_start = d
			return
		var rel: Vector2 = event.relative
		match mode:
			"COCKPIT":
				look_yaw = clampf(look_yaw - rel.x * 0.005, deg_to_rad(-160), deg_to_rad(160))
				look_pitch = clampf(look_pitch - rel.y * 0.004, deg_to_rad(-60), deg_to_rad(50))
			"ORBIT", "WIDE":
				orbit_yaw -= rel.x * 0.006
				orbit_pitch = clampf(orbit_pitch + rel.y * 0.005, deg_to_rad(-20), deg_to_rad(85))
				if mode == "WIDE":
					set_mode("ORBIT")
			"TOP":
				pass
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom(0.9)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom(1.1)


func _zoom(factor: float) -> void:
	factor = clampf(factor, 0.8, 1.25)
	match mode:
		"ORBIT", "WIDE":
			orbit_dist = clampf(orbit_dist * factor, 25.0, 600.0)
		"TOP":
			top_height = clampf(top_height * factor, 60.0, 3000.0)
		"COCKPIT":
			fov = clampf(fov * factor, 35.0, 85.0)


func update_camera(dt: float) -> void:
	if target == null:
		return
	# Near clip grows with distance in the outside views so far-away ground, water and
	# markings don't flicker (depth precision); the cockpit keeps a tiny near plane.
	match mode:
		"COCKPIT":
			near = 0.1
		"TOP":
			near = clampf(top_height * 0.02, 0.5, 60.0)
		"ORBIT":
			near = clampf(orbit_dist * 0.02, 0.3, 12.0)
		_:
			near = 0.5
	_t += dt
	var tf := target.global_transform
	match mode:
		"COCKPIT":
			# Buffeting: runway roughness on the ground, turbulence and stall buffet in the air.
			var shake_amp := 0.0
			if fm:
				if fm.on_ground:
					shake_amp = clampf(fm.gs_kt / 160.0, 0.0, 1.0) * 0.012
				else:
					shake_amp = fm.turbulence * 0.01 + (0.02 if fm.stall_warning else 0.0)
				shake_amp += clampf(absf(fm.g_load - 1.0) * 0.004, 0.0, 0.01)
			_shake = _shake.lerp(Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * shake_amp, minf(1.0, dt * 20.0))
			var eye := tf * (AircraftVisual.EYE_POS + _shake)
			var look := Basis.from_euler(Vector3(look_pitch, look_yaw, 0), EULER_ORDER_YXZ)
			global_transform = Transform3D(tf.basis.orthonormalized() * look, eye)
		"WIDE":
			var want := tf.origin + tf.basis.z * 62.0 + Vector3.UP * 14.0
			if _chase_pos == Vector3.ZERO:
				_chase_pos = want
			_chase_pos = _chase_pos.lerp(want, minf(1.0, dt * 3.0))
			global_position = _chase_pos
			look_at(tf.origin + Vector3.UP * 3.0 - tf.basis.z * 20.0, Vector3.UP)
		"ORBIT":
			var hdg := fm.heading if fm else 0.0
			var yaw := orbit_yaw - hdg
			var offset := Vector3(sin(yaw) * cos(orbit_pitch), sin(orbit_pitch), cos(yaw) * cos(orbit_pitch)) * orbit_dist
			global_position = tf.origin + offset
			look_at(tf.origin, Vector3.UP)
		"TOP":
			var fwd := -tf.basis.z
			fwd.y = 0.0
			if fwd.length() < 0.01:
				fwd = Vector3.FORWARD
			global_position = tf.origin + Vector3.UP * top_height
			look_at(tf.origin, fwd.normalized())
	if crash_orbit and mode == "ORBIT":
		orbit_yaw += dt * 0.35
	if impact_shake > 0.001:
		global_position += Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * impact_shake * (0.35 if mode == "COCKPIT" else 2.5)
		impact_shake = maxf(0.0, impact_shake - dt * 0.9)
	# Keep the camera above the ground.
	if fm and mode != "COCKPIT":
		var gh: float = fm.ground_height.call(global_position.x, global_position.z)
		if global_position.y < gh + 2.0:
			global_position.y = gh + 2.0
