class_name WindscreenFx
extends Control
## What the glass in front of you does: rain drops that gather, run up the screen in the
## airflow and are swept away by the wipers, and the glare of a low sun ahead (softened
## when the sun visor is down). Drawn over the 3D view, under the panel; never takes touches.

var w                      # the flight scene
var band := Rect2()        # the windscreen area on screen (between the top bar and the panel)
var drops: Array = []      # [pos: Vector2, r: float, streak: float, wiper: int]
const MAX_DROPS := 140
var glare := 0.0           # 0..1, how hard the sun shines into your eyes
var sun_px := Vector2.ZERO
var _prev_phi := [PI, PI]
var _spawn := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Wiper pivot on screen (bottom of the left / right half of the windscreen).
func _pivot(i: int) -> Vector2:
	return Vector2(band.position.x + band.size.x * (0.22 if i == 0 else 0.68), band.end.y + 10.0)


func step(dt: float, cockpit: bool, raining: bool) -> void:
	if not cockpit:
		if not drops.is_empty():
			drops.clear()
		glare = 0.0
		queue_redraw()
		return
	var fm: FlightModel = w.fm
	# --- rain on the glass
	if raining:
		var rate := 25.0 + clampf(fm.gs_kt / 160.0, 0.0, 1.0) * 90.0
		_spawn += rate * dt
		while _spawn >= 1.0 and drops.size() < MAX_DROPS:
			_spawn -= 1.0
			var p := Vector2(randf_range(band.position.x, band.end.x), randf_range(band.position.y, band.end.y))
			drops.append([p, randf_range(2.0, 5.0), 0.0, 0 if p.x < band.get_center().x else 1])
	else:
		_spawn = 0.0
	# In the airflow the drops run up and outward across the glass.
	var flow := clampf((fm.ias_kt - 40.0) / 120.0, 0.0, 1.0)
	if flow > 0.0:
		var c := band.get_center()
		for d in drops:
			var p: Vector2 = d[0]
			var dir := Vector2((p.x - c.x) / band.size.x * 0.8, -1.0).normalized()
			p += dir * flow * 240.0 * dt * (0.5 + float(d[1]) / 4.0)
			d[0] = p
			d[2] = flow * 14.0
	# Wipers: anything the blade passes over is gone.
	var wa: Array = w.visual.wiper_angle if w.visual else [0.0, 0.0]
	for i in 2:
		var phi := PI - float(wa[i]) * PI * 0.62
		var lo := minf(phi, _prev_phi[i])
		var hi := maxf(phi, _prev_phi[i])
		if hi - lo > 0.0005:
			var pv := _pivot(i)
			var keep: Array = []
			for d in drops:
				var v: Vector2 = d[0] - pv
				var ang := atan2(-v.y, v.x)
				if int(d[3]) == i and ang >= lo - 0.03 and ang <= hi + 0.03:
					continue
				keep.append(d)
			drops = keep
		_prev_phi[i] = phi
	# Drops that ran off the glass.
	drops = drops.filter(func(d): return band.grow(20.0).has_point(d[0]))
	# --- sun glare
	glare = 0.0
	var world = w.world
	if world and world.sun and world.sun.light_energy > 0.02:
		var to_sun: Vector3 = world.sun.global_transform.basis.z.normalized()
		var cam: Camera3D = w.camera
		var fwd := -cam.global_transform.basis.z
		var elev := rad_to_deg(asin(clampf(to_sun.y, -1.0, 1.0)))
		var facing := fwd.dot(to_sun)
		if elev < 28.0 and facing > 0.6:
			glare = clampf((facing - 0.6) / 0.35, 0.0, 1.0) * clampf((28.0 - elev) / 18.0, 0.0, 1.0) * clampf(world.sun.light_energy * 1.5, 0.0, 1.0)
			if not cam.is_position_behind(cam.global_position + to_sun * 1000.0):
				sun_px = cam.unproject_position(cam.global_position + to_sun * 1000.0)
			if w.visual and w.visual.visor_down and sun_px.y < band.position.y + band.size.y * 0.42:
				glare *= 0.25
	queue_redraw()


func _draw() -> void:
	if glare > 0.01:
		# Washed-out glass plus a bright bloom around the sun.
		draw_rect(band, Color(1.0, 0.95, 0.8, 0.30 * glare))
		for i in 6:
			var r := 60.0 + i * 70.0
			draw_circle(sun_px, r, Color(1.0, 0.93, 0.75, 0.16 * glare * (1.0 - i / 6.0)))
	for d in drops:
		var p: Vector2 = d[0]
		var r: float = d[1]
		var streak: float = d[2]
		if streak > 1.0:
			draw_line(p, p + Vector2(0, streak), Color(0.85, 0.9, 1.0, 0.18), r * 0.7)
		# A water bead: dark rim (it refracts the darker ground), clear middle, bright glint.
		draw_circle(p, r + 1.0, Color(0.15, 0.18, 0.22, 0.30))
		draw_circle(p, r * 0.8, Color(0.85, 0.9, 0.95, 0.30))
		draw_circle(p + Vector2(-r * 0.3, -r * 0.3), r * 0.35, Color(1, 1, 1, 0.6))
