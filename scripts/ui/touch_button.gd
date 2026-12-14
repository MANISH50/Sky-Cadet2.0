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
	# A real cockpit push-button: a dark square cap set in the panel, engraved legend, and a
	# light window that glows only when the system is ON (dark-cockpit philosophy).
	var r := Rect2(Vector2.ZERO, size)
	var font := ThemeDB.fallback_font
	var fs := font_size
	draw_rect(r, PanelSkin.paint().darkened(0.3))
	var off := Vector2(2, 2) if _down else Vector2.ZERO
	var cap := Rect2(r.position + Vector2(3, 3) + off, r.size - Vector2(6, 6))
	var cap_col := Color(0.11, 0.115, 0.125) if style != "key" else Color(0.16, 0.17, 0.19)
	if disabled:
		cap_col = cap_col.darkened(0.4)
	draw_rect(cap, cap_col)
	if not _down:
		draw_line(cap.position, Vector2(cap.end.x, cap.position.y), cap_col.lightened(0.25), 1.0)
		draw_line(cap.position, Vector2(cap.position.x, cap.end.y), cap_col.lightened(0.15), 1.0)
	draw_line(Vector2(cap.position.x, cap.end.y), cap.end, Color(0, 0, 0, 0.8), 1.5)
	draw_line(Vector2(cap.end.x, cap.position.y), cap.end, Color(0, 0, 0, 0.8), 1.5)
	var ink := PanelSkin.ink()
	if style == "push":
		# Legend on top, light window below (lit shows ON / AVAIL / FAULT).
		PanelSkin.engraved(self, Vector2(cap.position.x + 2, cap.position.y + cap.size.y * 0.36 + fs * 0.35), text, cap.size.x - 4, fs)
		var win := Rect2(cap.position.x + cap.size.x * 0.14, cap.position.y + cap.size.y * 0.56, cap.size.x * 0.72, cap.size.y * 0.32)
		draw_rect(win, Color(0.02, 0.02, 0.025))
		var label := on_text if lit and on_text != "" else sub_text
		if lit:
			draw_rect(win.grow(3), Color(lit_color.r, lit_color.g, lit_color.b, 0.10))
			draw_rect(win, lit_color.darkened(0.72))
			draw_string(font, Vector2(win.position.x, win.position.y + win.size.y * 0.78), label, HORIZONTAL_ALIGNMENT_CENTER, win.size.x, int(fs * 0.8), lit_color)
		elif label != "":
			draw_string(font, Vector2(win.position.x, win.position.y + win.size.y * 0.78), label, HORIZONTAL_ALIGNMENT_CENTER, win.size.x, int(fs * 0.8), Color(0.3, 0.3, 0.3))
	else:
		var col := lit_color if lit else ink
		if sub_text != "":
			PanelSkin.engraved(self, Vector2(cap.position.x, cap.position.y + cap.size.y * 0.45), text, cap.size.x, fs, HORIZONTAL_ALIGNMENT_CENTER, col)
			PanelSkin.engraved(self, Vector2(cap.position.x, cap.position.y + cap.size.y * 0.45 + fs * 1.1), sub_text, cap.size.x, int(fs * 0.8), HORIZONTAL_ALIGNMENT_CENTER, col.darkened(0.25))
		else:
			PanelSkin.engraved(self, Vector2(cap.position.x, cap.position.y + cap.size.y * 0.5 + fs * 0.35), text, cap.size.x, fs, HORIZONTAL_ALIGNMENT_CENTER, col)
		if lit:
			# Lit annunciator bar along the bottom of the cap, with a soft glow.
			var bar := Rect2(cap.position.x + 8, cap.position.y + 4, cap.size.x - 16, 4)
			draw_rect(bar.grow(3), Color(lit_color.r, lit_color.g, lit_color.b, 0.15))
			draw_rect(bar, lit_color)
