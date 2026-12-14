class_name SkyPath
extends Node3D
## Draws the guidance as hoops in the sky (green when you are on the path, amber when off)
## and a translucent glide-path ribbon leading down to the destination runway.

var guidance: Guidance
var _hoops: MultiMeshInstance3D
var _ribbon: MeshInstance3D
var _ribbon_for := ""
const MAX_HOOPS := 10


func _ready() -> void:
	var torus := TorusMesh.new()
	torus.inner_radius = 22.0
	torus.outer_radius = 25.5
	torus.rings = 24
	torus.ring_segments = 6
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = torus
	mm.instance_count = MAX_HOOPS
	mm.visible_instance_count = 0
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_hoops = MultiMeshInstance3D.new()
	_hoops.multimesh = mm
	_hoops.material_override = mat
	_hoops.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_hoops)


func build_ribbon(threshold: Vector3, heading_deg: float, gear_height: float) -> void:
	if _ribbon:
		_ribbon.queue_free()
	var dir := FlightModel.heading_vector(deg_to_rad(heading_deg))
	var right := Vector3(cos(deg_to_rad(heading_deg)), 0, sin(deg_to_rad(heading_deg)))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := 22.0
	var step := 250.0
	var d := 12000.0
	while d > 300.0:
		var d2 := d - step
		var p1 := threshold + dir * (300.0 - d) + Vector3.UP * (Guidance.GS_TAN * d + gear_height)
		var p2 := threshold + dir * (300.0 - d2) + Vector3.UP * (Guidance.GS_TAN * d2 + gear_height)
		var a := clampf((12000.0 - d) / 3000.0, 0.0, 1.0) * 0.22
		st.set_color(Color(0.2, 1.0, 0.45, a))
		for v in [p1 - right * half, p1 + right * half, p2 + right * half, p1 - right * half, p2 + right * half, p2 - right * half]:
			st.add_vertex(v)
		d = d2
	_ribbon = MeshInstance3D.new()
	_ribbon.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test = false
	_ribbon.material_override = mat
	_ribbon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ribbon)


func refresh(enabled: bool, dest: Dictionary, gear_height: float) -> void:
	if _ribbon_for != str(dest.code):
		_ribbon_for = str(dest.code)
		build_ribbon(dest.threshold, float(dest.heading), gear_height)
	var show := enabled and guidance != null and guidance.valid
	_ribbon.visible = show and guidance.mode == "APPROACH"
	var mm := _hoops.multimesh
	if not show:
		mm.visible_instance_count = 0
		return
	var pts := guidance.path
	var n := mini(pts.size(), MAX_HOOPS)
	var col := Color(0.3, 1.0, 0.5, 0.9) if guidance.on_path else Color(1.0, 0.72, 0.1, 0.95)
	for i in n:
		var p: Vector3 = pts[i]
		var nxt: Vector3 = pts[i + 1] if i + 1 < pts.size() else p + (p - pts[maxi(i - 1, 0)])
		var axis := (nxt - p).normalized()
		if axis.length() < 0.5:
			axis = Vector3.FORWARD
		# Torus axis is +Y: build a basis whose Y points along the path.
		var x := axis.cross(Vector3.UP)
		if x.length() < 0.01:
			x = Vector3.RIGHT
		x = x.normalized()
		var z := x.cross(axis).normalized()
		mm.set_instance_transform(i, Transform3D(Basis(x, axis, z), p))
		var fade := 1.0 - float(i) / float(MAX_HOOPS) * 0.6
		mm.set_instance_color(i, Color(col.r, col.g, col.b, col.a * fade))
	mm.visible_instance_count = n
