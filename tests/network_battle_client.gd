extends SceneTree
func _initialize():call_deferred("run")
func run():root.add_child(load("res://scripts/debug/network_smoke.gd").new())
