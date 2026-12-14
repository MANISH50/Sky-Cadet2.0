class_name PanelSkin
extends RefCounted
## Shared "real hardware" look for the 2D flight deck: painted metal panels with a soft
## bevel and screw heads, dark glass display bezels and engraved white labels. Colours come
## from data/aircraft.json "flight_deck" (each plane's panel paint), dimmed at night.

static var plate := Color(0.24, 0.28, 0.32)   # panel paint
static var night := 0.0
const INK := Color(0.88, 0.89, 0.87)            # engraved label white (never pure white)
const INK_NIGHT := Color(1.0, 0.86, 0.62)       # integral panel lighting at night (warm)
const GLASS := Color(0.025, 0.028, 0.032)


static func setup(deck: Dictionary, p_night: float) -> void:
	var c = deck.get("panel", null)
	if c is Array and c.size() >= 3:
		plate = Color(c[0], c[1], c[2])
	night = p_night


static func paint() -> Color:
	return plate.lerp(Color(0.06, 0.065, 0.07), night * 0.7)


static func ink() -> Color:
	return INK.lerp(INK_NIGHT, night)


## Painted panel with a gentle top-to-bottom shade, bevelled edges and optional screws.
static func draw_plate(ci: CanvasItem, r: Rect2, screws := true) -> void:
	var c := paint()
	var top := c.lightened(0.05)
	var bot := c.darkened(0.12)
	ci.draw_polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]),
		PackedColorArray([top, top, bot, bot]))
	ci.draw_line(r.position, Vector2(r.end.x, r.position.y), c.lightened(0.22), 1.0)
	ci.draw_line(r.position, Vector2(r.position.x, r.end.y), c.lightened(0.14), 1.0)
	ci.draw_line(Vector2(r.position.x, r.end.y - 1), r.end - Vector2(0, 1), c.darkened(0.45), 1.5)
	ci.draw_line(Vector2(r.end.x - 1, r.position.y), r.end - Vector2(1, 0), c.darkened(0.35), 1.5)
	if screws and r.size.x > 40 and r.size.y > 40:
		for p in [r.position + Vector2(7, 7), Vector2(r.end.x - 7, r.position.y + 7), Vector2(r.position.x + 7, r.end.y - 7), r.end - Vector2(7, 7)]:
			screw(ci, p)


static func screw(ci: CanvasItem, p: Vector2) -> void:
	var c := paint()
	ci.draw_circle(p, 3.2, c.darkened(0.4))
	ci.draw_circle(p, 2.4, c.lightened(0.12))
	ci.draw_line(p + Vector2(-1.8, 1.0), p + Vector2(1.8, -1.0), c.darkened(0.5), 1.0)


## Display bezel: a frame around the screen with dark glass and a soft inner shadow.
static func draw_bezel(ci: CanvasItem, r: Rect2) -> void:
	var c := paint()
	var outer := r.grow(7)
	ci.draw_rect(outer, c.darkened(0.35))
	ci.draw_rect(outer, c.lightened(0.1), false, 1.0)
	ci.draw_rect(r.grow(2), Color(0.0, 0.0, 0.0))
	ci.draw_rect(r, GLASS)


## Soft inner shadow and a faint glass glare drawn ON TOP of a display.
static func draw_glass(ci: CanvasItem, r: Rect2) -> void:
	for i in 3:
		ci.draw_rect(r.grow(-float(i)), Color(0, 0, 0, [0.35, 0.2, 0.1][i]), false, 1.0)
	ci.draw_polygon(PackedVector2Array([r.position, r.position + Vector2(r.size.x * 0.45, 0), r.position + Vector2(r.size.x * 0.2, r.size.y * 0.35), r.position + Vector2(0, r.size.y * 0.35)]),
		PackedColorArray([Color(1, 1, 1, 0.025), Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.012)]))


## Engraved label: a 1 px dark shadow, then the ink.
static func engraved(ci: CanvasItem, pos: Vector2, text: String, width: float, fs: int, align := HORIZONTAL_ALIGNMENT_CENTER, col := Color(-1, 0, 0)) -> void:
	var font := ThemeDB.fallback_font
	var ink_col := ink() if col.r < 0.0 else col
	ci.draw_string(font, pos + Vector2(0, 1), text, align, width, fs, Color(0, 0, 0, 0.6))
	ci.draw_string(font, pos, text, align, width, fs, ink_col)
