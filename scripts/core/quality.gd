class_name Quality
extends RefCounted
## Graphics quality for the world scripts. The level itself lives in the Graphics autoload
## (scripts/render/graphics.gd): 0 Lite, 1 Medium, 2 High, 3 Ultra.
## level() keeps SkyCadet's three steps (Ultra counts as High) so every existing
## Quality.pick(low, med, high) call keeps working; full() gives all four.

static func full() -> int:
	var gs: Node = Engine.get_main_loop().root.get_node_or_null("/root/GameState")
	if gs == null:
		return 1
	return clampi(int(gs.settings.get("quality", 2)), 0, 3)


static func level() -> int:
	return mini(full(), 2)


## Pick a value for the current level.
static func pick(low, med, high):
	return [low, med, high][level()]


## Pick a value for each of the four levels.
static func pick4(lite, med, high, ultra):
	return [lite, med, high, ultra][full()]


static func shadows() -> bool:
	return level() >= 1


static func apply_viewport(vp: Viewport) -> void:
	var g: Node = Engine.get_main_loop().root.get_node_or_null("/root/Graphics")
	if g:
		g.apply_viewport(vp)
		return
	vp.scaling_3d_scale = pick(0.7, 0.85, 1.0)
	vp.msaa_3d = Viewport.MSAA_DISABLED if level() < 2 else Viewport.MSAA_2X
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED if level() == 0 else Viewport.SCREEN_SPACE_AA_FXAA
