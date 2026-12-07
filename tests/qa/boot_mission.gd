extends SceneTree
## Boot for the mission play-through harness: $G --headless --path . -s res://tests/qa/boot_mission.gd

func _initialize() -> void:
	var n: Node = load("res://tests/qa/mission_play.gd").new()
	root.add_child.call_deferred(n)
