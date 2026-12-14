class_name World
extends Node3D
## The world: terrain heightfield, sea, sky and lighting, two airports, scenery.
## ground_height() is shared by the renderer and the flight model so wheels meet the mesh.

const AIRPORTS := {
	"SKC": {"name": "Cadet International", "origin": Vector3(0, 0, 0)},
	"HBF": {"name": "Harbor Field", "origin": Vector3(92000, 0, -6000)},
	# A short island strip out at sea (Prop 72 and Jet 190 only).
	"GUL": {"name": "Gull Island", "origin": Vector3(40500, 0, 31800), "runway_length": 1600.0, "island": true},
}
const MIN_X := -45000.0
const MAX_X := 135000.0
const MIN_Z := -60000.0
const MAX_Z := 50000.0
const GRID := 900.0

var airports := {}
var sun: DirectionalLight3D
var env: Environment
var sky_mat: ProceduralSkyMaterial
var time_h := 10.0
var visibility_m := 40000.0
var _noise := FastNoiseLite.new()
var _detail := FastNoiseLite.new()
var _heights := PackedFloat32Array()
var _nx := 0
var _nz := 0
var roads: Roads


func _init() -> void:
	_noise.seed = 1337
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 0.000022
	_noise.fractal_octaves = 4
	_detail.seed = 99
	_detail.frequency = 0.0002


## Terrain height (metres) at a world position. Flat near airports, mountains to the north,
## sea to the south.
func ground_height(x: float, z: float) -> float:
	# Beyond the rendered terrain there is only open sea: no invisible hills out there.
	if x < MIN_X or x > MAX_X or z < MIN_Z or z > MAX_Z:
		return -30.0
	var n := _noise.get_noise_2d(x, z)              # -1..1
	var h := 120.0 + n * 420.0
	# Mountains rise to the north (negative Z).
	h += clampf((-z - 18000.0) / 25000.0, 0.0, 1.0) * (900.0 + n * 700.0)
	# Coastline: land falls into the sea to the south.
	var coast := 16000.0 + _detail.get_noise_1d(x) * 6000.0
	h -= clampf((z - coast) / 5000.0, 0.0, 1.0) * 500.0
	h += _detail.get_noise_2d(x, z) * 25.0
	# Flatten airports and their approach corridors.
	for code in AIRPORTS:
		var o: Vector3 = AIRPORTS[code].origin
		var dx := x - o.x
		var dz := z - o.z
		var d := sqrt(dx * dx + dz * dz)
		if AIRPORTS[code].get("island", false):
			# Island: a flat airfield with shallow water round it, open sea beyond.
			if d < 9000.0:
				h = maxf(h, lerpf(-30.0, h, smoothstep(5000.0, 9000.0, d)))
				h = lerpf(h, 0.0, 1.0 - smoothstep(2300.0, 3400.0, d))
			continue
		var flat := 1.0 - smoothstep(3500.0, 7500.0, d)
		# Approach/departure corridor along the runway (east-west).
		var corridor := (1.0 - smoothstep(1500.0, 4000.0, absf(dz))) * (1.0 - smoothstep(14000.0, 26000.0, absf(dx)))
		flat = maxf(flat, corridor * 0.85)
		# Approach corridors are dry farmland (never sea or beach) so the ground below a
		# landing aircraft is easy to read.
		var target := 0.0 if d < 4000.0 else clampf(h, 4.0, 20.0 + absf(dx) * 0.012)
		h = lerpf(h, target, flat)
		if d >= 4000.0 and corridor > 0.3:
			h = maxf(h, 3.0 * corridor)
	return h


func surface_type(x: float, z: float) -> String:
	for code in airports:
		var ap: Airport = airports[code]
		var l := ap.to_local(Vector3(x, 0, z))
		if ap.is_paved_local(l.x, l.z):
			return "paved"
	var h := ground_height(x, z)
	if h < -1.0:
		return "water"
	var dmin := INF
	for code in AIRPORTS:
		dmin = minf(dmin, Vector2(x, z).distance_to(Vector2(AIRPORTS[code].origin.x, AIRPORTS[code].origin.z)))
	return "grass" if dmin < 4000.0 else "terrain"


func build(p_time_h: float, p_visibility: float) -> void:
	time_h = p_time_h
	visibility_m = p_visibility
	var night := night_factor()
	_build_environment(night)
	_build_terrain()
	_build_sea()
	for code in AIRPORTS:
		var ap := Airport.new()
		ap.setup(code, AIRPORTS[code].name, AIRPORTS[code].origin)
		ap.runway_length = float(AIRPORTS[code].get("runway_length", ap.runway_length))
		ap.island = bool(AIRPORTS[code].get("island", false))
		add_child(ap)
		ap.build(night)
		airports[code] = ap
	roads = Roads.new()
	add_child(roads)
	roads.build(self, night)
	_build_scenery(night)


func night_factor() -> float:
	# 0 = full day, 1 = night. Twilight around 6-7 and 18-20.
	var t := time_h
	if t >= 7.5 and t <= 17.5:
		return 0.0
	if t > 17.5 and t < 20.0:
		return (t - 17.5) / 2.5
	if t > 5.0 and t < 7.5:
		return 1.0 - (t - 5.0) / 2.5
	return 1.0


func _build_environment(night: float) -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky_mat = ProceduralSkyMaterial.new()
	var dusk := clampf(1.0 - absf(night - 0.5) * 2.0, 0.0, 1.0) if night > 0.0 and night < 1.0 else 0.0
	var day_top := Color(0.22, 0.45, 0.85)
	var night_top := Color(0.01, 0.015, 0.05)
	sky_mat.sky_top_color = day_top.lerp(night_top, night)
	sky_mat.sky_horizon_color = Color(0.68, 0.8, 0.95).lerp(Color(0.05, 0.06, 0.12), night).lerp(Color(0.98, 0.55, 0.3), dusk * 0.8)
	sky_mat.ground_horizon_color = sky_mat.sky_horizon_color
	sky_mat.ground_bottom_color = Color(0.2, 0.22, 0.2).lerp(Color(0.01, 0.01, 0.02), night)
	sky_mat.sun_angle_max = 30.0
	sky.sky_material = sky_mat
	env.sky = sky
	horizon_color = sky_mat.sky_horizon_color
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = lerpf(0.65, 0.25, night)
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = sky_mat.sky_horizon_color
	# Depth fog: crisp near the aircraft, haze only in the distance.
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_density = 1.0
	env.fog_depth_begin = clampf(visibility_m * 0.12, 150.0, 3500.0)
	env.fog_depth_end = clampf(visibility_m * 1.6, 1500.0, 90000.0)
	env.fog_depth_curve = 1.6
	env.fog_sky_affect = 0.25 if visibility_m > 10000.0 else 0.9
	env.fog_aerial_perspective = 0.3
	env.tonemap_exposure = 1.0
	env.adjustment_enabled = Quality.level() >= 1   # extra full-screen pass: skip on Low
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.12
	env.glow_enabled = Quality.level() >= 1
	env.glow_intensity = lerpf(0.3, 1.2, night)
	we.environment = env
	add_child(we)

	sun = DirectionalLight3D.new()
	# Sun elevation follows the clock: highest at 13:00.
	var elev := sin((time_h - 7.0) / 12.0 * PI) * 60.0
	sun.rotation_degrees = Vector3(-maxf(elev, 3.0), 160.0 - (time_h - 12.0) * 12.0, 0)
	sun.light_energy = clampf(elev / 25.0, 0.0, 1.0) if elev > 0.0 else 0.0
	sun.light_color = Color(1, 0.96, 0.9).lerp(Color(1.0, 0.6, 0.35), dusk)
	sun.shadow_enabled = Quality.shadows()
	sun.directional_shadow_max_distance = 400.0
	add_child(sun)
	_premium_sky(night, elev, dusk)
	if night > 0.6:
		var moon := DirectionalLight3D.new()
		moon.rotation_degrees = Vector3(-50, 30, 0)
		moon.light_energy = 0.12
		moon.light_color = Color(0.6, 0.7, 1.0)
		add_child(moon)


## SkyCadet 2.0: a physically based sky (atmosphere scattering, sun disc, drifting cumulus
## and cirrus, stars at night; shaders/sky.gdshader, forked from RotorCadet) on Medium and
## above. Lite keeps the simple gradient sky. Pure code: no download needed.
var premium_sky: ShaderMaterial
var horizon_color := Color(0.68, 0.8, 0.95)


func _premium_sky(night: float, elev: float, dusk: float) -> void:
	if Quality.full() < 1:
		return
	premium_sky = ShaderMaterial.new()
	premium_sky.shader = load("res://shaders/sky.gdshader")
	var cn := NoiseTexture2D.new()
	var nz := FastNoiseLite.new()
	nz.noise_type = FastNoiseLite.TYPE_PERLIN
	nz.frequency = 0.008
	nz.fractal_type = FastNoiseLite.FRACTAL_FBM
	nz.fractal_octaves = 5
	nz.seed = 3
	cn.noise = nz
	cn.width = 512
	cn.height = 512
	cn.seamless = true
	cn.normalize = true
	cn.generate_mipmaps = true
	premium_sky.set_shader_parameter("cloud_noise", cn)
	# The real sun path (below the horizon at night), from the same clock as the light.
	var az := deg_to_rad(160.0 - (time_h - 12.0) * 12.0)
	var el := deg_to_rad(elev if night < 0.999 else minf(elev, -12.0))
	var to_sun := Vector3(sin(az) * cos(el), sin(el), cos(az) * cos(el)).normalized()
	premium_sky.set_shader_parameter("sun_dir", to_sun)
	premium_sky.set_shader_parameter("coverage", 0.3 if visibility_m > 9000.0 else 0.6)
	premium_sky.set_shader_parameter("cirrus", 0.55)
	premium_sky.set_shader_parameter("stars", clampf((night - 0.6) * 2.5, 0.0, 1.0))
	premium_sky.set_shader_parameter("exposure", 0.42)
	premium_sky.set_shader_parameter("ground_col", Color(0.16, 0.2, 0.14))
	premium_sky.set_shader_parameter("haze", 1.0 if visibility_m > 15000.0 else 2.2)
	env.sky.sky_material = premium_sky
	env.sky.radiance_size = Sky.RADIANCE_SIZE_128 if Quality.full() <= 2 else Sky.RADIANCE_SIZE_256
	env.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	# Haze in the distance takes the colour of the sky at the horizon.
	horizon_color = Color(0.72, 0.8, 0.9).lerp(Color(0.05, 0.06, 0.1), night).lerp(Color(0.95, 0.62, 0.42), dusk * 0.7)
	env.fog_light_color = horizon_color
	premium_sky.set_shader_parameter("horizon_haze", horizon_color)
	premium_sky.set_shader_parameter("horizon_mix", 0.75 * (1.0 - night))
	env.fog_sky_affect = 0.0 if visibility_m > 10000.0 else 0.6


## Cloud cover from the weather (0 clear .. 1 overcast), set by the cloud layer.
func set_sky_cover(c: float) -> void:
	if premium_sky:
		premium_sky.set_shader_parameter("coverage", clampf(0.3 + c * 0.6, 0.0, 0.95))


func _terrain_color(h: float, x: float, z: float, coast := false) -> Color:
	var v := _detail.get_noise_2d(x * 3.0, z * 3.0) * 0.06
	if h < 2.0 and coast:
		return Color(0.55, 0.5, 0.34)
	if h < 220.0:
		return Color(0.3 + v, 0.47 + v, 0.2)
	if h < 600.0:
		return Color(0.2 + v, 0.36 + v, 0.16)
	if h < 1300.0:
		return Color(0.42 + v, 0.4 + v, 0.36)
	return Color(0.93, 0.94, 0.97)


func _build_terrain() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var nx := int((MAX_X - MIN_X) / GRID)
	var nz := int((MAX_Z - MIN_Z) / GRID)
	_nx = nx
	_nz = nz
	var heights := _heights
	heights.resize((nx + 1) * (nz + 1))
	for j in nz + 1:
		for i in nx + 1:
			var x := MIN_X + i * GRID
			var z := MIN_Z + j * GRID
			heights[j * (nx + 1) + i] = ground_height(x, z)
	for j in nz:
		for i in nx:
			var x0 := MIN_X + i * GRID
			var z0 := MIN_Z + j * GRID
			var p00 := Vector3(x0, heights[j * (nx + 1) + i], z0)
			var p10 := Vector3(x0 + GRID, heights[j * (nx + 1) + i + 1], z0)
			var p01 := Vector3(x0, heights[(j + 1) * (nx + 1) + i], z0 + GRID)
			var p11 := Vector3(x0 + GRID, heights[(j + 1) * (nx + 1) + i + 1], z0 + GRID)
			for p in [p00, p10, p11, p00, p11, p01]:
				st.set_color(_terrain_color(p.y, p.x, p.z, _near_sea(p.x, p.z)))
				st.add_vertex(p - Vector3(0, 0.35, 0))
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = ground_material(true, 0.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.name = "Terrain"
	add_child(mi)


## Beach only where the sea is within ~2 grid cells (flat airport land stays green).
func _near_sea(x: float, z: float) -> bool:
	var i := int(roundf((x - MIN_X) / GRID))
	var j := int(roundf((z - MIN_Z) / GRID))
	for dj in range(-1, 2):
		for di in range(-1, 2):
			var ii := clampi(i + di, 0, _nx)
			var jj := clampi(j + dj, 0, _nz)
			if _heights[jj * (_nx + 1) + ii] < -1.0:
				return true
	return false


## Shared ground material: detailed shader on Medium/High, plain vertex colours on Low.
func ground_material(fields: bool, stripes: float, tint := Color.WHITE, bias := -2.0) -> Material:
	if Quality.level() == 0:
		# Plain vertex colours (cheapest). Airport surfaces and roads carry a positive depth
		# offset, so they still draw on top of this ground.
		var lite := StandardMaterial3D.new()
		lite.vertex_color_use_as_albedo = true
		lite.albedo_color = tint
		lite.roughness = 1.0
		return lite
	var sm := ShaderMaterial.new()
	sm.shader = load("res://shaders/ground.gdshader")
	var nt := NoiseTexture2D.new()
	nt.width = 256
	nt.height = 256
	nt.seamless = true
	var fn := FastNoiseLite.new()
	fn.frequency = 0.03
	fn.fractal_octaves = 3
	nt.noise = fn
	sm.set_shader_parameter("noise_tex", nt)
	sm.set_shader_parameter("fields", 1.0 if fields and Quality.level() >= 1 else 0.0)
	sm.set_shader_parameter("bias", bias)
	sm.set_shader_parameter("stripes", stripes)
	sm.set_shader_parameter("tint", tint)
	# SkyCadet 2.0: photo-scanned ground layers when the Core art pack is on the phone.
	var la = Art.resource(Art.GROUND_ALBEDO)
	if la is TextureLayered:
		sm.set_shader_parameter("use_art", true)
		sm.set_shader_parameter("layer_albedo", la)
		sm.set_shader_parameter("layer_nrah", Art.resource(Art.GROUND_NRAH))
		sm.set_shader_parameter("detail", Quality.full())
	return sm


## Height of the rendered terrain mesh (same triangles), so roads and buildings sit on it.
func mesh_height(x: float, z: float) -> float:
	if _heights.is_empty():
		return ground_height(x, z)
	var fx := clampf((x - MIN_X) / GRID, 0.0, _nx - 0.001)
	var fz := clampf((z - MIN_Z) / GRID, 0.0, _nz - 0.001)
	var i := int(fx)
	var j := int(fz)
	var u := fx - i
	var v := fz - j
	var h00 := _heights[j * (_nx + 1) + i]
	var h10 := _heights[j * (_nx + 1) + i + 1]
	var h01 := _heights[(j + 1) * (_nx + 1) + i]
	var h11 := _heights[(j + 1) * (_nx + 1) + i + 1]
	var h: float
	if u >= v:
		h = h00 + u * (h10 - h00) + v * (h11 - h10)
	else:
		h = h00 + v * (h01 - h00) + u * (h11 - h01)
	return h - 0.35


func _build_sea() -> void:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(400000, 400000)
	mi.mesh = pm
	if Quality.level() == 0:
		# Low: cheap flat water with the same depth offset as the water shader.
		mi.material_override = Airport.layer_mat(Color(0.08, 0.28, 0.45), -3.0)
	else:
		var sm := ShaderMaterial.new()
		sm.shader = load("res://shaders/water.gdshader")
		for k in ["normal_a", "normal_b"]:
			var nt := NoiseTexture2D.new()
			nt.width = 256
			nt.height = 256
			nt.seamless = true
			nt.as_normal_map = true
			nt.bump_strength = 6.0
			var fn := FastNoiseLite.new()
			fn.frequency = 0.02 if k == "normal_a" else 0.035
			fn.seed = 5 if k == "normal_a" else 9
			nt.noise = fn
			sm.set_shader_parameter(k, nt)
		mi.material_override = sm
	mi.position = Vector3(45000, -2.5, 0)
	mi.name = "Sea"
	add_child(mi)


func _build_scenery(night: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2024
	# Trees.
	var tree_mesh := CylinderMesh.new()
	tree_mesh.top_radius = 0.0
	tree_mesh.bottom_radius = 4.0
	tree_mesh.height = 12.0
	tree_mesh.radial_segments = 5
	tree_mesh.rings = 1
	var trees := []
	var tree_target: int = Quality.pick(1200, 3500, 6000)
	while trees.size() < tree_target:
		var x := rng.randf_range(-12000, 105000)
		var z := rng.randf_range(-14000, 12000)
		var h := ground_height(x, z)
		if h < 5.0 or h > 900.0:
			continue
		var near_ap := false
		for code in AIRPORTS:
			var o: Vector3 = AIRPORTS[code].origin
			if absf(x - o.x) < 3500.0 and absf(z - o.z) < 1400.0:
				near_ap = true
		if near_ap:
			continue
		var s := rng.randf_range(0.7, 1.6)
		trees.append(Transform3D(Basis.from_scale(Vector3(s, s, s)), Vector3(x, mesh_height(x, z) + 6.0 * s - 0.2, z)))
	var tm := StandardMaterial3D.new()
	tm.albedo_color = Color(0.13, 0.3, 0.12)
	_add_multimesh(tree_mesh, tm, trees)
	# City blocks south-east of each airport, lit windows at night.
	var bmesh := BoxMesh.new()
	bmesh.size = Vector3(1, 1, 1)
	var blocks := []
	var roofs := []
	var bcols := []
	for code in AIRPORTS:
		if AIRPORTS[code].get("island", false):
			continue
		var o: Vector3 = AIRPORTS[code].origin
		var center := o + Vector3(2500, 0, 5200)
		for k in int(Quality.pick(220, 520, 850)):
			var x := center.x + rng.randf_range(-2600, 2600)
			var z := center.z + rng.randf_range(-1400, 1400)
			# Keep the street grid free (buildings only inside the blocks).
			if Roads.on_city_street(x - center.x, z - center.z, 30.0):
				continue
			var h := mesh_height(x, z)
			if ground_height(x, z) < 2.0:
				continue
			var tall := rng.randf_range(8, 30) * (1.0 + 3.0 * exp(-pow(Vector2(x - center.x, z - center.z).length() / 900.0, 2)))
			var wdt := rng.randf_range(18, 45)
			var dep := rng.randf_range(18, 45)
			blocks.append(Transform3D(Basis.from_scale(Vector3(wdt, tall, dep)), Vector3(x, h + tall / 2.0, z)))
			if Quality.level() >= 1:
				roofs.append(Transform3D(Basis.from_scale(Vector3(wdt + 1.0, 1.2, dep + 1.0)), Vector3(x, h + tall + 0.6, z)))
			bcols.append([Color(0.78, 0.76, 0.7), Color(0.85, 0.8, 0.68), Color(0.65, 0.68, 0.72), Color(0.8, 0.62, 0.52), Color(0.9, 0.9, 0.88)][rng.randi_range(0, 4)])
	var bm := StandardMaterial3D.new()
	bm.vertex_color_use_as_albedo = true
	if Quality.level() >= 1:
		bm.albedo_texture = _window_texture()
	bm.uv1_triplanar = Quality.level() >= 1
	bm.uv1_world_triplanar = true
	bm.uv1_scale = Vector3(0.12, 0.25, 0.12)
	if night > 0.3:
		bm.emission_enabled = true
		bm.emission = Color(1.0, 0.8, 0.45)
		bm.emission_energy_multiplier = 0.35 * night
		if Quality.level() >= 1:
			bm.emission_texture = bm.albedo_texture
	var mmi := _add_multimesh(bmesh, bm, blocks)
	for i in bcols.size():
		mmi.multimesh.set_instance_color(i, bcols[i])
	if not roofs.is_empty():
		var rm := StandardMaterial3D.new()
		rm.albedo_color = Color(0.32, 0.32, 0.34)
		_add_multimesh(bmesh, rm, roofs)


## Facade texture: rows of windows so buildings read as buildings.
static func _window_texture() -> ImageTexture:
	var img := Image.create(32, 32, false, Image.FORMAT_RGB8)
	img.fill(Color(1, 1, 1))
	for y in 32:
		for x in 32:
			if (y % 8) >= 3 and (y % 8) <= 5 and (x % 8) >= 2 and (x % 8) <= 5:
				img.set_pixel(x, y, Color(0.35, 0.42, 0.5))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _add_multimesh(mesh: Mesh, mat: Material, transforms: Array) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	return mmi
