class_name Effects
extends Node3D
## Particle effects around the player's aircraft: tyre smoke at touchdown, engine exhaust
## heat shimmer, contrails at high altitude, wingtip vapour at high angle of attack in
## humid air, spray from wet runways and reverser dust. Amounts scale with Quality.

var w
var _exhaust: Array[CPUParticles3D] = []
var _contrails: Array[CPUParticles3D] = []
var _vapour: Array[CPUParticles3D] = []
var _spray: Array[CPUParticles3D] = []
var _rev: Array[CPUParticles3D] = []
var _smoke_mat: StandardMaterial3D
var humid := false
var wet := false
var crash_nodes: Array = []     # fire, smoke, debris and light at a crash site
var _fire_light: OmniLight3D
var _fire_t := 0.0


func setup(flight) -> void:
	w = flight
	_smoke_mat = _soft_material(Color(0.9, 0.9, 0.9, 0.8))
	var q := Quality.level()
	for side in [-1.0, 1.0]:
		_exhaust.append(_emitter(Vector3(side * 5.8, -2.2, 0.5), Color(0.6, 0.6, 0.62, 0.18), [0, 24, 48][q], 0.8, 1.5, 2.0))
		_contrails.append(_emitter(Vector3(side * 5.8, -2.2, 1.0), Color(1, 1, 1, 0.55), [40, 90, 160][q], 10.0, 2.0, 4.5))
		_vapour.append(_emitter(Vector3(side * 16.2, 0.1, 0.6), Color(1, 1, 1, 0.35), [20, 50, 90][q], 1.4, 0.5, 1.2))
		_spray.append(_emitter(Vector3(side * 3.8, -3.2, 2.5), Color(0.85, 0.88, 0.92, 0.35), [20, 60, 120][q], 1.2, 2.5, 3.5))
		_rev.append(_emitter(Vector3(side * 5.8, -2.6, -1.0), Color(0.75, 0.7, 0.6, 0.3), [10, 30, 60][q], 1.5, 2.0, 3.0))


func _soft_material(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_color = c
	m.albedo_texture = Clouds.soft_texture()
	return m


func _emitter(local_pos: Vector3, c: Color, amount: int, lifetime: float, size_min: float, size_max: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = maxi(amount, 1)
	p.lifetime = lifetime
	p.local_coords = false
	p.emitting = false
	p.position = local_pos
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	p.mesh = q
	p.material_override = _soft_material(c)
	p.direction = Vector3(0, 0, 1)
	p.spread = 12.0
	p.gravity = Vector3.ZERO
	p.initial_velocity_min = 1.0
	p.initial_velocity_max = 3.0
	p.scale_amount_min = size_min
	p.scale_amount_max = size_max
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.4))
	curve.add_point(Vector2(1, 1.6))
	p.scale_amount_curve = curve
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(1, 1, 1, 0))
	p.color_ramp = grad
	p.visible = amount > 0
	w.visual.add_child(p)
	return p


## One-shot puff of tyre smoke at a world position (strength 0..1).
func tyre_smoke(world_pos: Vector3, strength: float) -> void:
	if not is_inside_tree():
		return
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = int(Quality.pick(8, 18, 32) * clampf(strength, 0.3, 1.5))
	p.lifetime = 2.5
	p.explosiveness = 0.9
	p.local_coords = false
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	p.mesh = q
	p.material_override = _smoke_mat
	p.direction = Vector3(0, 0.4, 1)
	p.spread = 60.0
	p.gravity = Vector3(0, 0.6, 0)
	p.initial_velocity_min = 1.0
	p.initial_velocity_max = 5.0
	p.damping_min = 1.5
	p.damping_max = 2.5
	p.scale_amount_min = 3.0
	p.scale_amount_max = 7.0 * (0.6 + strength)
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 0.9))
	grad.set_color(1, Color(1, 1, 1, 0))
	p.color_ramp = grad
	add_child(p)
	p.global_position = world_pos
	p.emitting = true
	get_tree().create_timer(3.5, false).timeout.connect(p.queue_free)


func on_touchdown(fpm: float) -> void:
	var tf := Transform3D(w.fm.basis, w.fm.pos)
	var s := clampf(absf(fpm) / 400.0, 0.3, 1.5)
	for side in [-1.0, 1.0]:
		tyre_smoke(tf * Vector3(side * 3.8, -3.2, 1.2), s)


func update(_dt: float) -> void:
	var fm: FlightModel = w.fm
	var sys: AircraftSystems = w.sys
	for i in 2:
		var n1: float = sys.engines[i].n1
		var running := sys.engine_running(i)
		_exhaust[i].emitting = running and fm.gs_kt < 60.0 and Quality.level() > 0
		_exhaust[i].initial_velocity_min = 4.0 + n1 * 0.2
		_exhaust[i].initial_velocity_max = 8.0 + n1 * 0.3
		_contrails[i].emitting = running and fm.alt_ft > 26000.0
		_vapour[i].emitting = humid and not fm.on_ground and fm.alpha_deg > 9.0
		_spray[i].emitting = wet and fm.on_ground and fm.gs_kt > 35.0
		_rev[i].emitting = sys.reverse and fm.on_ground and running and fm.gs_kt > 20.0
		_rev[i].direction = Vector3(0, 0.3, -1)


# ================================================================== crash
## Crash site: a fireball, burning wreck, black smoke column, flying debris and a flickering
## fire light - or sparks (belly landing) or a big spray (water). Amounts follow Quality.
func crash(world_pos: Vector3, kind: String) -> void:
	clear_crash()
	var q := Quality.level()
	var water := kind == "water"
	var belly := kind == "belly"
	if water:
		_crash_emitter(world_pos, Color(0.92, 0.95, 1.0, 0.8), [40, 80, 140][q], 2.5, 4.0, 10.0, 8.0, 26.0, 50.0, Vector3(0, -9.8, 0), true, false)
		_crash_emitter(world_pos, Color(0.85, 0.88, 0.92, 0.35), [12, 30, 60][q], 9.0, 10.0, 24.0, 2.0, 5.0, 20.0, Vector3(0, 0.8, 0), false, false)
		return
	if belly:
		# Sparks and grey smoke from the fuselage scraping along the runway.
		_crash_emitter(world_pos, Color(1.0, 0.85, 0.35, 1.0), [30, 60, 110][q], 0.5, 0.15, 0.35, 6.0, 16.0, 70.0, Vector3(0, -6.0, 0), false, true)
		_crash_emitter(world_pos, Color(0.45, 0.45, 0.47, 0.55), [16, 36, 70][q], 7.0, 6.0, 16.0, 2.0, 5.0, 25.0, Vector3(0, 1.0, 0), false, false)
		return
	# Fireball: a quick bright orange-to-black burst.
	var fb := _crash_emitter(world_pos + Vector3.UP * 3.0, Color(1.0, 0.55, 0.12, 1.0), [24, 48, 90][q], 1.8, 6.0, 15.0, 6.0, 22.0, 90.0, Vector3(0, 3.0, 0), true, true)
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.95, 0.6, 1.0))
	g.add_point(0.35, Color(1.0, 0.45, 0.08, 0.95))
	g.set_color(g.get_point_count() - 1, Color(0.12, 0.1, 0.1, 0.0))
	fb.color_ramp = g
	# Flames on the wreck.
	_crash_emitter(world_pos + Vector3.UP * 1.5, Color(1.0, 0.5, 0.1, 0.9), [10, 22, 40][q], 0.9, 2.5, 6.0, 3.0, 7.0, 25.0, Vector3(0, 2.0, 0), false, true)
	# Thick black smoke climbing high.
	_crash_emitter(world_pos + Vector3.UP * 4.0, Color(0.08, 0.08, 0.09, 0.75), [16, 40, 80][q], 10.0, 8.0, 24.0, 4.0, 8.0, 18.0, Vector3(0, 1.2, 0), false, false)
	# Debris thrown out.
	var deb := _crash_emitter(world_pos + Vector3.UP * 2.0, Color(0.25, 0.25, 0.27, 1.0), [12, 24, 40][q], 3.5, 0.4, 1.2, 10.0, 28.0, 65.0, Vector3(0, -9.8, 0), true, false)
	var box := BoxMesh.new()
	box.size = Vector3(1.0, 0.25, 0.6)
	deb.mesh = box
	var dm := StandardMaterial3D.new()
	dm.albedo_color = Color(0.3, 0.3, 0.32)
	dm.metallic = 0.6
	deb.material_override = dm
	deb.color_ramp = null
	# Flickering firelight.
	_fire_light = OmniLight3D.new()
	_fire_light.light_color = Color(1.0, 0.55, 0.2)
	_fire_light.light_energy = 6.0
	_fire_light.omni_range = 90.0
	add_child(_fire_light)
	_fire_light.global_position = world_pos + Vector3.UP * 6.0
	crash_nodes.append(_fire_light)


func _crash_emitter(at: Vector3, c: Color, amount: int, lifetime: float, size_min: float, size_max: float,
		vel_min: float, vel_max: float, spread: float, gravity: Vector3, one_shot: bool, additive: bool) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = maxi(amount, 1)
	p.lifetime = lifetime
	p.one_shot = one_shot
	p.explosiveness = 0.9 if one_shot else 0.0
	p.local_coords = false
	var qm := QuadMesh.new()
	qm.size = Vector2(1, 1)
	p.mesh = qm
	var m := _soft_material(c)
	if additive:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	p.material_override = m
	p.direction = Vector3.UP
	p.spread = spread
	p.gravity = gravity
	p.initial_velocity_min = vel_min
	p.initial_velocity_max = vel_max
	p.scale_amount_min = size_min
	p.scale_amount_max = size_max
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.5))
	curve.add_point(Vector2(1, 1.8))
	p.scale_amount_curve = curve
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(1, 1, 1, 0))
	p.color_ramp = grad
	add_child(p)
	p.global_position = at
	p.emitting = true
	crash_nodes.append(p)
	return p


func clear_crash() -> void:
	for n in crash_nodes:
		if is_instance_valid(n):
			n.queue_free()
	crash_nodes.clear()
	_fire_light = null


func update_crash(dt: float) -> void:
	if _fire_light and is_instance_valid(_fire_light):
		_fire_t += dt
		_fire_light.light_energy = 4.5 + sin(_fire_t * 17.0) * 1.2 + sin(_fire_t * 7.3) * 0.8 + randf() * 0.8
