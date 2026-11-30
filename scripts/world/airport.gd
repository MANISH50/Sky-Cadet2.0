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
var taxi_offset := 160.0     # taxiway A centreline, south of the runway (+Z)
var apron_center := Vector3(-700, 0, 330)
var stand_name := "3"
var hold_name := "A1"
var _papi: Array[MeshInstance3D] = []
var _papi_mats: Array[StandardMaterial3D] = []
var _lights_mats: Array[StandardMaterial3D] = []
var _night := 0.0

const ASPHALT := Color(0.16, 0.16, 0.17)
const TAXI_ASPHALT := Color(0.22, 0.22, 0.23)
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


func _build_surfaces() -> void:
	var asphalt := _mat(ASPHALT)
	var taxi := _mat(TAXI_ASPHALT)
	var rects := paved_rects()
	for i in rects.size():
		var r: Array = rects[i]
		var sz := Vector3(r[2] - r[0], 0.2, r[3] - r[1])
		var c := Vector3((r[0] + r[2]) / 2.0, 0.0 + 0.01 * i, (r[1] + r[3]) / 2.0)
		_box(sz, c, asphalt if i == 0 else taxi)
	# Grass infield slightly lighter so the airport reads well from the air.
	var grass := _mat(Color(0.32, 0.45, 0.22))
	_box(Vector3(runway_length + 900.0, 0.1, 900.0), Vector3(0, -0.06, 150), grass)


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
	var white := _mat(WHITE)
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
	var yellow := _mat(YELLOW)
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
	var stop := []
	for cx in [x1, 0.0, x2]:
		for k in range(-12, 13, 3):
			stop.append(Transform3D(Basis(), Vector3(cx + k, 0.3, 66.0)))
	_multimesh(sphere, _mat(Color(1, 0.05, 0.05), true, energy * 1.3), stop)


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
	for s in [-160.0, 160.0]:
		var other := AircraftVisual.new()
		other.parked = true
		other.position = Vector3(apron_center.x + s, 3.3, apron_center.z + 25.0)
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
