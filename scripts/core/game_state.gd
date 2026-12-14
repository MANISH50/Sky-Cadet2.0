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
	"challenges": {},   # id -> best stars
	"badges": {},       # id -> date earned
	"daily_done": "",   # date of the last completed daily challenge
	"reviews": {},      # id -> best after-flight review score
	"full_pilot": false, # the Full Pilot unlock was bought (checked again with Google Play at start)
}
var settings := {
	"voice": true,
	"sound": true,
	"engine_sound": 0,          # 0 Simple, 1 Louder (higher, broader, speaker-safe)
	"head_motion": 1,           # 0 off, 1 normal, 2 strong: the pilot's body moves with the plane
	"glance_return": 1,         # 0 stay, 1 the view drifts back to the front after looking around
	"panel_light": 2,           # 0 night, 1 dim, 2 full: brightness of the instrument panel
	"left_hand": 0,             # 1 = stick on the right, thrust on the left (left-handed)
	"landing_guide": true,      # landing guide card on every approach (passenger and free flights)
	"crew_checklists": 1,       # 1 = the first officer can read the checklists with you
	"traffic": 1,               # 0 none, 1 less, 2 high (planes queue to take off and land)
	"invert_pitch": false,     # false = drag down to pull back (like a real stick)
	"sensitivity": 1.0,
	"auto_trim": true,
	"steady_stick": true,
	"easy_stick": true,         # Beginner: stick position = climb rate and bank (centre = hold height, wings level)
	"speed_helper": true,       # Beginner/Normal: autothrust looks after the speed after takeoff
	"aircraft": "SC-320",       # chosen plane (data/aircraft.json)
	"unlock_all_planes": false, # skip the plane unlock rules
	"surprises": false,
	"free_airport": "SKC",      # free flight: where to start
	"free_time": "day",         # day, sunset, night
	"free_weather": "clear",    # clear, rain, low_cloud, crosswind         # passenger flights: a random go-around or engine failure
	"show_guidance": true,      # green taxi chevrons
	"flight_guidance": true,    # flight director bars + sky-path hoops
	"assist": 0,                # 0 Beginner, 1 Normal, 2 Pro
	"quality": -1,              # 0 Lite, 1 Medium, 2 High, 3 Ultra; -1 = not chosen yet (Graphics guesses)
	"art_variant": "",          # downloaded art: "" automatic, "sd" Standard, "hd" HD
	"fps60": true,              # frame cap: 60 (true) or 30 frames per second
	"haptics": true,
	"coach": true,              # step-by-step help in every mode
	"hand_hints": true,         # animated hand shows what to press
	"hint_delay": 2.0,          # seconds of hesitation before the hand appears
	"traffic_labels": true,     # name + distance tags on other aircraft and vehicles
}
const ASSIST_NAMES := ["Beginner", "Normal", "Pro"]
const QUALITY_NAMES := ["Lite", "Medium", "High", "Ultra"]
const BADGES := {
	"first_solo": {"title": "First Solo", "desc": "Land any flight by yourself."},
	"first_pax": {"title": "Revenue Pilot", "desc": "Complete a passenger flight."},
	"landings_10": {"title": "Ten Landings", "desc": "Log 10 landings."},
	"butter": {"title": "Butter!", "desc": "Touch down softer than 100 ft/min."},
	"perfect": {"title": "By the Book", "desc": "Finish a passenger flight with zero examiner notes."},
	"graduate": {"title": "Graduate", "desc": "Complete all Flight School lessons."},
	"honours": {"title": "Honours Graduate", "desc": "3 stars in every lesson."},
	"night_owl": {"title": "Night Owl", "desc": "Land at night."},
	"engine_out": {"title": "Cool Under Pressure", "desc": "Survive an engine failure and land or reach safe altitude."},
	"crosswind": {"title": "Crosswind Ace", "desc": "Win the crosswind landing challenge."},
	"no_rewind": {"title": "No Second Chances", "desc": "Complete a passenger flight without rewinding."},
	"daily": {"title": "Daily Flyer", "desc": "Complete a daily challenge."},
	"captain": {"title": "Four Stripes", "desc": "Reach the rank of Captain."},
}
var session := {}
var persist := true   # tests switch this off so they never touch the player's save
var lessons: Array = []
var missions: Array = []
var challenges: Array = []
var aircraft_types := {}       # id -> spec (data/aircraft.json)
var aircraft_order: Array = []


func _ready() -> void:
	lessons = _load_json("res://data/lessons.json")
	missions = _load_json("res://data/missions.json")
	challenges = _load_json("res://data/challenges.json")
	_load_aircraft()
	load_progress()


func _load_json(path: String) -> Array:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("Missing data file " + path)
		return []
	var data = JSON.parse_string(f.get_as_text())
	return data if data is Array else []


func _load_aircraft() -> void:
	var f := FileAccess.open("res://data/aircraft.json", FileAccess.READ)
	if f == null:
		push_error("Missing data file aircraft.json")
		return
	var data = JSON.parse_string(f.get_as_text())
	if data is Dictionary:
		aircraft_types = data.get("types", {})
		aircraft_order = data.get("order", aircraft_types.keys())


## The spec of a plane (falls back to the SC-320).
func aircraft_spec(id: String = "") -> Dictionary:
	if aircraft_types.is_empty():
		_load_aircraft()
	if id == "":
		id = str(settings.get("aircraft", "SC-320"))
	return aircraft_types.get(id, aircraft_types.get("SC-320", {}))


## Planes unlock by rank: the Prop 72 and 320 are always open; the 190 and 350 need some
## passenger flights or lessons first (or the "Unlock all planes" setting).
func plane_unlocked(id: String) -> bool:
	var u: Dictionary = aircraft_spec(id).get("unlock", {})
	if u.is_empty() or settings.get("unlock_all_planes", false):
		return true
	if progress.missions.size() >= int(u.get("missions", 999)):
		return true
	if u.has("lesson") and progress.lessons.has(str(u.lesson)):
		return true
	if u.get("school", false):
		var all_done := true
		var any := false
		for l in lessons:
			if l.get("school", false):
				any = true
				if not progress.lessons.has(str(l.id)):
					all_done = false
		if any and all_done:
			return true
	return false


func plane_unlock_text(id: String) -> String:
	return str(aircraft_spec(id).get("unlock", {}).get("text", ""))


static func _read_json(path: String):
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	return JSON.parse_string(f.get_as_text())


func set_setting(key: String, value) -> void:
	settings[key] = value
	save_progress()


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


## Wipes all progress (stars, XP, hours, logbook, badges, reviews...) but keeps the Full Pilot purchase.
func reset_progress() -> void:
	for k in progress.keys():
		if k == "full_pilot":
			continue
		match typeof(progress[k]):
			TYPE_DICTIONARY: progress[k] = {}
			TYPE_ARRAY: progress[k] = []
			TYPE_INT: progress[k] = 0
			TYPE_FLOAT: progress[k] = 0.0
			TYPE_STRING: progress[k] = ""
			TYPE_BOOL: progress[k] = false
	save_progress()


func challenge_by_id(id: String) -> Dictionary:
	for c in challenges:
		if c.id == id:
			return c
	return {}


## Today's daily challenge: a challenge picked by date with date-seeded weather.
func daily_challenge() -> Dictionary:
	var d := Time.get_date_dict_from_system()
	var seed_val := int(d.year) * 400 + int(d.month) * 32 + int(d.day)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var base: Dictionary = challenges[seed_val % challenges.size()].duplicate(true)
	base["daily"] = true
	base["title"] = "Daily: " + str(base.title)
	if not base.has("wind_from"):
		base["wind_from"] = rng.randi_range(40, 140)
		base["wind_kt"] = rng.randi_range(4, 18)
	# Date-seeded weather only where the challenge doesn't set its own (night, low cloud...).
	var t_pick: float = [8.0, 12.0, 16.5, 19.0, 22.0][rng.randi_range(0, 4)]
	var g_pick := rng.randi_range(0, 8)
	if not base.has("time_h"):
		base["time_h"] = t_pick
	if not base.has("gust_kt"):
		base["gust_kt"] = g_pick
	return base


func award_badge(id: String) -> bool:
	if not BADGES.has(id) or progress.badges.has(id):
		return false
	progress.badges[id] = Time.get_date_string_from_system()
	save_progress()
	return true


func lesson_unlocked(index: int) -> bool:
	if index == 0 or progress.lessons.has(lessons[index].id):
		return true
	if progress.lessons.has(lessons[index - 1].id):
		return true
	# Flying School lessons open together once the Takeoff lesson is done; the main course
	# lessons need the previous main lesson (the school lessons in between are optional).
	if lessons[index].get("school", false):
		return progress.lessons.has("L4_takeoff")
	for j in range(index - 1, -1, -1):
		if not lessons[j].get("school", false):
			return progress.lessons.has(lessons[j].id)
	return false


func mission_unlocked(index: int) -> bool:
	if index == 0:
		return true
	if missions[index].get("extra", false):
		return progress.missions.has(missions[0].id) or settings.get("unlock_all_planes", false)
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


func record_review(id: String, score: int) -> void:
	if id == "":
		return
	if not progress.has("reviews") or not progress.reviews is Dictionary:
		progress["reviews"] = {}
	progress.reviews[id] = maxi(int(progress.reviews.get(id, 0)), score)
	save_progress()


func best_review(id: String) -> int:
	return int(progress.get("reviews", {}).get(id, -1))


func record_result(kind: String, id: String, stars: int, xp: int, flight_seconds: float, landed: bool, landing_fpm: float) -> void:
	var table: Dictionary = progress.lessons
	if kind == "mission":
		table = progress.missions
	elif kind == "challenge":
		table = progress.challenges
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


# ===================================================================== Full Pilot (free / paid)
## The free part of the game: the first four main lessons, the first passenger flight, the
## daily challenge and free flight in the Cadet 320 by day in clear weather. Everything else
## comes with the one-time Full Pilot unlock (Google Play in-app purchase, see store.gd).
const FREE_LESSONS := ["L1_cockpit", "L2_start", "L3_taxi", "L4_takeoff"]
const FREE_MISSIONS := ["M1_first_revenue"]
const FREE_PLANES := ["SC-320"]
const FREE_TIMES := ["day"]
const FREE_WEATHER := ["clear"]
var open_shop := false   # the main menu opens the Full Pilot page when it appears

var full_pilot: bool:
	get: return bool(progress.get("full_pilot", false))


func set_full_pilot(on: bool) -> void:
	if full_pilot == on:
		return
	progress["full_pilot"] = on
	save_progress()


## Is this content behind the Full Pilot unlock? kind: lesson, mission, challenge, plane, time, weather.
func premium_locked(kind: String, id: String) -> bool:
	if full_pilot:
		return false
	match kind:
		"lesson": return not FREE_LESSONS.has(id)
		"mission": return not FREE_MISSIONS.has(id)
		"challenge": return true          # the daily challenge stays free (start_challenge)
		"plane": return not FREE_PLANES.has(id)
		"time": return not FREE_TIMES.has(id)
		"weather": return not FREE_WEATHER.has(id)
	return false


func _to_shop() -> void:
	open_shop = true
	go_to_menu()


## Free players fly the free plane (a plane picked before may now be locked).
func _free_plane() -> void:
	if premium_locked("plane", str(settings.get("aircraft", "SC-320"))):
		settings["aircraft"] = FREE_PLANES[0]


func start_lesson(id: String) -> void:
	if premium_locked("lesson", id):
		_to_shop()
		return
	_free_plane()
	session = {"mode": "lesson", "id": id}
	get_tree().change_scene_to_file("res://scenes/flight.tscn")


func start_mission(id: String) -> void:
	if premium_locked("mission", id):
		_to_shop()
		return
	_free_plane()
	session = {"mode": "mission", "id": id}
	get_tree().change_scene_to_file("res://scenes/flight.tscn")


func start_challenge(id: String, daily := false) -> void:
	if not daily and premium_locked("challenge", id):
		_to_shop()
		return
	_free_plane()
	session = {"mode": "challenge", "id": id, "daily": daily}
	get_tree().change_scene_to_file("res://scenes/flight.tscn")


func start_free_flight(start: String) -> void:
	_free_plane()
	if premium_locked("time", str(settings.get("free_time", "day"))):
		settings["free_time"] = FREE_TIMES[0]
	if premium_locked("weather", str(settings.get("free_weather", "clear"))):
		settings["free_weather"] = FREE_WEATHER[0]
	if str(settings.get("free_airport", "SKC")) == "GUL" and str(settings.get("aircraft", "SC-320")) in ["SC-320", "SC-350"]:
		settings["free_airport"] = "SKC"   # the island runway is too short for the big jets
	session = {"mode": "free", "id": "free", "start": start, "airport": str(settings.get("free_airport", "SKC")),
		"time": str(settings.get("free_time", "day")), "weather": str(settings.get("free_weather", "clear"))}
	get_tree().change_scene_to_file("res://scenes/flight.tscn")


func go_to_menu() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
