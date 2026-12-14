class_name Quality
extends RefCounted
## Graphics quality levels (Settings): 0 Low, 1 Medium, 2 High.
## Low keeps older phones smooth; High turns on every effect.

static func level() -> int:
	var gs: Node = Engine.get_main_loop().root.get_node_or_null("/root/GameState")
	if gs == null:
		return 1
	return clampi(int(gs.settings.get("quality", 1)), 0, 2)


## Pick a value for the current level.
static func pick(low, med, high):
	return [low, med, high][level()]


static func shadows() -> bool:
	return level() >= 1


static func apply_viewport(vp: Viewport) -> void:
	vp.scaling_3d_scale = pick(0.7, 0.85, 1.0)
	vp.msaa_3d = Viewport.MSAA_DISABLED if level() < 2 else Viewport.MSAA_2X
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED if level() == 0 else Viewport.SCREEN_SPACE_AA_FXAA
