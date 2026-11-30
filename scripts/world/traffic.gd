class_name Traffic
extends Node3D
## Living airports: AI airliners landing and departing on runway 09 (sequenced around the
## player, with go-arounds and holds), apron service vehicles, and the pushback tug.

var w
var conflicts := true      # when true ATC holds the player for AI traffic (passenger flights)
var planes: Array = []
var vehicles: Array = []
var tug: Node3D
var _timers := {}
var _rng := RandomNumberGenerator.new()
var _callsign_n := 300
const AI_CALLSIGNS := ["Coastal", "Blue Gull", "Sunline", "Northair", "Islander"]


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


func setup(flight) -> void:
	w = flight
	_rng.seed = 42
	for code in w.world.airports:
		_timers[code + "_arr"] = 25.0 + _rng.randf() * 30.0
		_timers[code + "_dep"] = 70.0 + _rng.randf() * 40.0
	_build_vehicles()
	_build_tug()


func max_planes() -> int:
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
		if p.phase in ["flare", "rollout", "lineup", "takeoff"]:
			return true
	return false


func nearest_arrival_nm(code: String) -> float:
	var best := 99.0
	for p in planes:
		if p.airport.code == code and p.kind == "arrival" and p.phase == "final":
			best = minf(best, -p.along / 1852.0)
	return best


# ================================================================== update
func update(dt: float) -> void:
	for code in w.world.airports:
		var ap: Airport = w.world.airports[code]
		if not _player_near(ap, 30000.0):
			continue
		_timers[code + "_arr"] -= dt
		_timers[code + "_dep"] -= dt
		if _timers[code + "_arr"] <= 0.0:
			_timers[code + "_arr"] = _rng.randf_range(160.0, 260.0)
			if planes.size() < max_planes():
				_spawn_arrival(ap)
		if _timers[code + "_dep"] <= 0.0:
			_timers[code + "_dep"] = _rng.randf_range(200.0, 320.0)
			if planes.size() < max_planes():
				_spawn_departure(ap)
	for p in planes.duplicate():
		_step_plane(p, dt)
	for v in vehicles:
		_step_vehicle(v, dt)


func _new_plane(ap: Airport, kind: String) -> AIPlane:
	var p := AIPlane.new()
	p.kind = kind
	p.airport = ap
	p.visual = AircraftVisual.new()
	p.visual.parked = true
	add_child(p.visual)
	p.sys.set_engines_running()
	p.sys.strobe = true
	p.sys.landing_lights = true
	_callsign_n += _rng.randi_range(7, 61)
	p.callsign = "%s %d" % [AI_CALLSIGNS[_rng.randi_range(0, AI_CALLSIGNS.size() - 1)], _callsign_n % 900 + 100]
	planes.append(p)
	return p


func _spawn_arrival(ap: Airport) -> void:
	var p := _new_plane(ap, "arrival")
	p.phase = "final"
	p.along = -15000.0
	p.speed = 72.0
	p.height = Guidance.GS_TAN * (15000.0 + 300.0)
	p.fm.flaps_deg = 30.0
	p.fm.gear_pos = 1.0
	_radio(ap, p.callsign + ", established ILS runway 09.", ap.airport_name + " Tower: " + p.callsign + ", runway 09, cleared to land.")


func _spawn_departure(ap: Airport) -> void:
	var p := _new_plane(ap, "departure")
	p.phase = "taxi"
	var x := 0.0   # A3 midfield intersection
	p.path = [Vector3(x - 260.0, 0, ap.taxi_offset), Vector3(x, 0, ap.taxi_offset), Vector3(x, 0, 75.0)]
	var start: Vector3 = p.path[0]
	p.along = start.x + ap.runway_length / 2.0
	p.cross = start.z
	p.heading = 90.0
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


func _player_on_final(ap: Airport) -> bool:
	var l: Vector3 = ap.to_local(w.fm.pos)
	var along: float = l.x + ap.runway_length / 2.0
	return not w.fm.on_ground and along > -10000.0 and along < 200.0 and absf(l.z) < 1500.0 and w.fm.agl_ft < 3500.0


func _step_plane(p: AIPlane, dt: float) -> void:
	var ap := p.airport
	var hl := ap.runway_length / 2.0
	match p.phase:
		"final":
			p.along += p.speed * dt
			p.height = Guidance.GS_TAN * (-p.along + 300.0)
			p.pitch = 2.5
			p.heading = 90.0
			# Go around if the player is on the runway or on a closer final.
			if p.along > -4000.0 and p.along < -400.0 and (_player_on_runway(ap) or (_player_on_final(ap) and ap.to_local(w.fm.pos).x + hl > p.along)):
				p.phase = "goaround"
				_radio(ap, "", ap.airport_name + " Tower: " + p.callsign + ", go around, runway occupied.")
			elif p.along > 0.0:
				p.phase = "flare"
		"flare":
			p.along += p.speed * dt
			p.height = maxf(0.0, p.height - maxf(0.6, p.height * 0.25) * dt)
			p.pitch = lerpf(p.pitch, 5.0, dt)
			if p.height <= 0.01 and p.along > 250.0:
				p.phase = "rollout"
				w.effects.tyre_smoke(ap.to_global(Vector3(p.along - hl, 0.0, p.cross)), 0.6)
		"rollout":
			p.pitch = maxf(0.0, p.pitch - 2.0 * dt)
			p.fm.spoilers = 1.0
			p.sys.reverse = p.speed > 35.0
			p.speed = maxf(12.0, p.speed - 2.4 * dt)
			p.along += p.speed * dt
			if p.along >= ap.runway_length - 60.0 or (p.speed <= 12.5 and p.along > ap.runway_length - 120.0):
				p.phase = "taxi"
				p.fm.spoilers = 0.0
				p.sys.reverse = false
				p.fm.flaps_deg = 0.0
				var x2 := hl - 50.0
				p.path = [Vector3(x2, 0, 0), Vector3(x2, 0, ap.taxi_offset), Vector3(700.0, 0, ap.taxi_offset), Vector3(600.0, 0, 300.0)]
			elif p.speed <= 12.5:
				pass
		"goaround":
			p.along += p.speed * dt
			p.speed = minf(85.0, p.speed + 1.5 * dt)
			p.pitch = lerpf(p.pitch, 12.0, dt)
			p.height += p.speed * sin(deg_to_rad(7.0)) * dt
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
		"holding":
			p.heading = 0.0
			p.wait += dt
			var clear := not _player_on_runway(ap) and not _player_on_final(ap) and not _ai_landing_soon(ap)
			if w.atc.state == ATC.S.TAKEOFF and w.fm.on_ground and w.origin.code == ap.code and not w.monitor.took_off:
				clear = false   # the player has been cleared for takeoff
			if clear and p.wait > 8.0:
				p.phase = "lineup"
				p.path = [Vector3(p.along - hl + 25.0, 0, 20.0), Vector3(p.along - hl + 60.0, 0, 0.0)]
				_radio(ap, "", ap.airport_name + " Tower: " + p.callsign + ", runway 09 at A3, cleared for takeoff.")
		"lineup":
			if _follow_path(p, dt, 5.0):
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


func _ai_landing_soon(ap: Airport) -> bool:
	for p in planes:
		if p.airport == ap and p.kind == "arrival" and p.phase in ["final", "flare", "rollout"] and p.along > -6000.0:
			return true
	return false


## Moves along p.path (airport-local points). Returns true when the path is finished.
func _follow_path(p: AIPlane, dt: float, speed: float) -> bool:
	var hl := p.airport.runway_length / 2.0
	if p.path.is_empty():
		return true
	var target: Vector3 = p.path[0]
	var cur := Vector3(p.along - hl, 0, p.cross)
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


# ================================================================== apron vehicles
func _build_vehicles() -> void:
	var n: int = Quality.pick(2, 4, 6)
	for code in w.world.airports:
		var ap: Airport = w.world.airports[code]
		for i in n:
			var v := _vehicle_mesh(i % 3)
			ap.add_child(v)
			var cx: float = ap.apron_center.x + [-220.0, 120.0, -60.0, 230.0, -150.0, 60.0][i]
			var loop := [Vector3(cx, 0, ap.apron_center.z + 60), Vector3(cx + 70, 0, ap.apron_center.z + 60), Vector3(cx + 70, 0, ap.apron_center.z - 20), Vector3(cx, 0, ap.apron_center.z - 20)]
			vehicles.append({"node": v, "loop": loop, "i": i % 4, "t": 0.0, "speed": 5.0 + i})
			v.position = loop[0]


func _vehicle_mesh(kind: int) -> Node3D:
	var root := Node3D.new()
	var colors := [Color(0.95, 0.8, 0.1), Color(0.9, 0.9, 0.9), Color(0.2, 0.4, 0.8)]
	var body := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = [Vector3(2.4, 2.6, 7.5), Vector3(1.8, 1.6, 3.0), Vector3(2.0, 2.2, 5.0)][kind]
	body.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = colors[kind]
	body.material_override = m
	body.position.y = bm.size.y / 2.0 + 0.4
	root.add_child(body)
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
	beacon.position.y = bm.size.y + 0.6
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
