class_name World
extends Node3D
## The world: terrain heightfield, sea, sky and lighting, two airports, scenery.
## ground_height() is shared by the renderer and the flight model so wheels meet the mesh.

const AIRPORTS := {
	"SKC": {"name": "Cadet International", "origin": Vector3(0, 0, 0)},
	"HBF": {"name": "Harbor Field", "origin": Vector3(92000, 0, -6000)},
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
		var flat := 1.0 - smoothstep(3500.0, 7500.0, d)
		# Approach/departure corridor along the runway (east-west).
		var corridor := (1.0 - smoothstep(1500.0, 4000.0, absf(dz))) * (1.0 - smoothstep(14000.0, 26000.0, absf(dx)))
		flat = maxf(flat, corridor * 0.85)
		h = lerpf(h, 0.0 if d < 4000.0 else minf(h, 20.0 + absf(dx) * 0.012), flat)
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
		add_child(ap)
		ap.build(night)
		airports[code] = ap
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
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = lerpf(1.0, 0.25, night)
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = sky_mat.sky_horizon_color
	env.fog_density = clampf(2.6 / maxf(visibility_m, 500.0), 0.00002, 0.004)
	env.fog_sky_affect = 0.35 if visibility_m > 10000.0 else 0.9
	env.fog_aerial_perspective = 0.6
	env.glow_enabled = Quality.level() >= 1
	env.glow_intensity = lerpf(0.3, 1.2, night)
	we.environment = env
	add_child(we)

	sun = DirectionalLight3D.new()
	# Sun elevation follows the clock: highest at 13:00.
	var elev := sin((time_h - 7.0) / 12.0 * PI) * 60.0
	sun.rotation_degrees = Vector3(-maxf(elev, 3.0), 160.0 - (time_h - 12.0) * 12.0, 0)
	sun.light_energy = clampf(elev / 25.0, 0.0, 1.2) if elev > 0.0 else 0.0
	sun.light_color = Color(1, 0.96, 0.9).lerp(Color(1.0, 0.6, 0.35), dusk)
	sun.shadow_enabled = Quality.shadows()
	sun.directional_shadow_max_distance = 400.0
	add_child(sun)
	if night > 0.6:
		var moon := DirectionalLight3D.new()
		moon.rotation_degrees = Vector3(-50, 30, 0)
		moon.light_energy = 0.12
		moon.light_color = Color(0.6, 0.7, 1.0)
		add_child(moon)


func _terrain_color(h: float, x: float, z: float) -> Color:
	var v := _detail.get_noise_2d(x * 3.0, z * 3.0) * 0.06
	if h < 2.0:
		return Color(0.76, 0.7, 0.52)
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
	var heights := PackedFloat32Array()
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
				st.set_color(_terrain_color(p.y, p.x, p.z))
				st.add_vertex(p - Vector3(0, 0.35, 0))
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 1.0
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.name = "Terrain"
	add_child(mi)


func _build_sea() -> void:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(400000, 400000)
	mi.mesh = pm
	if Quality.level() == 0:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.08, 0.28, 0.45)
		m.metallic = 0.3
		m.roughness = 0.15
		mi.material_override = m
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
	mi.position = Vector3(45000, -1.5, 0)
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
		trees.append(Transform3D(Basis.from_scale(Vector3(s, s, s)), Vector3(x, h + 6.0 * s - 0.5, z)))
	var tm := StandardMaterial3D.new()
	tm.albedo_color = Color(0.13, 0.3, 0.12)
	_add_multimesh(tree_mesh, tm, trees)
	# City blocks south-east of each airport, lit windows at night.
	var bmesh := BoxMesh.new()
	bmesh.size = Vector3(1, 1, 1)
	var blocks := []
	for code in AIRPORTS:
		var o: Vector3 = AIRPORTS[code].origin
		var center := o + Vector3(2500, 0, 5200)
		for k in int(Quality.pick(200, 420, 700)):
			var x := center.x + rng.randf_range(-2600, 2600)
			var z := center.z + rng.randf_range(-1400, 1400)
			var h := ground_height(x, z)
			if h < 2.0:
				continue
			var tall := rng.randf_range(8, 30) * (1.0 + 3.0 * exp(-pow(Vector2(x - center.x, z - center.z).length() / 900.0, 2)))
			var wdt := rng.randf_range(18, 50)
			blocks.append(Transform3D(Basis.from_scale(Vector3(wdt, tall, rng.randf_range(18, 50))), Vector3(x, h + tall / 2.0, z)))
	var bm := StandardMaterial3D.new()
	bm.albedo_color = Color(0.72, 0.7, 0.66)
	if night > 0.3:
		bm.emission_enabled = true
		bm.emission = Color(1.0, 0.8, 0.45)
		bm.emission_energy_multiplier = 0.35 * night
	_add_multimesh(bmesh, bm, blocks)


func _add_multimesh(mesh: Mesh, mat: Material, transforms: Array) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
