extends Node
## Runs the existing offline battle scene against an isolated in-memory draft.
signal finished
var battle
var prior := {}
var layer:CanvasLayer

func begin(map:Dictionary, count:int):
	for key in ["city","room","formation","task_states","last_result","save_path"]:
		prior[key]=Session.get(key)
	Session.save_path="user://map_editor/playtest.json"
	Session.task_states={}
	Session.last_result={}
	Session.reset_formation()
	Session.city=map
	Session.room={"name":"地图试战","map":map.id,"enemies":count,"team_size":count,"duration":1200,"target":100,
		"ready":true,"spawn":1,"faction":false,"unit_cost_limit":0,"formation_cost_limit":0,"capacity":18,
		"player_team":0,"submode":"order","ai_difficulty":"hard"}
	MapCache.set_map(map)
	battle=load("res://scenes/battle/battle_screen.tscn").instantiate()
	add_child(battle)
	battle.returned.connect(close)
	# Practice never settles currency, experience or tasks.
	battle.world.match_finished.disconnect(battle._show_result)
	battle.world.match_finished.connect(func(_result):close())
	var city=battle.world.city
	if not city.building_shadows:
		city.building_shadows=Node2D.new()
		city.building_shadows.visible=Session.settings.shadows
		city.add_child(city.building_shadows)
		city.move_child(city.building_shadows,map.terrainChunks.size()+1)
		city.building_shadows.draw.connect(city._draw_building_shadows)
	layer=CanvasLayer.new()
	layer.layer=112
	add_child(layer)
	var back := ExitButton.new()
	back.text="  F2  返回地图编辑  "
	back.theme=load("res://assets/ui/themes/project_war.tres")
	layer.add_child(back)
	back.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	back.position.y-=86
	back.pressed.connect(close)
	battle.selection_remaining=0.0
	battle._deploy()
	# Skip the carrier cinematic on repeated tests, still let the normal landing cleanup run.
	if not battle.deploying: battle.intro_remaining=0.01

class ExitButton extends Button:
	func _input(event):
		if event is InputEventKey and event.pressed and not event.echo and event.keycode==KEY_F2:
			get_viewport().set_input_as_handled()
			pressed.emit()

func close():
	if not is_instance_valid(battle):return
	battle.world.suspended=true
	battle.queue_free()
	battle=null
	layer.queue_free()
	await get_tree().process_frame
	restore()
	finished.emit()
	queue_free()

func restore():
	if prior.is_empty():return
	for key in prior:Session.set(key,prior[key])
	MapCache.set_map(Session.city)
	prior.clear()

func _exit_tree():
	restore()

