class_name LessonRunner
extends RefCounted
## Runs a data-driven training lesson. Each step has instructor text, an optional control
## to highlight, and a condition (a Godot Expression) that must become true to advance.
## Condition variables:  s = AircraftSystems, f = FlightModel, w = Flight scene, ap = Autopilot

signal step_changed(index: int, step: Dictionary)
signal finished

var lesson: Dictionary
var steps: Array = []
var index := -1
var step_time := 0.0
var done := false
var _expr: Expression
var _ctx: Array = []
var _satisfied_time := 0.0


func setup(lesson_data: Dictionary, ctx: Array) -> void:
	lesson = lesson_data
	steps = lesson_data.get("steps", [])
	_ctx = ctx


func start() -> void:
	_go(0)


func current() -> Dictionary:
	if index < 0 or index >= steps.size():
		return {}
	return steps[index]


func needs_next_button() -> bool:
	return current().get("cond", "") == ""


func next_pressed() -> void:
	if needs_next_button():
		_go(index + 1)


## Used by REWIND to return to an earlier step.
func jump_to(i: int) -> void:
	done = false
	_go(clampi(i, 0, steps.size() - 1))


func _go(i: int) -> void:
	index = i
	step_time = 0.0
	_satisfied_time = 0.0
	if index >= steps.size():
		done = true
		finished.emit()
		return
	var cond: String = steps[index].get("cond", "")
	_expr = null
	if cond != "":
		_expr = Expression.new()
		var err := _expr.parse(cond, ["s", "f", "w", "ap"])
		if err != OK:
			push_error("Lesson %s step %d: bad condition '%s': %s" % [lesson.get("id"), index, cond, _expr.get_error_text()])
			_expr = null
	step_changed.emit(index, steps[index])


func evaluate() -> bool:
	if _expr == null:
		return false
	var result = _expr.execute(_ctx, null, false)
	if _expr.has_execute_failed():
		return false
	return bool(result)


func update(dt: float) -> void:
	if done or index < 0:
		return
	step_time += dt
	if _expr == null:
		return
	var min_time: float = float(current().get("min_time", 1.2))
	if evaluate():
		_satisfied_time += dt
		if step_time >= min_time and _satisfied_time >= float(current().get("hold", 0.0)):
			_go(index + 1)
	else:
		_satisfied_time = 0.0


## Replace {v1} style tokens with live values from the flight scene.
static func format_text(text: String, tokens: Dictionary) -> String:
	var t := text
	for k in tokens:
		if k.begins_with("_"):
			continue
		t = t.replace("{" + k + "}", str(tokens[k]))
	# Whole words that depend on the plane (POWER / TO / CLB on the Prop 72, yoke vs stick)
	# and on the invert-pitch setting ("stick DOWN" means nose up normally).
	var words: Dictionary = tokens.get("_words", {})
	for wd in words:
		var re := RegEx.create_from_string("\\b" + str(wd) + "\\b")
		t = re.sub(t, "\u0001" + str(wd) + "\u0001", true)
	for wd in words:
		t = t.replace("\u0001" + str(wd) + "\u0001", str(words[wd]))
	return t
