extends Node
## Renders screenshots of the game for visual checks (needs a display / software GPU).
##   xvfb-run godot --path . res://tests/screenshots.tscn -- <out_dir>

var out_dir := "user://shots"


func _ready() -> void:
	GameState.persist = false
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	get_window().size = Vector2i(1920, 1080)
	await _menu()
	await _scenario("gate_cockpit", {"mode": "lesson", "id": "L2_start"}, "COCKPIT", func(f): f.ui.open_panel("overhead"))
	await _scenario("taxi_wide", {"mode": "lesson", "id": "L3_taxi"}, "WIDE", func(f): f.sys.taxi_lights = true)
	await _scenario("runway_cockpit", {"mode": "free", "id": "free", "start": "runway"}, "COCKPIT", func(f): pass)
	await _scenario("approach_cockpit", {"mode": "lesson", "id": "L6_approach"}, "COCKPIT", func(f): pass)
	await _scenario("final_cockpit", {"mode": "lesson", "id": "L7_landing"}, "COCKPIT", func(f): pass, 2.0)
	await _scenario("final_orbit", {"mode": "lesson", "id": "L7_landing"}, "ORBIT", func(f): pass)
	await _scenario("climb_top", {"mode": "lesson", "id": "L5_cruise"}, "TOP", func(f): f.ui.open_panel("fcu"))
	await _scenario("night_mission", {"mode": "mission", "id": "M4_night"}, "WIDE", func(f): f.lesson_next())
	await _scenario("pedestal", {"mode": "lesson", "id": "L2_start"}, "COCKPIT", func(f): f.ui.open_panel("pedestal"))
	await _scenario("checklist", {"mode": "mission", "id": "M1_first_revenue"}, "COCKPIT", func(f): f.lesson_next(); f.ui.open_panel("checklist"))
	await _scenario("debrief", {"mode": "lesson", "id": "L7_landing"}, "WIDE", func(f):
		f.monitor.penalize("x", "Firm landing (-412 fpm)", 12)
		f.monitor.landing = {"fpm": -412.0, "rating": "Hard", "centerline_m": 2.1, "distance_m": 420.0, "ias_kt": 128.0}
		f.lesson.done = true
		f.finish_flight(true))
	get_tree().quit()


func _menu() -> void:
	var m: Node = load("res://scenes/main_menu.tscn").instantiate()
	add_child(m)
	await _frames(20)
	m.show_lessons()
	await _frames(10)
	_save("menu_lessons")
	m.show_missions()
	await _frames(10)
	_save("menu_missions")
	m.queue_free()
	await _frames(2)


func _scenario(name: String, session: Dictionary, cam: String, setup: Callable, sim_seconds := 1.0) -> void:
	GameState.session = session
	var f: Node = load("res://scenes/flight.tscn").instantiate()
	add_child(f)
	await _frames(3)
	f.audio.enabled = false
	f.audio.voice_enabled = false
	f.camera.set_mode(cam)
	setup.call(f)
	await _frames(int(sim_seconds * 60))
	_save(name)
	f.queue_free()
	get_tree().paused = false
	await _frames(3)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	var img := get_viewport().get_texture().get_image()
	img.save_png(out_dir.path_join(name + ".png"))
	print("saved ", name)
