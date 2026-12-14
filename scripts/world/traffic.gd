class_name Traffic
extends Node3D
## Living airports: AI airliners landing and departing on runway 09 (sequenced around the
## player, with go-arounds and holds), apron service vehicles, and the pushback tug.

var w
var player_priority := false   # after the tower sent the player around once: the player lands next
var conflicts := true      # when true ATC holds the player for AI traffic (passenger flights)
var planes: Array = []
var vehicles: Array = []
var tug: Node3D
var _timers := {}
var _rng := RandomNumberGenerator.new()
var _callsign_n := 300
const AI_CALLSIGNS := ["Coastal", "Blue Gull", "Sunline", "Northair", "Islander"]
const LEVEL_NAMES := ["No traffic", "Less traffic", "High traffic"]
var level := 1               # 0 none, 1 less (a few planes), 2 high (planes queue to take off and land)
var player_ready_t := -1.0   # sim time the player reported ready for departure (-1 = not yet)
var _t := 0.0
var _seeded := false
const QUEUE_GAP := 70.0      # metres kept behind the plane ahead on the taxiway
const ARRIVAL_GAP := 7500.0  # metres between planes on final (high traffic)
const FINAL_GAP_BEHIND := 5000.0  # an AI arrival behind the player on final keeps at least this far back


class AIPlane:
	var visual: AircraftVisual
	var fm := FlightModel.new()
	var sys := AircraftSystems.new()
	var kind := "arrival"
	var phase := ""
	var airport: Airport
	var along := 0.0          # metres from the runway 09 threshold along the runway
	var cross := 0.0
	var height := 0.0         # metres above the runway
	var speed := 0.0          # m/s
	var heading := 90.0
	var pitch := 0.0
	var path: Array = []      # taxi points (airport-local)
	var wait := 0.0
	var callsign := ""
	var label: Label3D
	var type_id := "SC-320"
	var hold_since := -1.0    # sim time it reached the holding point
	var stopped := false      # waiting behind another plane
	var face_player_t := 0.0  # seconds stuck nose-to-nose with the player
	var radius := 17.0        # half the wingspan (collision size), metres


func setup(flight) -> void:
	w = flight
	_rng.seed = 42
	for code in w.world.airports:
		_timers[code + "_arr"] = 25.0 + _rng.randf() * 30.0
		_timers[code + "_dep"] = 70.0 + _rng.randf() * 40.0
	_build_vehicles()
	_build_tug()


func max_planes() -> int:
	match level:
		0: return 0
		2: return Quality.pick(5, 7, 9)
	return Quality.pick(1, 2, 3)


# ================================================================== queries for ATC / player
func _player_near(ap: Airport, radius: float) -> bool:
	return w.fm.pos.distance_to(ap.global_position) < radius


## True when an AI arrival is close in on final or rolling out at this airport.
func runway_busy_for_departure(code: String) -> bool:
	if not conflicts:
		return false
	for p in planes:
		if p.airport.code == code and p.kind == "arrival" and p.phase in ["final", "flare", "rollout"] and p.along > -7000.0:
			return true
	return false


## True when an AI aircraft is on (or lining up on) the runway.
func runway_occupied(code: String) -> bool:
	if not conflicts:
		return false
	for p in planes:
		if p.airport.code != code:
			continue
		if p.phase in ["flare", "rollout", "lineup"]:
			return true
		# A departing plane frees the runway once it is airborne.
		if p.phase == "takeoff" and p.height < 30.0:
			return true
	return false


## High traffic: an AI plane that was waiting at its holding point before the player called
## ready goes first ("number 2 for departure").
func departure_ahead(code: String) -> bool:
	if not conflicts:
		return false
	for p in planes:
		if p.airport.code == code and p.kind == "departure":
			if p.phase in ["lineup"] or (p.phase == "takeoff" and p.height < 30.0):
				return true
			if p.phase == "holding" and _goes_before_player(p):
				return true
	return false


func _goes_before_player(p: AIPlane) -> bool:
	return level == 2 and p.hold_since >= 0.0 and (player_ready_t < 0.0 or p.hold_since < player_ready_t)


## Planes to land and to take off before the player: {land, depart}.
func queue_ahead(code: String) -> Dictionary:
	var land := 0
	var dep := 0
	for p in planes:
		if p.airport.code != code:
			continue
		if p.kind == "arrival" and p.phase in ["final", "flare", "rollout"] and (p.phase != "final" or p.along > -9000.0):
			land += 1
		elif p.kind == "departure" and (p.phase == "lineup" or (p.phase == "takeoff" and p.height < 30.0) or (p.phase == "holding" and _goes_before_player(p))):
			dep += 1
	return {"land": land, "depart": dep}


func nearest_arrival_nm(code: String) -> float:
	var best := 99.0
	for p in planes:
		if p.airport.code == code and p.kind == "arrival" and p.phase == "final":
			best = minf(best, -p.along / 1852.0)
	return best


# ================================================================== update
## The player says "ready" at the holding point: a landing plane still far out goes around
## so the player goes first (keeps the wait short).
func player_ready(code: String) -> void:
	if player_ready_t < 0.0:
		player_ready_t = _t
	# High traffic: planes close in on final still land first; further out they wait.
	var limit := -9000.0 if level == 2 else -1000.0
	for p in planes.duplicate():
		if p.airport.code == code and p.kind == "arrival" and p.phase == "final" and p.along < limit:
			_radio(p.airport, "", p.airport.airport_name + " Tower: " + p.callsign + ", extend downwind, departure first.")
			_remove(p)


## Seconds until the runway is free for the player (0 when free).
func runway_free_eta(code: String) -> float:
	var eta := 0.0
	for p in planes:
		if p.airport.code != code:
			continue
		match p.phase:
			"final":
				if p.kind == "arrival" and p.along > -7000.0:
					eta = maxf(eta, -p.along / maxf(p.speed, 1.0) + 1500.0 / 42.0 + 2.0)
			"flare", "rollout":
				var to_exit := maxf(p.airport.runway_length / 2.0 - p.along, 0.0)
				eta = maxf(eta, to_exit / maxf((p.speed + 30.0) * 0.5, 30.0) + 2.0)
			"lineup":
				eta = maxf(eta, 30.0)
			"holding":
				if p.kind == "departure" and _goes_before_player(p):
					eta = maxf(eta, 40.0)
			"takeoff":
				if p.height < 30.0:
					eta = maxf(eta, maxf(3.0, (75.0 - p.speed) / 2.4))
	return eta


## Name of the aircraft the player is waiting for.
func debug_dump(code: String) -> String:
	var out := []
	for p in planes:
		if p.airport.code == code:
			out.append("%s %s %s along=%.0f h=%.0f spd=%.0f" % [p.callsign, p.kind, p.phase, p.along, p.height, p.speed])
	return " | ".join(out)


func blocking_name(code: String) -> String:
	for p in planes:
		if p.airport.code == code and p.phase in ["final", "flare", "rollout", "lineup", "takeoff"]:
			return p.callsign
	return "Another plane"


func update(dt: float) -> void:
	_t += dt
	if level == 0:
		for p in planes.duplicate():
			_remove(p)
	if level == 2 and not _seeded:
		_seeded = true
		_seed_queue(w.origin_ap)
	for code in w.world.airports:
		var ap: Airport = w.world.airports[code]
		if level == 0 or not _player_near(ap, 30000.0):
			continue
		# No new arrivals while the player waits at the holding point.
		if level == 1 and w.at_hold_point and w.origin.code == code and w.fm.on_ground and not w.monitor.took_off:
			_timers[code + "_arr"] = maxf(_timers[code + "_arr"], 30.0)
		_timers[code + "_arr"] -= dt
		_timers[code + "_dep"] -= dt
		if _timers[code + "_arr"] <= 0.0:
			_timers[code + "_arr"] = _rng.randf_range(160.0, 260.0) if level == 1 else _rng.randf_range(95.0, 140.0)
			if planes.size() < max_planes() and _arrival_slot_free(ap):
				_spawn_arrival(ap)
			elif level == 2:
				_timers[code + "_arr"] = 15.0
		if _timers[code + "_dep"] <= 0.0:
			_timers[code + "_dep"] = _rng.randf_range(200.0, 320.0) if level == 1 else _rng.randf_range(45.0, 75.0)
			if planes.size() < max_planes() and _departures_at(ap) < 3:
				_spawn_departure(ap)
	for p in planes.duplicate():
		_step_plane(p, dt)
		# Nose to nose with the player on a taxiway: the AI plane gives way (turns off and
		# clears the taxiway) so nobody is stuck.
		if p.face_player_t > 4.0 and p in planes:
			_radio(p.airport, "", p.airport.airport_name + " Ground: " + p.callsign + ", give way to the arriving traffic, hold clear.")
			_remove(p)
	for v in vehicles:
		_step_vehicle(v, dt)
	_label_t -= dt
	if _label_t <= 0.0:
		_label_t = 0.4
		_update_labels()


var _label_t := 0.0


## A tag that always faces the camera, keeps a readable size and shows through objects.
func _make_label(col: Color) -> Label3D:
	var l := Label3D.new()
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.fixed_size = true
	l.pixel_size = 0.0012
	l.font_size = 18
	l.outline_size = 4
	l.outline_modulate = Color(0, 0, 0, 0.7)
	l.modulate = col
	l.no_depth_test = true
	l.render_priority = 10
	l.visible = false
	return l


var labels_on: bool:
	get: return GameState.settings.get("traffic_labels", true)


func _update_labels() -> void:
	var cam_pos: Vector3 = w.camera.global_position if w.camera else w.fm.pos
	var max_d: float = Quality.pick(2500.0, 12000.0, 18000.0)
	for p in planes:
		var d: float = p.fm.pos.distance_to(w.fm.pos)
		p.label.visible = labels_on and d < max_d and not w.replay.playing
		if p.label.visible:
			var what: String = {"final": "landing", "flare": "landing", "rollout": "landed", "goaround": "going around",
				"taxi": "taxiing", "holding": "waiting", "lineup": "lining up", "takeoff": "taking off"}.get(p.phase, "")
			var dist := ("%.1f nm" % (d / 1852.0)) if d > 900.0 else ("%d m" % int(d))
			p.label.text = "%s\n%s · %s" % [p.callsign, what, dist]
			p.label.modulate.a = clampf(1.3 - d / max_d, 0.35, 1.0)
	# Only the two nearest vehicles get a tag, so the view stays clean.
	var show_vehicles: bool = labels_on and w.fm.on_ground
	var near := []
	for v in vehicles:
		var node: Node3D = v.node
		(v.label as Label3D).visible = false
		var d := node.global_position.distance_to(w.fm.pos)
		if show_vehicles and d < 350.0:
			near.append([d, v])
	near.sort_custom(func(a, b): return a[0] < b[0])
	for k in mini(2, near.size()):
		var v: Dictionary = near[k][1]
		var l: Label3D = v.label
		l.visible = true
		l.text = "%s · %d m" % [v.name, int(near[k][0])]

func _new_plane(ap: Airport, kind: String) -> AIPlane:
	var p := AIPlane.new()
	p.kind = kind
	p.airport = ap
	var li := _rng.randi_range(1, AircraftVisual.LIVERIES.size() - 1)
	var lv: Dictionary = AircraftVisual.LIVERIES[li]
	# Mixed fleet: every plane type in the hangar flies around the airports.
	var types: Array = GameState.aircraft_order
	p.type_id = str(types[_rng.randi_range(0, types.size() - 1)]) if not types.is_empty() else "SC-320"
	var spec := GameState.aircraft_spec(p.type_id)
	p.fm.load_type(spec)
	p.visual = AircraftVisual.new()
	p.visual.parked = true
	p.visual.livery = lv
	p.visual.spec_visual = spec.get("visual", {})
	p.radius = 17.0 * float(p.visual.spec_visual.get("scale", 1.0))
	add_child(p.visual)
	p.label = _make_label(Color(1.0, 0.95, 0.6))
	p.visual.add_child(p.label)
	p.label.position = Vector3(0, 9.0 / maxf(0.5, float(p.visual.spec_visual.get("scale", 1.0))), 0)
	p.sys.set_engines_running()
	p.sys.strobe = true
	p.sys.landing_lights = true
	_callsign_n += _rng.randi_range(7, 61)
	p.callsign = "%s %d" % [lv.name, _callsign_n % 900 + 100]
	planes.append(p)
	return p


## High traffic: a new arrival only when the plane ahead on final is far enough ahead, and
## never just in front of the player on the same final.
func _arrival_slot_free(ap: Airport) -> bool:
	# Never spawn right next to the player on a long final (any traffic level).
	var pl := _player_final_along(ap)
	if pl < -11000.0:
		return false
	if level != 2:
		return true
	for p in planes:
		if p.airport == ap and p.kind == "arrival" and p.phase == "final" and p.along < -15000.0 + ARRIVAL_GAP:
			return false
	return true


## Player's distance along the final (metres from the threshold, negative before it), or INF.
func _player_final_along(ap: Airport) -> float:
	if w.fm.on_ground:
		return INF
	var l: Vector3 = ap.to_local(w.fm.pos)
	var along: float = l.x + ap.runway_length / 2.0
	if along > -18000.0 and along < 200.0 and absf(l.z) < 2500.0 and w.fm.agl_ft < 5000.0:
		return along
	return INF


func _departures_at(ap: Airport) -> int:
	var n := 0
	for p in planes:
		if p.airport == ap and p.kind == "departure" and p.phase in ["taxi", "holding", "lineup"]:
			n += 1
	return n


## High traffic: start with a row of planes waiting to take off and one on final.
func _seed_queue(ap: Airport) -> void:
	if ap == null:
		return
	var hl := ap.runway_length / 2.0
	var hx := -hl + 50.0
	var spots := [Vector3(hx, 0, 75.0), Vector3(hx, 0, 75.0 + QUEUE_GAP), Vector3(hx + QUEUE_GAP, 0, ap.taxi_offset)]
	for i in spots.size():
		var p := _new_plane(ap, "departure")
		var at: Vector3 = spots[i]
		p.along = at.x + hl
		p.cross = at.z
		p.fm.flaps_deg = 5.0
		p.fm.gear_pos = 1.0
		p.sys.landing_lights = false
		if i == 0:
			p.phase = "holding"
			p.heading = 0.0
			p.hold_since = 0.0
		else:
			p.phase = "taxi"
			p.heading = 0.0 if i == 1 else 270.0
			p.path = [Vector3(hx, 0, 75.0)] if i == 1 else [Vector3(hx, 0, ap.taxi_offset), Vector3(hx, 0, 75.0)]
		_step_plane(p, 0.0)
	var a := _new_plane(ap, "arrival")
	a.phase = "final"
	a.along = -9000.0
	a.speed = 72.0
	a.height = Guidance.GS_TAN * (9000.0 + 300.0)
	a.fm.flaps_deg = 30.0
	a.fm.gear_pos = 1.0


func _spawn_arrival_dbg(ap: Airport) -> void:
	if OS.get_environment("SKY_DEBUG") != "":
		print("DBG SPAWN arrival at %s, player final along %s" % [ap.code, str(_player_final_along(ap))])


func _spawn_arrival(ap: Airport) -> void:
	_spawn_arrival_dbg(ap)
	var p := _new_plane(ap, "arrival")
	p.phase = "final"
	p.along = -15000.0
	p.speed = 72.0
	p.height = Guidance.GS_TAN * (15000.0 + 300.0)
	p.fm.flaps_deg = 30.0
	p.fm.gear_pos = 1.0
	_radio(ap, p.callsign + ", established ILS runway 09.", ap.airport_name + " Tower: " + p.callsign + ", runway 09, cleared to land.")


func _spawn_departure(ap: Airport) -> void:
	var hl := ap.runway_length / 2.0
	var path: Array = []
	var hdg := 90.0
	if level == 2:
		# High traffic: join the queue for holding point A1 (the player's queue too).
		var hx := -hl + 50.0
		var sx := ap.apron_center.x - 200.0
		path = [Vector3(sx, 0, ap.taxi_offset), Vector3(hx, 0, ap.taxi_offset), Vector3(hx, 0, 75.0)]
		hdg = 270.0
		# Not on top of the player or another plane.
		var sp: Vector3 = ap.to_global(path[0])
		if Vector2(sp.x - w.fm.pos.x, sp.z - w.fm.pos.z).length() < 150.0:
			return
		for q in planes:
			if q.airport == ap and Vector2(q.along - hl - sx, q.cross - ap.taxi_offset).length() < QUEUE_GAP * 1.5:
				return
	else:
		var x := 0.0   # A3 midfield intersection
		path = [Vector3(x - 260.0, 0, ap.taxi_offset), Vector3(x, 0, ap.taxi_offset), Vector3(x, 0, 75.0)]
		# Never pop up on the taxiway right in front of the player (taxiing in after landing).
		if w.fm.on_ground:
			var pl: Vector3 = ap.to_local(w.fm.pos)
			var seg := Geometry2D.get_closest_point_to_segment(Vector2(pl.x, pl.z), Vector2(path[0].x, path[0].z), Vector2(path[1].x, path[1].z))
			if seg.distance_to(Vector2(pl.x, pl.z)) < 250.0:
				return
	var p := _new_plane(ap, "departure")
	p.phase = "taxi"
	p.path = path
	var start: Vector3 = p.path[0]
	p.along = start.x + hl
	p.cross = start.z
	p.heading = hdg
	p.speed = 0.0
	p.fm.flaps_deg = 5.0
	p.fm.gear_pos = 1.0
	p.sys.landing_lights = false


func _remove(p: AIPlane) -> void:
	p.visual.queue_free()
	planes.erase(p)


func _radio(ap: Airport, pilot: String, tower: String) -> void:
	if w.fm.pos.distance_to(ap.global_position) < 25000.0 and w.ui:
		if pilot != "":
			w.ui.add_atc("", "[color=#9a9a9a]" + pilot + "[/color]", false)
		w.ui.add_atc("", "[color=#9a9a9a]" + tower + "[/color]", false)


func _player_on_runway(ap: Airport) -> bool:
	var l: Vector3 = ap.to_local(w.fm.pos)
	return w.fm.on_ground and ap.is_on_runway_local(l.x, l.z)


## Less traffic: the player has priority. An AI arrival that would still be on the runway when the
## player gets there goes around (in High traffic the tower sends the player around instead).
func _player_needs_runway_first(ap: Airport, p: AIPlane) -> bool:
	if level >= 2 and not player_priority:
		return false
	var pa := _player_final_along(ap)
	if pa == INF or pa < -14000.0:
		return false
	var player_eta := -pa / maxf(w.fm.gs_kt * 0.5144, 40.0)
	var ai_clear := -p.along / maxf(p.speed, 1.0) + 75.0
	return player_eta < ai_clear + 25.0


## Less traffic: the player will reach the runway within `secs` seconds (AI departures wait).
func _player_close_in(ap: Airport, secs: float) -> bool:
	if level >= 2 and not player_priority:
		return false
	if w.fm.on_ground:
		return false
	# Any approach path (also curved island approaches): close to the field and low.
	var thr: Vector3 = ap.to_global(Vector3(-ap.runway_length / 2.0, 0, 0))
	var d := Vector2(w.fm.pos.x - thr.x, w.fm.pos.z - thr.z).length()
	return w.fm.agl_ft < 6000.0 and d / maxf(w.fm.gs_kt * 0.5144, 40.0) < secs


func _player_on_final(ap: Airport) -> bool:
	var l: Vector3 = ap.to_local(w.fm.pos)
	var along: float = l.x + ap.runway_length / 2.0
	return not w.fm.on_ground and along > -10000.0 and along < 200.0 and absf(l.z) < 1500.0 and w.fm.agl_ft < 3500.0


func _step_plane(p: AIPlane, dt: float) -> void:
	var ap := p.airport
	var hl := ap.runway_length / 2.0
	match p.phase:
		"final":
			# Behind the player on the same final: slow down and keep a gap (slow planes such
			# as the turboprop fly the approach well below the AI's 140 kt).
			var pl := _player_final_along(ap)
			var want := 72.0
			if pl != INF and pl > p.along and pl - p.along < FINAL_GAP_BEHIND:
				want = clampf(w.fm.gs_kt * 0.5144 - (FINAL_GAP_BEHIND - (pl - p.along)) * 0.004, 45.0, 72.0)
			p.speed = move_toward(p.speed, want, 3.0 * dt)
			p.along += p.speed * dt
			p.height = Guidance.GS_TAN * (-p.along + 300.0)
			p.pitch = 2.5
			p.heading = 90.0
			# Go around if the player is on the runway or on a closer final.
			if p.along > (-4000.0 if level >= 2 else -6000.0) and p.along < -400.0 and (_player_on_runway(ap) or (_player_on_final(ap) and ap.to_local(w.fm.pos).x + hl > p.along) or _ai_on_runway(ap, p) or _player_needs_runway_first(ap, p)):
				p.phase = "goaround"
				_radio(ap, "", ap.airport_name + " Tower: " + p.callsign + ", go around, runway occupied.")
			elif p.along > 0.0:
				p.phase = "flare"
		"flare":
			p.along += p.speed * dt
			p.height = maxf(0.0, p.height - maxf(2.5, p.height * 0.6) * dt)
			p.pitch = lerpf(p.pitch, 5.0, dt)
			if p.height <= 0.01 and p.along > 250.0:
				p.phase = "rollout"
				w.effects.tyre_smoke(ap.to_global(Vector3(p.along - hl, 0.0, p.cross)), 0.6)
		"rollout":
			p.pitch = maxf(0.0, p.pitch - 2.0 * dt)
			p.fm.spoilers = 1.0
			p.sys.reverse = p.speed > 35.0
			p.speed = maxf(30.0 if level != 2 else 38.0, p.speed - 5.0 * dt)   # firm braking, then roll to the high-speed exit
			p.along += p.speed * dt
			# Leave the runway at the first exit ahead once slow (midfield A3, else the end).
			# First exit ahead: A2 (one third), A3 (midfield) or the end.
			var exit_x := 0.0 if p.along < hl - 10.0 and level != 2 else hl - 50.0
			if p.along >= exit_x + hl - 15.0 and (p.speed <= 31.0 or level == 2) or p.along >= ap.runway_length - 60.0:
				p.phase = "taxi"
				p.fm.spoilers = 0.0
				p.sys.reverse = false
				p.fm.flaps_deg = 0.0
				p.path = [Vector3(exit_x, 0, 20.0), Vector3(exit_x, 0, ap.taxi_offset), Vector3(700.0, 0, ap.taxi_offset), Vector3(600.0, 0, 300.0)]
			elif p.speed <= 12.5:
				pass
		"goaround":
			p.along += p.speed * dt
			p.speed = minf(85.0, p.speed + 1.5 * dt)
			p.pitch = lerpf(p.pitch, 12.0, dt)
			var climb := p.speed * sin(deg_to_rad(7.0)) * dt
			# Never climb into the player: stay well below a player above and close, and
			# side-step away from its line.
			if not w.fm.on_ground:
				var pl: Vector3 = ap.to_local(w.fm.pos)
				var horiz := Vector2(pl.x - (p.along - hl), pl.z - p.cross).length()
				var pl_h := pl.y - p.fm.gear_height
				if horiz < 4000.0 and pl_h > p.height - 100.0:
					climb = minf(climb, maxf(0.0, (pl_h - 300.0) - p.height))
					p.pitch = lerpf(p.pitch, 4.0, dt)
					p.cross += (-1.0 if pl.z > p.cross else 1.0) * 25.0 * dt
			p.height += climb
			p.fm.gear_pos = maxf(0.0, p.fm.gear_pos - dt / 8.0)
			if p.height > 700.0:
				_remove(p)
				return
		"taxi":
			if _follow_path(p, dt, 8.0):
				if p.kind == "arrival":
					_remove(p)
					return
				p.phase = "holding"
				p.speed = 0.0
				p.hold_since = _t
		"holding":
			p.heading = 0.0
			p.wait += dt
			var clear := not _player_on_runway(ap) and not _player_on_final(ap) and not _player_close_in(ap, 150.0) and not _ai_landing_soon(ap) and not _ai_on_runway(ap, p)
			if (w.atc.state == ATC.S.TAKEOFF or w.atc.takeoff_pending) and w.fm.on_ground and w.origin.code == ap.code and not w.monitor.took_off:
				# The player is cleared or waiting: the player goes first - unless (high traffic)
				# this plane was here first and the player has not been cleared yet.
				if w.atc.state == ATC.S.TAKEOFF or not _goes_before_player(p):
					clear = false
			if clear and p.wait > 8.0:
				p.phase = "lineup"
				p.path = [Vector3(p.along - hl + 25.0, 0, 20.0), Vector3(p.along - hl + 60.0, 0, 0.0)]
				_radio(ap, "", ap.airport_name + " Tower: " + p.callsign + ", runway 09 at A3, cleared for takeoff.")
		"lineup":
			if _player_on_runway(ap) or _player_close_in(ap, 60.0):
				p.speed = move_toward(p.speed, 0.0, 4.0 * dt)
			elif _follow_path(p, dt, 5.0):
				p.phase = "takeoff"
				p.heading = 90.0
				p.sys.landing_lights = true
		"takeoff":
			p.speed += (2.4 if p.height < 1.0 else 1.2) * dt
			p.along += p.speed * dt
			if p.speed > 72.0:
				p.pitch = lerpf(p.pitch, 13.0, dt * 0.8)
				p.height += p.speed * sin(deg_to_rad(maxf(p.pitch - 5.0, 0.0))) * dt
			if p.height > 60.0:
				p.fm.gear_pos = maxf(0.0, p.fm.gear_pos - dt / 8.0)
			if p.height > 900.0 or p.along > 15000.0:
				_remove(p)
				return
	var local := Vector3(p.along - hl, p.height + p.fm.gear_height, p.cross)
	p.fm.pos = ap.to_global(local)
	p.fm.basis = Basis.from_euler(Vector3(deg_to_rad(p.pitch), -deg_to_rad(p.heading), 0.0), EULER_ORDER_YXZ)
	p.fm.on_ground = p.height < 0.05
	p.visual.update_from(p.fm, p.sys, dt)


## Another AI plane on the runway (lining up, taking off low or rolling out).
func _ai_on_runway(ap: Airport, except: AIPlane) -> bool:
	for q in planes:
		if q == except or q.airport != ap:
			continue
		if q.phase in ["lineup", "rollout", "flare"] or (q.phase == "takeoff" and q.height < 30.0):
			return true
	return false


func _ai_landing_soon(ap: Airport) -> bool:
	for p in planes:
		if p.airport == ap and p.kind == "arrival" and p.phase in ["final", "flare", "rollout"] and p.along > -5500.0:
			return true
	return false


## Moves along p.path (airport-local points). Returns true when the path is finished.
func _follow_path(p: AIPlane, dt: float, speed: float) -> bool:
	var hl := p.airport.runway_length / 2.0
	if p.path.is_empty():
		return true
	var target: Vector3 = p.path[0]
	var cur := Vector3(p.along - hl, 0, p.cross)
	# Keep a gap behind the plane ahead (and behind the player): a queue on the taxiway.
	p.stopped = _blocked_ahead(p, cur)
	if p.stopped and w.fm.on_ground and _player_head_on(p, cur):
		p.face_player_t += dt
	else:
		p.face_player_t = 0.0
	if p.stopped:
		p.speed = move_toward(p.speed, 0.0, 4.0 * dt)
		p.fm.steer_angle = 0.0
		var step0 := FlightModel.heading_vector(deg_to_rad(p.heading)) * p.speed * dt
		p.along += step0.x
		p.cross += step0.z
		return false
	var to := target - cur
	to.y = 0.0
	var d := to.length()
	p.speed = move_toward(p.speed, speed, 2.0 * dt)
	if d < maxf(3.0, p.speed * dt * 1.5):
		p.path.pop_front()
		return p.path.is_empty()
	var desired := fposmod(rad_to_deg(atan2(to.x, -to.z)), 360.0)
	p.heading = p.heading + clampf(wrapf(desired - p.heading, -180, 180), -30.0 * dt, 30.0 * dt)
	var step := FlightModel.heading_vector(deg_to_rad(p.heading)) * p.speed * dt
	p.along += step.x
	p.cross += step.z
	p.fm.steer_angle = deg_to_rad(clampf(wrapf(desired - p.heading, -180, 180), -40, 40))
	return false


## True when another plane (or the player) is just ahead on the ground.
func _blocked_ahead(p: AIPlane, cur: Vector3) -> bool:
	var hl := p.airport.runway_length / 2.0
	var fwd := FlightModel.heading_vector(deg_to_rad(p.heading))
	for q in planes:
		if q == p or q.airport != p.airport or q.height > 1.0:
			continue
		# Only a queue in the same direction counts (two planes nose to nose would wait forever),
		# and never while on the runway: the runway must be cleared.
		if p.phase == "rollout":
			continue
		var qf := FlightModel.heading_vector(deg_to_rad(q.heading))
		if qf.dot(fwd) < -0.3:
			continue
		var rel := Vector3(q.along - hl, 0, q.cross) - cur
		if _in_front(rel, fwd, QUEUE_GAP):
			return true
	if w.fm.on_ground:
		var rel2: Vector3 = p.airport.to_local(w.fm.pos) - cur
		rel2.y = 0.0
		if _in_front(rel2, fwd, QUEUE_GAP + 10.0):
			return true
		# Turning at a corner the nose points away from where the plane is going: also stop
		# for a player close by in front, or on the way to the next path point.
		if rel2.length() < 60.0 and rel2.dot(fwd) > -5.0:
			return true
		if not p.path.is_empty():
			var seg: Vector3 = p.path[0] - cur
			seg.y = 0.0
			var sl := seg.length()
			if sl > 1.0:
				var u := seg / sl
				var a := clampf(rel2.dot(u), 0.0, minf(sl, QUEUE_GAP + 30.0))
				if a > 0.0 and (rel2 - u * a).length() < 32.0:
					return true
	return false


## The player is close in front of this AI plane and pointing back at it.
func _player_head_on(p: AIPlane, cur: Vector3) -> bool:
	var rel: Vector3 = p.airport.to_local(w.fm.pos) - cur
	rel.y = 0.0
	if rel.length() > QUEUE_GAP + 40.0:
		return false
	var fwd := FlightModel.heading_vector(deg_to_rad(p.heading))
	var pf := p.airport.global_transform.basis.inverse() * FlightModel.heading_vector(deg_to_rad(w.fm.heading_deg))
	return Vector2(pf.x, pf.z).normalized().dot(Vector2(fwd.x, fwd.z)) < -0.3


static func _in_front(rel: Vector3, fwd: Vector3, gap: float) -> bool:
	var ahead := rel.dot(fwd)
	if ahead <= 1.0 or ahead > gap:
		return false
	var side := (rel - fwd * ahead).length()
	return side < 25.0


# ================================================================== apron vehicles
func _build_vehicles() -> void:
	var n: int = Quality.pick(3, 5, 7)
	var kinds := ["Tug", "Catering truck", "Baggage train", "Fuel truck", "Bus", "Tug", "Baggage train"]
	for code in w.world.airports:
		var ap: Airport = w.world.airports[code]
		for i in n:
			var kind: String = kinds[i]
			var v := _vehicle_mesh(kind)
			ap.add_child(v)
			var cx: float = ap.apron_center.x + [-220.0, 120.0, -60.0, 230.0, -150.0, 60.0, -10.0][i]
			var loop := [Vector3(cx, 0, ap.apron_center.z + 60), Vector3(cx + 70, 0, ap.apron_center.z + 60), Vector3(cx + 70, 0, ap.apron_center.z - 20), Vector3(cx, 0, ap.apron_center.z - 20)]
			var label := _make_label(Color(1.0, 0.75, 0.3))
			v.add_child(label)
			label.position = Vector3(0, 5.5, 0)
			vehicles.append({"node": v, "loop": loop, "i": i % 4, "t": 0.0, "speed": 4.0 + i * 0.8, "name": kind, "label": label})
			v.position = loop[0]
		# Fire engine parked by the tower.
		var fire := _vehicle_mesh("Fire engine")
		ap.add_child(fire)
		fire.position = Vector3(ap.apron_center.x + 360.0, 0, ap.apron_center.z + 40.0)


func _part(root: Node3D, size: Vector3, pos: Vector3, col: Color, metal := 0.2) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = metal
	m.roughness = 0.5
	mi.material_override = m
	mi.position = pos
	root.add_child(mi)
	return mi


## Recognisable apron vehicles built from boxes, each with a flashing orange beacon.
func _vehicle_mesh(kind: String) -> Node3D:
	var root := Node3D.new()
	var dark := Color(0.1, 0.11, 0.12)
	var glass := Color(0.15, 0.2, 0.28)
	var top := 2.6
	match kind:
		"Tug":
			_part(root, Vector3(2.6, 1.3, 5.5), Vector3(0, 1.05, 0), Color(0.95, 0.8, 0.1))
			_part(root, Vector3(2.2, 1.0, 1.6), Vector3(0, 2.2, 1.4), glass)
			top = 2.8
		"Catering truck":
			_part(root, Vector3(2.4, 1.8, 2.6), Vector3(0, 1.3, -3.0), Color(0.92, 0.92, 0.94))
			_part(root, Vector3(2.0, 0.8, 1.2), Vector3(0, 2.4, -3.2), glass)
			_part(root, Vector3(2.5, 2.8, 5.0), Vector3(0, 3.0, 1.0), Color(0.95, 0.95, 0.97))
			_part(root, Vector3(2.4, 0.3, 5.0), Vector3(0, 1.4, 1.0), Color(0.6, 0.6, 0.62), 0.6)
			top = 4.6
		"Baggage train":
			_part(root, Vector3(1.6, 1.2, 2.6), Vector3(0, 0.9, -4.5), Color(0.15, 0.35, 0.75))
			for k in 3:
				_part(root, Vector3(1.6, 1.3, 2.4), Vector3(0, 1.1, -1.4 + k * 2.9), Color(0.65, 0.66, 0.68), 0.5)
				_part(root, Vector3(1.4, 0.9, 2.0), Vector3(0, 2.2, -1.4 + k * 2.9), [Color(0.6, 0.2, 0.15), Color(0.1, 0.3, 0.5), Color(0.2, 0.2, 0.2)][k])
			top = 2.2
		"Fuel truck":
			_part(root, Vector3(2.5, 2.0, 2.5), Vector3(0, 1.4, -3.6), Color(0.92, 0.92, 0.92))
			_part(root, Vector3(2.1, 0.8, 1.0), Vector3(0, 2.6, -3.9), glass)
			var tank := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 1.25
			cyl.bottom_radius = 1.25
			cyl.height = 6.5
			tank.mesh = cyl
			var tm := StandardMaterial3D.new()
			tm.albedo_color = Color(0.85, 0.85, 0.88)
			tm.metallic = 0.7
			tm.roughness = 0.25
			tank.material_override = tm
			tank.rotation_degrees = Vector3(90, 0, 0)
			tank.position = Vector3(0, 2.1, 1.0)
			root.add_child(tank)
			top = 3.5
		"Bus":
			_part(root, Vector3(2.8, 3.0, 12.0), Vector3(0, 1.9, 0), Color(0.1, 0.45, 0.75))
			_part(root, Vector3(2.85, 1.0, 11.0), Vector3(0, 2.3, 0), glass)
			top = 3.5
		"Fire engine":
			_part(root, Vector3(2.8, 3.0, 9.5), Vector3(0, 2.0, 0), Color(0.85, 0.08, 0.06))
			_part(root, Vector3(2.6, 0.9, 1.4), Vector3(0, 2.9, -4.2), glass)
			_part(root, Vector3(0.4, 0.4, 5.0), Vector3(0, 3.8, 1.0), Color(0.8, 0.8, 0.82), 0.7)
			top = 4.0
	# Wheels.
	var wheel := Color(0.05, 0.05, 0.05)
	for z in ([-3.5, 3.0] if kind in ["Bus", "Fire engine", "Fuel truck", "Catering truck"] else [-1.8, 1.8]):
		for x in [-1.25, 1.25]:
			_part(root, Vector3(0.35, 0.9, 0.9), Vector3(x, 0.45, z), wheel)
	var beacon := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.25
	sm.height = 0.5
	beacon.mesh = sm
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(1, 0.5, 0)
	bmat.emission_enabled = true
	bmat.emission = Color(1, 0.5, 0)
	beacon.material_override = bmat
	beacon.position.y = top + 0.3
	beacon.name = "Beacon"
	root.add_child(beacon)
	return root


func _step_vehicle(v: Dictionary, dt: float) -> void:
	var node: Node3D = v.node
	var target: Vector3 = v.loop[v.i]
	var to: Vector3 = target - node.position
	to.y = 0.0
	if to.length() < 1.0:
		v.i = (v.i + 1) % v.loop.size()
		return
	node.position += to.normalized() * minf(v.speed * dt, to.length())
	node.rotation.y = atan2(-to.x, -to.z)
	v.t += dt
	var b := node.get_node("Beacon") as MeshInstance3D
	(b.material_override as StandardMaterial3D).emission_energy_multiplier = 4.0 if fmod(v.t, 0.8) < 0.3 else 0.2


# ================================================================== pushback tug
func _build_tug() -> void:
	tug = Node3D.new()
	var body := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(3.2, 1.6, 7.0)
	body.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.95, 0.85, 0.1)
	body.material_override = m
	body.position.y = 1.2
	tug.add_child(body)
	var cab := MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(2.6, 1.4, 2.2)
	cab.mesh = cm
	var cmat := StandardMaterial3D.new()
	cmat.albedo_color = Color(0.15, 0.2, 0.25)
	cab.material_override = cmat
	cab.position = Vector3(0, 2.6, 1.8)
	tug.add_child(cab)
	var bar := MeshInstance3D.new()
	var barm := BoxMesh.new()
	barm.size = Vector3(0.25, 0.25, 5.0)
	bar.mesh = barm
	bar.material_override = m
	bar.position = Vector3(0, 0.8, -5.5)
	tug.add_child(bar)
	tug.visible = false
	add_child(tug)


## Places the tug in front of the nose gear (blend 0..1 moves it from parked to attached).
func place_tug(fm: FlightModel, attached_blend: float) -> void:
	tug.visible = attached_blend > 0.0
	var tf := Transform3D(fm.basis, fm.pos)
	var attached := tf * Vector3(0, -3.3, -21.5)
	var away := tf * Vector3(-25, -3.3, -45)
	var p := away.lerp(attached, clampf(attached_blend, 0.0, 1.0))
	p.y = w.world.ground_height(p.x, p.z)
	tug.global_position = p
	tug.rotation.y = -fm.heading + PI
