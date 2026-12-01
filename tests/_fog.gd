extends Node3D
func _ready():
	var args := OS.get_cmdline_user_args()
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	env.sky = sky
	env.fog_aerial_perspective = float(args[1])
	env.fog_sky_affect = 0.25
	env.adjustment_enabled = args[2] == "1"
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.12
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.08
	env.fog_enabled = true
	env.fog_light_color = Color(1, 1, 1)
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_density = float(args[0])
	env.fog_depth_begin = 3500.0
	env.fog_depth_end = 64000.0
	env.fog_depth_curve = 1.6
	we.environment = env
	add_child(we)
	var cam := Camera3D.new()
	cam.far = 200000
	add_child(cam)
	cam.current = true
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-90, 0, 0)
	add_child(sun)
	# Green quads at distances, side by side.
	var ds := [500.0, 2000.0, 5000.0, 10000.0, 30000.0]
	for i in ds.size():
		var d: float = ds[i]
		var mi := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(d * 0.15, d * 0.3)
		mi.mesh = q
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0, 0.6, 0)
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mi.material_override = m
		mi.position = Vector3((i - 2) * d * 0.2, 0, -d)
		add_child(mi)
	await get_tree().create_timer(0.5).timeout
	var img := get_viewport().get_texture().get_image()
	var out := ""
	for i in ds.size():
		var d: float = ds[i]
		var wp := Vector3((i - 2) * d * 0.2, 0, -d)
		var sp := cam.unproject_position(wp)
		out += "%dm:%s  " % [int(d), img.get_pixelv(Vector2i(sp)).to_html(false)]
	print("args=", args, "  ", out)
	get_tree().quit()
