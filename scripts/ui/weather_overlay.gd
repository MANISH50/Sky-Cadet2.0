class_name WeatherOverlay
extends Control
## Screen-space atmosphere drawn under the cockpit UI: rain drops streaming over the
## windscreen, a grey whiteout inside clouds, and sun glare with lens flare ghosts.

var w
var _drops: Array = []
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_dt: float) -> void:
	queue_redraw()


func _draw() -> void:
	if w == null or w.camera == null:
		return
	var vs := size
	var cockpit: bool = w.camera.mode == "COCKPIT"
	var top := CockpitUI.TOP_H
	var bottom: float = vs.y - (CockpitUI.PANEL_H if not w.ui.panel_hidden else 0.0)
	# Inside a cloud: soft grey-white veil.
	if w.clouds and w.clouds.in_cloud > 0.02:
		var c := Color(0.85, 0.87, 0.9, w.clouds.in_cloud * 0.55)
		if w.world.night_factor() > 0.5:
			c = Color(0.15, 0.16, 0.2, w.clouds.in_cloud * 0.6)
		draw_rect(Rect2(0, top, vs.x, bottom - top), c)
	_draw_glare(vs, cockpit)
	if cockpit and w.clouds and w.clouds.raining_here():
		_draw_rain(vs, top, bottom)
	else:
		_drops.clear()


func _draw_rain(vs: Vector2, top: float, bottom: float) -> void:
	var fm: FlightModel = w.fm
	var dt := get_process_delta_time()
	var target: int = Quality.pick(30, 70, 120)
	while _drops.size() < target:
		_drops.append({"p": Vector2(_rng.randf_range(0, vs.x), _rng.randf_range(top, bottom)), "r": _rng.randf_range(2.0, 6.0), "life": _rng.randf_range(0.5, 3.0)})
	# At speed the airflow sweeps the drops up and outwards across the glass.
	var speed := clampf(fm.ias_kt / 150.0, 0.0, 1.5)
	var center := Vector2(vs.x / 2.0, bottom)
	for d in _drops:
		var pos: Vector2 = d.p
		var flow := (pos - center).normalized() * 380.0 * speed + Vector2(0, 30.0 * (1.0 - speed))
		var p2 := pos + flow * dt
		d.p = p2
		d.life -= dt
		var r: float = d.r
		if speed > 0.4:
			draw_line(pos, p2 - flow.normalized() * r * 3.0, Color(0.85, 0.9, 1.0, 0.35), r * 0.6)
		else:
			draw_circle(pos, r, Color(0.8, 0.85, 0.95, 0.22))
			draw_circle(pos - Vector2(r * 0.3, r * 0.3), r * 0.35, Color(1, 1, 1, 0.35))
		if d.life <= 0.0 or p2.y < top or p2.x < 0.0 or p2.x > vs.x or p2.y > bottom:
			d.p = Vector2(_rng.randf_range(0, vs.x), _rng.randf_range(top, bottom))
			d.life = _rng.randf_range(0.5, 3.0)


func _draw_glare(vs: Vector2, cockpit: bool) -> void:
	var sun: DirectionalLight3D = w.world.sun
	if sun == null or sun.light_energy < 0.2:
		return
	var cam: Camera3D = w.camera
	var to_sun := sun.global_transform.basis.z.normalized()
	var p3 := cam.global_position + to_sun * 5000.0
	if cam.is_position_behind(p3):
		return
	var sp := cam.unproject_position(p3)
	var fwd := -cam.global_transform.basis.z
	var facing := clampf((fwd.dot(to_sun) - 0.6) / 0.4, 0.0, 1.0)
	if facing <= 0.0:
		return
	if w.clouds and w.clouds.in_cloud > 0.5:
		return
	var k := facing * clampf(sun.light_energy, 0.0, 1.0) * (1.0 if cockpit else 0.7)
	# Bloom around the sun.
	for i in 6:
		var r := 30.0 + i * 45.0
		draw_circle(sp, r, Color(1.0, 0.95, 0.8, 0.06 * k * (6 - i) / 6.0))
	# Lens-flare ghosts along the line through the screen centre.
	var c := vs / 2.0
	for g in [[0.5, 22.0, Color(1, 0.8, 0.5)], [-0.3, 40.0, Color(0.6, 0.8, 1)], [-0.8, 16.0, Color(0.8, 1, 0.7)], [-1.3, 60.0, Color(1, 0.7, 0.9)]]:
		var gp: Vector2 = c + (sp - c) * float(g[0])
		var col: Color = g[2]
		draw_circle(gp, g[1], Color(col.r, col.g, col.b, 0.12 * k))
	# Overall glare wash when looking straight at the sun.
	draw_rect(Rect2(Vector2.ZERO, vs), Color(1, 0.97, 0.9, 0.12 * k * k))
