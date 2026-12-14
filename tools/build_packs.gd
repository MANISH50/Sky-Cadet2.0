extends SceneTree
## Builds the downloadable art packs from the imported files under res://dlc/<id>/.
##
##   godot --headless --path . -s res://tools/build_packs.gd -- --variant hd --out export/packs
##   options: --pack core (default: every dlc/<id>/ with a pack.json), --flavour etc2|s3tc
##
## Run it after the art is imported (tools/import_art.sh). For every imported file (textures,
## models) the pack gets the imported copy for one texture flavour (etc2 = phones, the
## default; s3tc = desktops) and a small remap file that points at it, so the game loads
## res://dlc/<id>/... exactly as in the editor. It also gets dlc/<id>/pack.json and
## dlc/<id>/pack_index.json (every file and its uid; Packs registers the uids on mounting).
## Packs carry no code: scripts, native libraries and scenes with scripts are refused.
## Writes <out>/<id>-<variant>-v<version>.pck and <out>/<id>-<variant>.json (size, SHA-256).

const CODE_EXT := ["gd", "gdc", "cs", "gdextension", "so", "dll", "dylib", "jar", "dex", "aar", "wasm", "js", "py"]
const SKIP_EXT := ["import", "hold", "md5", "tmp", "blend", "blend1"]

var out_dir := "export/packs"
var variant := "hd"
var flavour := "etc2"
var only := ""
var errors: PackedStringArray = []


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	for i in a.size():
		match a[i]:
			"--out": out_dir = a[i + 1]
			"--variant": variant = a[i + 1]
			"--flavour": flavour = a[i + 1]
			"--pack": only = a[i + 1]
	if not out_dir.is_absolute_path():
		out_dir = ProjectSettings.globalize_path("res://").path_join(out_dir)
	DirAccess.make_dir_recursive_absolute(out_dir)
	var ids: PackedStringArray = []
	var d := DirAccess.open("res://dlc")
	if d != null:
		for sub in d.get_directories():
			if (only == "" or sub == only) and FileAccess.file_exists("res://dlc/%s/pack.json" % sub):
				ids.append(sub)
	if ids.is_empty():
		printerr("build_packs: no packs found under res://dlc (need dlc/<id>/pack.json)")
		quit(1)
		return
	for id in ids:
		_build(id)
	if errors.size() > 0:
		for e in errors:
			printerr("build_packs: ", e)
		quit(1)
		return
	quit(0)


func _build(id: String) -> void:
	var root := "res://dlc/%s/" % id
	var meta = JSON.parse_string(FileAccess.get_file_as_string(root + "pack.json"))
	if not (meta is Dictionary) or str(meta.get("id", "")) != id:
		errors.append("%s/pack.json must be a JSON object with \"id\": \"%s\"" % [root, id])
		return
	var version := int(meta.get("version", 1))
	var tmp := "user://packbuild/%s-%s/" % [id, variant]
	DirAccess.make_dir_recursive_absolute(tmp)
	var entries: Array = []      # [pck path, source file]
	var index: Array = []        # {path, uid, type}
	var files := _walk(root)
	for f in files:
		var ext := f.get_extension().to_lower()
		if ext in CODE_EXT:
			errors.append("%s is code: packs may only carry art and data" % f)
			continue
		if ext in SKIP_EXT or f.get_file() in ["pack.json", "pack_index.json", ".gdignore"]:
			continue
		if FileAccess.file_exists(f + ".import"):
			_add_imported(f, tmp, entries, index)
		elif ext in ["json", "txt", "csv", "ogg", "wav", "mp3"]:
			entries.append([f, f])
			index.append({"path": f, "type": "file"})
		# Other source files (.png/.gltf/.bin without an import) are build inputs only.
	if errors.size() > 0:
		return
	var idx := {"id": id, "version": version, "variant": variant, "flavour": flavour, "files": index}
	var idx_path := tmp + "pack_index.json"
	var fi := FileAccess.open(idx_path, FileAccess.WRITE)
	fi.store_string(JSON.stringify(idx, " ", false) + "\n")
	fi.close()
	entries.append([root + "pack_index.json", idx_path])
	entries.append([root + "pack.json", root + "pack.json"])
	var name := "%s-%s-v%d.pck" % [id, variant, version]
	var out := out_dir.path_join(name)
	var pk := PCKPacker.new()
	if pk.pck_start(out) != OK:
		errors.append("cannot write " + out)
		return
	var seen := {}
	for e in entries:
		if seen.has(e[0]):
			continue
		seen[e[0]] = true
		var src := ProjectSettings.globalize_path(e[1])
		if pk.add_file(e[0], src) != OK:
			errors.append("cannot add %s (from %s)" % [e[0], src])
	pk.flush(false)
	var size := FileAccess.open(out, FileAccess.READ).get_length()
	var rec := {
		"id": id, "variant": variant, "version": version, "file": name, "bytes": size,
		"sha256": FileAccess.get_sha256(out), "files": seen.size(),
		"title": str(meta.get("title", id)), "about": str(meta.get("about", "")),
		"full": bool(meta.get("full", false)), "min_app": int(meta.get("min_app", 1)),
	}
	var fj := FileAccess.open(out_dir.path_join("%s-%s.json" % [id, variant]), FileAccess.WRITE)
	fj.store_string(JSON.stringify(rec, " ", false) + "\n")
	fj.close()
	print("pack %s: %d files, %.1f MB, sha256 %s" % [name, seen.size(), size / 1048576.0, rec.sha256.substr(0, 12)])


## An imported file: its imported copy for our flavour, and a remap that points at it.
func _add_imported(src: String, tmp: String, entries: Array, index: Array) -> void:
	var cf := ConfigFile.new()
	if cf.load(src + ".import") != OK:
		errors.append("cannot read %s.import" % src)
		return
	var path := str(cf.get_value("remap", "path." + flavour, cf.get_value("remap", "path", "")))
	if path == "":
		if cf.has_section_key("remap", "path.s3tc") or cf.has_section_key("remap", "path.etc2"):
			errors.append("%s has no %s texture (import it with that format enabled)" % [src, flavour])
		else:
			errors.append("%s has not been imported (run tools/import_art.sh)" % src)
		return
	if not FileAccess.file_exists(path):
		errors.append("%s: imported file %s is missing (run tools/import_art.sh)" % [src, path])
		return
	var type := str(cf.get_value("remap", "type", ""))
	var uid := str(cf.get_value("remap", "uid", ""))
	if type == "PackedScene" and not _scene_is_clean(src):
		return
	var text := "[remap]\n\nimporter=\"%s\"\ntype=\"%s\"\n" % [cf.get_value("remap", "importer", ""), type]
	if uid != "":
		text += "uid=\"%s\"\n" % uid
	text += "path=\"%s\"\n" % path
	var remap := tmp + "%d.import" % entries.size()
	var f := FileAccess.open(remap, FileAccess.WRITE)
	f.store_string(text)
	f.close()
	entries.append([src + ".import", remap])
	entries.append([path, path])
	index.append({"path": src, "uid": uid, "type": type})
	# Everything the resource uses must be in this pack or in the app itself.
	for dep in ResourceLoader.get_dependencies(src):
		var dp: String = dep.get_slice("::", dep.get_slice_count("::") - 1)
		if dp.begins_with("uid://"):
			dp = ResourceUID.get_id_path(ResourceUID.text_to_id(dp)) if ResourceUID.has_id(ResourceUID.text_to_id(dp)) else dp
		if dp.begins_with("res://dlc/") and not dp.begins_with("res://dlc/" + src.get_slice("/", 3) + "/"):
			errors.append("%s uses %s from another pack" % [src, dp])


func _scene_is_clean(src: String) -> bool:
	var ps := load(src) as PackedScene
	if ps == null:
		errors.append("%s does not load" % src)
		return false
	var st := ps.get_state()
	for i in st.get_node_count():
		for j in st.get_node_property_count(i):
			var v = st.get_node_property_value(i, j)
			if v is Script:
				errors.append("%s has a script on node %s: packs may not carry code" % [src, st.get_node_name(i)])
				return false
	return true


func _walk(dir: String) -> PackedStringArray:
	var out: PackedStringArray = []
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		out.append(dir + f)
	for sub in d.get_directories():
		if not sub.begins_with("."):
			out.append_array(_walk(dir + sub + "/"))
	out.sort()
	return out
