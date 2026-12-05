extends SceneTree
func _initialize():call_deferred("run")
func run():root.add_child(load("res://server/battle_worker.gd").new())
