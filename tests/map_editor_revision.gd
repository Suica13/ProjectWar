extends SceneTree
## Run with a rendering backend and an isolated user directory.
const SCENE := "res://scenes/map_editor/map_editor.tscn"
const Doc = preload("res://scripts/map_editor/document.gd")
const Bake = preload("res://scripts/map_editor/bake.gd")

var failures:=0
var ui
var board
func _initialize():call_deferred("run")

func check(ok:bool,note:String):
	if not ok:failures+=1
	print("OK " if ok else "FAIL ",note)

func mouse(pos:Vector2,pressed:bool):
	var event:=InputEventMouseButton.new()
	event.button_index=MOUSE_BUTTON_LEFT
	event.position=pos
	event.pressed=pressed
	root.push_input(event,true)

func stroke(a:Vector2,b:Vector2):
	var origin:Vector2=board.global_position+board.offset
	mouse(origin+a*board.zoom,true)
	var move:=InputEventMouseMotion.new()
	move.button_mask=MOUSE_BUTTON_MASK_LEFT
	move.position=origin+b*board.zoom
	move.relative=(b-a)*board.zoom
	root.push_input(move,true)
	mouse(move.position,false)

func capture(label:String):
	await RenderingServer.frame_post_draw
	var dir:="res://Tester/EditorCheck/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	root.get_texture().get_image().save_png(dir+label+".png")

func run():
	var EnvironmentRules=load("res://scripts/components/unit_environment.gd")
	var session=root.get_node("Session")
	var previous=session.city
	var save_path=session.save_path
	var prior_tasks=session.task_states
	var previous_form=session.formation
	ui=load(SCENE).instantiate()
	root.add_child(ui)
	board=ui.board
	var doc=ui.doc
	for i in 6:await process_frame
	await capture("overview")
	check(board.size.x>500 and board.size.y>300,"canvas layout")
	check(ui.tools.point.get_global_rect().end.y<=ui.tools.point.get_parent().get_parent().get_global_rect().end.y+1,"all tools visible")
	check(Bake.validate(doc).is_empty(),"sample valid")
	var initial:Dictionary=doc.data.duplicate(true)
	var riverbed:=Vector2(480,240)
	ui.choose("water")
	stroke(riverbed,riverbed)
	check(doc.cell_at(15,7)==2 and doc.data.cells[doc.cell_index(15,7)]==1,"water retains underlying grass")
	board.erase_water=true
	stroke(riverbed,riverbed)
	check(doc.cell_at(15,7)==1,"removing water reveals grass")
	board.erase_water=false
	ui.history(false)
	ui.history(false)
	check(initial==doc.data,"independent brush undo")
	var legacy:=initial.duplicate(true)
	legacy.version=1
	for i in legacy.cells.size():
		if legacy.water[i]:legacy.cells[i]=2
	legacy.erase("water")
	legacy.erase("templates")
	var name_legacy:="legacy_"+str(Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Doc.FOLDER))
	var path_legacy:=Doc.FOLDER.path_join(name_legacy+".json")
	var file:=FileAccess.open(path_legacy,FileAccess.WRITE)
	file.store_string(JSON.stringify(legacy))
	file.close()
	var converted:=Doc.new()
	check(converted.open_draft(name_legacy) and converted.data.cells==initial.cells and converted.data.water==initial.water,"legacy split on open")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path_legacy))
	var deck_at:=Vector2i(1536,480)
	board.refresh(true)
	await RenderingServer.frame_post_draw
	var deck_color:Color=board.surface.get_texture().get_image().get_pixelv(deck_at)
	ui.choose("bridge")
	ui.layer_buttons.bridges.button_pressed=false
	check(board.tool=="select","no drawing on hidden bridge layer")
	await RenderingServer.frame_post_draw
	var water_color:Color=board.surface.get_texture().get_image().get_pixelv(deck_at)
	ui.layer_buttons.water.button_pressed=false
	await RenderingServer.frame_post_draw
	var road_color:Color=board.surface.get_texture().get_image().get_pixelv(deck_at)
	await capture("underlay")
	ui.layer_buttons.roads.button_pressed=false
	await RenderingServer.frame_post_draw
	var ground_color:Color=board.surface.get_texture().get_image().get_pixelv(deck_at)
	check(water_color!=deck_color and water_color!=road_color and ground_color!=road_color,"hide bridge, water and roads in succession")
	check(not doc.dirty(),"visibility is preview only")
	for b in ui.layer_buttons.values():b.button_pressed=true
	var p:=Vector2(1152,448)
	var q:=Vector2(1776,448)
	ui.choose("water")
	stroke(Vector2(320,240),Vector2(896,240))
	check(doc.dirty() and doc.cell_at(18,7)==2 and doc.past.size()==1,"paint with real mouse events")
	ui.history(false)
	check(initial==doc.data and not doc.dirty(),"undo whole stroke")
	ui.history(true)
	check(doc.cell_at(18,7)==2,"redo")
	ui.history(false)
	ui.choose("road")
	stroke(p,q)
	check(doc.future.is_empty() and doc.data.items.back().kind=="road","fork clears redo")
	ui.history(false)
	ui.choose("curve")
	stroke(Vector2(720,320),Vector2(2320,320))
	ui.choose("select")
	if not board.selected.is_empty():
		stroke(Doc.control(board.selected), Vector2(1520,128))
		check(Doc.control(board.selected)==Vector2(1520,128),"drag control point")
		await capture("road")
		ui.history(false)
		ui.history(false)
	else: check(false,"select curve")
	ui.choose("grass")
	board.bucket=true
	stroke(Vector2(560,250),Vector2(560,250))
	board.bucket=false
	check(doc.cell_at(16,7)==1,"fill respects existing grass")
	ui.choose("paving")
	board.bucket=true
	stroke(Vector2(560,250),Vector2(560,250))
	board.bucket=false
	check(doc.cell_at(16,7)==0 and doc.cell_at(80,7)==1,"fill bounded")
	ui.history(false)
	ui.choose("tree")
	stroke(Vector2(400,160),Vector2(800,160))
	check(doc.data.items.size()>initial.items.size()+6,"tree stroke")
	ui.history(false)
	check(doc.data.items.size()==initial.items.size(),"tree undo")
	var removed:Dictionary=doc.data.items.filter(func(o):return o.kind=="bridge")[0]
	board.selected=removed
	board.remove_selected()
	var location:=Vector2(1536,480)*2.5
	var water_sample:={"tileWidth":20,"tileHeight":20,"columns":384,"rows":240,"waterTileMask":Bake.water(doc)}
	check(EnvironmentRules.water_at(water_sample,location),"water returns after deleting bridge")
	ui.choose("bridge")
	stroke(Vector2(1024,480),Vector2(2048,480))
	water_sample.waterTileMask=Bake.water(doc)
	check(not EnvironmentRules.water_at(water_sample,location),"new bridge gives dry deck")
	ui.place_asset("tower")
	stroke(Vector2(112,144),Vector2(112,144))
	ui.choose("select")
	stroke(Vector2(112,144),Vector2(144,176))
	check(doc.data.items.back().get("asset")=="tower" and Doc.start(doc.data.items.back())==Vector2(144,176),"place and move building")
	ui.setting("weather","rain")
	ui.setting("angle",25)
	var title:="test_"+str(Time.get_ticks_usec())
	check(doc.save_as(title)=="" and not doc.dirty(),"save")
	var loaded=Doc.new()
	check(loaded.open_draft(title) and loaded.data.items.size()==doc.data.items.size() and loaded.data.weather=="rain" and loaded.data.angle==25,"reload")
	loaded.data.angle=32
	check(loaded.save_as(title)=="" and loaded.open_draft(title) and loaded.data.angle==32,"overwrite")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Doc.FOLDER.path_join(title+".json")))
	ui.setting("weather","clear")
	ui.players=3
	ui.new_dialog()
	await capture("new")
	ui.get_node("%Shade").hide()
	var original_edit:Dictionary=doc.data.duplicate(true)
	for pass_index in 2:
		if pass_index==1:
			doc.reset(Doc.SIZES[0],"试战")
			ui.after_load()
			await process_frame
			ui.choose("river")
			stroke(Vector2(800,0),Vector2(800,1264))
			ui.choose("select")
			check(board.selected.get("kind")=="river","river painted")
			var mask:={"tileWidth":20,"tileHeight":20,"columns":256,"rows":160,"waterTileMask":Bake.water(doc)}
			check(EnvironmentRules.water_at(mask,Doc.line(board.selected)[20]*2.5),"curved water mask")
			ui.choose("bridge")
			stroke(Vector2(640,640),Vector2(1280,640))
			ui.choose("select")
			mask.waterTileMask=Bake.water(doc)
			check(not EnvironmentRules.water_at(mask,Vector2(960,640)*2.5),"bridge across curved water")
			await process_frame
			await capture("bend")
		if pass_index==0:
			ui.layer_buttons.water.button_pressed=false
			ui.layer_buttons.bridges.button_pressed=false
		print("START TRIAL ",pass_index)
		await ui.launch()
		if not is_instance_valid(ui.play):
			check(false,"trial entry")
			break
		var screen=ui.play.battle
		var world=screen.world
		check(not screen.deploying and world.actors.size()==6,"deployed 3v3")
		check(session.city.id=="EDITOR_LOCAL" and session.save_path!=save_path and session.task_states.is_empty(),"practice session")
		check(not world.match_finished.is_connected(screen._show_result),"no profile settlement")
		if pass_index==0:
			check(world.city.buildings.has("hq-base-A") and world.city.buildings.has("hq-base-X"),"both bases")
			check(not EnvironmentRules.water_at(session.city,location) and EnvironmentRules.water_at(session.city,location+Vector2(0,200)),"battle water mask")
			var deck_page:Image=ui.bake.textures[1].get_image()
			check(deck_page.get_pixel(514,482)==deck_color and deck_page.get_pixel(514,562)!=ground_color,"trial includes hidden bridge and water")
			for i in 150:await physics_frame
			check(world.elapsed>0 and not world.suspended,"intro ends and simulation advances")
			await capture("match")
			var id="draft-"+str(doc.data.items.back().id)
			world.city.apply_building_health(id,0)
			await physics_frame
			await physics_frame
			check(world.city.buildings[id].body.collision_layer==0 and world.city.building_sprites[id].sprite.texture!=null,"destroyed building")
		else:
			await process_frame
			check(session.city.width==5120 and world.city.buildings.size()==10,"blank map")
		var key:=InputEventKey.new()
		key.keycode=KEY_F2
		key.pressed=true
		root.push_input(key,true)
		for i in 5:await process_frame
		check(not is_instance_valid(ui.play) and ui.get_node("Interface").visible,"return to editing")
		check(session.city==previous and session.save_path==save_path and session.task_states==prior_tasks and session.formation==previous_form,"session restored")
		if pass_index==0:
			check(original_edit==doc.data,"draft unchanged")
			check(not board.ground.enabled("water") and not board.ground.enabled("bridges"),"trial restores layer preview")
			for b in ui.layer_buttons.values():b.button_pressed=true
	doc.reset(Doc.SIZES.back(),"大型地图")
	ui.after_load()
	await process_frame
	await RenderingServer.frame_post_draw
	check(board.surface.get_texture().get_size()==Vector2(5120,3200),"largest terrain viewport")
	print("EDITOR FAILURES ",failures)
	quit(int(failures!=0))

