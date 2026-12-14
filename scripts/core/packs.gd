extends Node
## Forked from RotorCadet (MANISH50/Helicopter-Stimulator) scripts/core/packs.gd.
## Autoload "Packs": art and region packs live in the cloud (this repo's GitHub Releases)
## and download when the phone needs them, so the app itself stays small.
##
## - manifest.json on the release lists every pack, its versions (Standard "sd" and HD
##   "hd"), sizes and SHA-256 checksums;
## - downloads resume after a dropped connection (HTTP Range), are checked with SHA-256
##   and need enough free space first;
## - packs hold only textures, models, sounds and data, never code, and they are mounted
##   so they can never replace the app's own files;
## - Godot cannot unmount a pack: updates and removals of a pack that is in use take
##   effect at the next start.

signal manifest_changed
signal pack_progress(id: String, done: int, total: int)
signal pack_done(id: String, ok: bool, message: String)

const DEFAULT_DIR := "user://packs/"
const APP_PACK_FORMAT := 1
const MIN_FREE_EXTRA := 64 * 1024 * 1024

var root := DEFAULT_DIR          # where pack files, state.json and the manifest copy live
var config := {}
var base_url := ""
var channel := "dev"
var manifest := {}
var manifest_status := ""        # "", "loading", "ok", "offline"
var state := {"installed": {}, "pending": {}, "remove": []}
var mounted := {}                # id -> file mounted in this run
var job: PackJob = null
var _manifest_job: PackJob = null
var _queue: Array = []           # [id, variant]


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(root)
	var c = GameState._read_json("res://data/packs_config.json")
	config = c if c is Dictionary else {}
	channel = "dev" if OS.is_debug_build() else "stable"
	if OS.get_environment("SC2_PACK_CHANNEL") != "":
		channel = OS.get_environment("SC2_PACK_CHANNEL")
	base_url = str(config.get("base_url_" + channel, ""))
	if OS.get_environment("SC2_PACK_URL") != "":
		base_url = OS.get_environment("SC2_PACK_URL")
	if base_url != "" and not base_url.ends_with("/"):
		base_url += "/"
	_load_state()
	_apply_pending()
	_mount_installed()
	var cached = GameState._read_json(root + "manifest.json")
	if cached is Dictionary:
		manifest = cached


## Tests: keep pack files and state in another folder (nothing already mounted changes).
func use_root(path: String) -> void:
	root = path if path.ends_with("/") else path + "/"
	DirAccess.make_dir_recursive_absolute(root)
	state = {"installed": {}, "pending": {}, "remove": []}
	_queue.clear()
	job = null
	_manifest_job = null
	manifest = {}
	manifest_status = ""
	_load_state()


# ------------------------------------------------------------------ queries

func is_installed(id: String) -> bool:
	return mounted.has(id)


func busy() -> bool:
	return job != null


## Standard textures for Lite/Medium phones, HD for High/Ultra (unless the player chose).
func variant_for_level(level: int) -> String:
	var v := str(GameState.settings.get("art_variant", ""))
	if v == "sd" or v == "hd":
		return v
	return "hd" if level >= 2 else "sd"


func manifest_pack(id: String) -> Dictionary:
	for p in manifest.get("packs", []):
		if p is Dictionary and str(p.get("id", "")) == id:
			return p
	return {}


## A merged view for the Downloads screen.
func list() -> Array:
	var out: Array = []
	var ids: Array = []
	for p in manifest.get("packs", []):
		if p is Dictionary:
			ids.append(str(p.get("id", "")))
	for id in state.installed:
		if not ids.has(id):
			ids.append(id)
	for id in ids:
		out.append(info(id))
	return out


func info(id: String) -> Dictionary:
	var mp := manifest_pack(id)
	var inst: Dictionary = state.installed.get(id, {})
	var pend: Dictionary = state.pending.get(id, {})
	var want := variant_for_level(Graphics.level)
	var variants: Dictionary = mp.get("variants", {})
	var vv: Dictionary = variants.get(want, variants.get("sd", {}))
	var d := {
		"id": id,
		"title": str(mp.get("title", inst.get("title", id))),
		"about": str(mp.get("about", "")),
		"full": bool(mp.get("full", false)),
		"version": int(mp.get("version", 0)),
		"variant": want,
		"bytes": int(vv.get("bytes", 0)),
		"sizes": {"sd": int(variants.get("sd", {}).get("bytes", 0)), "hd": int(variants.get("hd", {}).get("bytes", 0))},
		"installed_version": int(inst.get("version", 0)),
		"installed_variant": str(inst.get("variant", "")),
		"installed_bytes": int(inst.get("bytes", 0)),
		"mounted": mounted.has(id),
		"pending": not pend.is_empty(),
		"removing": state.remove.has(str(inst.get("file", "#"))) or (inst.is_empty() and mounted.has(id)),
		"too_new": int(mp.get("min_app", 1)) > APP_PACK_FORMAT,
	}
	var s := "remote"
	if job != null and job.id == id:
		s = "downloading"
	elif _queued(id):
		s = "queued"
	elif d.pending:
		s = "restart"
	elif not inst.is_empty():
		s = "installed"
		if d.version > d.installed_version and d.version > 0:
			s = "update"
	elif mounted.has(id):
		s = "restart"
	d["state"] = s
	return d


func installed_bytes() -> int:
	var total := 0
	var dir := DirAccess.open(root)
	if dir == null:
		return 0
	for f in dir.get_files():
		if f.ends_with(".pck") or f.ends_with(".part"):
			var fa := FileAccess.open(root + f, FileAccess.READ)
			if fa:
				total += fa.get_length()
	return total


func free_space() -> int:
	var dir := DirAccess.open(root)
	return dir.get_space_left() if dir else -1


func _queued(id: String) -> bool:
	for q in _queue:
		if q[0] == id:
			return true
	return false


# ------------------------------------------------------------------ manifest

func refresh_manifest() -> void:
	if _manifest_job != null:
		return
	if base_url == "":
		manifest_status = "offline"
		manifest_changed.emit()
		return
	manifest_status = "loading"
	_manifest_job = PackJob.new()
	_manifest_job.id = "#manifest"
	_manifest_job.to_memory = true
	_manifest_job.start(base_url + "manifest.json?nocache=%d" % Time.get_unix_time_from_system())
	manifest_changed.emit()


func _manifest_finished(j: PackJob) -> void:
	_manifest_job = null
	if j.error == "":
		var d = JSON.parse_string(j.body.get_string_from_utf8())
		if d is Dictionary and d.has("packs"):
			manifest = d
			manifest_status = "ok"
			var f := FileAccess.open(root + "manifest.json", FileAccess.WRITE)
			if f:
				f.store_string(JSON.stringify(d))
			manifest_changed.emit()
			return
	manifest_status = "offline"
	manifest_changed.emit()


# ------------------------------------------------------------------ download / remove

## Starts (or queues) a download. Returns "" or a reason it cannot start.
func download(id: String, variant := "") -> String:
	var mp := manifest_pack(id)
	if mp.is_empty():
		return "This pack is not on the download list yet."
	if int(mp.get("min_app", 1)) > APP_PACK_FORMAT:
		return "This pack needs a newer version of the app."
	if variant == "":
		variant = variant_for_level(Graphics.level)
	var variants: Dictionary = mp.get("variants", {})
	if not variants.has(variant):
		variant = "sd" if variants.has("sd") else str(variants.keys()[0]) if variants.size() > 0 else ""
	if variant == "":
		return "This pack has no files."
	var v: Dictionary = variants[variant]
	var need := int(v.get("bytes", 0))
	var free := free_space()
	if free >= 0 and free < need + MIN_FREE_EXTRA:
		return "Not enough free space: this pack needs %s, the phone has %s free." % [size_text(need + MIN_FREE_EXTRA), size_text(free)]
	if job != null:
		if job.id != id and not _queued(id):
			_queue.append([id, variant])
		return ""
	job = PackJob.new()
	job.id = id
	job.variant = variant
	job.version = int(mp.get("version", 1))
	job.title = str(mp.get("title", id))
	job.expect_bytes = need
	job.expect_sha = str(v.get("sha256", "")).to_lower()
	job.path = root + str(v.get("file", "%s-%s.pck" % [id, variant]))
	job.start(base_url + str(v.get("file", "")))
	return ""


func cancel() -> void:
	if job:
		job.close()
		job = null
	_queue.clear()


func remove(id: String) -> String:
	var inst: Dictionary = state.installed.get(id, {})
	if inst.is_empty():
		return ""
	state.installed.erase(id)
	state.pending.erase(id)
	var file := str(inst.get("file", ""))
	var msg := "Removed."
	if mounted.has(id):
		state.remove.append(file)
		msg = "Removed: the space is freed at the next start."
	else:
		DirAccess.remove_absolute(root + file)
	_save_state()
	manifest_changed.emit()
	return msg


func _process(_dt: float) -> void:
	if _manifest_job:
		_manifest_job.poll()
		if _manifest_job.finished:
			_manifest_finished(_manifest_job)
	if job:
		job.poll()
		pack_progress.emit(job.id, job.done_bytes, maxi(job.total, job.expect_bytes))
		if job.finished:
			var j := job
			job = null
			_job_finished(j)
			if _queue.size() > 0 and job == null:
				var q: Array = _queue.pop_front()
				download(q[0], q[1])


func _job_finished(j: PackJob) -> void:
	if j.error != "":
		pack_done.emit(j.id, false, j.error)
		manifest_changed.emit()
		return
	var rec := {"version": j.version, "variant": j.variant, "file": j.path.get_file(), "bytes": j.done_bytes,
		"sha256": j.expect_sha, "title": j.title}
	var msg := "Installed."
	if mounted.has(j.id):
		state.pending[j.id] = rec
		msg = "Downloaded: it is used from the next start of the app."
	else:
		if not _mount(j.id, rec.file):
			DirAccess.remove_absolute(j.path)
			pack_done.emit(j.id, false, "The pack could not be opened. Please try again.")
			return
		state.installed[j.id] = rec
	_save_state()
	pack_done.emit(j.id, true, msg)
	manifest_changed.emit()


# ------------------------------------------------------------------ mounting

func _mount(id: String, file: String) -> bool:
	var path := root + file
	if not FileAccess.file_exists(path):
		return false
	if not mount_file(path, id):
		return false
	mounted[id] = file
	return true


## Mounts a pack file (never replacing the app's own files) and tells Godot the uids of the
## resources in it (from dlc/<id>/pack_index.json), so models find their textures by uid.
func mount_file(path: String, id: String) -> bool:
	if not ProjectSettings.load_resource_pack(path, false):
		return false
	var idx = GameState._read_json("res://dlc/%s/pack_index.json" % id)
	if idx is Dictionary:
		for f in idx.get("files", []):
			var u := str(f.get("uid", "")) if f is Dictionary else ""
			if not u.begins_with("uid://"):
				continue
			var n := ResourceUID.text_to_id(u)
			if n == ResourceUID.INVALID_ID:
				continue
			if ResourceUID.has_id(n):
				ResourceUID.set_id(n, str(f.path))
			else:
				ResourceUID.add_id(n, str(f.path))
	return true


func _mount_installed() -> void:
	for id in state.installed.keys():
		var rec: Dictionary = state.installed[id]
		if not _mount(id, str(rec.get("file", ""))):
			push_warning("Pack %s is missing or damaged; it can be downloaded again." % id)
			state.installed.erase(id)
	_save_state()


## Finishes what had to wait for a restart: removals and updates downloaded last time.
func _apply_pending() -> void:
	for f in state.remove:
		DirAccess.remove_absolute(root + str(f))
	state.remove = []
	for id in state.pending.keys():
		var rec: Dictionary = state.pending[id]
		var old: Dictionary = state.installed.get(id, {})
		if FileAccess.file_exists(root + str(rec.get("file", ""))):
			if not old.is_empty() and str(old.get("file", "")) != str(rec.get("file", "")):
				DirAccess.remove_absolute(root + str(old.get("file", "")))
			state.installed[id] = rec
	state.pending = {}
	# Leftover partial downloads of packs no longer wanted stay for resuming; files that no
	# record points to are cleared.
	var keep := {}
	for id in state.installed:
		keep[str(state.installed[id].get("file", ""))] = true
	var dir := DirAccess.open(root)
	if dir:
		for f in dir.get_files():
			if f.ends_with(".pck") and not keep.has(f):
				DirAccess.remove_absolute(root + f)
	_save_state()


func _load_state() -> void:
	var d = GameState._read_json(root + "state.json")
	if d is Dictionary:
		for k in ["installed", "pending"]:
			if d.get(k) is Dictionary:
				state[k] = d[k]
		if d.get("remove") is Array:
			state.remove = d.remove


func _save_state() -> void:
	var f := FileAccess.open(root + "state.json", FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(state, " "))


static func size_text(b: int) -> String:
	if b >= 1024 * 1024 * 1024:
		return "%.1f GB" % (b / 1073741824.0)
	if b >= 1024 * 1024:
		return "%d MB" % int(round(b / 1048576.0))
	return "%d KB" % maxi(1, int(round(b / 1024.0)))
