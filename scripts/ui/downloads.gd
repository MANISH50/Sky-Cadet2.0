class_name DownloadsPanel
## Forked from RotorCadet (MANISH50/Helicopter-Stimulator) scripts/ui/downloads.gd.
extends VBoxContainer
## The Downloads screen: every pack on the download list with its size, what is on the
## phone, and buttons to download, update or remove. Standard or HD art can be chosen.

var _list: VBoxContainer
var _footer: Label
var _status: Label
var _rows := {}               # id -> {bar, state, button, remove}


func _ready() -> void:
	add_theme_constant_override("separation", 18)
	var art := UiTheme.hbox(12)
	art.add_child(UiTheme.label("Art quality:", 24, UiTheme.SOFT, false))
	for v in [["", "AUTO"], ["sd", "STANDARD"], ["hd", "HD"]]:
		var b := UiTheme.button(v[1], _set_variant.bind(v[0]), 150, 22)
		b.toggle_mode = true
		b.button_pressed = str(GameState.settings.get("art_variant", "")) == v[0]
		b.name = "Variant_" + (v[0] if v[0] != "" else "auto")
		art.add_child(b)
	add_child(art)
	_status = UiTheme.label("", 22, UiTheme.SOFT)
	add_child(_status)
	_list = UiTheme.vbox(14)
	add_child(_list)
	_footer = UiTheme.label("", 20, UiTheme.SOFT)
	add_child(_footer)
	Packs.manifest_changed.connect(_rebuild)
	Packs.pack_progress.connect(_on_progress)
	Packs.pack_done.connect(_on_done)
	Packs.refresh_manifest()
	_rebuild()


func _exit_tree() -> void:
	if Packs.manifest_changed.is_connected(_rebuild):
		Packs.manifest_changed.disconnect(_rebuild)
		Packs.pack_progress.disconnect(_on_progress)
		Packs.pack_done.disconnect(_on_done)


func _set_variant(v: String) -> void:
	GameState.set_setting("art_variant", v)
	for c in get_children():
		if c is HBoxContainer:
			for b in c.get_children():
				if b is Button:
					b.button_pressed = b.name == "Variant_" + (v if v != "" else "auto")
	_rebuild()


func _rebuild() -> void:
	for c in _list.get_children():
		c.queue_free()
	_rows.clear()
	match Packs.manifest_status:
		"loading":
			_status.text = "Checking the download list..."
		"offline":
			_status.text = "Can't reach the download server. Check the internet connection; packs already on the phone still work."
		_:
			_status.text = ""
	var items := Packs.list()
	if items.is_empty() and Packs.manifest_status != "loading":
		_list.add_child(UiTheme.label("No packs on the list yet.", 24, UiTheme.SOFT))
	for d in items:
		_list.add_child(_row(d))
	_footer.text = "On this phone: %s of packs · %s free · Server: GitHub Releases (%s)" % [
		Packs.size_text(Packs.installed_bytes()), Packs.size_text(maxi(Packs.free_space(), 0)), Packs.channel]


func _row(d: Dictionary) -> Control:
	var card := UiTheme.card()
	var v := UiTheme.vbox(10)
	card.add_child(v)
	var top := UiTheme.hbox(16)
	var title := UiTheme.label(str(d.title), 30, UiTheme.INK, false)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	var sizes: Dictionary = d.sizes
	var size_txt := ""
	if sizes.sd > 0:
		size_txt += "Standard %s" % Packs.size_text(sizes.sd)
	if sizes.hd > 0:
		size_txt += ("  ·  " if size_txt != "" else "") + "HD %s" % Packs.size_text(sizes.hd)
	top.add_child(UiTheme.label(size_txt, 20, UiTheme.SOFT, false))
	v.add_child(top)
	if str(d.about) != "":
		v.add_child(UiTheme.label(str(d.about), 22, UiTheme.SOFT))
	var st := UiTheme.label(_state_text(d), 22, UiTheme.GOOD if d.state in ["installed"] else UiTheme.SOFT)
	v.add_child(st)
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(0, 26)
	bar.visible = d.state == "downloading"
	bar.max_value = 1.0
	bar.step = 0.001
	v.add_child(bar)
	var btns := UiTheme.hbox(12)
	var main := UiTheme.button("", Callable(), 260, 24)
	main.pressed.connect(_main_action.bind(str(d.id)))
	match str(d.state):
		"remote":
			main.text = "DOWNLOAD %s" % Packs.size_text(int(d.bytes))
			main.disabled = bool(d.too_new) or int(d.bytes) <= 0
		"update":
			main.text = "UPDATE %s" % Packs.size_text(int(d.bytes))
		"downloading", "queued":
			main.text = "CANCEL"
		_:
			main.visible = false
	if d.state == "installed" and d.installed_variant != "" and d.installed_variant != d.variant and int(d.bytes) > 0:
		main.visible = true
		main.text = "GET %s %s" % ["HD" if d.variant == "hd" else "STANDARD", Packs.size_text(int(d.bytes))]
	btns.add_child(main)
	var rm := UiTheme.button("REMOVE", _remove.bind(str(d.id)), 200, 24)
	rm.visible = d.state in ["installed", "update", "restart"] and d.installed_version > 0
	btns.add_child(rm)
	v.add_child(btns)
	_rows[str(d.id)] = {"bar": bar, "state": st}
	return card


func _state_text(d: Dictionary) -> String:
	if bool(d.too_new):
		return "Needs a newer version of the app."
	match str(d.state):
		"installed":
			return "On this phone (%s, %s)." % ["HD" if d.installed_variant == "hd" else "Standard", Packs.size_text(int(d.installed_bytes))]
		"update":
			return "An update is ready to download."
		"downloading":
			return "Downloading..."
		"queued":
			return "Waiting for the other download to finish."
		"restart":
			return "Ready: used from the next start of the app."
	return "Not on this phone yet."


func _main_action(id: String) -> void:
	var d := Packs.info(id)
	if d.state in ["downloading", "queued"]:
		Packs.cancel()
		_rebuild()
		return
	var msg := Packs.download(id)
	if msg != "":
		_status.text = msg
	_rebuild()


func _remove(id: String) -> void:
	_status.text = Packs.remove(id)
	_rebuild()


func _on_progress(id: String, done: int, total: int) -> void:
	var r: Dictionary = _rows.get(id, {})
	if r.is_empty():
		return
	r.bar.visible = true
	r.bar.value = float(done) / maxf(float(total), 1.0)
	r.state.text = "Downloading: %s of %s" % [Packs.size_text(done), Packs.size_text(total)]


func _on_done(_id: String, ok: bool, message: String) -> void:
	_rebuild()
	_status.text = message
	_status.add_theme_color_override("font_color", UiTheme.GOOD if ok else UiTheme.WARN)
