extends SceneTree
func _initialize():
	call_deferred("run")
func owned(node, root_node):
	for child in node.get_children():
		child.owner = root_node
		owned(child, root_node)
func save_scene(node, path):
	owned(node, node)
	var packed = PackedScene.new()
	assert(packed.pack(node) == OK)
	assert(ResourceSaver.save(packed, path) == OK)
func run():
	var menu = load("res://scenes/main_menu/menu.tscn").instantiate()
	root.add_child(menu)
	for field in ["nav", "content_title", "content_hint", "breadcrumb", "body", "sidebar", "brand", "outer", "settings_button", "page_content"]:
		menu.get(field).name = field.to_pascal_case()
	for key in menu.primary_buttons:
		menu.primary_buttons[key].name = "Primary_" + key
	save_scene(menu, "res://scenes/main_menu/menu.tscn")
	root.get_node("Session").create_room()
	var battle = load("res://scripts/battle_screen.gd").new()
	root.add_child(battle)
	for field in ["status", "message_panel", "message_text", "resume_button", "pause_button", "weapon_bar"]:
		battle.get(field).name = field.to_pascal_case()
	for i in range(3):
		battle.weapons[i].name = "Weapon%d" % i
	battle.message_panel.get_child(0).get_child(2).name = "LeaveButton"
	battle.hud.name = "HUD"
	save_scene(battle.hud, "res://scenes/battle/pages/battle_hud.tscn")
	quit()