class_name HandHint
extends Control
## A drawn hand that shows the player exactly what to do on a real control:
##   tap  - finger presses the button twice
##   hold - finger presses and stays down (a ring fills up)
##   drag - finger slides in a direction (yoke pad, levers, steering slider) with a trail
## Plays for about 3.5 seconds. Drawn with polygons, so no emoji font is needed.

const DURATION := 3.6

var target: Control
var gesture := {}
var _t := -1.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


var playing: bool:
	get: return _t >= 0.0 and _t < DURATION


## gesture = {type: tap|hold|drag, dir: up|down|left|right, amount: 0..1}
func play(p_target: Control, p_gesture: Dictionary) -> void:
	if p_target == null or not p_target.is_visible_in_tree():
		return
	target = p_target
	gesture = p_gesture
	_t = 0.0
	visible = true


func stop() -> void:
	_t = -1.0
	queue_redraw()


func _process(dt: float) -> void:
	if _t < 0.0:
		return
	_t += dt
	if _t >= DURATION or target == null or not is_instance_valid(target) or not target.is_visible_in_tree():
		_t = -1.0
	queue_redraw()


## Where the finger starts and ends, in this overlay's coordinates.
func _path() -> Array:
	var r := Rect2(target.global_position - global_position, target.size)
	var c := r.get_center()
	var type: String = gesture.get("type", "tap")
	if type != "drag":
		return [c, c]
	var dir: String = gesture.get("dir", "down")
	var v := {"up": Vector2(0, -1), "down": Vector2(0, 1), "left": Vector2(-1, 0), "right": Vector2(1, 0)}.get(dir, Vector2(0, 1)) as Vector2
	var start := c
	var dist := minf(r.size.x, r.size.y) * 0.32
	if target is Lever:
		var lv: Lever = target
		var tr: Rect2 = lv._track()
		if lv.horizontal:
			start = r.position + Vector2(tr.position.x + (lv.value + 1.0) * 0.5 * tr.size.x, tr.get_center().y)
			dist = tr.size.x * 0.35
		else:
			start = r.position + Vector2(tr.get_center().x, tr.end.y - lv.value * tr.size.y)
			dist = tr.size.y * clampf(float(gesture.get("amount", 0.45)), 0.12, 1.0)
	elif target is YokePad:
		dist = (target as YokePad)._radius() * clampf(float(gesture.get("amount", 0.65)), 0.25, 0.95)
	return [start, start + v * dist]


func _draw() -> void:
	if _t < 0.0 or target == null or not is_instance_valid(target):
		return
	var type: String = gesture.get("type", "tap")
	var pts := _path()
	var a: Vector2 = pts[0]
	var b: Vector2 = pts[1]
	var fade := clampf(minf(_t / 0.25, (DURATION - _t) / 0.3), 0.0, 1.0)
	var pos := a
	var pressed := false
	match type:
		"drag":
			# Approach (0-0.5 s), press, slide (0.6-2.4 s), hold, lift.
			var k := clampf((_t - 0.6) / 1.8, 0.0, 1.0)
			k = k * k * (3.0 - 2.0 * k)
			pos = a.lerp(b, k)
			pressed = _t > 0.5 and _t < 3.0
			if _t > 0.6:
				_trail(a, pos, fade)
				_arrowhead(a, b, fade)
		"hold":
			pressed = _t > 0.5 and _t < 3.2
			if pressed:
				var p := clampf((_t - 0.5) / 2.5, 0.0, 1.0)
				draw_arc(a, 46.0, -PI / 2.0, -PI / 2.0 + TAU * p, 40, Color(1.0, 0.85, 0.2, 0.9 * fade), 7.0)
				_label(a + Vector2(0, -70), "HOLD", fade)
		_:
			# Two taps.
			var cyc := fmod(_t, 1.3)
			pressed = (cyc > 0.45 and cyc < 0.75) and _t < 3.0
			if pressed:
				draw_arc(a, 30.0 + (cyc - 0.45) * 90.0, 0, TAU, 32, Color(1, 1, 1, 0.8 * fade), 4.0)
			_label(a + Vector2(0, -70), "TAP", fade)
	_hand(pos, pressed, fade)


func _trail(a: Vector2, b: Vector2, fade: float) -> void:
	var n := 14
	for i in n:
		var t0 := float(i) / n
		var t1 := float(i + 1) / n
		draw_line(a.lerp(b, t0), a.lerp(b, t1), Color(1.0, 0.85, 0.2, 0.25 + 0.55 * t1 * fade), 10.0)


func _arrowhead(a: Vector2, b: Vector2, fade: float) -> void:
	var d := (b - a).normalized()
	if d.length() < 0.5:
		return
	var n := d.orthogonal()
	var tip := b + d * 26.0
	draw_colored_polygon(PackedVector2Array([tip, tip - d * 30.0 + n * 18.0, tip - d * 30.0 - n * 18.0]), Color(1.0, 0.85, 0.2, 0.9 * fade))


func _label(p: Vector2, text: String, fade: float) -> void:
	var font := ThemeDB.fallback_font
	draw_string_outline(font, p - Vector2(60, 0), text, HORIZONTAL_ALIGNMENT_CENTER, 120, 30, 8, Color(0, 0, 0, 0.8 * fade))
	draw_string(font, p - Vector2(60, 0), text, HORIZONTAL_ALIGNMENT_CENTER, 120, 30, Color(1.0, 0.9, 0.3, fade))


## A simple cartoon hand with the index finger pointing up; the fingertip is at `tip`.
func _hand(tip: Vector2, pressed: bool, fade: float) -> void:
	var s := 0.92 if pressed else 1.0
	var skin := Color(1.0, 0.86, 0.72, fade)
	var line := Color(0.35, 0.22, 0.12, fade)
	var o := tip + Vector2(0, 6)
	var xf := func(p: Vector2) -> Vector2: return o + p * s
	# Index finger.
	var finger := PackedVector2Array()
	for p in [Vector2(-11, 0), Vector2(11, 0), Vector2(12, 62), Vector2(-12, 62)]:
		finger.append(xf.call(p))
	# Palm with folded fingers.
	var palm := PackedVector2Array()
	for p in [Vector2(-14, 50), Vector2(48, 52), Vector2(54, 84), Vector2(44, 124), Vector2(-6, 126), Vector2(-26, 98), Vector2(-40, 70), Vector2(-28, 62)]:
		palm.append(xf.call(p))
	# Shadow for depth.
	var shadow := PackedVector2Array()
	for p in palm:
		shadow.append(p + Vector2(5, 6))
	draw_colored_polygon(shadow, Color(0, 0, 0, 0.25 * fade))
	draw_colored_polygon(palm, skin)
	draw_polyline(palm + PackedVector2Array([palm[0]]), line, 3.0)
	draw_colored_polygon(finger, skin)
	draw_circle(xf.call(Vector2(0, 0)), 11.0 * s, skin)
	draw_polyline(PackedVector2Array([finger[3], finger[0]]), line, 3.0)
	draw_polyline(PackedVector2Array([finger[1], finger[2]]), line, 3.0)
	draw_arc(xf.call(Vector2(0, 0)), 11.0 * s, PI, TAU, 12, line, 3.0)
	# Knuckle lines of the folded fingers.
	for x in [8.0, 24.0, 38.0]:
		draw_line(xf.call(Vector2(x, 56)), xf.call(Vector2(x + 2, 72)), line, 2.0)
	# Fingernail.
	draw_rect(Rect2(xf.call(Vector2(-6, 2)), Vector2(12, 10) * s), Color(1, 0.95, 0.9, fade))
	# Press glow at the fingertip.
	if pressed:
		draw_circle(tip, 16.0, Color(1.0, 1.0, 0.6, 0.45 * fade))
