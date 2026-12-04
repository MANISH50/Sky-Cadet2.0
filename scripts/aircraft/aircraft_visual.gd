class_name AircraftVisual
extends Node3D
## The SC-320 model built from primitives, with moving control surfaces, flaps, spoilers,
## landing gear, engine fans, reversers and the full set of exterior lights.
## Layer 1 = always visible (wings, engines), layer 2 = exterior only (fuselage, hidden in
## the cockpit view), layer 3 = cockpit interior (only visible in the cockpit view).

const LAYER_EXTERIOR := 2
const LAYER_COCKPIT := 4
const EYE_POS := Vector3(-0.55, 0.95, -14.6)

var _flaps: Array[Node3D] = []
var _ailerons: Array[Node3D] = []
var _spoilers: Array[Node3D] = []
var _elevators: Array[Node3D] = []
var _rudder: Node3D
var _gear: Array[Node3D] = []
var _fans: Array[Node3D] = []
var _reversers: Array[MeshInstance3D] = []
var _beacons: Array[OmniLight3D] = []
var _beacon_meshes: Array[MeshInstance3D] = []
var _strobes: Array[OmniLight3D] = []
var _nav: Array[Node3D] = []
var _landing: Array[SpotLight3D] = []
var _taxi: SpotLight3D
var _nose_wheel: Node3D
var _t := 0.0
var _cabin_mat: StandardMaterial3D
var parked := false
var spec_visual := {}   # data/aircraft.json "visual": scale, wing, engines, tail, main_wheels
var size_scale := 1.0
var _props: Array[Node3D] = []
var night := 0.0       # set by the flight scene: dims/brightens cockpit lighting
var _screen_mats: Array[StandardMaterial3D] = []
var _flood: OmniLight3D
var _fcu_label: Label3D   # scenery aircraft: everything on layer 1, no cockpit interior

var white := _mat(Color(0.95, 0.95, 0.97), 0.35)
var blue := _mat(Color(0.05, 0.22, 0.55), 0.4)

## Airline colour schemes. The player is always SkyCadet; other aircraft get the others.
const LIVERIES := [
	{"name": "SkyCadet", "code": "SC", "color": Color(0.05, 0.22, 0.55)},
	{"name": "Coastal", "code": "CO", "color": Color(0.0, 0.55, 0.55)},
	{"name": "Sunline", "code": "SL", "color": Color(0.95, 0.45, 0.05)},
	{"name": "Northair", "code": "NA", "color": Color(0.75, 0.08, 0.1)},
	{"name": "Islander", "code": "IS", "color": Color(0.15, 0.55, 0.2)},
	{"name": "Blue Gull", "code": "BG", "color": Color(0.1, 0.1, 0.35)},
]
var livery: Dictionary = LIVERIES[0]
var grey := _mat(Color(0.62, 0.64, 0.67), 0.5)
var dark := _mat(Color(0.08, 0.08, 0.1), 0.6)
var metal := _mat(Color(0.75, 0.76, 0.78), 0.3, 0.7)


static func _mat(c: Color, rough := 0.5, metallic := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metallic
	return m


func _vis(k: String, d):
	return spec_visual.get(k, d)


func _ready() -> void:
	size_scale = float(_vis("scale", 1.0))
	scale = Vector3.ONE * size_scale
	blue.albedo_color = livery.color
	_build_fuselage()
	_build_wings()
	_build_tail()
	_build_engines()
	_build_gear()
	_build_lights()
	if not parked:
		_build_cockpit_interior()
	else:
		transform = transform  # keep placement given by the airport


func _mesh(mesh: Mesh, mat: Material, pos: Vector3, rot_deg := Vector3.ZERO, parent: Node3D = self, layer := 1) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.layers = 1 if parked else layer
	parent.add_child(mi)
	return mi


func _box(size: Vector3, mat: Material, pos: Vector3, rot_deg := Vector3.ZERO, parent: Node3D = self, layer := 1) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	return _mesh(b, mat, pos, rot_deg, parent, layer)


func _cyl(r_top: float, r_bot: float, h: float, mat: Material, pos: Vector3, rot_deg := Vector3.ZERO, parent: Node3D = self, layer := 1, segs := 24) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = r_top
	c.bottom_radius = r_bot
	c.height = h
	c.radial_segments = segs
	c.rings = 1
	return _mesh(c, mat, pos, rot_deg, parent, layer)


func _build_fuselage() -> void:
	var L := LAYER_EXTERIOR
	# Main barrel (cylinder axis along Z after rotating 90 degrees about X).
	_cyl(1.98, 1.98, 27.0, white, Vector3(0, 0, -1.0), Vector3(90, 0, 0), self, L)
	# Nose: tapered cylinder + sphere cap.
	_cyl(0.9, 1.98, 3.4, white, Vector3(0, -0.15, -16.2), Vector3(-90, 0, 0), self, L)
	var nose := SphereMesh.new()
	nose.radius = 0.95
	nose.height = 1.6
	_mesh(nose, white, Vector3(0, -0.2, -17.9), Vector3(90, 0, 0), self, L)
	# Tail cone sweeping up to the APU exhaust.
	_cyl(0.35, 1.98, 7.5, white, Vector3(0, 0.7, 16.2), Vector3(82, 0, 0), self, L)
	# Belly fairing.
	_box(Vector3(3.2, 1.0, 9.0), grey, Vector3(0, -1.75, 1.0), Vector3.ZERO, self, L)
	# Cheatline and windows.
	for side in [-1.0, 1.0]:
		_box(Vector3(0.05, 0.25, 26.0), blue, Vector3(side * 1.96, -0.25, -0.5), Vector3.ZERO, self, L)
		_box(Vector3(0.05, 0.32, 25.0), dark, Vector3(side * 1.95, 0.55, -1.0), Vector3.ZERO, self, L)
		# Cockpit side windows.
		_box(Vector3(0.05, 0.45, 1.4), dark, Vector3(side * 1.35, 0.85, -15.6), Vector3(0, 0, side * 25.0), self, L)
	# Windscreen.
	_box(Vector3(1.9, 0.5, 0.05), dark, Vector3(0, 0.95, -16.85), Vector3(-50, 0, 0), self, L)
	# Doors.
	for z in [-13.2, 13.0]:
		for side in [-1.0, 1.0]:
			_box(Vector3(0.04, 1.9, 0.85), grey, Vector3(side * 1.97, 0.1, z), Vector3.ZERO, self, L)
	# Airline titles.
	for side in [-1.0, 1.0]:
		var l := Label3D.new()
		l.text = str(livery.name)
		l.font_size = 160
		l.pixel_size = 0.01
		l.modulate = livery.color
		l.position = Vector3(side * 2.0, 1.05, -6.0)
		l.rotation_degrees = Vector3(0, side * 90.0, 0)
		l.layers = 1 if parked else L
		add_child(l)
	# Cabin glow (windows light up at night).
	_cabin_mat = _mat(Color(1.0, 0.85, 0.55))
	_cabin_mat.emission_enabled = true
	_cabin_mat.emission = Color(1.0, 0.85, 0.55)
	_cabin_mat.emission_energy_multiplier = 0.0
	for side in [-1.0, 1.0]:
		_box(Vector3(0.03, 0.18, 24.0), _cabin_mat, Vector3(side * 1.975, 0.55, -1.0), Vector3.ZERO, self, L)


func _build_wings() -> void:
	for side in [-1.0, 1.0]:
		var wing := Node3D.new()
		wing.position = Vector3(side * 1.6, -1.0, 0.2)
		wing.rotation_degrees = Vector3(0, -side * 25.0, side * 5.0)
		if _vis("wing", "low") == "high":
			wing.position = Vector3(side * 1.2, 1.85, -1.5)
			wing.rotation_degrees = Vector3(0, -side * 3.0, -side * 1.5)
		add_child(wing)
		# Inner (thicker) and outer wing panels.
		_box(Vector3(7.0, 0.5, 5.6), white, Vector3(side * 3.5, 0, 0.4), Vector3.ZERO, wing)
		_box(Vector3(9.0, 0.32, 3.6), white, Vector3(side * 11.5, 0, 0.0), Vector3.ZERO, wing)
		# Winglet.
		if _vis("wing", "low") != "high":
			_box(Vector3(0.15, 2.2, 1.4), blue, Vector3(side * 16.1, 1.0, 0.6), Vector3(0, 0, side * -10.0), wing)
		# Flaps (two panels each side, hinge at the trailing edge).
		for k in 2:
			var hinge := Node3D.new()
			hinge.position = Vector3(side * (2.5 + k * 5.0), -0.1, 2.5 - k * 0.5)
			wing.add_child(hinge)
			_box(Vector3(4.8, 0.14, 1.5), grey, Vector3(0, 0, 0.75), Vector3.ZERO, hinge)
			_flaps.append(hinge)
		# Aileron.
		var ail := Node3D.new()
		ail.position = Vector3(side * 13.5, 0, 1.7)
		ail.set_meta("side", side)
		wing.add_child(ail)
		_box(Vector3(4.0, 0.12, 0.9), grey, Vector3(0, 0, 0.45), Vector3.ZERO, ail)
		_ailerons.append(ail)
		# Spoilers on the upper surface.
		for k in 3:
			var sp := Node3D.new()
			sp.position = Vector3(side * (5.0 + k * 2.6), 0.2, 1.4)
			wing.add_child(sp)
			_box(Vector3(2.4, 0.06, 1.0), grey, Vector3(0, 0, 0.5), Vector3.ZERO, sp)
			_spoilers.append(sp)
		# Wing-tip nav light housing.
		var nav_col := Color(0, 1, 0.2) if side > 0 else Color(1, 0.05, 0.05)
		var nm := _mat(nav_col)
		nm.emission_enabled = true
		nm.emission = nav_col
		nm.emission_energy_multiplier = 0.0
		var nav_mesh := _box(Vector3(0.3, 0.2, 0.3), nm, Vector3(side * 16.1, 0.1, -0.3), Vector3.ZERO, wing)
		var light := OmniLight3D.new()
		light.light_color = nav_col
		light.omni_range = 8.0
		light.light_energy = 0.0
		light.position = nav_mesh.position
		wing.add_child(light)
		_nav.append(light)
		_nav.append(nav_mesh)
		# Strobe.
		var strobe := OmniLight3D.new()
		strobe.light_color = Color(1, 1, 1)
		strobe.omni_range = 25.0
		strobe.light_energy = 0.0
		strobe.position = Vector3(side * 16.2, 0.1, 0.4)
		wing.add_child(strobe)
		_strobes.append(strobe)
		# Landing light in the wing root.
		var ll := SpotLight3D.new()
		ll.position = Vector3(side * 4.0, -0.2, -2.6)
		ll.rotation_degrees = Vector3(-2, side * 25.0, 0)
		ll.spot_range = 900.0
		ll.spot_angle = 12.0
		ll.light_energy = 0.0
		ll.shadow_enabled = false
		wing.add_child(ll)
		_landing.append(ll)


func _build_tail() -> void:
	var L := LAYER_EXTERIOR
	# Vertical fin (swept): a leaning box plus the rudder on a hinge.
	_box(Vector3(0.35, 6.5, 4.2), blue, Vector3(0, 4.6, 15.6), Vector3(-35, 0, 0), self, L)
	var hinge := Node3D.new()
	hinge.position = Vector3(0, 4.4, 18.0)
	hinge.rotation_degrees = Vector3(-35, 0, 0)
	add_child(hinge)
	_box(Vector3(0.3, 5.6, 1.4), blue, Vector3(0, 0, 0.7), Vector3.ZERO, hinge, L)
	_rudder = hinge
	var logo := Label3D.new()
	logo.text = str(livery.code)
	logo.font_size = 300
	logo.pixel_size = 0.01
	logo.modulate = Color.WHITE
	logo.position = Vector3(0.2, 4.8, 15.8)
	logo.rotation_degrees = Vector3(0, 90, 0)
	logo.layers = 1 if parked else L
	add_child(logo)
	var logo2 := logo.duplicate()
	logo2.position = Vector3(-0.2, 4.8, 15.8)
	logo2.rotation_degrees = Vector3(0, -90, 0)
	add_child(logo2)
	# Horizontal stabiliser + elevators.
	for side in [-1.0, 1.0]:
		var st := Node3D.new()
		st.position = Vector3(side * 0.8, 0.9, 16.3)
		st.rotation_degrees = Vector3(0, -side * 30.0, side * 5.0)
		if _vis("tail", "normal") == "T":
			st.position = Vector3(side * 0.2, 7.25, 17.6)
			st.rotation_degrees = Vector3(0, -side * 25.0, 0)
		add_child(st)
		_box(Vector3(6.0, 0.22, 2.6), white, Vector3(side * 3.0, 0, 0), Vector3.ZERO, st, L)
		var eh := Node3D.new()
		eh.position = Vector3(side * 3.0, 0, 1.3)
		st.add_child(eh)
		_box(Vector3(5.6, 0.12, 1.0), grey, Vector3(0, 0, 0.5), Vector3.ZERO, eh, L)
		_elevators.append(eh)


func _build_engines() -> void:
	var kind: String = _vis("engines", "wing")
	if kind == "prop":
		_build_props()
		return
	for side in [-1.0, 1.0]:
		var eng := Node3D.new()
		eng.position = Vector3(side * 5.8, -2.2, -3.2)
		if kind == "rear":
			eng.position = Vector3(side * 3.4, 1.3, 11.5)
			eng.scale = Vector3.ONE * 0.85
		add_child(eng)
		_cyl(1.0, 1.0, 4.2, white, Vector3.ZERO, Vector3(90, 0, 0), eng)
		_cyl(0.55, 0.9, 1.4, grey, Vector3(0, 0, 2.6), Vector3(90, 0, 0), eng)
		# Inlet lip.
		var lip := TorusMesh.new()
		lip.inner_radius = 0.82
		lip.outer_radius = 1.05
		_mesh(lip, metal, Vector3(0, 0, -2.1), Vector3(90, 0, 0), eng)
		# Fan with a spinner.
		var fan := Node3D.new()
		fan.position = Vector3(0, 0, -1.8)
		eng.add_child(fan)
		for b in 6:
			_box(Vector3(0.12, 1.7, 0.05), dark, Vector3.ZERO, Vector3(0, 0, b * 30.0), fan)
		var spinner := SphereMesh.new()
		spinner.radius = 0.3
		spinner.height = 0.6
		_mesh(spinner, metal, Vector3(0, 0, -0.1), Vector3.ZERO, fan)
		_fans.append(fan)
		# Pylon (sideways into the tail for rear engines).
		if kind == "rear":
			_box(Vector3(1.6, 0.35, 2.4), white, Vector3(-side * 1.2, 0, 0.6), Vector3.ZERO, eng)
		else:
			_box(Vector3(0.4, 1.1, 4.2), white, Vector3(0, 1.1, 0.4), Vector3.ZERO, eng)
		# Thrust reverser sleeves (shown when deployed).
		var rev := _cyl(1.06, 1.06, 0.8, grey, Vector3(0, 0, 1.2), Vector3(90, 0, 0), eng)
		rev.visible = false
		_reversers.append(rev)


## Turboprops: slim nacelles under the high wing with four-blade propellers.
func _build_props() -> void:
	for side in [-1.0, 1.0]:
		var eng := Node3D.new()
		eng.position = Vector3(side * 5.2, 1.25, -2.6)
		add_child(eng)
		_cyl(0.6, 0.6, 3.6, white, Vector3(0, 0, 0.6), Vector3(90, 0, 0), eng)
		_cyl(0.2, 0.6, 2.2, white, Vector3(0, -0.05, 3.4), Vector3(90, 0, 0), eng)
		var spinner := SphereMesh.new()
		spinner.radius = 0.38
		spinner.height = 1.1
		_mesh(spinner, blue, Vector3(0, 0, -1.4), Vector3(90, 0, 0), eng)
		var prop := Node3D.new()
		prop.position = Vector3(0, 0, -1.5)
		eng.add_child(prop)
		for b in 4:
			_box(Vector3(0.22, 3.6, 0.06), dark, Vector3.ZERO, Vector3(0, 0, b * 45.0), prop)
		_props.append(prop)
		_fans.append(prop)
		var rev := _cyl(0.62, 0.62, 0.4, grey, Vector3(0, 0, 1.0), Vector3(90, 0, 0), eng)
		rev.visible = false
		_reversers.append(rev)


func _build_gear() -> void:
	var tyre := _mat(Color(0.06, 0.06, 0.06), 0.9)
	var specs := [Vector3(0, -1.6, -12.8), Vector3(-3.8, -1.6, 1.2), Vector3(3.8, -1.6, 1.2)]
	for i in specs.size():
		var g := Node3D.new()
		g.position = specs[i]
		add_child(g)
		_cyl(0.12, 0.12, 1.7, metal, Vector3(0, -0.85, 0), Vector3.ZERO, g)
		var wheel_r := 0.38 if i == 0 else 0.58
		var axle := Node3D.new()
		axle.position.y = -(3.3 - 1.6) + wheel_r
		g.add_child(axle)
		var axles := [0.0] if i == 0 or int(_vis("main_wheels", 4)) <= 4 else [-0.65, 0.0, 0.65]
		for dz in axles:
			for dx in ([-0.25, 0.25] if i == 0 else [-0.45, 0.45]):
				_cyl(wheel_r * (0.8 if axles.size() > 1 else 1.0), wheel_r * (0.8 if axles.size() > 1 else 1.0), 0.35, tyre, Vector3(dx, 0, dz), Vector3(0, 0, 90), axle, 1, 14)
		_gear.append(g)
		if i == 0:
			_nose_wheel = g
	# Nose-gear taxi light.
	_taxi = SpotLight3D.new()
	_taxi.position = Vector3(0, -1.2, -13.2)
	_taxi.rotation_degrees = Vector3(-6, 0, 0)
	_taxi.spot_range = 160.0
	_taxi.spot_angle = 30.0
	_taxi.light_energy = 0.0
	add_child(_taxi)


func _build_lights() -> void:
	for y in [2.05, -2.3]:
		var col := Color(1, 0.05, 0.02)
		var m := _mat(col)
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = 0.0
		var mesh := _box(Vector3(0.3, 0.15, 0.3), m, Vector3(0, y, 0.5), Vector3.ZERO, self, LAYER_EXTERIOR)
		_beacon_meshes.append(mesh)
		var l := OmniLight3D.new()
		l.light_color = col
		l.omni_range = 14.0
		l.light_energy = 0.0
		l.position = Vector3(0, y, 0.5)
		add_child(l)
		_beacons.append(l)
	var tail := OmniLight3D.new()
	tail.light_color = Color(1, 1, 1)
	tail.omni_range = 6.0
	tail.position = Vector3(0, 1.0, 20.0)
	tail.light_energy = 0.0
	add_child(tail)
	_nav.append(tail)


func _build_cockpit_interior() -> void:
	var L := LAYER_COCKPIT
	var panel := _mat(Color(0.2, 0.22, 0.25), 0.8)
	var frame := _mat(Color(0.16, 0.17, 0.18), 1.0)
	var e := EYE_POS
	# Glareshield across the front, below the windscreen.
	_box(Vector3(2.6, 0.12, 0.7), panel, e + Vector3(0.55, -0.42, -0.95), Vector3(-8, 0, 0), self, L)
	_box(Vector3(2.6, 0.55, 0.1), panel, e + Vector3(0.55, -0.72, -1.25), Vector3.ZERO, self, L)
	# Window frames (cockpit centre line is x = 0; the captain sits 0.55 m left of it):
	# thin centre post, the two side posts and the overhead panel edge.
	var cx := -e.x
	_box(Vector3(0.035, 0.7, 0.035), frame, e + Vector3(cx, 0.02, -1.2), Vector3(-30, 0, 0), self, L)
	for side in [-1.0, 1.0]:
		var sx: float = cx + side * 1.32
		_box(Vector3(0.04, 0.75, 0.04), frame, e + Vector3(sx, 0.02, -0.62), Vector3(-20, 0, side * -8.0), self, L)
		_box(Vector3(0.08, 0.08, 1.4), frame, e + Vector3(sx + side * 0.1, -0.38, -0.1), Vector3.ZERO, self, L)
	_box(Vector3(2.9, 0.12, 1.0), panel, e + Vector3(cx, 0.42, -0.55), Vector3(12, 0, 0), self, L)
	# FCU strip on the glareshield with live amber readouts.
	_box(Vector3(1.1, 0.09, 0.16), _mat(Color(0.12, 0.13, 0.15), 0.6), e + Vector3(cx, -0.36, -0.86), Vector3(-8, 0, 0), self, L)
	_fcu_label = Label3D.new()
	_fcu_label.font_size = 40
	_fcu_label.pixel_size = 0.0011
	_fcu_label.modulate = Color(1.0, 0.7, 0.2)
	_fcu_label.outline_size = 0
	_fcu_label.shaded = false
	_fcu_label.position = e + Vector3(cx, -0.31, -0.8)
	_fcu_label.rotation_degrees = Vector3(-50, 0, 0)
	_fcu_label.layers = L
	_fcu_label.text = "SPD ---   HDG ---   ALT -----"
	add_child(_fcu_label)
	# Glowing top edges of the five display units seen below the glareshield.
	for i in 5:
		var sm := _mat(Color(0.05, 0.1, 0.16))
		sm.emission_enabled = true
		sm.emission = Color(0.35, 0.65, 1.0)
		sm.emission_energy_multiplier = 0.0
		_screen_mats.append(sm)
		var sx := cx + (i - 2) * 0.42
		_box(Vector3(0.34, 0.03, 0.02), sm, e + Vector3(sx, -0.47, -1.08), Vector3(-10, 0, 0), self, L)
	# Side consoles, sliding-window rails and the first officer's seat.
	var console := _mat(Color(0.24, 0.26, 0.29), 0.8)
	_box(Vector3(0.35, 0.25, 1.4), console, e + Vector3(-0.55, -0.55, 0.2), Vector3.ZERO, self, L)
	_box(Vector3(0.35, 0.25, 1.4), console, e + Vector3(cx + 1.1, -0.55, 0.2), Vector3.ZERO, self, L)
	var seat := _mat(Color(0.18, 0.2, 0.26), 0.9)
	_box(Vector3(0.55, 0.75, 0.15), seat, e + Vector3(cx * 2.0, -0.1, 0.55), Vector3(-8, 0, 0), self, L)
	_box(Vector3(0.3, 0.22, 0.12), seat, e + Vector3(cx * 2.0, 0.38, 0.6), Vector3.ZERO, self, L)
	# Warm flood light for night flying.
	_flood = OmniLight3D.new()
	_flood.position = e + Vector3(cx, 0.35, -0.45)
	_flood.omni_range = 2.2
	_flood.light_color = Color(1.0, 0.82, 0.6)
	_flood.light_energy = 0.0
	_flood.shadow_enabled = false
	add_child(_flood)


## Animate the model from the simulation state.
func update_from(fm: FlightModel, sys: AircraftSystems, dt: float) -> void:
	_t += dt
	transform = Transform3D(fm.basis.scaled(Vector3.ONE * size_scale), fm.pos)
	var flap_angle := fm.flaps_deg * 1.2
	for f in _flaps:
		f.rotation_degrees.x = -flap_angle
	for a in _ailerons:
		var side: float = a.get_meta("side")
		a.rotation_degrees.x = fm.aileron * 18.0 * side
	var spoiler_ang := fm.spoilers * 45.0
	for i in _spoilers.size():
		# Roll spoilers on the down-going wing assist the ailerons in flight.
		var side := -1.0 if i < 3 else 1.0
		var roll_sp := maxf(0.0, fm.aileron * side) * 20.0 if not fm.on_ground else 0.0
		_spoilers[i].rotation_degrees.x = maxf(spoiler_ang, roll_sp)
	for e in _elevators:
		e.rotation_degrees.x = fm.elevator * 20.0
	if _rudder:
		_rudder.rotation_degrees.y = -fm.rudder * 25.0
	# Gear retracts upward into the fuselage.
	for g in _gear:
		g.visible = fm.gear_pos > 0.02
		g.scale = Vector3.ONE * clampf(fm.gear_pos * 1.1, 0.05, 1.0)
	if _nose_wheel:
		_nose_wheel.rotation.y = -fm.steer_angle * 0.5 if fm.on_ground else 0.0
	for i in 2:
		_fans[i].rotation.z += sys.engines[i].n1 * 0.035 * dt * 60.0 * (0.6 if not _props.is_empty() else 0.2)
		_reversers[i].visible = sys.reverse and fm.on_ground and sys.engines[i].state == AircraftSystems.Eng.RUNNING
	# Lights.
	var powered := sys.battery
	var beacon_on := powered and sys.beacon and fmod(_t, 1.2) < 0.15
	for b in _beacons:
		b.light_energy = 6.0 if beacon_on else 0.0
	for m in _beacon_meshes:
		(m.material_override as StandardMaterial3D).emission_energy_multiplier = 8.0 if beacon_on else 0.0
	var strobe_on := powered and sys.strobe and (fmod(_t, 1.0) < 0.06 or (fmod(_t, 1.0) > 0.14 and fmod(_t, 1.0) < 0.2))
	for s in _strobes:
		s.light_energy = 16.0 if strobe_on else 0.0
	for n in _nav:
		if n is OmniLight3D:
			n.light_energy = 1.5 if (powered and sys.nav_lights) else 0.0
		elif n is MeshInstance3D:
			(n.material_override as StandardMaterial3D).emission_energy_multiplier = 4.0 if (powered and sys.nav_lights) else 0.0
	for ll in _landing:
		ll.light_energy = 8.0 if (powered and sys.landing_lights) else 0.0
	_taxi.light_energy = 5.0 if (powered and sys.taxi_lights and fm.gear_pos > 0.9) else 0.0
	_cabin_mat.emission_energy_multiplier = 1.2 if powered else 0.0
	for m in _screen_mats:
		m.emission_energy_multiplier = (1.0 + night * 1.5) if powered else 0.0
	if _flood:
		_flood.light_energy = 0.5 * night if powered else 0.0


## Live autopilot readout on the glareshield FCU.
func set_fcu(ap: Autopilot, powered: bool) -> void:
	if _fcu_label == null:
		return
	_fcu_label.visible = powered
	_fcu_label.text = "SPD %03d   HDG %03d   ALT %05d   %s %s" % [int(ap.spd_sel), int(ap.hdg_sel), int(ap.alt_sel), "AP1" if ap.ap_on else "   ", "A/THR" if ap.athr_on else ""]
