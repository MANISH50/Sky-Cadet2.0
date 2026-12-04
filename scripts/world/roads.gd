class_name Roads
extends Node3D
## Roads, cars and street furniture around each airport:
##   - a dual carriageway from the terminal to the city, the terminal kerb road and a car park
##   - a perimeter road outside the airport fence
##   - a street grid in the city (buildings are kept inside the blocks)
## Roads are darker asphalt with WHITE markings (taxiways use YELLOW), so the two can't be
## confused. Cars drive on the right with headlights / tail-lights at night.

const CITY_OFFSET := Vector3(2500, 0, 5200)     # city centre relative to the airport origin
const CITY_HALF := Vector2(2600, 1400)
const STREET_SPACING := 220.0
const ROAD_COL := Color(0.11, 0.11, 0.12)
const HIGHWAY_COL := Color(0.09, 0.09, 0.1)
const PARK_COL := Color(0.24, 0.24, 0.25)
const KINDS := {
	"highway": {"width": 18.0, "lanes": 2, "speed": 22.0, "color": HIGHWAY_COL},
	"road": {"width": 9.0, "lanes": 1, "speed": 14.0, "color": ROAD_COL},
	"street": {"width": 9.0, "lanes": 1, "speed": 10.0, "color": ROAD_COL},
}

var world
var roads: Array = []        # [{pts: PackedVector3Array (world), kind, width, airport, closed}]
var cars: Array = []         # [{road, s, dir, lane, speed}]
var _car_mm: MultiMesh
var _cab_mm: MultiMesh
var _head_mm: MultiMesh
var _tail_mm: MultiMesh
var _night := 0.0
var _rng := RandomNumberGenerator.new()
var _airport_of_car: Array = []


## True when a point (relative to the city centre) is on, or within `margin` of, a city street.
static func on_city_street(lx: float, lz: float, margin: float) -> bool:
	if absf(lx) > CITY_HALF.x + margin or absf(lz) > CITY_HALF.y + margin:
		return false
	var u := fposmod(lx + CITY_HALF.x, STREET_SPACING)
	var v := fposmod(lz + CITY_HALF.y, STREET_SPACING)
	return u < margin or u > STREET_SPACING - margin or v < margin or v > STREET_SPACING - margin


func build(p_world, night: float) -> void:
	world = p_world
	_night = night
	_rng.seed = 314
	for code in world.airports:
		var ap: Airport = world.airports[code]
		if ap.island:
			_fence(ap)
			continue
		_airport_roads(ap)
		_city_streets(ap)
		_fence(ap)
		_car_park(ap)
	_build_meshes()
	if Quality.level() >= 1:
		_street_lights()
	_spawn_cars()


# ============================================================== layout
func _add(ap: Airport, local_pts: Array, kind: String, closed := false, city := false) -> void:
	var pts := PackedVector3Array()
	for p in local_pts:
		var g: Vector3 = (ap.global_position + CITY_OFFSET + p) if city else ap.to_global(p)
		pts.append(g)
	roads.append({"pts": _dense(pts, 30.0), "kind": kind, "width": float(KINDS[kind].width), "airport": ap.code, "closed": closed})


func _airport_roads(ap: Airport) -> void:
	var city_entry := Vector3(CITY_OFFSET.x + 40.0, 0, CITY_OFFSET.z - CITY_HALF.y)
	# Terminal kerb road and the dual carriageway to the city.
	_add(ap, [Vector3(-1020, 0, 495), Vector3(-380, 0, 495)], "road")
	_add(ap, [Vector3(-380, 0, 495), Vector3(-260, 0, 520), Vector3(-200, 0, 600), Vector3(-200, 0, 1000),
		Vector3(300, 0, 1700), Vector3(1300, 0, 2700), Vector3(2300, 0, 3400), city_entry], "highway")
	# Perimeter road outside the fence (clear of the runway approach lights).
	_add(ap, [Vector3(-2700, 0, 700), Vector3(2700, 0, 700), Vector3(2700, 0, -420), Vector3(-2700, 0, -420), Vector3(-2700, 0, 700)], "road", true)


func _city_streets(ap: Airport) -> void:
	var nx := int(CITY_HALF.x * 2.0 / STREET_SPACING)
	var nz := int(CITY_HALF.y * 2.0 / STREET_SPACING)
	var step := 1 if Quality.level() >= 1 else 2
	for i in range(0, nx + 1, step):
		var x := -CITY_HALF.x + i * STREET_SPACING
		_add(ap, [Vector3(x, 0, -CITY_HALF.y), Vector3(x, 0, CITY_HALF.y)], "street", false, true)
	for j in range(0, nz + 1, step):
		var z := -CITY_HALF.y + j * STREET_SPACING
		_add(ap, [Vector3(-CITY_HALF.x, 0, z), Vector3(CITY_HALF.x, 0, z)], "street", false, true)


## Splits a polyline into short segments and drapes it on the terrain.
func _dense(pts: PackedVector3Array, step: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var n := maxi(1, int(ceil(Vector2(b.x - a.x, b.z - a.z).length() / step)))
		for k in n:
			out.append(a.lerp(b, float(k) / n))
	out.append(pts[pts.size() - 1])
	for i in out.size():
		out[i].y = road_height(out[i].x, out[i].z)
	return out


func road_height(x: float, z: float) -> float:
	var h: float = world.mesh_height(x, z) + 0.3
	if absf(world.ground_height(x, z)) < 0.01:
		h = maxf(h, 0.06)       # flat airport area: sit above the grass infield
	return h


# ============================================================== meshes
func _build_meshes() -> void:
	var asphalt := SurfaceTool.new()
	asphalt.begin(Mesh.PRIMITIVE_TRIANGLES)
	var paint := SurfaceTool.new()
	paint.begin(Mesh.PRIMITIVE_TRIANGLES)
	var green := SurfaceTool.new()
	green.begin(Mesh.PRIMITIVE_TRIANGLES)
	var marks := Quality.level() >= 1
	for r in roads:
		var pts: PackedVector3Array = r.pts
		var w: float = r.width
		var col: Color = KINDS[r.kind].color
		_strip(asphalt, pts, -w / 2.0, w / 2.0, 0.0, col)
		if r.kind == "highway":
			_strip(green, pts, -1.2, 1.2, 0.04, Color(0.25, 0.4, 0.2))           # median
			_strip(paint, pts, -w / 2.0 + 0.5, -w / 2.0 + 0.8, 0.05, Color.WHITE)
			_strip(paint, pts, w / 2.0 - 0.8, w / 2.0 - 0.5, 0.05, Color.WHITE)
			if marks:
				_dashes(paint, pts, -5.0, 0.2, 3.0, 9.0)
				_dashes(paint, pts, 5.0, 0.2, 3.0, 9.0)
		elif marks or r.kind == "road":
			_dashes(paint, pts, 0.0, 0.15, 3.0, 9.0)
			if r.kind == "road":
				_strip(paint, pts, -w / 2.0 + 0.3, -w / 2.0 + 0.5, 0.05, Color.WHITE)
				_strip(paint, pts, w / 2.0 - 0.5, w / 2.0 - 0.3, 0.05, Color.WHITE)
	for st in [asphalt, paint, green]:
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		var m = Airport.layer_mat(Color.WHITE, 0.6 if st == paint else 0.2)
		if m is ShaderMaterial:
			m.set_shader_parameter("use_color", 1.0)
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)


static func _seg_right(a: Vector3, b: Vector3) -> Vector3:
	var d := Vector3(b.x - a.x, 0, b.z - a.z)
	if d.length() < 0.001:
		return Vector3.RIGHT
	d = d.normalized()
	return Vector3(-d.z, 0, d.x)


## Ribbon between lateral offsets o0..o1 along the polyline.
func _strip(st: SurfaceTool, pts: PackedVector3Array, o0: float, o1: float, dy: float, col: Color) -> void:
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var ra := _seg_right(pts[maxi(i - 1, 0)], b)
		var rb := _seg_right(a, pts[mini(i + 2, pts.size() - 1)])
		var up := Vector3(0, dy, 0)
		var v := [a + ra * o0 + up, a + ra * o1 + up, b + rb * o1 + up, a + ra * o0 + up, b + rb * o1 + up, b + rb * o0 + up]
		for p in v:
			st.set_color(col)
			st.set_normal(Vector3.UP)
			st.add_vertex(p)


func _dashes(st: SurfaceTool, pts: PackedVector3Array, off: float, half_w: float, dash: float, period: float) -> void:
	var s := 0.0
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var len := a.distance_to(b)
		var r := _seg_right(a, b)
		var t := fposmod(-s, period)
		while t < len:
			var t1 := minf(t + dash, len)
			var p0 := a.lerp(b, t / len) + r * off + Vector3(0, 0.05, 0)
			var p1 := a.lerp(b, t1 / len) + r * off + Vector3(0, 0.05, 0)
			for p in [p0 - r * half_w, p0 + r * half_w, p1 + r * half_w, p0 - r * half_w, p1 + r * half_w, p1 - r * half_w]:
				st.set_color(Color.WHITE)
				st.set_normal(Vector3.UP)
				st.add_vertex(p)
			t += period
		s += len


func _fence(ap: Airport) -> void:
	# Fence just inside the perimeter road, with a gate where the highway leaves the airport.
	var x0 := -2600.0
	var x1 := 2600.0
	var z0 := -380.0
	var z1 := 660.0
	var sides := [[Vector3(x0, 0, z0), Vector3(x1, 0, z0)], [Vector3(x1, 0, z0), Vector3(x1, 0, z1)],
		[Vector3(x1, 0, z1), Vector3(-170, 0, z1)], [Vector3(-230, 0, z1), Vector3(x0, 0, z1)], [Vector3(x0, 0, z1), Vector3(x0, 0, z0)]]
	var post := BoxMesh.new()
	post.size = Vector3(0.15, 2.6, 0.15)
	var posts := []
	var spacing: float = Quality.pick(16.0, 8.0, 6.0)
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	for sd in sides:
		var a: Vector3 = ap.to_global(sd[0])
		var b: Vector3 = ap.to_global(sd[1])
		var n := int(a.distance_to(b) / spacing)
		for k in n + 1:
			var p := a.lerp(b, float(k) / maxf(n, 1))
			p.y = road_height(p.x, p.z) + 1.3
			posts.append(Transform3D(Basis(), p))
		# Wire mesh panels (two-sided, semi-transparent).
		var ya := road_height(a.x, a.z)
		var yb := road_height(b.x, b.z)
		for q in [Vector3(a.x, ya, a.z), Vector3(b.x, yb, b.z), Vector3(b.x, yb + 2.4, b.z), Vector3(a.x, ya, a.z), Vector3(b.x, yb + 2.4, b.z), Vector3(a.x, ya + 2.4, a.z)]:
			mesh.add_vertex(q)
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color(0.6, 0.62, 0.64)
	_mm(post, pm, posts)
	if Quality.level() == 0:
		return
	var mi := MeshInstance3D.new()
	mi.mesh = mesh.commit()
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.7, 0.72, 0.74, 0.28)
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.cull_mode = BaseMaterial3D.CULL_DISABLED
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = fm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _car_park(ap: Airport) -> void:
	var rect := Rect2(-980, 520, 340, 120)
	var c: Vector3 = ap.to_global(Vector3(rect.get_center().x, 0, rect.get_center().y))
	var bm := BoxMesh.new()
	bm.size = Vector3(rect.size.x, 0.1, rect.size.y)
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.material_override = Airport.layer_mat(PARK_COL, 0.2)
	mi.position = c + Vector3(0, road_height(c.x, c.z) - c.y - 0.02, 0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	# Bay lines and parked cars.
	var line := BoxMesh.new()
	line.size = Vector3(0.15, 0.02, 5.0)
	var lines := []
	var parked := []
	var cols := []
	for row in 3:
		var z := rect.position.y + 15.0 + row * 40.0
		var x := rect.position.x + 5.0
		while x < rect.end.x - 5.0:
			var p: Vector3 = ap.to_global(Vector3(x, 0, z))
			p.y = road_height(p.x, p.z) + 0.05
			lines.append(Transform3D(Basis(), p))
			if _rng.randf() < Quality.pick(0.3, 0.65, 0.65) and x + 3.0 < rect.end.x:
				var cp: Vector3 = ap.to_global(Vector3(x + 1.4, 0, z))
				cp.y = road_height(cp.x, cp.z) + 0.75
				parked.append(Transform3D(Basis.from_scale(Vector3(1.8, 1.4, 4.3)), cp))
				cols.append(_car_color())
			x += 2.8
	_mm(line, Airport.layer_mat(Color.WHITE, 0.6), lines)
	var cb := BoxMesh.new()
	cb.size = Vector3.ONE
	var cm := StandardMaterial3D.new()
	cm.vertex_color_use_as_albedo = true
	cm.metallic = 0.4
	cm.roughness = 0.35
	var mmi := _mm(cb, cm, parked)
	for i in cols.size():
		mmi.multimesh.set_instance_color(i, cols[i])


func _street_lights() -> void:
	var pole := BoxMesh.new()
	pole.size = Vector3(0.2, 9.0, 0.2)
	var bulb := SphereMesh.new()
	bulb.radius = 0.45
	bulb.height = 0.6
	bulb.radial_segments = 6
	bulb.rings = 3
	var poles := []
	var bulbs := []
	for r in roads:
		if r.kind == "street" or r.closed:
			continue
		var pts: PackedVector3Array = r.pts
		var w: float = r.width
		for i in range(0, pts.size() - 1, 2):
			var right := _seg_right(pts[i], pts[i + 1])
			for side in ([-1.0, 1.0] if r.kind == "highway" else [1.0]):
				var p: Vector3 = pts[i] + right * side * (w / 2.0 + 1.5)
				poles.append(Transform3D(Basis(), p + Vector3(0, 4.5, 0)))
				bulbs.append(Transform3D(Basis(), p + Vector3(0, 9.0, 0) - right * side * 0.8))
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color(0.45, 0.46, 0.48)
	_mm(pole, pm, poles)
	var bm := StandardMaterial3D.new()
	bm.albedo_color = Color(1.0, 0.75, 0.4)
	bm.emission_enabled = true
	bm.emission = Color(1.0, 0.7, 0.35)
	bm.emission_energy_multiplier = 3.5 * _night if _night > 0.2 else 0.0
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if _night > 0.2 else BaseMaterial3D.SHADING_MODE_PER_PIXEL
	_mm(bulb, bm, bulbs)


func _mm(mesh: Mesh, mat: Material, transforms: Array) -> MultiMeshInstance3D:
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


# ============================================================== cars
func _car_color() -> Color:
	return [Color(0.75, 0.1, 0.1), Color(0.92, 0.92, 0.92), Color(0.12, 0.25, 0.6), Color(0.62, 0.63, 0.65),
		Color(0.1, 0.1, 0.12), Color(0.95, 0.78, 0.1), Color(0.2, 0.45, 0.3)][_rng.randi_range(0, 6)]


static func road_length(r: Dictionary) -> float:
	var pts: PackedVector3Array = r.pts
	var l := 0.0
	for i in pts.size() - 1:
		l += pts[i].distance_to(pts[i + 1])
	return l


func _spawn_cars() -> void:
	var total: int = Quality.pick(25, 120, 250) * world.airports.size()
	var lens := []
	var sum := 0.0
	for r in roads:
		var l := road_length(r)
		lens.append(l)
		sum += l
	for i in roads.size():
		var r: Dictionary = roads[i]
		r["length"] = lens[i]
		var n := int(round(total * lens[i] / sum * (2.5 if r.kind != "street" else 0.6)))
		for k in n:
			var dir := 1 if _rng.randf() < 0.5 else -1
			var lanes: int = KINDS[r.kind].lanes
			var bus := _rng.randf() < 0.07
			cars.append({"road": i, "s": _rng.randf() * lens[i], "dir": dir, "lane": _rng.randi_range(0, lanes - 1),
				"speed": float(KINDS[r.kind].speed) * _rng.randf_range(0.8, 1.15) * (0.75 if bus else 1.0), "bus": bus})
	var n := cars.size()
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	_car_mm = _new_mm(box, _car_material(), n)
	_cab_mm = _new_mm(box, _glass_material(), n)
	for i in n:
		var c: Dictionary = cars[i]
		var col := _car_color()
		if c.bus:
			col = [Color(0.95, 0.5, 0.1), Color(0.15, 0.35, 0.75)][_rng.randi_range(0, 1)]
		_car_mm.set_instance_color(i, col)
	if _night > 0.3 and Quality.level() >= 1:
		var q := QuadMesh.new()
		q.size = Vector2(0.5, 0.35)
		var hm := StandardMaterial3D.new()
		hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		hm.albedo_color = Color(1.0, 0.97, 0.85)
		hm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		hm.emission_enabled = true
		hm.emission = hm.albedo_color
		hm.emission_energy_multiplier = 4.0
		_head_mm = _new_mm(q, hm, n * 2)
		var tm := hm.duplicate()
		tm.albedo_color = Color(1.0, 0.1, 0.08)
		tm.emission = tm.albedo_color
		_tail_mm = _new_mm(q, tm, n * 2)
	update(0.0, Vector3.ZERO, true)


func _new_mm(mesh: Mesh, mat: Material, n: int) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = n
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	return mm


func _car_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.metallic = 0.45
	m.roughness = 0.3
	return m


func _glass_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.08, 0.1, 0.13)
	m.metallic = 0.6
	m.roughness = 0.15
	return m


## Position and heading on a road at distance s, shifted into a lane (right-hand traffic).
func lane_pose(c: Dictionary) -> Transform3D:
	var r: Dictionary = roads[c.road]
	var pts: PackedVector3Array = r.pts
	var s: float = c.s
	var i := 0
	while i < pts.size() - 2 and s > pts[i].distance_to(pts[i + 1]):
		s -= pts[i].distance_to(pts[i + 1])
		i += 1
	var a := pts[i]
	var b := pts[i + 1]
	var t := clampf(s / maxf(a.distance_to(b), 0.01), 0.0, 1.0)
	var p := a.lerp(b, t)
	var fwd := Vector3(b.x - a.x, 0, b.z - a.z).normalized() * float(c.dir)
	if fwd.length() < 0.5:
		fwd = Vector3.FORWARD
	var right := Vector3(-fwd.z, 0, fwd.x)
	var w: float = r.width
	var lanes: int = KINDS[r.kind].lanes
	var lane_w := (w / 2.0 - (1.5 if r.kind == "highway" else 0.5)) / lanes
	var off := (1.4 if r.kind == "highway" else 0.3) + lane_w * (float(c.lane) + 0.5)
	p += right * off
	return Transform3D(Basis.looking_at(fwd, Vector3.UP), p)


## Where a car is, including cars driving back along the road (s measured from the far end).
func car_pose(c: Dictionary) -> Transform3D:
	if c.dir > 0:
		return lane_pose(c)
	var c2 := c.duplicate()
	c2.s = float(roads[c.road].length) - float(c.s)
	return lane_pose(c2)


func update(dt: float, cam_pos: Vector3, force := false) -> void:
	if cars.is_empty():
		return
	# Only animate the cars near the camera (one airport at a time).
	var near := ""
	for code in world.airports:
		var ap: Airport = world.airports[code]
		if force or cam_pos.distance_to(ap.global_position + CITY_OFFSET * 0.5) < 16000.0:
			near = code
	for i in cars.size():
		var c: Dictionary = cars[i]
		var r: Dictionary = roads[c.road]
		if not force and r.airport != near:
			continue
		c.s += c.speed * dt
		var L: float = r.length
		if c.s > L:
			if r.closed:
				c.s -= L
			else:
				c.s = 0.0
				c.dir = -c.dir if not r.closed else c.dir
		var tf := car_pose(c)
		var size := Vector3(2.5, 3.0, 11.0) if c.bus else Vector3(1.8, 1.0, 4.3)
		var body := Transform3D(tf.basis * Basis.from_scale(size), tf.origin + Vector3(0, size.y / 2.0 + 0.25, 0))
		_car_mm.set_instance_transform(i, body)
		var cab_size := Vector3(2.4, 0.9, 10.0) if c.bus else Vector3(1.6, 0.6, 2.2)
		var cab_y := (size.y * 0.75) if c.bus else (size.y + 0.25 + 0.3)
		_cab_mm.set_instance_transform(i, Transform3D(tf.basis * Basis.from_scale(cab_size), tf.origin + Vector3(0, cab_y, 0) + tf.basis.z * (0.0 if c.bus else 0.3)))
		if _head_mm:
			var fwd := -tf.basis.z
			var right := tf.basis.x
			var base := tf.origin + Vector3(0, 0.7, 0)
			for k in 2:
				var side := (k * 2 - 1) * (size.x * 0.35)
				_head_mm.set_instance_transform(i * 2 + k, Transform3D(Basis(), base + fwd * (size.z / 2.0 + 0.05) + right * side))
				_tail_mm.set_instance_transform(i * 2 + k, Transform3D(Basis(), base - fwd * (size.z / 2.0 + 0.05) + right * side))


## For tests: true if a world point lies on any road surface.
func on_road(p: Vector3, margin := 0.0) -> bool:
	for r in roads:
		var pts: PackedVector3Array = r.pts
		var half: float = r.width / 2.0 + margin
		for i in pts.size() - 1:
			var a := Vector2(pts[i].x, pts[i].z)
			var b := Vector2(pts[i + 1].x, pts[i + 1].z)
			var q := Vector2(p.x, p.z)
			var ab := b - a
			var t := clampf((q - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
			if q.distance_to(a + ab * t) <= half:
				return true
	return false
