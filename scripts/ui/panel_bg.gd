class_name PanelBg
extends Control
## The instrument panel itself: painted metal, a glareshield lip along the top edge and a
## bezel around each display. Redrawn only when the layout or the lighting changes.

var displays: Array = []   # Controls to frame (PFD, ND, engine display)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	PanelSkin.draw_plate(self, Rect2(Vector2.ZERO, size), false)
	# Glareshield lip: the dark padded edge the panel sits under.
	draw_rect(Rect2(0, 0, size.x, 10), Color(0.04, 0.04, 0.045))
	draw_rect(Rect2(0, 10, size.x, 2), Color(0, 0, 0, 0.5))
	for d in displays:
		var c := d as Control
		if c == null or not c.visible:
			continue
		var r := Rect2(c.position, c.size)
		PanelSkin.draw_bezel(self, r)
		for p in [r.position + Vector2(-4, -4), Vector2(r.end.x + 4, r.position.y - 4), Vector2(r.position.x - 4, r.end.y + 4), r.end + Vector2(4, 4)]:
			PanelSkin.screw(self, p)
