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
var _prop_discs: Array[MeshInstance3D] = []   # the blur disc a spinning propeller makes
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
	_use_premium_model()
	if not parked:
		_build_cockpit_interior()
	else:
		transform = transform  # keep placement given by the airport


# ===================================================================== premium model
## SkyCadet 2.0: when the art pack is on the phone, the detailed model from
## tools/blender/airliner.py replaces the built-in shapes. Its moving parts are moved onto
## the same hinge nodes the built-in model uses, so update_from() animates them unchanged;
## lights, the cockpit and the airline titles stay as they are. Without the pack (or with
## SC2_NO_ART=1) nothing changes.
var premium := false


func _use_premium_model() -> void:
	var inst := Art.model(str(_vis("model", "")))
	if inst == null:
		return
	premium = true
	# Hide the built-in exterior (the cockpit interior is built later and stays).
	for mi in find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).visible = false
	add_child(inst)
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		var m3 := mi as MeshInstance3D
		var ext := String(m3.name).begins_with("ext_") or (m3.get_parent() != null and String(m3.get_parent().name).begins_with("ext_"))
		m3.layers = 1 if parked or not ext else LAYER_EXTERIOR
		for si in m3.mesh.get_surface_count():
			var old := m3.mesh.surface_get_material(si)
			m3.set_surface_override_material(si, _premium_material(old.resource_name if old else "", old))
	# Moving parts onto the built-in hinges (same index order: left side first).
	for i in _wings.size():
		_adopt(inst, "Wing_%d" % i, _wings[i][0])
		_wings[i][2] = (_wings[i][0] as Node3D).rotation.z
	for i in _flaps.size():
		_adopt(inst, "Flap_%d" % i, _flaps[i])
	for i in _ailerons.size():
		_adopt(inst, "Aileron_%d" % i, _ailerons[i])
	for i in _spoilers.size():
		_adopt(inst, "Spoiler_%d" % i, _spoilers[i])
	for i in _elevators.size():
		_adopt(inst, "Elevator_%d" % i, _elevators[i])
	if _rudder:
		_adopt(inst, "Rudder", _rudder)
	for i in _fans.size():
		_adopt(inst, "Fan_%d" % i, _fans[i])
	for i in _gear.size():
		_adopt(inst, "Gear_%d" % i, _gear[i])
	for i in _axles.size():
		_adopt(inst, "Axle_%d" % i, _axles[i][0])
		_axles[i][2] = (_axles[i][0] as Node3D).position.y
	for i in _reversers.size():
		var rv := inst.find_child("Reverser_%d" % i, true, false) as Node3D
		if rv:
			var holder := MeshInstance3D.new()   # update_from() shows/hides this
			rv.get_parent().add_child(holder)
			holder.transform = rv.transform
			rv.get_parent().remove_child(rv)
			holder.add_child(rv)
			rv.transform = Transform3D.IDENTITY
			holder.visible = false
			_reversers[i] = holder


## Moves a model pivot's contents onto a built-in hinge: the hinge takes the pivot's place
## (so it turns about the model's own hinge line), the parts keep their look.
func _adopt(inst: Node3D, pivot_name: String, hinge: Node3D) -> void:
	var piv := inst.find_child(pivot_name, true, false) as Node3D
	if piv == null or hinge == null:
		return
	var parent_g := (hinge.get_parent() as Node3D).global_transform
	hinge.transform = parent_g.affine_inverse() * piv.global_transform
	for c in piv.get_children():
		if c is Node3D and not _is_pivot_name(String(c.name)):
			var xf := (c as Node3D).transform
			piv.remove_child(c)
			hinge.add_child(c)
			(c as Node3D).transform = xf


## Pivots are adopted on their own (a flap inside the wing frame moves to its own hinge).
static func _is_pivot_name(n: String) -> bool:
	for p in ["Flap_", "Aileron_", "Spoiler_", "Elevator_", "Fan_", "Axle_", "Reverser_"]:
		if n.begins_with(p):
			return true
	return false


## The look of each model material (by name prefix); the baked shading map stays.
func _premium_material(name: String, old: Material) -> Material:
	var n := name.to_lower()
	var tex: Texture2D = (old as BaseMaterial3D).albedo_texture if old is BaseMaterial3D else null
	var m := StandardMaterial3D.new()
	m.roughness = 0.4
	if n.begins_with("paint"):
		m.albedo_color = Color(0.95, 0.96, 0.98)
		m.roughness = 0.28
		m.clearcoat_enabled = Quality.full() >= 2
		m.clearcoat = 0.5
		m.clearcoat_roughness = 0.15
	elif n.begins_with("livery"):
		m.albedo_color = livery.color
		m.roughness = 0.3
		m.clearcoat_enabled = Quality.full() >= 2
		m.clearcoat = 0.5
	elif n.begins_with("grey"):
		m.albedo_color = Color(0.7, 0.72, 0.75)
		m.roughness = 0.45
		m.metallic = 0.1
	elif n.begins_with("metal"):
		m.albedo_color = Color(0.72, 0.73, 0.75)
		m.metallic = 0.9
		m.roughness = 0.28
	elif n.begins_with("window"):
		return _cabin_window_mat()
	elif n.begins_with("glass"):
		m.albedo_color = Color(0.04, 0.05, 0.06)
		m.metallic = 0.4
		m.roughness = 0.05
	elif n.begins_with("rubber"):
		m.albedo_color = Color(0.04, 0.04, 0.04)
		m.roughness = 0.9
	else:
		m.albedo_color = Color(0.08, 0.08, 0.09)
		m.roughness = 0.5
		m.metallic = 0.4
	if tex != null and (n.begins_with("paint") or n.begins_with("livery") or n.begins_with("grey")):
		m.albedo_texture = tex
	return m


## Cabin windows: dark glass by day; they glow with the cabin lights (same as the built-in).
func _cabin_window_mat() -> StandardMaterial3D:
	var m := _mat(Color(0.05, 0.06, 0.08), 0.12, 0.3)
	m.emission_enabled = true
	m.emission = Color(1.0, 0.85, 0.55)
	m.emission_energy_multiplier = 0.0
	_window_mats.append(m)
	return m


var _window_mats: Array[StandardMaterial3D] = []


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
		_wings.append([wing, side, wing.rotation.z])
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


## Turboprops: slim nacelles under the high wing with six-blade propellers. At power the
## blades blur into a faint disc, as they do to the eye.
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
		for b in 3:
			_box(Vector3(0.2, 3.6, 0.05), dark, Vector3.ZERO, Vector3(0, 0, b * 60.0), prop)
		_props.append(prop)
		_fans.append(prop)
		var dm := StandardMaterial3D.new()
		dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		dm.cull_mode = BaseMaterial3D.CULL_DISABLED
		dm.albedo_color = Color(0.1, 0.1, 0.11, 0.0)
		var disc := _cyl(1.8, 1.8, 0.02, dm, Vector3(0, 0, -1.5), Vector3(90, 0, 0), eng)
		disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		disc.visible = false
		_prop_discs.append(disc)
		# Turboprops have no thrust-reverser sleeves (the blades go to reverse pitch instead).
		var rev := MeshInstance3D.new()
		rev.visible = false
		eng.add_child(rev)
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
		_axles.append([axle, wheel_r, axle.position.y])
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


# ===================================================================== flight deck
## The captain's view of the flight deck, built from data/aircraft.json "flight_deck".
## Everything is placed by angle from the pilot's eye (azimuth: + right of the nose,
## elevation: + up), in real metres, so each plane's windows, posts and glareshield line up
## with the camera exactly. Rule: no frame member inside |az| < 18 above the glareshield and
## below 12 deg up, so the runway stays clear even in a crosswind crab.
var deck := {}                 # data/aircraft.json "flight_deck"
var eye_pos := EYE_POS         # pilot's eye in model units (the camera uses this)
var rain := false              # wipers run in rain (set by the flight scene)
var wiper_angle := [0.0, 0.0]  # current sweep of each wiper, 0..1 (read by the rain-on-glass layer)
var visor_down := false        # the captain's sun visor pulled down (set by the flight scene)
var _visor_down_mesh: MeshInstance3D
var _ovhd: Array = []          # [key, MeshInstance3D, StandardMaterial3D, lit colour]
var _wings: Array = []         # [Node3D, side, base z rotation]
var _axles: Array = []         # [Node3D, wheel radius, base y]
var _strut_s := 0.0            # oleo compression 0..1 (spring)
var _strut_v := 0.0
var _was_ground := true
var _contrails: Array = []
var _deck: Node3D
var _deck_mats: Array = []     # [material, base colour]
var _deck_night := -1.0
var _wipers: Array = []        # [MeshInstance3D, pivot az, pivot el, phase]
var _compass: Label3D
var _wiper_t := 0.0
const DECK_D := 0.85           # metres from the eye to the window frame


func _d(k: String, def):
	return deck.get(k, def)


func _dcol(k: String, def: Color) -> Color:
	var c = deck.get(k, null)
	return Color(c[0], c[1], c[2]) if c is Array and c.size() >= 3 else def


func _deck_mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = c
	_deck_mats.append([m, c])
	return m


## A point on a sphere around the eye (deck-local metres).
static func _at(az: float, el: float, d := DECK_D) -> Vector3:
	var ar := deg_to_rad(az)
	var er := deg_to_rad(el)
	return Vector3(sin(ar) * cos(er), sin(er), -cos(ar) * cos(er)) * d


## A square bar from p to q (deck-local).
func _strut(p: Vector3, q: Vector3, w: float, mat: Material) -> MeshInstance3D:
	var mi := _box(Vector3(w, w, maxf(p.distance_to(q), 0.001)), mat, Vector3.ZERO, Vector3.ZERO, _deck, LAYER_COCKPIT)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_place_strut(mi, p, q)
	return mi


static func _place_strut(mi: MeshInstance3D, p: Vector3, q: Vector3) -> void:
	var dir := (q - p).normalized()
	var up := Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
	mi.transform = Transform3D(Basis.looking_at(dir, up), (p + q) * 0.5)
	(mi.mesh as BoxMesh).size.z = maxf(p.distance_to(q), 0.001)


## A curved band between two elevations across an azimuth range, facing the eye
## (glareshield face, ceiling, side sills). seg_deg keeps it smooth.
func _band(az0: float, az1: float, el0: float, el1: float, mat: Material, d := DECK_D, seg_deg := 10.0) -> MeshInstance3D:
	# One curved strip on the sphere around the eye - a single mesh (one draw call).
	var n := maxi(1, int(ceil(absf(az1 - az0) / seg_deg)))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in n:
		var a0 := lerpf(az0, az1, float(i) / n)
		var a1 := lerpf(az0, az1, float(i + 1) / n)
		var p00 := _at(a0, el0, d)
		var p10 := _at(a1, el0, d)
		var p11 := _at(a1, el1, d)
		var p01 := _at(a0, el1, d)
		for v in [p00, p10, p11, p00, p11, p01]:
			st.add_vertex(v)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.layers = LAYER_COCKPIT
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_deck.add_child(mi)
	return mi


func _build_cockpit_interior() -> void:
	var e: Array = _d("eye", [])
	if e.size() == 3:
		eye_pos = Vector3(e[0], e[1], e[2])
	_deck = Node3D.new()
	_deck.name = "FlightDeck"
	_deck.position = eye_pos
	_deck.scale = Vector3.ONE / size_scale   # deck-local units are real metres
	add_child(_deck)
	var frame := _deck_mat(_dcol("frame", Color(0.17, 0.18, 0.2)))
	var glare := _deck_mat(_dcol("glare", Color(0.11, 0.12, 0.14)))
	var panel := _deck_mat(_dcol("panel", Color(0.24, 0.28, 0.32)))
	var edge := _deck_mat(_dcol("glare", Color(0.11, 0.12, 0.14)).lightened(0.18))
	var ge: float = float(_d("glare_el", -13.5))
	var te: float = float(_d("top_el", 15.0))
	var post: float = float(_d("post_az", 22.0))
	var pil: Array = _d("pillar_az", [-42.0, 78.0])
	var pl: float = float(pil[0])
	var pr: float = float(pil[1])
	var sw: Array = _d("side_win", [-18.0, 10.0, -100.0])
	var fw: float = float(_d("frame_w", 0.04))
	var mask: bool = _d("mask", false)
	var corners: bool = _d("corners", false)
	var fwm := fw * (1.35 if mask else 0.8)
	# Glareshield: the dark coaming right above the instrument panel, its lit edge, and the
	# ceiling above the windows.
	_band(pl - 25.0, pr + 25.0, ge - 16.0, ge, glare, DECK_D * 0.95)
	_band(pl - 25.0, pr + 25.0, ge - 0.6, ge, edge, DECK_D * 0.94)
	_band(pl - 25.0, pr + 25.0, te, te + 30.0, glare, DECK_D * 1.02)
	# Autopilot panel (FCU) on the coaming, centred between the pilots, with live readouts.
	_band(post - 17.0, post + 17.0, ge - 6.5, ge - 1.2, panel, DECK_D * 0.93, 11.0)
	_fcu_label = Label3D.new()
	_fcu_label.font_size = 40
	_fcu_label.pixel_size = 0.0003
	_fcu_label.modulate = Color(1.0, 0.68, 0.2)
	_fcu_label.outline_size = 0
	_fcu_label.shaded = false
	_fcu_label.layers = LAYER_COCKPIT
	var fp := _at(post, ge - 2.4, DECK_D * 0.92)
	_fcu_label.transform = Transform3D(Basis.looking_at(fp.normalized(), Vector3.UP), fp)
	_fcu_label.text = "SPD ---   HDG ---   ALT -----"
	_deck.add_child(_fcu_label)
	# Captain's display-control panel on the coaming (left), small lit knobs.
	_band(pl + 8.0, pl + 24.0, ge - 5.5, ge - 1.5, panel, DECK_D * 0.93, 16.0)
	# Window frame: pillars, centre post and the top frame.
	var lo := ge - 1.0
	for az in [pl, pr]:
		_strut(_at(az, lo), _at(az, te + 1.0), fwm * 1.25, frame)
	_strut(_at(post, lo), _at(post, te + 1.0), fwm, frame)
	var tops := [pl, (pl + post) * 0.5, post, (post + pr) * 0.5, pr]
	for i in tops.size() - 1:
		_strut(_at(tops[i], te), _at(tops[i + 1], te), fwm * 1.2, frame)
	if corners:
		# Rounded window corners (regional and turboprop windscreens).
		for az in [pl, post, pr]:
			for dir in [-1.0, 1.0]:
				if (az == pl and dir < 0) or (az == pr and dir > 0):
					continue
				_strut(_at(az, te - 4.0), _at(az + dir * 4.0, te), fwm, frame)
				_strut(_at(az, lo + 3.5), _at(az + dir * 4.0, lo), fwm, frame)
	# Side windows: sill, top frame, the sliding-window post and the rear post.
	var s_lo: float = float(sw[0])
	var s_hi: float = float(sw[1])
	var s_back: float = float(sw[2])
	for side in [-1.0, 1.0]:
		var a0 := pl if side < 0 else pr
		var a1 := s_back if side < 0 else pr + 32.0
		_band(minf(a0, a1), maxf(a0, a1), s_lo - 30.0, s_lo, glare, DECK_D * 1.0, 12.0)
		_band(minf(a0, a1), maxf(a0, a1), s_hi, te + 30.0, glare, DECK_D * 1.03, 12.0)
		_strut(_at(a0, s_lo), _at(a1, s_lo), fwm * 1.5, frame)
		_strut(_at(a0, s_hi), _at(a1, s_hi), fwm * 1.2, frame)
		var mid := (a0 + a1) * 0.5
		_strut(_at(mid, s_lo), _at(mid, s_hi), fwm, frame)
		_strut(_at(a1, s_lo - 10.0), _at(a1, te + 10.0), fwm * 1.5, frame)
	# Sun visors stowed against the top frame.
	var visor := _deck_mat(Color(0.12, 0.14, 0.12))
	_band(pl + 4.0, post - 6.0, te + 0.6, te + 3.6, visor, DECK_D * 0.99, 12.0)
	# ...and pulled down: tinted plastic across the top of the captain's windscreen.
	var vm := StandardMaterial3D.new()
	vm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	vm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	vm.cull_mode = BaseMaterial3D.CULL_DISABLED
	vm.albedo_color = Color(0.05, 0.09, 0.06, 0.72)
	_visor_down_mesh = _band(pl + 3.0, post - 3.0, te - 13.0, te + 0.6, vm, DECK_D * 0.985, 12.0)
	_visor_down_mesh.visible = false
	_build_overhead_3d(te)
	# Standby compass on top of the centre post.
	_box(Vector3(0.05, 0.035, 0.04), frame, _at(post, te - 1.6, DECK_D * 0.97), Vector3.ZERO, _deck, LAYER_COCKPIT)
	_compass = Label3D.new()
	_compass.font_size = 64
	_compass.pixel_size = 0.00015
	_compass.modulate = Color(0.95, 0.95, 0.9)
	_compass.shaded = false
	_compass.outline_size = 0
	_compass.layers = LAYER_COCKPIT
	var cp := _at(post, te - 1.6, DECK_D * 0.94)
	_compass.transform = Transform3D(Basis.looking_at(cp.normalized(), Vector3.UP), cp)
	_deck.add_child(_compass)
	# Wipers, parked flat on the bottom of each windscreen.
	var wiper := _deck_mat(Color(0.05, 0.05, 0.06))
	for wa in [pl + 12.0, post + 12.0]:
		var arm := _strut(_at(wa, ge + 0.3), _at(wa - 20.0, ge + 1.0), 0.012, wiper)
		_wipers.append([arm, wa, ge + 0.3, 0.0 if wa < post else 0.6])
	# Flight controls below the coaming (seen when the panel is hidden or looking down).
	if str(_d("control", "sidestick")) == "yoke":
		var col := _deck_mat(Color(0.1, 0.1, 0.11))
		_strut(_at(0.0, -62.0, 0.7), _at(0.0, -38.0, 0.62), 0.06, col)
		_strut(_at(-14.0, -36.0, 0.6), _at(14.0, -36.0, 0.6), 0.045, col)
		for sx in [-14.0, 14.0]:
			_strut(_at(sx, -36.0, 0.6), _at(sx * 1.05, -28.0, 0.58), 0.04, col)
	else:
		var stick := _deck_mat(Color(0.1, 0.1, 0.11))
		_strut(_at(-62.0, -52.0, 0.55), _at(-62.0, -40.0, 0.5), 0.035, stick)
	# Side consoles and the first officer's seat.
	var console := _deck_mat(_dcol("panel", Color(0.24, 0.28, 0.32)).darkened(0.2))
	_band(-140.0, s_back, -60.0, -30.0, console, 0.7, 20.0)
	var seat := _deck_mat(Color(0.18, 0.2, 0.26))
	_box(Vector3(0.55, 0.75, 0.15), seat, Vector3(1.1, -0.1, 0.4), Vector3(-8, 0, 0), _deck, LAYER_COCKPIT)
	# Warm flood light for night flying.
	_flood = OmniLight3D.new()
	_flood.position = Vector3(0.55, 0.35, -0.45)
	_flood.omni_range = 2.2
	_flood.light_color = Color(1.0, 0.82, 0.6)
	_flood.light_energy = 0.0
	_flood.shadow_enabled = false
	_deck.add_child(_flood)


## Day: the deck is in shade against the bright sky; night: dark with a warm flood glow.
func _update_deck(fm: FlightModel, dt: float) -> void:
	if _deck == null:
		return
	if absf(night - _deck_night) > 0.02:
		_deck_night = night
		var lvl := lerpf(1.0, 0.3, night)
		var warm := Color(1.0, 0.8, 0.6) * 0.08 * night
		for pair in _deck_mats:
			var c: Color = pair[1]
			(pair[0] as StandardMaterial3D).albedo_color = Color(c.r * lvl + warm.r, c.g * lvl + warm.g, c.b * lvl + warm.b)
	if _compass:
		_compass.text = "%03d" % (int(roundf(fm.heading_deg)) % 360)
	# Wipers: sweep in rain, park otherwise.
	_wiper_t = _wiper_t + dt if rain else 0.0
	var ge: float = float(_d("glare_el", -13.5))
	for wp in _wipers:
		var ang := 0.0
		if rain:
			ang = (0.5 - 0.5 * cos(_wiper_t * TAU * 0.55 + float(wp[3]))) * 60.0
		wiper_angle[_wipers.find(wp)] = ang / 60.0
		var a0: float = wp[1]
		var r := deg_to_rad(ang)
		var tip := _at(a0 - 20.0 * cos(r), float(wp[2]) + 20.0 * sin(r) + 0.7 * cos(r))
		_place_strut(wp[0], _at(a0, float(wp[2])), tip)


## The overhead panel above your head: a row of switch lights that match the OVHD page.
## Look up (drag the view) to see it; it lights up as you set up the plane.
const OVHD_LIGHTS := [
	["battery", "BAT", Color(0.3, 1.0, 0.5)], ["apu_master", "APU", Color(0.3, 1.0, 0.5)],
	["fuel_pumps", "PUMPS", Color(0.3, 1.0, 0.5)], ["eng1_fuel", "ENG1", Color(0.3, 1.0, 0.5)],
	["eng2_fuel", "ENG2", Color(0.3, 1.0, 0.5)], ["transponder", "XPDR", Color(0.3, 1.0, 0.5)],
	["beacon", "BCN", Color(1.0, 0.25, 0.2)], ["nav_lights", "NAV", Color(1.0, 1.0, 0.95)],
	["strobe", "STROBE", Color(1.0, 1.0, 0.95)], ["taxi_lights", "TAXI", Color(1.0, 1.0, 0.95)],
	["landing_lights", "LAND", Color(1.0, 1.0, 0.95)], ["seatbelt_sign", "BELTS", Color(1.0, 0.75, 0.25)]]

func _build_overhead_3d(te: float) -> void:
	var plate := _deck_mat(_dcol("panel", Color(0.24, 0.28, 0.32)))
	var d := DECK_D * 0.86
	_band(-26.0, 26.0, te + 7.0, te + 30.0, plate, d, 13.0)
	for i in OVHD_LIGHTS.size():
		var row := i / 6
		var colm := i % 6
		var az := -20.0 + colm * 8.0
		var el := te + 24.0 - row * 9.0
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(0.06, 0.07, 0.08)
		var pos := _at(az, el, d * 0.94)
		var mi := _box(Vector3(0.03, 0.017, 0.006), m, Vector3.ZERO, Vector3.ZERO, _deck, LAYER_COCKPIT)
		mi.transform = Transform3D(Basis.looking_at(-pos.normalized(), Vector3.UP), pos)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ovhd.append([OVHD_LIGHTS[i][0], mi, m, OVHD_LIGHTS[i][2]])
		var lb := Label3D.new()
		lb.text = OVHD_LIGHTS[i][1]
		lb.font_size = 64
		lb.pixel_size = 0.00022
		lb.outline_size = 0
		lb.shaded = false
		lb.modulate = Color(0.88, 0.89, 0.87)
		lb.layers = LAYER_COCKPIT
		var lp := _at(az, el + 2.8, d * 0.94)
		lb.transform = Transform3D(Basis.looking_at(lp.normalized(), Vector3.UP), lp)
		_deck.add_child(lb)


func _update_overhead(sys: AircraftSystems) -> void:
	for o in _ovhd:
		var on := sys.battery and bool(sys.get(o[0]))
		var c: Color = o[3] if on else Color(0.06, 0.07, 0.08)
		if o[2].albedo_color != c:
			o[2].albedo_color = c


## Contrails: thin white trails behind the engines in the cold air above about FL260.
func _update_contrails(fm: FlightModel, sys: AircraftSystems) -> void:
	var want: bool = fm.alt_ft > 26000.0 and _props.is_empty() and sys.engines[0].n1 > 40.0
	if want and _contrails.is_empty():
		for i in 2:
			var pt := CPUParticles3D.new()
			pt.amount = 90
			pt.lifetime = 9.0
			pt.local_coords = false
			pt.gravity = Vector3.ZERO
			pt.direction = Vector3(0, 0, 1)
			pt.spread = 2.0
			pt.initial_velocity_min = 2.0
			pt.initial_velocity_max = 4.0
			pt.scale_amount_min = 1.0
			pt.scale_amount_max = 1.6
			var curve := Curve.new()
			curve.add_point(Vector2(0.0, 0.3))
			curve.add_point(Vector2(1.0, 3.0))
			pt.scale_amount_curve = curve
			var q := QuadMesh.new()
			q.size = Vector2(1.6, 1.6)
			var mat := StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
			mat.vertex_color_use_as_albedo = true
			mat.albedo_color = Color(1, 1, 1, 0.55)
			q.material = mat
			pt.mesh = q
			var grad := Gradient.new()
			grad.set_color(0, Color(1, 1, 1, 0.9))
			grad.set_color(1, Color(1, 1, 1, 0.0))
			pt.color_ramp = grad
			pt.position = Vector3(0, 0, 6.0)
			_fans[i].get_parent().add_child(pt)
			_contrails.append(pt)
	for pt in _contrails:
		pt.emitting = want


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
	# Wheels roll with the ground speed; the oleo struts squash at touchdown and settle.
	if dt > 0.0:
		if fm.on_ground and not _was_ground:
			_strut_v += clampf(-fm.vel.y * 0.6, 0.5, 3.0)
		_was_ground = fm.on_ground
		var goal := 0.45 if fm.on_ground else 0.0
		_strut_v += ((goal - _strut_s) * 60.0 - _strut_v * 9.0) * dt
		_strut_s = clampf(_strut_s + _strut_v * dt, 0.0, 1.0)
		for ax in _axles:
			if fm.on_ground:
				ax[0].rotation.x -= fm.gs_kt * 0.5144 / float(ax[1]) * dt
			ax[0].position.y = float(ax[2]) + _strut_s * 0.35
	# Wings bend up with the load (much more on the long-span heavy jet).
	var flex := clampf(fm.g_load - (1.0 if not fm.on_ground else 1.2), -0.6, 1.5) * (2.5 if size_scale > 1.2 else 1.0)
	for wg in _wings:
		wg[0].rotation.z = float(wg[2]) + float(wg[1]) * deg_to_rad(1.2) * flex
	for i in 2:
		_fans[i].rotation.z += sys.engines[i].n1 * 0.035 * dt * 60.0 * (0.6 if not _props.is_empty() else 0.2)
		_reversers[i].visible = _props.is_empty() and sys.reverse and fm.on_ground and sys.engines[i].state == AircraftSystems.Eng.RUNNING
		if i < _prop_discs.size():
			var blur := clampf((sys.engines[i].n1 - 40.0) / 40.0, 0.0, 1.0)
			_prop_discs[i].visible = sys.engines[i].n1 > 30.0
			(_prop_discs[i].material_override as StandardMaterial3D).albedo_color.a = 0.10 + 0.22 * blur
			_props[i].visible = blur < 0.85
	# Lights.
	var powered := sys.battery
	var beacon_on := powered and sys.beacon and fmod(_t, 1.2) < 0.15
	for b in _beacons:
		b.light_energy = 6.0 if beacon_on else 0.0
	for m in _beacon_meshes:
		(m.material_override as StandardMaterial3D).emission_energy_multiplier = 8.0 if beacon_on else 0.0
	# Wing strobes: a double flash on the Airbus-style planes, a single flash on the others.
	var st := fmod(_t, 1.0) if str(deck.get("strobe", "double")) == "double" else fmod(_t, 1.2)
	var strobe_on := powered and sys.strobe and (st < 0.06 or (str(deck.get("strobe", "double")) == "double" and st > 0.14 and st < 0.2))
	for s in _strobes:
		s.light_energy = 16.0 if strobe_on else 0.0
	for n in _nav:
		if n is OmniLight3D:
			n.light_energy = 1.5 if (powered and sys.nav_lights) else 0.0
		elif n is MeshInstance3D:
			(n.material_override as StandardMaterial3D).emission_energy_multiplier = 4.0 if (powered and sys.nav_lights) else 0.0
	for ll in _landing:
		ll.light_energy = (8.0 + 10.0 * night) if (powered and sys.landing_lights) else 0.0
	_taxi.light_energy = 5.0 if (powered and sys.taxi_lights and fm.gear_pos > 0.9) else 0.0
	_cabin_mat.emission_energy_multiplier = 1.2 if powered else 0.0
	for wm in _window_mats:
		wm.emission_energy_multiplier = (0.25 + 1.6 * night) if powered else 0.0
	for m in _screen_mats:
		m.emission_energy_multiplier = (1.0 + night * 1.5) if powered else 0.0
	if _flood:
		_flood.light_energy = 0.5 * night if powered else 0.0
	_update_deck(fm, dt)
	if not _ovhd.is_empty():
		_update_overhead(sys)
		_update_contrails(fm, sys)
	if _visor_down_mesh:
		_visor_down_mesh.visible = visor_down


## Live autopilot readout on the glareshield FCU.
func set_fcu(ap: Autopilot, powered: bool) -> void:
	if _fcu_label == null:
		return
	_fcu_label.visible = powered
	_fcu_label.text = "SPD %03d   HDG %03d   ALT %05d   %s %s" % [int(ap.spd_sel), int(ap.hdg_sel), int(ap.alt_sel), "AP1" if ap.ap_on else "   ", "A/THR" if ap.athr_on else ""]
