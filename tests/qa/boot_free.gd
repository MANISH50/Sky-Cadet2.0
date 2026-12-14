extends SceneTree
## Boot for the free play-through harness: $G --headless --path . -s res://tests/qa/boot_free.gd

func _initialize() -> void:
	var n: Node = load("res://tests/qa/free_play.gd").new()
	root.add_child.call_deferred(n)
