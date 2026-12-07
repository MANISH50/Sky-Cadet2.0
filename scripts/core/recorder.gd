class_name Recorder
extends RefCounted
## Flight recorder: full state snapshots twice a second (for REWIND) and a 30 Hz pose
## track of the last 90 seconds (for the instant landing replay).

const SNAP_INTERVAL := 0.5
const MAX_SNAPS := 360          # 3 minutes of rewind
const POSE_INTERVAL := 1.0 / 30.0
const MAX_POSES := 2700         # 90 s of replay

var snaps: Array = []
var poses: Array = []
var touchdown_pose_index := -1
var saved_landing: Array = []
var _td_gone := false
var rewinds_used := 0
var _snap_t := 0.0
var _pose_t := 0.0
var _time := 0.0


## Copies every script variable of an object, skipping objects/callables (references).
static func dump(obj: Object, skip: Array = []) -> Dictionary:
	var out := {}
	for p in obj.get_property_list():
		if not (p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		var n: String = p.name
		if n in skip:
			continue
		var v = obj.get(n)
		var t := typeof(v)
		if t == TYPE_OBJECT or t == TYPE_CALLABLE or t == TYPE_SIGNAL:
			continue
		if t == TYPE_ARRAY or t == TYPE_DICTIONARY:
			v = v.duplicate(true)
		out[n] = v
	return out


static func restore(obj: Object, data: Dictionary) -> void:
	for n in data:
		var v = data[n]
		if typeof(v) == TYPE_ARRAY or typeof(v) == TYPE_DICTIONARY:
			v = v.duplicate(true)
		obj.set(n, v)


func record(dt: float, w) -> void:
	_time += dt
	_snap_t += dt
	_pose_t += dt
	if _snap_t >= SNAP_INTERVAL:
		_snap_t = 0.0
		snaps.append(_snapshot(w))
		if snaps.size() > MAX_SNAPS:
			snaps.pop_front()
	if _pose_t >= POSE_INTERVAL:
		_pose_t = 0.0
		var fm: FlightModel = w.fm
		var sys: AircraftSystems = w.sys
		poses.append({
			"t": _time, "pos": fm.pos, "q": fm.basis.get_rotation_quaternion(), "flaps": fm.flaps_deg,
			"gear": fm.gear_pos, "spoilers": fm.spoilers, "ail": fm.aileron, "elev": fm.elevator,
			"rud": fm.rudder, "steer": fm.steer_angle, "ground": fm.on_ground, "rev": sys.reverse,
			"n1": [sys.engines[0].n1, sys.engines[1].n1], "ias": fm.ias_kt, "vs": fm.vs_fpm, "agl": fm.agl_ft,
			"lights": [sys.beacon, sys.strobe, sys.nav_lights, sys.landing_lights, sys.taxi_lights],
		})
		if poses.size() > MAX_POSES:
			poses.pop_front()
			if touchdown_pose_index >= 0:
				touchdown_pose_index -= 1
				if touchdown_pose_index < 0:
					_td_gone = true   # scrolled out (taxi-in): the saved clip keeps the landing
		if not _td_gone and (fm.touchdown_event or (touchdown_pose_index < 0 and fm.on_ground and w.landed)):
			if touchdown_pose_index < 0:
				touchdown_pose_index = poses.size() - 1
		# 12 s after touchdown: keep a copy of the landing, so taxi-in and shutdown
		# (several minutes) can't push it out of the 90 s track.
		if touchdown_pose_index >= 0 and saved_landing.is_empty() and poses.size() - 1 >= touchdown_pose_index + 360:
			saved_landing = landing_clip()


func _snapshot(w) -> Dictionary:
	return {
		"time": _time,
		"fm": dump(w.fm),
		"sys": dump(w.sys),
		"ap": dump(w.ap),
		"atc": dump(w.atc),
		"monitor": dump(w.monitor, ["penalties"]),
		"penalties": w.monitor.penalties.duplicate(true),
		"flight": {"landed": w.landed, "route_index": w.route_index, "_to_calls": w._to_calls.duplicate(),
			"_failure_done": w._failure_done, "_event_done": w._event_done, "pa_done": w.pa_done},
		"lesson": w.lesson.index if w.lesson else -1,
	}


func can_rewind() -> bool:
	return snaps.size() >= 2


## Restores the state from `seconds` ago. Returns false if there is no history.
func rewind(w, seconds: float, keep_penalties: bool) -> bool:
	if snaps.is_empty():
		return false
	var back := clampi(int(seconds / SNAP_INTERVAL), 1, snaps.size())
	var snap: Dictionary = snaps[snaps.size() - back]
	snaps.resize(snaps.size() - back + 1)
	restore(w.fm, snap.fm)
	restore(w.sys, snap.sys)
	restore(w.ap, snap.ap)
	restore(w.atc, snap.atc)
	restore(w.monitor, snap.monitor)
	if not keep_penalties:
		w.monitor.penalties = snap.penalties.duplicate(true)
	for k in snap.flight:
		w.set(k, snap.flight[k])
	if w.lesson and int(snap.lesson) >= 0 and int(snap.lesson) != w.lesson.index:
		w.lesson.jump_to(int(snap.lesson))
	# Drop the replay track after the rewind point.
	while not poses.is_empty() and float(poses[poses.size() - 1].t) > float(snap.time):
		poses.pop_back()
	if touchdown_pose_index >= poses.size():
		touchdown_pose_index = -1
	if not saved_landing.is_empty() and float(saved_landing[saved_landing.size() - 1].t) > float(snap.time):
		saved_landing = []   # rewound to before that landing
		_td_gone = false
	_time = snap.time
	rewinds_used += 1
	return true


## Poses around the landing: 40 s before touchdown to 12 s after.
func landing_clip() -> Array:
	if not saved_landing.is_empty():
		return saved_landing
	if touchdown_pose_index < 0 or poses.is_empty():
		return poses.slice(maxi(0, poses.size() - 900))
	var a := maxi(0, touchdown_pose_index - 1200)
	var b := mini(poses.size(), touchdown_pose_index + 360)
	return poses.slice(a, b)
