extends SceneTree
## Run with --headless --script res://tests/medium_maps_revision.gd
const Doc = preload("res://scripts/map_editor/document.gd")
const Bake = preload("res://scripts/map_editor/bake.gd")
const Rules = preload("res://scripts/core/map_rules.gd")
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok:bool, label:String) -> void:
	if not ok:
		printerr("FAIL ",label)
		failures+=1

func run() -> void:
	var surface = load("res://scripts/components/unit_environment.gd")
	var session = root.get_node("Session")
	session.save_path="user://medium-map-test.json"
	session.reset_formation()
	session.create_room()
	var doc=Doc.new()
	doc.reset(Vector2i(96,60),"[M]测试")
	check(doc.data.items.size()==5 and Bake.validate(doc)=="","medium editor defaults")
	doc.data.items.remove_at(0)
	check(not Bake.validate(doc).is_empty(),"medium editor rejects a lost base")
	for key in ["NEWCITY_01","HK_XMAS","HK_NEWYEAR"]:
		check(Doc.HK.read(doc,key) and Bake.validate(doc)=="","HK editor "+key)
	var total:=0
	for item in session.map_catalog:
		if not str(item.name).begins_with("[M]"): continue
		total+=1
		session.select_map(item.id)
		var map: Dictionary = session.city
		check(map.id==item.id and map.name==item.name and session.room.capacity==18,"selection "+item.id)
		for team in 2:
			var hqs:Array = map.bases.filter(func(b):return int(b.owner)==team)
			check(hqs.size()==2,"base count "+item.id)
			if hqs.size()==2:
				check(Rules.marker_label(map,hqs[0])!=Rules.marker_label(map,hqs[1]),"distinct markers "+item.id)
		print("MEDIUM ",map.name," bases=",map.bases.size())
	var room=load("res://scenes/main_menu/pages/lobby/room.tscn").instantiate()
	root.add_child(room)
	var selector:OptionButton=room.find_child("MapSelector",true,false)
	var index:int=session.map_catalog.find_custom(func(m):return m.id=="PVP_FOREST_PASS")
	if index<0 or selector==null:
		printerr("FAIL no selector or forest")
		quit(1)
		return
	check("WIP" in selector.get_item_text(index),"WIP visible in editor room")
	selector.select(index)
	selector.item_selected.emit(index)
	var forest:Dictionary=session.city
	check(forest.id=="PVP_FOREST_PASS" and forest.name=="[M]森林战线" and session.room.map==forest.id,"forest room")
	room.queue_free()
	await process_frame
	session.room.team_size=18
	session.room.enemies=18
	var world=load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	await physics_frame
	var city=world.city
	check(world.actors.size()==36,"full local roster")
	check(forest.points.size()==7 and forest.sprites.size()==68,"markers and buildings")
	# The point sprite and capture trigger share the centre of the Tiled apron.
	var pads := [Vector2(53,11),Vector2(53,85),Vector2(59,49),Vector2(84,48),Vector2(109,49),Vector2(116,11),Vector2(116,85)]
	for point in forest.points:
		var centre:Vector2 = pads[int(point.number)-1] * forest.tileWidth
		check(centre==Vector2(point.x,point.y),"capture centre "+point.id)
		check(city.point_beacons[point.id].get_parent().position==centre,"sprite centre "+point.id)
		check(city.relief.ground(centre)==0.0,"level apron "+point.id)
	var heights:PackedFloat32Array = city.relief.heights
	check(heights.has(10.0) and heights.has(20.0),"two levels of grass terraces")
	var matches := true
	for i in heights.size():
		if (heights[i]>0.0)!=(forest.mountainTileMask[i]=="1"): matches=false
	check(matches,"mountain mask agrees with the terrain")
	check(forest.terrainChunks.size()==18,"terrain")
	for page in forest.terrainChunks:
		var tex=load("res://assets/"+page.file)
		check(tex!=null and tex.get_size()==Vector2(page.width,page.height)/(2.5*forest.battleScale)+Vector2.ONE*4,"terrain "+page.file)
	for team in 2:
		check(world.recall_bases(team).size()==2,"both bases online")
	for actor in world.actors:
		check(not surface.water_at(forest,actor.position) and not city.grid.is_point_solid(city.cell_for(actor.position)),"spawn "+str(actor.actor_id))
	for b in forest.bases:
		var start:=Vector2(b.x,b.y)+Vector2(320 if b.owner==0 else -320,0)*float(forest.battleScale)
		check(not city.grid.is_point_solid(city.cell_for(start)),"HQ approach "+b.id)
		for point in forest.points:
			var p:=Vector2(point.x,point.y)
			check(not city.grid.is_point_solid(city.cell_for(p)) and not surface.water_at(forest,p),"clear "+point.id)
			check(not city.route(start,p).is_empty(),b.id+" to "+point.id)
	var walls:=0
	for sprite in forest.sprites:
		var key:String=sprite.buildingId
		check(city.buildings.has(key) and city.building_sprites.has(key),"bound "+key)
		if not key.begins_with("wall-"): continue
		walls+=1
		city.apply_building_health(key,0.0)
		check(city.building_sprites[key].sprite.texture==city.props.texture(sprite.destroyedFile),"ruin "+key)
	await physics_frame
	await physics_frame
	check(walls==24,"wall segments")
	for key in city.buildings:
		if str(key).begins_with("wall-"):check(city.buildings[key].body.collision_layer==0,"wall opens "+key)
	var enemies:Array=world.recall_bases(1)
	for i in 2:
		var hq=city.buildings["hq-"+str(enemies[i].id)]
		world.city.damage_building(hq.body,{"damageComponents":{"shell":99999999},"type":"shell"},world.player)
		check(world.recall_bases(1).size()==1-i,"loss of one headquarters")
		check(world.ended==(i==1),"finish after second HQ")
	print("MEDIUM_RESULT maps=",total," actors=",world.actors.size()," walls=",walls," failures=",failures)
	world.queue_free()
	await process_frame
	quit(failures)

