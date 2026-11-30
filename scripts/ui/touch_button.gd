class_name TouchButton
extends Control
## Multi-touch cockpit pushbutton / switch. Works while another finger holds the yoke.
## Styles: "push" (overhead-style lit pushbutton), "key" (plain key), "hold" (momentary).

signal pressed
signal held(down: bool)

var text := ""
var sub_text := ""
var lit := false
var lit_color := Color(0.25, 1.0, 0.45)
var on_text := ""        # replaces sub_text when lit
var style := "push"
var font_size := 22
var disabled := false
var _down := false
var _touch_index := -1


func _init(p_text := "", p_style := "push") -> void:
	text = p_text
	style = p_style
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(110, 70)


func _gui_input(event: InputEvent) -> void:
	if disabled:
		return
	if event is InputEventScreenTouch:
		if event.pressed and _touch_index == -1:
			_touch_index = event.index
			_down = true
			if style == "hold":
				held.emit(true)
			else:
				pressed.emit()
			queue_redraw()
		elif not event.pressed and event.index == _touch_index:
			_touch_index = -1
			_down = false
			if style == "hold":
				held.emit(false)
			queue_redraw()
		accept_event()
	elif event is InputEventMouseButton:
		accept_event()   # handled through the touch event emulated from the mouse


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT and style == "hold" and _down and _touch_index == 0:
		pass


func set_lit(v: bool) -> void:
	if v != lit:
		lit = v
		queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var font := ThemeDB.fallback_font
	var bg := Color(0.13, 0.14, 0.16)
	if style == "key":
		bg = Color(0.2, 0.22, 0.26)
	if _down:
		bg = bg.lightened(0.25)
	if disabled:
		bg = bg.darkened(0.4)
	draw_rect(r, bg)
	draw_rect(r, Color(0.45, 0.47, 0.5), false, 2.0)
	var fs := font_size
	var main_col := Color(0.92, 0.92, 0.92)
	if style == "push":
		# Label on top, light window below (lit shows ON / AVAIL / FAULT).
		draw_string(font, Vector2(4, size.y * 0.38 + fs * 0.35), text, HORIZONTAL_ALIGNMENT_CENTER, size.x - 8, fs, main_col)
		var win := Rect2(size.x * 0.15, size.y * 0.58, size.x * 0.7, size.y * 0.3)
		draw_rect(win, Color(0.05, 0.05, 0.06))
		var label := on_text if lit and on_text != "" else sub_text
		if lit:
			draw_rect(win, lit_color.darkened(0.55))
			draw_string(font, Vector2(win.position.x, win.position.y + win.size.y * 0.78), label, HORIZONTAL_ALIGNMENT_CENTER, win.size.x, int(fs * 0.8), lit_color)
		elif label != "":
			draw_string(font, Vector2(win.position.x, win.position.y + win.size.y * 0.78), label, HORIZONTAL_ALIGNMENT_CENTER, win.size.x, int(fs * 0.8), Color(0.35, 0.35, 0.35))
	else:
		var col := lit_color if lit else main_col
		if sub_text != "":
			draw_string(font, Vector2(2, size.y * 0.45), text, HORIZONTAL_ALIGNMENT_CENTER, size.x - 4, fs, col)
			draw_string(font, Vector2(2, size.y * 0.45 + fs * 1.1), sub_text, HORIZONTAL_ALIGNMENT_CENTER, size.x - 4, int(fs * 0.8), col.darkened(0.15))
		else:
			draw_string(font, Vector2(2, size.y * 0.5 + fs * 0.35), text, HORIZONTAL_ALIGNMENT_CENTER, size.x - 4, fs, col)
		if lit:
			draw_rect(r.grow(-3), lit_color, false, 3.0)
