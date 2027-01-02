extends SceneTree
func _initialize():call_deferred("run")
func run():
 var panel=load(get_script().resource_path.get_base_dir()+"/shadow_panel.gd").new()
 root.add_child(panel)
 panel.run()
