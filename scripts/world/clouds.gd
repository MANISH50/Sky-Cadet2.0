class_name Clouds
extends Node3D
## Weather: billboard cloud layers you can fly through (fog and bumps inside), rain falling
## around the camera, and lightning flashes with thunder in night storms.

var w
var base_m := 0.0
var top_m := 0.0
var cover := 0.0
var rain := false
var storm := false
var in_cloud := 0.0         # 0..1 how deep inside a cloud the aircraft is
var _clusters: Array = []   # [{pos: Vector3, r: float}]
var _mm: MultiMeshInstance3D
var _rain: CPUParticles3D
var _flash := 0.0
var _next_flash := 8.0
var _base_fog := 0.0      # fog_depth_end outside clouds
var _base_begin := 0.0
var _base_ambient := 1.0
var _rng := RandomNumberGenerator.new()
static var _tex: ImageTexture


## A soft round puff texture shared by clouds and smoke.
static func soft_texture() -> ImageTexture:
	if _tex:
		return _tex
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.frequency = 0.08
	for y in n:
		for x in n:
			var d := Vector2(x - n / 2.0, y - n / 2.0).length() / (n / 2.0)
			var a := pow(clampf(1.0 - d * d, 0.0, 1.0), 1.4)
			a *= 0.8 + 0.2 * noise.get_noise_2d(x, y)
			img.set_pixel(x, y, Color(1, 1, 1, clampf(a, 0.0, 1.0)))
	_tex = ImageTexture.create_from_image(img)
	return _tex


func setup(flight, cfg: Dictionary) -> void:
	w = flight
	_rng.seed = 77
	base_m = float(cfg.get("base_ft", 4000.0)) / FlightModel.M_TO_FT
	top_m = float(cfg.get("top_ft", 6000.0)) / FlightModel.M_TO_FT
	cover = clampf(float(cfg.get("cover", 0.0)), 0.0, 1.0)
	rain = bool(cfg.get("rain", false))
	storm = bool(cfg.get("storm", false))
	_base_fog = w.world.env.fog_depth_end
	_base_begin = w.world.env.fog_depth_begin
	_base_ambient = w.world.env.ambient_light_energy
	w.world.set_sky_cover(cover)
	if cover > 0.0:
		_build_layer()
	if rain:
		_build_rain()


func _build_layer() -> void:
	var clusters: int = int(Quality.pick(90, 200, 340) * cover)
	var puffs_per: int = Quality.pick(5, 8, 12)
	var t := []
	var cols := []
	var night: float = w.world.night_factor()
	var tint := Color(1, 1, 1).lerp(Color(0.25, 0.27, 0.35), night)
	if storm:
		tint = tint.darkened(0.35)
	for c in clusters:
		# Most clouds sit along the airway between the two airports, where you fly.
		var zr := 12000.0 if c % 10 < 7 else 30000.0
		var center := Vector3(_rng.randf_range(-30000, 120000), _rng.randf_range(base_m, top_m), _rng.randf_range(-zr, zr))
		var radius := _rng.randf_range(700.0, 1700.0)
		_clusters.append({"pos": center, "r": radius})
		for p in puffs_per:
			var off := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-0.35, 0.35), _rng.randf_range(-1, 1)) * radius
			var s := _rng.randf_range(radius * 0.7, radius * 1.3)
			t.append(Transform3D(Basis.from_scale(Vector3(s, s * 0.7, s)), center + off))
			var shade := 1.0 - (1.0 - clampf((off.y + radius * 0.35) / (radius * 0.7), 0.0, 1.0)) * 0.15
			cols.append(Color(tint.r * shade, tint.g * shade, tint.b * shade, 0.95))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	mm.mesh = q
	mm.instance_count = t.size()
	for i in t.size():
		mm.set_instance_transform(i, t[i])
		mm.set_instance_color(i, cols[i])
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = soft_texture()
	mat.disable_receive_shadows = true
	_mm = MultiMeshInstance3D.new()
	_mm.multimesh = mm
	_mm.material_override = mat
	_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mm)


func _build_rain() -> void:
	_rain = CPUParticles3D.new()
	_rain.amount = Quality.pick(300, 900, 1800)
	_rain.lifetime = 1.2
	_rain.local_coords = false
	_rain.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_rain.emission_box_extents = Vector3(60, 5, 60)
	_rain.direction = Vector3(0, -1, 0)
	_rain.spread = 3.0
	_rain.gravity = Vector3(0, -9.8, 0)
	_rain.initial_velocity_min = 40.0
	_rain.initial_velocity_max = 50.0
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.03, 1.2, 0.03)
	_rain.mesh = mesh
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.75, 0.8, 0.9, 0.35)
	_rain.material_override = m
	add_child(_rain)


## Is it raining where the aircraft is (below the cloud tops)?
func raining_here() -> bool:
	return rain and w.fm.pos.y < top_m


func update(dt: float, cam: Camera3D) -> void:
	var fm: FlightModel = w.fm
	# How deep inside a cloud are we?
	var depth := 0.0
	if cover > 0.0 and fm.pos.y > base_m - 200.0 and fm.pos.y < top_m + 300.0:
		for c in _clusters:
			var d: float = (c.pos as Vector3).distance_to(fm.pos)
			if d < c.r * 1.3:
				depth = maxf(depth, 1.0 - d / (c.r * 1.3))
	in_cloud = lerpf(in_cloud, clampf(depth * 1.8, 0.0, 1.0), minf(1.0, dt * 2.0))
	var env: Environment = w.world.env
	env.fog_depth_end = lerpf(_base_fog, 250.0, in_cloud)
	env.fog_depth_begin = lerpf(_base_begin, 0.0, in_cloud)
	if in_cloud > 0.2 and fm.turbulence < 0.15:
		fm.turbulence = 0.15
	if _rain:
		_rain.emitting = raining_here()
		_rain.global_position = cam.global_position + Vector3(0, 30, 0) + fm.vel * 0.5
	# Lightning in storms (mostly at night): a sky flash and a thunder rumble.
	if storm:
		_next_flash -= dt
		if _next_flash <= 0.0:
			_next_flash = _rng.randf_range(6.0, 18.0)
			_flash = 1.0
			if w.audio:
				w.audio.chime("thunder")
		_flash = maxf(0.0, _flash - dt * 4.0)
		var flicker := _flash * (0.6 + 0.4 * sin(_flash * 40.0))
		env.ambient_light_energy = _base_ambient + flicker * 3.0
		env.fog_light_color = w.world.horizon_color.lerp(Color(0.8, 0.85, 1.0), flicker)
