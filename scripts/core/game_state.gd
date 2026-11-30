extends Node
## Autoload: player progress, settings, and the session the flight scene should start.

const SAVE_PATH := "user://progress.json"
const RANKS := [
	{"name": "Cadet", "xp": 0},
	{"name": "Second Officer", "xp": 400},
	{"name": "First Officer", "xp": 1200},
	{"name": "Senior First Officer", "xp": 2600},
	{"name": "Captain", "xp": 4500},
	{"name": "Training Captain", "xp": 8000},
]

var progress := {
	"lessons": {},      # id -> best stars
	"missions": {},     # id -> best stars
	"xp": 0,
	"flights": 0,
	"landings": 0,
	"hours": 0.0,
	"best_landing_fpm": 0.0,
	"logbook": [],
}
var settings := {
	"voice": true,
	"sound": true,
	"invert_pitch": false,     # false = drag down to pull back (like a real stick)
	"sensitivity": 1.0,
	"auto_trim": true,
	"show_guidance": true,
}
var session := {}
var persist := true   # tests switch this off so they never touch the player's save
var lessons: Array = []
var missions: Array = []


func _ready() -> void:
	lessons = _load_json("res://data/lessons.json")
	missions = _load_json("res://data/missions.json")
	load_progress()


func _load_json(path: String) -> Array:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("Missing data file " + path)
		return []
	var data = JSON.parse_string(f.get_as_text())
	return data if data is Array else []


func load_progress() -> void:
	if not persist:
		return
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	var data = JSON.parse_string(f.get_as_text())
	if data is Dictionary:
		for k in data.get("progress", {}):
			progress[k] = data.progress[k]
		for k in data.get("settings", {}):
			settings[k] = data.settings[k]


func save_progress() -> void:
	if not persist:
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"progress": progress, "settings": settings}, "  "))


func lesson_by_id(id: String) -> Dictionary:
	for l in lessons:
		if l.id == id:
			return l
	return {}


func mission_by_id(id: String) -> Dictionary:
	for m in missions:
		if m.id == id:
			return m
	return {}


func lesson_unlocked(index: int) -> bool:
	if index == 0:
		return true
	return progress.lessons.has(lessons[index - 1].id)


func mission_unlocked(index: int) -> bool:
	if index == 0:
		return true
	return progress.missions.has(missions[index - 1].id)


func rank_name() -> String:
	var name: String = RANKS[0].name
	for r in RANKS:
		if progress.xp >= r.xp:
			name = r.name
	return name


func next_rank_xp() -> int:
	for r in RANKS:
		if progress.xp < r.xp:
			return r.xp
	return progress.xp


func record_result(kind: String, id: String, stars: int, xp: int, flight_seconds: float, landed: bool, landing_fpm: float) -> void:
	var table: Dictionary = progress.lessons if kind == "lesson" else progress.missions
	if stars > 0:
		table[id] = maxi(int(table.get(id, 0)), stars)
	progress.xp += xp
	progress.hours += flight_seconds / 3600.0
	if kind == "mission":
		progress.flights += 1
	if landed:
		progress.landings += 1
		if progress.best_landing_fpm == 0.0 or absf(landing_fpm) < absf(progress.best_landing_fpm):
			progress.best_landing_fpm = landing_fpm
	var log: Array = progress.logbook
	log.push_front({"kind": kind, "id": id, "stars": stars, "xp": xp, "date": Time.get_date_string_from_system()})
	if log.size() > 30:
		log.resize(30)
	save_progress()


func start_lesson(id: String) -> void:
	session = {"mode": "lesson", "id": id}
	get_tree().change_scene_to_file("res://scenes/flight.tscn")


func start_mission(id: String) -> void:
	session = {"mode": "mission", "id": id}
	get_tree().change_scene_to_file("res://scenes/flight.tscn")


func start_free_flight(start: String) -> void:
	session = {"mode": "free", "id": "free", "start": start}
	get_tree().change_scene_to_file("res://scenes/flight.tscn")


func go_to_menu() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
