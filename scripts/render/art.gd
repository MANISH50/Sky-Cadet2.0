class_name Art
extends RefCounted
## Premium art from the downloaded packs (dlc/<pack>/...), with the built-in, code-drawn
## look as the fallback. Every loader returns null when the pack is missing, so callers
## keep their procedural builders for that case.


## Packs may only carry data: refuse a model that has any script attached.
static func no_scripts(n: Node) -> bool:
	if n.get_script() != null:
		return false
	for c in n.get_children():
		if not no_scripts(c):
			return false
	return true


## Off for tests that must compare with the built-in look (SC2_NO_ART=1 also turns it off).
static var enabled := true


static func available(path: String) -> bool:
	if not enabled or OS.get_environment("SC2_NO_ART") == "1":
		return false
	return path != "" and ResourceLoader.exists(path)


## A model scene from a pack, or null.
static func model(path: String) -> Node3D:
	if not available(path):
		return null
	var ps = load(path)
	if not (ps is PackedScene):
		return null
	var inst = ps.instantiate()
	if not (inst is Node3D) or not no_scripts(inst):
		if inst:
			inst.free()
		return null
	return inst


## A texture from a pack, or null.
static func texture(path: String) -> Texture2D:
	if not available(path):
		return null
	var t = load(path)
	return t if t is Texture2D else null


## Any resource from a pack (for example a Texture2DArray), or null.
static func resource(path: String) -> Resource:
	if not available(path):
		return null
	return load(path)


const GROUND_ALBEDO := "res://dlc/core/terrain/layers_albedo.png"
const GROUND_NRAH := "res://dlc/core/terrain/layers_nrah.png"
