class_name Airport
extends Node3D
## Procedurally built airport: runway 09/27 with markings and lights, parallel taxiway A,
## apron with stands, terminal, control tower, PAPI and approach lights.
## Runway 09 points east (+X). The airport origin is the runway midpoint.

var code := "SKC"
var airport_name := "Cadet International"
var runway_length := 3000.0
var runway_width := 45.0
var runway_heading := 90.0
var island := false          # small island strip: no city, short runway
var taxi_offset := 160.0     # taxiway A centreline, south of the runway (+Z)
var apron_center := Vector3(-700, 0, 330)
var stand_name := "3"
var hold_name := "A1"
var _papi: Array[MeshInstance3D] = []
var _papi_mats: Array[StandardMaterial3D] = []
var _lights_mats: Array[StandardMaterial3D] = []
var _night := 0.0

const ASPHALT := Color(0.13, 0.13, 0.14)        # runway: darkest
const TAXI_ASPHALT := Color(0.33, 0.33, 0.34)   # taxiways: clearly lighter grey
const CONCRETE := Color(0.62, 0.61, 0.57)       # apron: pale concrete
const WHITE := Color(0.95, 0.95, 0.95)
const YELLOW := Color(0.95, 0.78, 0.1)


func setup(p_code: String, p_name: String, origin: Vector3) -> void:
	code = p_code
	airport_name = p_name
	position = origin
	name = "Airport_" + p_code


## World-space data the flight scene and autopilot need.
func info() -> Dictionary:
	return {
		"code": code,
		"name": airport_name,
		"runway_name": "09",
		"heading": runway_heading,
		"length": runway_length,
		"threshold": to_global(Vector3(-runway_length / 2.0, 0, 0)),
		"stand": stand_name,
		"hold_name": hold_name,
		"gate": to_global(gate_position()),
		"gate_heading": 180.0,
		"push_end": to_global(pushback_end()),
		"push_heading": 270.0,
		"hold": to_global(hold_position()),
		"origin": global_position,
	}


## Stand 3: the aircraft parks nose-in, facing the terminal (south).
func gate_position() -> Vector3:
	return apron_center + Vector3(0, 0, 40)


## Where the tug leaves the aircraft after pushback (nose facing west).
func pushback_end() -> Vector3:
	return apron_center + Vector3(19, 0, -26)


func hold_position() -> Vector3:
	# Holding point A1: on the connector at the west end, 75 m south of the runway centre line.
	return Vector3(-runway_length / 2.0 + 50.0, 0, 75.0)


## Taxi route from the gate to the holding point (local coordinates), used for guidance.
func taxi_route_out() -> Array[Vector3]:
	var x1 := -runway_length / 2.0 + 50.0
	return [pushback_end(), Vector3(apron_center.x - 80.0, 0, taxi_offset), Vector3(x1, 0, taxi_offset), hold_position()]


## Taxi route from the far end of the runway back to the gate.
func taxi_route_in() -> Array[Vector3]:
	var x2 := runway_length / 2.0 - 50.0
	return [Vector3(x2, 0, 40), Vector3(x2, 0, taxi_offset), Vector3(apron_center.x, 0, taxi_offset), gate_position()]


## Paved areas as local rectangles [min_x, min_z, max_x, max_z].
func paved_rects() -> Array:
	var h := runway_length / 2.0
	var x1 := -h + 50.0
	var x2 := h - 50.0
	return [
		[-h - 60.0, -runway_width / 2.0 - 8.0, h + 60.0, runway_width / 2.0 + 8.0],   # runway + shoulders
		[x1 - 120.0, taxi_offset - 15.0, x2 + 15.0, taxi_offset + 15.0],              # taxiway A
		[x1 - 15.0, 0.0, x1 + 15.0, taxi_offset],                                      # A1 connector
		[-15.0, 0.0, 15.0, taxi_offset],                                               # A3 connector
		[x2 - 15.0, 0.0, x2 + 15.0, taxi_offset],                                      # A5 connector
		[apron_center.x - 260.0, taxi_offset, apron_center.x + 260.0, apron_center.z + 70.0],  # apron
	]


func is_paved_local(lx: float, lz: float) -> bool:
	for r in paved_rects():
		if lx >= r[0] and lx <= r[2] and lz >= r[1] and lz <= r[3]:
			return true
	return false


func is_on_runway_local(lx: float, lz: float) -> bool:
	return absf(lx) <= runway_length / 2.0 + 5.0 and absf(lz) <= runway_width / 2.0 + 3.0


# ====================================================================== build
var _bridge: Node3D
var _bridge_tunnel: MeshInstance3D
var _bridge_ext := 1.0
var _bridge_target := 1.0
var _bridge_len := 0.0
var _beacon: SpotLight3D
var _beacon_mesh: MeshInstance3D


var _stop_bars := {}


## Red stop bar on (wait) or off with green lead-on lights (cleared onto the runway).
func set_stop_bar(hold: String, on: bool) -> void:
	if _stop_bars.has(hold):
		_stop_bars[hold][0].visible = on
		_stop_bars[hold][1].visible = not on


func stop_bar_on(hold: String) -> bool:
	return _stop_bars.has(hold) and _stop_bars[hold][0].visible


func _process(dt: float) -> void:
	if _bridge:
		_bridge_ext = move_toward(_bridge_ext, _bridge_target, dt / 6.0)
		var l := lerpf(_bridge_len * 0.45, _bridge_len, _bridge_ext)
		_bridge_tunnel.scale = Vector3(1, 1, l)
		_bridge_tunnel.position = Vector3(0, 0, -l / 2.0)
	if _beacon:
		_beacon.rotation.y += dt * 2.6
		var white := fmod(_beacon.rotation.y, TAU) < PI
		_beacon.light_color = Color(1, 1, 0.9) if white else Color(0.2, 1.0, 0.3)


## Extend (true) or retract (false) the jet bridge at our stand.
func set_bridge(extended: bool, instant := false) -> void:
	_bridge_target = 1.0 if extended else 0.0
	if instant:
		_bridge_ext = _bridge_target


func build(night: float) -> void:
	_night = night
	_build_surfaces()
	_build_runway_markings()
	_build_taxi_markings()
	_build_lights()
	_build_buildings()
	_build_papi()
	_build_signs()
	_build_detail_markings()


func _mat(c: Color, emissive := false, energy := 2.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	if emissive:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = energy
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


func _box(size: Vector3, pos: Vector3, mat: Material, parent: Node3D = self) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static var _layer_shader: Shader


## Ground-layer material with a distance-scaled depth offset (see shaders/layered.gdshader).
static func layer_mat(c: Color, bias: float, tex: Texture2D = null, tex_scale := 0.25, emission := 0.0) -> ShaderMaterial:
	if _layer_shader == null:
		_layer_shader = load("res://shaders/layered.gdshader")
	var m := ShaderMaterial.new()
	m.shader = _layer_shader
	m.set_shader_parameter("albedo", c)
	m.set_shader_parameter("bias", bias)
	m.set_shader_parameter("emission_v", emission)
	if tex:
		m.set_shader_parameter("tex", tex)
		m.set_shader_parameter("use_tex", 1.0)
		m.set_shader_parameter("tex_scale", tex_scale)
	return m


func _surface_mat(c: Color, grain: float, joints: bool, bias := 1.0) -> Material:
	var tex: Texture2D = _surface_texture(grain, joints) if Quality.level() >= 1 else null
	return layer_mat(c, bias, tex, 1.0 / (7.5 if joints else 4.0))


## Grain (asphalt) or concrete slabs with dark joints, tiling every 4 m / 7.5 m.
static func _surface_texture(grain: float, joints: bool) -> ImageTexture:
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11 if joints else 7
	for y in n:
		for x in n:
			var v := 1.0 + rng.randf_range(-grain, grain)
			if joints and (x == 0 or y == 0):
				v = 0.62
			img.set_pixel(x, y, Color(v, v, v))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _build_surfaces() -> void:
	var asphalt := _surface_mat(ASPHALT, 0.18, false, 1.6)
	var taxi := _surface_mat(TAXI_ASPHALT, 0.12, false, 1.3)
	var apron := _surface_mat(CONCRETE, 0.06, true, 1.0)
	var rects := paved_rects()
	for i in rects.size():
		var r: Array = rects[i]
		var sz := Vector3(r[2] - r[0], 0.2, r[3] - r[1])
		var c := Vector3((r[0] + r[2]) / 2.0, 0.0 + 0.01 * i, (r[1] + r[3]) / 2.0)
		var m := taxi
		if i == 0:
			m = asphalt
		elif i == rects.size() - 1:
			m = apron
		_box(sz, c, m)
	# Mowed grass infield (light/dark stripes) so it never looks like pavement.
	var grass: Material = get_parent().ground_material(false, 22.0, Color(0.34, 0.5, 0.22), -1.0) if get_parent() and get_parent().has_method("ground_material") else _mat(Color(0.32, 0.45, 0.22))
	_box(Vector3(runway_length + 900.0, 0.1, 900.0), Vector3(0, -0.06, 150), grass)


## Taxiway edge lines, wider centre lines, rubber marks, painted holding-point letters,
## stand numbers and STOP boxes, taxiway signs and green centre-line lights.
func _build_detail_markings() -> void:
	var h := runway_length / 2.0
	var x1 := -h + 50.0
	var x2 := h - 50.0
	var y := 0.15
	var plane := BoxMesh.new()
	plane.size = Vector3(1, 0.02, 1)
	var t := []
	# Taxiway A edges (double yellow) with gaps at the connectors and the apron.
	var ax0 := x1 - 120.0
	var ax1 := x2 + 15.0
	for edge in [[taxi_offset - 13.6, [x1, 0.0, x2]], [taxi_offset + 13.6, []]]:
		var z: float = edge[0]
		var gaps: Array = []
		for cx in edge[1]:
			gaps.append([cx - 16.0, cx + 16.0])
		if edge[1].is_empty():
			gaps.append([apron_center.x - 262.0, apron_center.x + 262.0])
		var a := ax0
		for g in gaps + [[ax1, ax1]]:
			var b: float = minf(g[0], ax1)
			if b > a:
				for dz in [-0.25, 0.25]:
					t.append(Transform3D(Basis.from_scale(Vector3(b - a, 1, 0.18)), Vector3((a + b) / 2.0, y, z + dz)))
			a = maxf(a, g[1])
	# Connector edges.
	for cx in [x1, 0.0, x2]:
		for side in [-1.0, 1.0]:
			for dx in [-0.25, 0.25]:
				t.append(Transform3D(Basis.from_scale(Vector3(0.18, 1, taxi_offset - 16.0 - 31.0)), Vector3(cx + side * 13.6 + dx, y, (31.0 + taxi_offset - 16.0) / 2.0)))
	# Wider centre lines on top of the existing thin ones.
	t.append(Transform3D(Basis.from_scale(Vector3(ax1 - ax0, 1, 0.8)), Vector3((ax0 + ax1) / 2.0, y + 0.005, taxi_offset)))
	for cx in [x1, 0.0, x2]:
		t.append(Transform3D(Basis.from_scale(Vector3(0.8, 1, taxi_offset - 25.0)), Vector3(cx, y + 0.005, (taxi_offset + 25.0) / 2.0)))
	t.append(Transform3D(Basis.from_scale(Vector3(0.8, 1, apron_center.z + 40.0 - taxi_offset)), Vector3(apron_center.x, y + 0.005, (apron_center.z + 40.0 + taxi_offset) / 2.0)))
	_multimesh(plane, layer_mat(YELLOW, 2.4), t)
	# Rubber marks in both touchdown zones.
	var rub := []
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for side in [-1.0, 1.0]:
		for k in Quality.pick(10, 30, 50):
			var d := rng.randf_range(250.0, 750.0)
			rub.append(Transform3D(Basis.from_scale(Vector3(rng.randf_range(15, 60), 1, rng.randf_range(0.6, 1.4))), Vector3(side * (h - d), 0.13, rng.randf_range(-7.0, 7.0))))
	_multimesh(plane, layer_mat(Color(0.07, 0.07, 0.07), 2.0), rub)
	# Red STOP boxes at the nose of each stand.
	var stops := []
	for sx in [-160.0, 0.0, 160.0]:
		stops.append(Transform3D(Basis.from_scale(Vector3(6.0, 1, 1.2)), Vector3(apron_center.x + sx, y, apron_center.z + 61.0)))
	_multimesh(plane, layer_mat(Color(0.85, 0.1, 0.08), 2.4), stops)
	# Painted letters: holding points and stand numbers.
	for d in [["A1", x1], ["A3", 0.0], ["A5", x2]]:
		_paint(str(d[0]), Vector3(float(d[1]), y + 0.01, 95.0), 0.0, YELLOW, Color(0.05, 0.05, 0.05), 9.0)
	for d in [["2", -160.0], ["3", 0.0], ["4", 160.0]]:
		_paint(str(d[0]), Vector3(apron_center.x + float(d[1]), y + 0.01, apron_center.z - 20.0), PI, YELLOW, Color(0.05, 0.05, 0.05), 6.0)
	# Taxiway signs: black location signs (yellow letter) and yellow direction signs (black text).
	for cx in [x1, 0.0, x2]:
		var hold := "A1" if cx == x1 else ("A3" if cx == 0.0 else "A5")
		_sign(Vector3(cx + 24.0, 0, taxi_offset + 22.0), "A", Color(0.05, 0.05, 0.05), YELLOW, 3.0)
		_sign(Vector3(cx + 33.0, 0, taxi_offset + 22.0), "^ %s  RWY 09-27" % hold, YELLOW, Color(0.05, 0.05, 0.05), 9.0)
	_sign(Vector3(apron_center.x + 30.0, 0, taxi_offset + 22.0), "<- A1   A ->", YELLOW, Color(0.05, 0.05, 0.05), 8.0)
	# Green taxiway centre-line lights (Medium / High).
	if Quality.level() >= 1:
		var sphere := SphereMesh.new()
		sphere.radius = 0.25
		sphere.height = 0.3
		sphere.radial_segments = 6
		sphere.rings = 2
		var g := []
		var x := ax0
		while x < ax1:
			g.append(Transform3D(Basis(), Vector3(x, 0.2, taxi_offset)))
			x += 30.0
		for cx in [x1, 0.0, x2]:
			var z := 30.0
			while z < taxi_offset:
				g.append(Transform3D(Basis(), Vector3(cx, 0.2, z)))
				z += 15.0
		_multimesh(sphere, _mat(Color(0.1, 1.0, 0.3), true, lerpf(0.8, 3.5, _night)), g)


## Flat painted text on the ground with a contrasting background, readable when taxiing north.
func _paint(text: String, pos: Vector3, yaw: float, fg: Color, bg: Color, size_m: float) -> void:
	var back := BoxMesh.new()
	back.size = Vector3(size_m * 0.65 * maxf(text.length(), 1), 0.02, size_m * 1.1)
	var b := MeshInstance3D.new()
	b.mesh = back
	b.material_override = layer_mat(bg, 2.0)
	b.position = pos
	b.rotation.y = yaw
	add_child(b)
	var l := Label3D.new()
	l.text = text
	l.font_size = 256
	l.pixel_size = size_m / 256.0
	l.modulate = fg
	l.outline_size = 0
	l.shaded = true
	l.double_sided = false
	l.position = pos + Vector3(0, 0.08, 0)
	l.rotation = Vector3(-PI / 2.0, yaw, 0)
	add_child(l)


func _sign(pos: Vector3, text: String, bg: Color, fg: Color, width: float) -> void:
	var board := _box(Vector3(width, 1.4, 0.4), pos + Vector3(0, 1.0, 0), _mat(bg))
	for side in [1.0, -1.0]:
		var l := Label3D.new()
		l.text = text
		l.font_size = 64
		l.pixel_size = 0.012
		l.modulate = fg
		l.outline_size = 0
		l.position = Vector3(0, 0, 0.21 * side)
		l.rotation.y = 0.0 if side > 0 else PI
		board.add_child(l)


func _multimesh(mesh: Mesh, mat: Material, transforms: Array) -> MultiMeshInstance3D:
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
	return mmi


func _build_runway_markings() -> void:
	var white := layer_mat(WHITE, 2.4)
	var h := runway_length / 2.0
	var y := 0.12
	var plane := BoxMesh.new()
	plane.size = Vector3(1, 0.02, 1)
	var t := []
	# Centre line dashes: 30 m stripe, 20 m gap.
	var x := -h + 200.0
	while x < h - 200.0:
		t.append(Transform3D(Basis.from_scale(Vector3(30, 1, 0.9)), Vector3(x + 15.0, y, 0)))
		x += 50.0
	# Edge lines.
	t.append(Transform3D(Basis.from_scale(Vector3(runway_length, 1, 0.9)), Vector3(0, y, -runway_width / 2.0 + 1.0)))
	t.append(Transform3D(Basis.from_scale(Vector3(runway_length, 1, 0.9)), Vector3(0, y, runway_width / 2.0 - 1.0)))
	for side in [-1.0, 1.0]:
		var end_x: float = side * h
		var inward: float = -side
		# Threshold "piano keys": 8 bars.
		for i in 8:
			var zz := -runway_width / 2.0 + 4.0 + i * 5.3 + (2.0 if i >= 4 else 0.0)
			t.append(Transform3D(Basis.from_scale(Vector3(30, 1, 1.8)), Vector3(end_x + inward * 25.0, y, zz)))
		# Aiming point markers (big blocks 300-360 m in).
		for zz in [-9.0, 9.0]:
			t.append(Transform3D(Basis.from_scale(Vector3(50, 1, 8)), Vector3(end_x + inward * 330.0, y, zz)))
		# Touchdown zone bars.
		for d in [150.0, 450.0, 600.0, 750.0]:
			for zz in [-11.0, -6.5, 6.5, 11.0]:
				t.append(Transform3D(Basis.from_scale(Vector3(22, 1, 1.8)), Vector3(end_x + inward * d, y, zz)))
	_multimesh(plane, white, t)
	# Runway designators.
	for d in [["09", -h + 90.0, 90.0], ["27", h - 90.0, -90.0]]:
		var l := Label3D.new()
		l.text = d[0]
		l.font_size = 900
		l.pixel_size = 0.02
		l.modulate = WHITE
		l.outline_size = 0
		l.position = Vector3(d[1], y + 0.02, 0)
		l.rotation = Vector3(-PI / 2.0, deg_to_rad(d[2]), 0)
		add_child(l)


func _build_taxi_markings() -> void:
	var yellow := layer_mat(YELLOW, 2.4)
	var plane := BoxMesh.new()
	plane.size = Vector3(1, 0.02, 1)
	var t := []
	var h := runway_length / 2.0
	var x1 := -h + 50.0
	var x2 := h - 50.0
	var y := 0.14
	t.append(Transform3D(Basis.from_scale(Vector3(x2 - x1 + 120.0, 1, 0.4)), Vector3((x1 + x2) / 2.0 - 60.0, y, taxi_offset)))
	for cx in [x1, 0.0, x2]:
		t.append(Transform3D(Basis.from_scale(Vector3(0.4, 1, taxi_offset - 25.0)), Vector3(cx, y, (taxi_offset + 25.0) / 2.0)))
		# Holding position markings (double solid + double dashed) at 75 m from centre line.
		for k in 4:
			t.append(Transform3D(Basis.from_scale(Vector3(28, 1, 0.3)), Vector3(cx, y, 68.0 + k * 1.0)))
	t.append(Transform3D(Basis.from_scale(Vector3(0.4, 1, apron_center.z + 40.0 - taxi_offset)), Vector3(apron_center.x, y, (apron_center.z + 40.0 + taxi_offset) / 2.0)))
	# Stand lead-in lines.
	for s in [-160.0, -80.0, 80.0, 160.0]:
		t.append(Transform3D(Basis.from_scale(Vector3(0.4, 1, 60)), Vector3(apron_center.x + s, y, apron_center.z - 10.0)))
	_multimesh(plane, yellow, t)


func _build_lights() -> void:
	var h := runway_length / 2.0
	var sphere := SphereMesh.new()
	sphere.radius = 0.35
	sphere.height = 0.7
	sphere.radial_segments = 6
	sphere.rings = 3
	var energy := lerpf(0.6, 4.0, _night)
	var edge := []
	var x := -h
	while x <= h:
		edge.append(Transform3D(Basis(), Vector3(x, 0.4, -runway_width / 2.0 - 1.5)))
		edge.append(Transform3D(Basis(), Vector3(x, 0.4, runway_width / 2.0 + 1.5)))
		x += 60.0
	_multimesh(sphere, _mat(Color(1.0, 0.95, 0.8), true, energy), edge)
	# Centre-line lights.
	var cl := []
	x = -h + 15.0
	while x < h:
		cl.append(Transform3D(Basis.from_scale(Vector3(0.6, 0.4, 0.6)), Vector3(x, 0.15, 0)))
		x += 30.0
	_multimesh(sphere, _mat(Color(1, 1, 1), true, energy * 0.8), cl)
	# Threshold (green) and runway end (red) lights.
	var green := []
	var red := []
	for zz in range(-24, 25, 3):
		green.append(Transform3D(Basis(), Vector3(-h - 2.0, 0.4, zz)))
		red.append(Transform3D(Basis(), Vector3(h + 2.0, 0.4, zz)))
		green.append(Transform3D(Basis(), Vector3(h + 4.0, 0.4, zz)))
		red.append(Transform3D(Basis(), Vector3(-h - 4.0, 0.4, zz)))
	_multimesh(sphere, _mat(Color(0.1, 1.0, 0.2), true, energy), green)
	_multimesh(sphere, _mat(Color(1.0, 0.1, 0.1), true, energy), red)
	# Approach lighting system for runway 09 (west): 900 m of crossbars + sequenced centre line.
	var appr := []
	for d in range(60, 901, 30):
		appr.append(Transform3D(Basis(), Vector3(-h - d, 0.8 + d * 0.004, 0)))
		if d % 150 == 0:
			for zz in range(-15, 16, 3):
				appr.append(Transform3D(Basis(), Vector3(-h - d, 0.8 + d * 0.004, zz)))
	_multimesh(sphere, _mat(Color(1, 0.97, 0.85), true, energy * 1.2), appr)
	# Blue taxiway edge lights.
	var blue := []
	var x1 := -h + 50.0
	var x2 := h - 50.0
	x = x1 - 110.0
	while x < x2:
		blue.append(Transform3D(Basis(), Vector3(x, 0.3, taxi_offset - 16.0)))
		blue.append(Transform3D(Basis(), Vector3(x, 0.3, taxi_offset + 16.0)))
		x += 45.0
	_multimesh(sphere, _mat(Color(0.2, 0.35, 1.0), true, energy), blue)
	# Red stop bars at the holding points.
	# One stop bar per holding point so it can switch off when you are cleared.
	var stop_red := _mat(Color(1, 0.05, 0.05), true, energy * 1.3)
	var lead_green := _mat(Color(0.1, 1.0, 0.3), true, energy * 1.3)
	for d in [["A1", x1], ["A3", 0.0], ["A5", x2]]:
		var stop := []
		var lead := []
		for k in range(-12, 13, 3):
			stop.append(Transform3D(Basis(), Vector3(float(d[1]) + k, 0.3, 66.0)))
		for z in [58.0, 48.0, 38.0, 28.0]:
			lead.append(Transform3D(Basis(), Vector3(float(d[1]) + (z - 58.0) * 0.6, 0.3, z)))
		var bar := _multimesh(sphere, stop_red, stop)
		var go := _multimesh(sphere, lead_green, lead)
		go.visible = false
		_stop_bars[d[0]] = [bar, go]


func _build_buildings() -> void:
	var concrete := _mat(Color(0.78, 0.78, 0.74))
	var glass := _mat(Color(0.2, 0.35, 0.5))
	glass.metallic = 0.6
	glass.roughness = 0.2
	var term_z := apron_center.z + 110.0
	_box(Vector3(560, 18, 60), Vector3(apron_center.x, 9, term_z), concrete)
	_box(Vector3(560.5, 8, 60.5), Vector3(apron_center.x, 12, term_z), glass)
	var roof := _mat(Color(0.55, 0.56, 0.58))
	_box(Vector3(580, 2, 70), Vector3(apron_center.x, 19, term_z), roof)
	# Jet bridges.
	for s in [-160.0, -80.0, 80.0, 160.0]:
		_box(Vector3(4, 4, 34), Vector3(apron_center.x + s - 12.0, 5, apron_center.z + 58.0), concrete)
	# Control tower.
	var tower := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 4.0
	cyl.bottom_radius = 6.0
	cyl.height = 52.0
	tower.mesh = cyl
	tower.material_override = concrete
	tower.position = Vector3(apron_center.x + 380.0, 26, term_z - 20.0)
	add_child(tower)
	var cab := MeshInstance3D.new()
	var cab_mesh := CylinderMesh.new()
	cab_mesh.top_radius = 9.0
	cab_mesh.bottom_radius = 7.0
	cab_mesh.height = 7.0
	cab.mesh = cab_mesh
	cab.material_override = glass
	cab.position = tower.position + Vector3(0, 29.5, 0)
	add_child(cab)
	_box(Vector3(20, 1.5, 20), cab.position + Vector3(0, 4.2, 0), roof)
	# Animated jet bridge for stand 3, from the terminal to the front-left door of a
	# nose-in aircraft (door at local (-1.97, -13.2) -> world offset (+1.97, +13.2)).
	var gp := gate_position()
	var p0 := Vector3(gp.x + 14.0, 4.6, term_z - 30.0)
	var p1 := Vector3(gp.x + 3.2, 4.6, gp.z + 13.2)
	_bridge = Node3D.new()
	_bridge.position = p0
	add_child(_bridge)
	_bridge.look_at_from_position(p0, p1, Vector3.UP)
	_bridge_len = p0.distance_to(p1)
	_bridge_tunnel = MeshInstance3D.new()
	var tb := BoxMesh.new()
	tb.size = Vector3(3.6, 3.4, 1.0)
	_bridge_tunnel.mesh = tb
	_bridge_tunnel.material_override = concrete
	_bridge.add_child(_bridge_tunnel)
	var rot := MeshInstance3D.new()
	var rc := CylinderMesh.new()
	rc.top_radius = 3.0
	rc.bottom_radius = 3.0
	rc.height = 4.0
	rot.mesh = rc
	rot.material_override = glass
	rot.position = p0
	add_child(rot)
	# Rotating airport beacon on the tower (white/green), lit at night.
	if _night > 0.3:
		_beacon = SpotLight3D.new()
		_beacon.position = cab.position + Vector3(0, 6.0, 0)
		_beacon.spot_range = 6000.0
		_beacon.spot_angle = 6.0
		_beacon.light_energy = 12.0 * _night
		_beacon.shadow_enabled = false
		add_child(_beacon)
		_beacon.rotation.x = deg_to_rad(-4.0)
	# Hangars.
	var hangar := _mat(Color(0.6, 0.64, 0.68))
	for i in 3:
		_box(Vector3(90, 26, 70), Vector3(500 + i * 110, 13, 330), hangar)
	# Other airliners parked nose-in at the terminal for life on the apron.
	# A mixed fleet: the big stands get the larger types.
	for s in parked_stands():
		var other := AircraftVisual.new()
		other.parked = true
		other.livery = AircraftVisual.LIVERIES[(code.length() + int(s)) % AircraftVisual.LIVERIES.size()] if s < 0 else AircraftVisual.LIVERIES[(code.hash() & 3) + 1]
		var tid := parked_type(s)
		other.spec_visual = GameState.aircraft_spec(tid).get("visual", {})
		other.set_meta("type_id", tid)
		other.name = "Parked_" + tid
		other.position = Vector3(apron_center.x + s, 3.3 * float(other.spec_visual.get("scale", 1.0)), apron_center.z + 25.0 + 12.0 * (float(other.spec_visual.get("scale", 1.0)) - 1.0))
		other.rotation.y = PI
		add_child(other)
	# Windsock near the 09 threshold.
	var pole := _box(Vector3(0.3, 8, 0.3), Vector3(-runway_length / 2.0 + 300, 4, -90), _mat(Color(0.8, 0.8, 0.8)))
	pole.name = "WindsockPole"
	var sock := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.3
	cone.bottom_radius = 0.8
	cone.height = 4.0
	sock.mesh = cone
	sock.material_override = _mat(Color(1.0, 0.45, 0.05))
	sock.name = "Windsock"
	sock.position = Vector3(-runway_length / 2.0 + 300, 7.6, -90)
	add_child(sock)


## Apron stands for scenery airliners (x offsets from the apron centre).
func parked_stands() -> Array:
	return [-160.0, 160.0]


## Which plane type sits on a stand: big airports park the Heavy 350 on the left stand.
func parked_type(stand_x: float) -> String:
	var order: Array = GameState.aircraft_order
	if order.is_empty():
		return "SC-320"
	if stand_x < 0.0:
		return "SC-350" if runway_length >= 2500.0 and order.has("SC-350") else str(order[0])
	return str(order[(code.hash() & 0x7fffffff) % order.size()])


func point_windsock(wind_from_deg: float, wind_kt: float) -> void:
	var sock := get_node_or_null("Windsock") as MeshInstance3D
	if sock == null:
		return
	var to_dir := FlightModel.heading_vector(deg_to_rad(wind_from_deg + 180.0))
	var droop := clampf(1.0 - wind_kt / 15.0, 0.0, 1.0) * 70.0
	# Cylinder axis is +Y; rotate it to point downwind and droop with low wind.
	var yaw := atan2(to_dir.x, to_dir.z)
	sock.rotation = Vector3(deg_to_rad(90.0 - droop), yaw, 0)
	sock.position = Vector3(-runway_length / 2.0 + 300, 7.6, -90) + to_dir * 2.0 * (1.0 - droop / 90.0)


func _build_papi() -> void:
	var h := runway_length / 2.0
	# Four PAPI boxes left of runway 09, 300 m from the threshold.
	for i in 4:
		var m := _mat(Color.WHITE, true, 4.0)
		var box := _box(Vector3(1.2, 1.0, 1.2), Vector3(-h + 300.0, 0.7, -runway_width / 2.0 - 15.0 - i * 9.0), m)
		_papi.append(box)
		_papi_mats.append(m)


## Update PAPI colours for an observer (eye) position in world space.
func update_papi(eye: Vector3) -> void:
	if _papi.is_empty():
		return
	var thresholds := [3.5, 3.17, 2.83, 2.5]   # inner to outer box angles in degrees
	for i in 4:
		var p := _papi[i].global_position
		var d := Vector2(eye.x - p.x, eye.z - p.z).length()
		var ang := rad_to_deg(atan2(eye.y - p.y, maxf(d, 1.0)))
		var white: bool = ang > thresholds[i]
		var c := Color(1, 1, 1) if white else Color(1, 0.1, 0.05)
		_papi_mats[i].albedo_color = c
		_papi_mats[i].emission = c


func _build_signs() -> void:
	var h := runway_length / 2.0
	for d in [["A1  9-27", -h + 50.0 + 22.0], ["A3  9-27", 22.0], ["A5  9-27", h - 50.0 + 22.0]]:
		var bg := _box(Vector3(7, 1.4, 0.4), Vector3(d[1], 1.0, 70.0), _mat(Color(0.7, 0.05, 0.05)))
		var l := Label3D.new()
		l.text = d[0]
		l.font_size = 64
		l.pixel_size = 0.01
		l.modulate = Color.WHITE
		l.position = Vector3(0, 0, 0.25)
		bg.add_child(l)
	var name_label := Label3D.new()
	name_label.text = airport_name.to_upper()
	name_label.font_size = 400
	name_label.pixel_size = 0.03
	name_label.modulate = Color(0.1, 0.2, 0.4)
	name_label.position = Vector3(apron_center.x, 14, apron_center.z + 79.0)
	name_label.rotation = Vector3(0, PI, 0)
	add_child(name_label)
