class_name Coach
extends RefCounted
## Always-on coach: looks at the live state and picks ONE thing for the player to do next,
## in plain English. Rules live in data/coach.json and are checked in order:
##   recover - something is going wrong right now (also used in lessons)
##   step    - the next real-world procedure step
##   wait    - nothing to do, explain what is happening
##   hint    - keep flying advice
## The flight scene shows the current rule, highlights its control, and asks HandHint to
## demonstrate it when the player hesitates.

signal changed(rule: Dictionary)

const EVAL_INTERVAL := 0.1
const MIN_SHOW := 2.0          # seconds a step stays up before a non-urgent change

var w
var rules: Array = []
var current: Dictionary = {}
var shown_t := 0.0             # time the current rule has been on screen
var demos := 0                 # how many times the hand has demonstrated it
var recover_only := false      # lessons: only recovery rules (lesson steps do the rest)
var _eval_t := 0.0


func setup(flight) -> void:
	w = flight
	var f := FileAccess.open("res://data/coach.json", FileAccess.READ)
	var data = JSON.parse_string(f.get_as_text()) if f else []
	for r in data:
		var e := Expression.new()
		if e.parse(str(r.when), ["s", "f", "w", "ap"]) != OK:
			push_error("Coach rule %s: %s" % [r.id, e.get_error_text()])
			continue
		r["_expr"] = e
		rules.append(r)


func _true(r: Dictionary) -> bool:
	var e: Expression = r._expr
	var v = e.execute([w.sys, w.fm, w, w.ap], null, false)
	return not e.has_execute_failed() and bool(v)


## Returns the first matching rule (or {}).
func pick() -> Dictionary:
	for r in rules:
		if recover_only and r.kind != "recover" and not (r.get("lesson", false) and w.lesson_hand_hints):
			continue
		if _true(r):
			return r
	return {}


func is_recovery() -> bool:
	return not current.is_empty() and current.kind == "recover"


func update(dt: float) -> void:
	shown_t += dt
	_eval_t -= dt
	if _eval_t > 0.0:
		return
	_eval_t = EVAL_INTERVAL
	var best := pick()
	var cur_id: String = current.get("id", "")
	var best_id: String = best.get("id", "")
	if best_id == cur_id:
		return
	# Urgent problems switch immediately; otherwise let the player read the step first,
	# unless the current step is already done (no longer true).
	var urgent: bool = not best.is_empty() and best.kind == "recover"
	var cur_still := not current.is_empty() and _true(current)
	if not urgent and cur_still and shown_t < MIN_SHOW:
		return
	current = best
	shown_t = 0.0
	demos = 0
	changed.emit(current)


func reset() -> void:
	current = {}
	shown_t = 0.0
	demos = 0
	_eval_t = 0.0
