extends SceneTree
## Forked from RotorCadet (MANISH50/Helicopter-Stimulator).
## Checks built packs the way a phone uses them: in a copy of the project with no dlc/
## folder, mount each pack and load every file its index lists (scenes are instanced).
##   PCKS=/abs/core-hd-v1.pck,... godot --headless --path <clean copy> -s res://tests/pack_check.gd
## Prints one "RESULT OK|FAIL | ..." line; exit code 1 on failure.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var packs = root.get_node("Packs")
	var bad: PackedStringArray = []
	var counts: PackedStringArray = []
	for p in OS.get_environment("PCKS").split(",", false):
		var id := p.get_file().get_slice("-", 0)
		if FileAccess.file_exists("res://dlc/%s/pack_index.json" % id):
			bad.append("%s: the project already has dlc/%s (use a clean copy)" % [p.get_file(), id])
			continue
		if not packs.mount_file(p, id):
			bad.append("%s: does not mount" % p.get_file())
			continue
		var idx = JSON.parse_string(FileAccess.get_file_as_string("res://dlc/%s/pack_index.json" % id))
		if not (idx is Dictionary):
			bad.append("%s: no pack_index.json" % p.get_file())
			continue
		var n := 0
		for f in idx.get("files", []):
			var path := str(f.path)
			if str(f.get("type", "")) == "file":
				if not FileAccess.file_exists(path):
					bad.append("%s: %s missing" % [p.get_file(), path])
				n += 1
				continue
			if not ResourceLoader.exists(path):
				bad.append("%s: %s not found" % [p.get_file(), path])
				continue
			var r := ResourceLoader.load(path)
			if r == null:
				bad.append("%s: %s does not load" % [p.get_file(), path])
				continue
			if r is PackedScene:
				var inst: Node = (r as PackedScene).instantiate()
				if inst == null:
					bad.append("%s: %s does not instance" % [p.get_file(), path])
				else:
					var meshes := inst.find_children("*", "MeshInstance3D", true, false).size()
					if meshes == 0:
						bad.append("%s: %s has no meshes" % [p.get_file(), path])
					inst.free()
			elif r is Texture2D and ((r as Texture2D).get_width() <= 0):
				bad.append("%s: %s is an empty texture" % [p.get_file(), path])
			n += 1
		counts.append("%s %d files" % [p.get_file(), n])
	if OS.get_environment("PCKS") == "":
		bad.append("set PCKS to the pack files to check")
	print("RESULT %s | %s%s" % ["OK" if bad.is_empty() else "FAIL", ", ".join(counts), "" if bad.is_empty() else " | " + "; ".join(bad)])
	quit(0 if bad.is_empty() else 1)
