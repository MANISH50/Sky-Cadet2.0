class_name UiTheme
## Forked from RotorCadet (MANISH50/Helicopter-Stimulator) scripts/ui/ui_theme.gd (used by the Downloads screen).
extends RefCounted
## The look of RotorCadet's menus: dark see-through cards, rounded finger-sized buttons
## and a cyan accent. Built in code (no theme files).

const ACCENT := Color(0.32, 0.86, 1.0)
const INK := Color(0.95, 0.97, 0.98)
const SOFT := Color(0.78, 0.85, 0.9)
const CARD := Color(0.03, 0.06, 0.09, 0.74)
const GOOD := Color(0.42, 0.95, 0.52)
const WARN := Color(1.0, 0.74, 0.22)


static func _box(bg: Color, radius := 18, border := Color(1, 1, 1, 0.14), bw := 2, pad := Vector2(26, 14)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.border_color = border
	s.set_border_width_all(bw)
	s.content_margin_left = pad.x
	s.content_margin_right = pad.x
	s.content_margin_top = pad.y
	s.content_margin_bottom = pad.y
	s.anti_aliasing = true
	return s


static func make() -> Theme:
	var t := Theme.new()
	t.default_font_size = 28
	t.set_color("font_color", "Label", INK)
	t.set_color("font_outline_color", "Label", Color(0, 0, 0, 0.6))
	t.set_constant("outline_size", "Label", 0)
	t.set_stylebox("normal", "Button", _box(Color(0.1, 0.15, 0.2, 0.9)))
	t.set_stylebox("hover", "Button", _box(Color(0.14, 0.21, 0.27, 0.95), 18, Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.5)))
	t.set_stylebox("pressed", "Button", _box(Color(0.1, 0.42, 0.52, 0.95), 18, ACCENT))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_stylebox("disabled", "Button", _box(Color(0.08, 0.1, 0.12, 0.6), 18, Color(1, 1, 1, 0.06)))
	t.set_color("font_color", "Button", INK)
	t.set_color("font_hover_color", "Button", INK)
	t.set_color("font_pressed_color", "Button", Color(1, 1, 1))
	t.set_color("font_disabled_color", "Button", Color(1, 1, 1, 0.35))
	t.set_font_size("font_size", "Button", 28)
	t.set_stylebox("panel", "PanelContainer", _box(CARD, 24, Color(1, 1, 1, 0.1), 2, Vector2(34, 28)))
	var bar_bg := _box(Color(1, 1, 1, 0.1), 10, Color(0, 0, 0, 0), 0, Vector2(0, 0))
	var bar_fill := _box(ACCENT, 10, Color(0, 0, 0, 0), 0, Vector2(0, 0))
	t.set_stylebox("background", "ProgressBar", bar_bg)
	t.set_stylebox("fill", "ProgressBar", bar_fill)
	t.set_font_size("font_size", "ProgressBar", 20)
	return t


static func label(text: String, fs := 28, col := INK, wrap := true) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", col)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


static func button(text: String, cb: Callable, min_w := 0.0, fs := 28) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, 84)
	b.add_theme_font_size_override("font_size", fs)
	if cb.is_valid():
		b.pressed.connect(cb)
	return b


static func card() -> PanelContainer:
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return p


static func vbox(sep := 16) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


static func hbox(sep := 16) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h
