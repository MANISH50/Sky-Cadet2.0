class_name ATC
extends RefCounted
## Scripted air traffic control: clearance delivery, ground, tower, departure, approach.
## The pilot requests the next clearance with the ATC button; some calls come automatically.

signal transmission(station: String, text: String, is_pilot: bool)
signal violation(text: String, points: int)

enum S { PARKED, CLEARANCE, STARTUP, TAXI, TAKEOFF, DEPARTURE, APPROACH, LANDING, LANDED, TAXI_IN, DONE, SHUTDOWN, SECURED }
const STATE_NAMES := ["PARKED", "CLEARANCE", "STARTUP", "TAXI", "TAKEOFF", "DEPARTURE", "APPROACH", "LANDING", "LANDED", "TAXI_IN", "DONE", "SHUTDOWN", "SECURED"]

var state: int = S.PARKED
var callsign := "SkyCadet 214"
var squawk := "4521"
var cruise_fl := 100
var w   # the Flight scene (world context)
var _cooldown := 0.0
var takeoff_pending := false   # asked for takeoff while traffic used the runway
var _warned := {}


var state_name: String:
	get: return STATE_NAMES[state]


func set_state(s: int) -> void:
	state = s


func _wind_text() -> String:
	var fm: FlightModel = w.fm
	if fm.wind_kt < 2.0:
		return "wind calm"
	var t := "wind %03d degrees, %d knots" % [int(roundf(fm.wind_from_deg / 10.0) * 10) % 360, int(fm.wind_kt)]
	if fm.gust_kt > 3.0:
		t += " gusting %d" % int(fm.wind_kt + fm.gust_kt)
	return t


func _say(station: String, text: String) -> void:
	transmission.emit(station, text, false)


func _pilot(text: String) -> void:
	transmission.emit("", text, true)


## Text for the ATC request button, or "" when there is nothing to request right now.
func request_label() -> String:
	match state:
		S.PARKED: return "Request IFR clearance"
		S.CLEARANCE: return "Request pushback & start" if w.at_stand else "Request start-up"
		S.STARTUP: return "Request taxi"
		S.TAXI: return "Ready for departure"
		S.DEPARTURE: return "Request approach"
		S.APPROACH: return "Request landing"
		S.LANDED: return "Request taxi to gate"
	return ""


func request() -> void:
	var o: Dictionary = w.origin
	var d: Dictionary = w.dest
	match state:
		S.PARKED:
			_pilot("%s Delivery, %s at stand %s, information Alpha, request IFR clearance to %s." % [o.name, callsign, o.stand, d.name])
			_say(o.name + " Delivery", "%s, cleared to %s, runway %s departure, climb 5000 feet, expect flight level %d, squawk %s." % [callsign, d.name, o.runway_name, cruise_fl, squawk])
			state = S.CLEARANCE
		S.CLEARANCE:
			if w.at_stand:
				_pilot("%s, stand %s, request pushback and start-up." % [callsign, o.stand])
				_say(o.name + " Ground", "%s, pushback and start-up approved, face west, QNH 1013." % callsign)
				w.begin_pushback()
			else:
				_pilot("%s, request start-up." % callsign)
				_say(o.name + " Ground", "%s, start-up approved, QNH 1013." % callsign)
			state = S.STARTUP
		S.STARTUP:
			if w.pushback_state in ["approaching", "connected", "pushing"]:
				_say(o.name + " Ground", "%s, report pushback complete." % callsign)
				return
			if not w.sys.both_engines_running:
				_say(o.name + " Ground", "%s, start-up approved, report ready for taxi." % callsign)
				return
			_pilot("%s, request taxi." % callsign)
			_say(o.name + " Ground", "%s, taxi to holding point %s runway %s via Alpha. %s." % [callsign, o.hold_name, o.runway_name, _cap(_wind_text())])
			state = S.TAXI
		S.TAXI:
			if not w.at_hold_point:
				_say(o.name + " Tower", "%s, report ready at holding point %s." % [callsign, o.hold_name])
				return
			_pilot("%s Tower, %s, ready for departure runway %s." % [o.name, callsign, o.runway_name])
			if w.traffic:
				w.traffic.player_ready(o.code)
			if w.traffic and (w.traffic.runway_busy_for_departure(o.code) or w.traffic.runway_occupied(o.code) or w.traffic.departure_ahead(o.code)):
				takeoff_pending = true
				var q: Dictionary = w.traffic.queue_ahead(o.code)
				var what := "one plane landing first"
				if int(q.land) + int(q.depart) > 1 or int(q.depart) > 0:
					what = "number %d for departure: %s" % [int(q.land) + int(q.depart) + 1, _queue_text(q)]
				_say(o.name + " Tower", "%s, hold short runway %s, %s. I will clear you in about %d seconds." % [callsign, o.runway_name, what, int(ceil(w.hold_eta))])
				return
			_clear_takeoff()
		S.DEPARTURE:
			_pilot("%s, request approach." % callsign)
			_give_approach()
		S.APPROACH:
			_pilot("%s Tower, %s, established ILS runway %s." % [d.name, callsign, d.runway_name])
			if w.traffic and w.traffic.runway_occupied(d.code):
				_say(d.name + " Tower", "%s, continue approach, departing traffic. Expect late landing clearance." % callsign)
				return
			_say(d.name + " Tower", "%s, %s, runway %s, cleared to land." % [callsign, _wind_text(), d.runway_name])
			state = S.LANDING
		S.LANDED:
			_pilot("%s, runway vacated, request taxi to the gate." % callsign)
			_say(d.name + " Ground", "%s, taxi to stand %s via Alpha. Welcome to %s." % [callsign, d.stand, d.name])
			state = S.TAXI_IN


func _queue_text(q: Dictionary) -> String:
	var parts := []
	if int(q.land) > 0:
		parts.append("%d landing" % int(q.land))
	if int(q.depart) > 0:
		parts.append("%d departing" % int(q.depart))
	return " and ".join(parts) + " ahead of you"


func _give_approach() -> void:
	var d: Dictionary = w.dest
	_say(d.name + " Approach", "%s, descend 3000 feet, QNH 1013, cleared ILS approach runway %s." % [callsign, d.runway_name])
	state = S.APPROACH


func _clear_takeoff() -> void:
	var o: Dictionary = w.origin
	takeoff_pending = false
	_say(o.name + " Tower", "%s, %s, runway %s, cleared for takeoff." % [callsign, _wind_text(), o.runway_name])
	state = S.TAKEOFF
	if w.origin_ap:
		w.origin_ap.set_stop_bar(o.hold_name, false)


func update(dt: float) -> void:
	_cooldown -= dt
	if takeoff_pending and state == S.TAXI and w.traffic and not (w.traffic.runway_busy_for_departure(w.origin.code) or w.traffic.runway_occupied(w.origin.code) or w.traffic.departure_ahead(w.origin.code)):
		_say(w.origin.name + " Tower", "%s, the traffic is clear of the runway." % callsign)
		_clear_takeoff()
	var fm: FlightModel = w.fm
	var o: Dictionary = w.origin
	var d: Dictionary = w.dest
	# ------------------------------------------------ automatic calls
	match state:
		S.TAKEOFF:
			if not fm.on_ground and w.origin_ap and not w.origin_ap.stop_bar_on(o.hold_name):
				w.origin_ap.set_stop_bar(o.hold_name, true)
			if not fm.on_ground and fm.agl_ft > 1500.0:
				_say(o.name + " Tower", "%s, contact Departure on 124.35. Good day." % callsign)
				_pilot("124.35, %s, good day." % callsign)
				_say("Departure", "%s, radar contact. Climb flight level %d, follow the route." % [callsign, cruise_fl])
				state = S.DEPARTURE
		S.DEPARTURE:
			# Top of descent: about 3 nm per 1000 ft to lose, plus 10 nm to slow down.
			var tod_m: float = (maxf(fm.alt_ft - 3000.0, 0.0) / 1000.0 * 3.0 + 10.0) * 1852.0
			if w.dist_to_go_m < tod_m and w.route_progress >= w.route_len - 3 and w.fm.alt_ft > 1500.0:
				_give_approach()
		S.APPROACH:
			if w.dist_to_dest_m < 14000.0 and absf(w.loc_dev) < 3.0 and not (w.traffic and w.traffic.runway_occupied(d.code)):
				_say(d.name + " Approach", "%s, contact Tower 118.7." % callsign)
				_say(d.name + " Tower", "%s, %s, runway %s, cleared to land." % [callsign, _wind_text(), d.runway_name])
				state = S.LANDING
		S.LANDING:
			# Runway blocked when the player is close in: order a go-around.
			if not fm.on_ground and not w.go_around_active and not w.atc_go_around and fm.agl_ft < 800.0 and fm.agl_ft > 150.0 and w.dist_to_dest_m < 6000.0 \
					and w.traffic and w.traffic.runway_occupied(d.code) \
					and w.traffic.runway_free_eta(d.code) > w.dist_to_dest_m / maxf(fm.gs_kt * 0.5144, 30.0) - 8.0:
				_say(d.name + " Tower", "%s, GO AROUND, I say again GO AROUND, %s is still on the runway. Climb straight ahead." % [callsign, w.traffic.blocking_name(d.code)])
				w.order_go_around("ATC: go around - runway occupied")
				if OS.get_environment("SKY_DEBUG") != "": print("DBG GA ", w.traffic.debug_dump(d.code))
			if fm.on_ground and fm.gs_kt < 40.0 and w.landed:
				_say(d.name + " Tower", "%s, vacate when able, contact Ground on 121.9." % callsign)
				state = S.LANDED
		S.TAXI_IN:
			if w.at_gate and fm.gs_kt < 0.5:
				_say(d.name + " Ground", "%s, parking approved. Set the parking brake, then shut down." % callsign)
				state = S.DONE
		S.DONE:
			if w.sys.parking_brake and fm.gs_kt < 0.5 and w.landed:
				_say("Ground crew", "Chocks are in, Captain. You can shut down the engines.")
				state = S.SHUTDOWN
		S.SHUTDOWN:
			if w.secured():
				_say("Ground crew", "Engines off, bridge connected, plane secured. Thanks, see you next flight!")
				state = S.SECURED

	# ------------------------------------------------ violations
	if fm.gs_kt > 4.0 and fm.on_ground and state in [S.PARKED, S.CLEARANCE, S.STARTUP] and not _warned.has("taxi"):
		_warned["taxi"] = true
		_say(o.name + " Ground", "%s, hold position, you are not cleared to taxi." % callsign)
		violation.emit("Taxied without clearance", 15)
	if fm.ias_kt > 50.0 and fm.on_ground and w.on_runway and state < S.TAKEOFF and not _warned.has("to"):
		_warned["to"] = true
		_say(o.name + " Tower", "%s, you were NOT cleared for takeoff! Possible pilot deviation, call the tower after landing." % callsign)
		violation.emit("Took off without clearance", 25)
	# Runway incursion: on the runway without a takeoff clearance while a plane is landing.
	if fm.on_ground and w.on_runway and state >= S.STARTUP and state < S.TAKEOFF and not w.monitor.took_off and not _warned.has("incursion") \
			and w.traffic and (w.traffic.runway_busy_for_departure(o.code) or w.traffic.runway_occupied(o.code)):
		_warned["incursion"] = true
		_say(o.name + " Tower", "%s, hold position! You are on the runway without a clearance, traffic on final." % callsign)
		violation.emit("Runway incursion - entered the runway without clearance with traffic landing", 20)
	if fm.touchdown_event and w.monitor.took_off and w.traffic and w.traffic.runway_occupied(d.code) and not _warned.has("occ"):
		_warned["occ"] = true
		if OS.get_environment("SKY_DEBUG") != "": print("DBG OCC ", w.traffic.debug_dump(d.code))
		_say(d.name + " Tower", "%s, you landed on an occupied runway!" % callsign)
		violation.emit("Landed while another plane was still on the runway", 25)
	if fm.touchdown_event and state in [S.DEPARTURE, S.APPROACH] and not _warned.has("ldg"):
		_warned["ldg"] = true
		_say(d.name + " Tower", "%s, you landed without a landing clearance." % callsign)
		violation.emit("Landed without clearance", 20)
		state = S.LANDING


static func _cap(t: String) -> String:
	return t.left(1).to_upper() + t.substr(1)
