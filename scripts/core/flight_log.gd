class_name FlightLog
extends RefCounted
## After-flight review: a sample every second (position, height, speed, climb, bank, phase,
## lane and glide-path errors) plus events, turned into per-phase scores and one tip.

const PHASE_NAMES := ["TAKEOFF", "CLIMB", "JOIN ROUTE", "CRUISE", "GO DOWN", "LINE UP", "GLIDE", "LAND", "SHUT DOWN"]   # SHUT DOWN is scored, never a sample phase
const MAX_SAMPLES := 3 * 3600      # about 3 hours at one sample per second

var samples: Array = []    # {t, x, z, alt, agl, ias, vs, bank, pitch, ph, xtk, gs, loc, over, slow, gnd}
var events: Array = []     # {t, x, z, alt, kind, text}
var _next_t := 0.0
var _pen_seen := 0
var _was_ground := true
var _ga := false
static var _tips := {}


func record(w, t: float) -> void:
	var fm: FlightModel = w.fm
	# Events: examiner notes, touchdowns, go-arounds.
	var pens: Array = w.monitor.penalties
	while _pen_seen < pens.size():
		add_event(w, t, "note", str(pens[_pen_seen].text))
		_pen_seen += 1
	if _was_ground and not fm.on_ground and w.monitor.took_off and samples.size() > 0:
		add_event(w, t, "liftoff", "Lift-off")
	if not _was_ground and fm.on_ground:
		add_event(w, t, "touchdown", "Touchdown")
	_was_ground = fm.on_ground
	if w.go_around_active and not _ga:
		add_event(w, t, "goaround", "Go-around")
	_ga = w.go_around_active
	if t < _next_t:
		return
	_next_t = t + 1.0
	var vs: Dictionary = fm.v_speeds()
	var s := {
		"t": t, "x": fm.pos.x, "z": fm.pos.z, "alt": fm.alt_ft, "agl": fm.agl_ft, "ias": fm.ias_kt,
		"vs": fm.vs_fpm, "bank": fm.roll_deg, "pitch": fm.pitch_deg, "ph": phase_index(w),
		"xtk": w.xtk_m, "gs": w.glide_state, "loc": float(w.ils.get("loc_deg", 0.0)) / 0.8 if not w.ils.is_empty() else 0.0,
		"over": fm.ias_kt > minf(fm.vmo_kt, fm.flap_limit_kt(fm.flaps_deg)) + 2.0,
		"slow": not fm.on_ground and fm.ias_kt < float(vs.vapp) - 15.0 and fm.agl_ft > 50.0,
		"gnd": fm.on_ground,
		# On the final approach course (not still turning in): only then do line-up and glide count.
		"fin": w.guidance != null and str(w.guidance.mode) == "APPROACH",
	}
	samples.append(s)
	if samples.size() > MAX_SAMPLES:
		samples.pop_front()


func add_event(w, t: float, kind: String, text: String) -> void:
	events.append({"t": t, "x": w.fm.pos.x, "z": w.fm.pos.z, "alt": w.fm.alt_ft, "kind": kind, "text": text})


## Rewind: forget everything after time t.
func trim(t: float) -> void:
	while not samples.is_empty() and float(samples[-1].t) > t:
		samples.pop_back()
	while not events.is_empty() and float(events[-1].t) > t:
		events.pop_back()
	_next_t = t


## Phase of flight for the review (missions use the phase card; lessons and free flight guess).
static func phase_index(w) -> int:
	var pg: Dictionary = w.phase_goal()
	if not pg.is_empty():
		return int(pg.idx)
	var fm: FlightModel = w.fm
	if fm.on_ground:
		return 0 if not w.monitor.took_off else 7
	if w.guidance.mode == "APPROACH":
		return 6 if fm.agl_ft < 2500.0 else 5
	if fm.agl_ft < 1500.0 and fm.vs_fpm > 300.0 and not w.landing_phase:
		return 0
	if fm.vs_fpm > 400.0:
		return 1
	if fm.vs_fpm < -400.0:
		return 4
	return 3


## Per-phase scores 0..100 with the worst measure of each phase:
## [{idx, name, score, n, worst}] for the phases that were flown.
func phase_scores(w = null) -> Array:
	var acc := {}
	for s in samples:
		var ph := int(s.ph)
		if not acc.has(ph):
			acc[ph] = {"n": 0, "lane": [0, 0], "speed": [0, 0], "climb": [0, 0], "glide": [0, 0], "line": [0, 0]}
		var a: Dictionary = acc[ph]
		a.n += 1
		if bool(s.gnd):
			continue
		_add(a.speed, not s.over and not s.slow)
		_add(a.climb, absf(float(s.vs)) < 3500.0 and float(s.pitch) < 20.0 and absf(float(s.bank)) < 33.0)
		if ph in [2, 3] or (ph in [1, 4] and absf(float(s.xtk)) > 0.0):
			_add(a.lane, absf(float(s.xtk)) < 600.0)
		if ph in [5, 6] and int(s.gs) != 2 and bool(s.get("fin", true)):
			_add(a.glide, int(s.gs) == 0)
			_add(a.line, absf(float(s.loc)) < 1.0)
	var out := []
	for ph in range(8):   # flown phases (8 = SHUT DOWN is added below)
		if not acc.has(ph):
			continue
		var a: Dictionary = acc[ph]
		var total := 0.0
		var cnt := 0
		var worst := ""
		var worst_v := 2.0
		for k in ["lane", "speed", "climb", "glide", "line"]:
			var m: Array = a[k]
			if m[1] < 3:
				continue
			var v := float(m[0]) / float(m[1])
			total += v
			cnt += 1
			if v < worst_v:
				worst_v = v
				worst = k
		var score := int(round(100.0 * total / cnt)) if cnt > 0 else 100
		if ph == 7 and w != null and not w.monitor.landing.is_empty():
			var td := touchdown_score(w.monitor.landing)
			score = int(round((score + td.score) / 2.0)) if cnt > 0 else td.score
			if td.score < 80 and td.score < int(round(100.0 * worst_v)):
				worst = td.key
				worst_v = td.score / 100.0
		out.append({"idx": ph, "name": PHASE_NAMES[ph], "score": score, "n": int(a.n), "worst": worst if worst_v < 0.95 else ""})
	# Parking & shutdown at the gate.
	if w != null and w.has_method("shutdown_score"):
		var sd: Dictionary = w.shutdown_score()
		if not sd.is_empty():
			out.append({"idx": 8, "name": PHASE_NAMES[8], "score": int(sd.score), "n": 1, "worst": str(sd.worst)})
	return out


static func _add(m: Array, ok: bool) -> void:
	m[1] += 1
	if ok:
		m[0] += 1


static func touchdown_score(landing: Dictionary) -> Dictionary:
	var fpm := absf(float(landing.get("fpm", 0.0)))
	var cl := float(landing.get("centerline_m", 0.0))
	var sc := 100.0
	var key := "touchdown_hard"
	if fpm > 600.0:
		sc = 30.0
	elif fpm > 360.0:
		sc = 65.0
	elif fpm > 240.0:
		sc = 85.0
	var cl_pen := clampf((cl - 3.0) * 4.0, 0.0, 40.0)
	if cl_pen > 100.0 - sc:
		key = "touchdown_centre"
	sc -= cl_pen
	if not bool(landing.get("on_runway", true)):
		sc = 0.0
		key = "touchdown_centre"
	return {"score": int(clampf(sc, 0.0, 100.0)), "key": key}


## Average of the phase scores.
func overall(scores: Array) -> int:
	if scores.is_empty():
		return 0
	var t := 0.0
	for p in scores:
		t += float(p.score)
	return int(round(t / scores.size()))


## One tip for the weakest phase: {phase, key, text}.
func tip(scores: Array) -> Dictionary:
	var worst: Dictionary = {}
	for p in scores:
		if str(p.worst) != "" and (worst.is_empty() or int(p.score) < int(worst.score)):
			worst = p
	if worst.is_empty():
		return {"phase": "", "key": "great", "text": tips().get("great", "")}
	var key := "%s_%s" % [str(worst.name).to_lower().replace(" ", "_"), worst.worst]
	var text: String = tips().get(key, tips().get(str(worst.worst), ""))
	return {"phase": worst.name, "key": key, "text": text}


static func tips() -> Dictionary:
	if _tips.is_empty():
		var f := FileAccess.open("res://data/review.json", FileAccess.READ)
		if f:
			var d = JSON.parse_string(f.get_as_text())
			if d is Dictionary:
				_tips = d.get("tips", {})
	return _tips
