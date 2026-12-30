extends SceneTree

const ID := "PVP_RIVER_DAY"
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(value: bool, label: String) -> void:
	if not value:
		print("FAIL ",label)
		failures += 1

func run() -> void:
	var environment_rules = load("res://scripts/components/unit_environment.gd")
	var session = root.get_node("Session")
	session.save_path = "user://river-test.json"
	session.reset_formation()
	session.create_room()
	var room = load("res://scenes/main_menu/pages/lobby/room.tscn").instantiate()
	root.add_child(room)
	var selector: OptionButton = room.find_child("MapSelector",true,false)
	var index: int = session.map_catalog.find_custom(func(m):return m.id==ID)
	if index<0 or selector==null:
		printerr("Missing map or room selector")
		quit(1)
		return
	selector.select(index)
	selector.item_selected.emit(index)
	var map: Dictionary = session.city
	check(map.id==ID and map.name==selector.get_item_text(index) and session.room.map==ID,"room selection")
	check(session.room.capacity==18 and map.timeOfDay=="random" and map.timeMode=="cycle","random start and capacity")
	check(map.width==map.columns*100 and map.height==map.rows*100 and map.waterTileMask.length()==map.columns*map.rows,"map extents")
	check(map.bases.size()==4 and map.spawns.size()==2 and map.points.size()==5,"anchors")
	room.queue_free()
	await process_frame
	for y in int(map.rows):
		for x in int(map.columns):
			var wet: bool = x>=71 and x<=87 and not (y in [16,17,18,48,49,50,80,81,82] or x>=74 and x<=84 and y>=44 and y<=54)
			if wet != environment_rules.water_at(map,Vector2(x+0.5,y+0.5)*map.tileHeight):
				check(false,"bridge or bank %d,%d"%[x,y])
				break
	session.room.team_size = 3
	session.room.enemies = 3
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	var city = world.city
	check(world.actors.size()>=6,"match spawned")
	for chunk in map.terrainChunks:
		var texture = load("res://assets/"+chunk.file)
		check(texture and texture.get_size()==Vector2(chunk.width,chunk.height)/(2.5*map.battleScale)+Vector2.ONE*4,"terrain "+chunk.file)
	for hq in map.bases:
		var pos := Vector2(hq.x,hq.y)
		var spawn := pos+Vector2(320 if int(hq.owner)==0 else -320,0)*float(map.battleScale)
		check(not environment_rules.water_at(map,pos) and not city.grid.is_point_solid(city.cell_for(spawn)),"safe HQ "+hq.name)
		for point in map.points:
			var center := Vector2(point.x,point.y)
			check(not environment_rules.water_at(map,center),"dry point "+point.id)
			check(not city.route(spawn,center).is_empty(),"route "+hq.name+" -> "+point.name)
			for wall in city.walls:
				check(not wall.grow(360*map.battleScale).has_point(center),"objective clearance "+point.id)
	for item in map.sprites:
		check(city.building_sprites.has(item.buildingId) and city.buildings.has(item.buildingId),"building "+item.file)
	if DisplayServer.get_name()!="headless":
		for i in 6: await process_frame
		await RenderingServer.frame_post_draw
		root.get_node("MapCache").texture().get_image().save_png("res://Tester/RiverDay/minimap.png")
	var variants := {}
	for item in map.sprites:
		var id: String = item.buildingId
		check(item.destroyedFile==item.file.get_basename()+"-ruin.png","rubble mapping "+id)
		if variants.has(item.file): continue
		variants[item.file] = id
		var sprite: Sprite2D = city.building_sprites[id].sprite
		var initial := sprite.texture
		city.apply_building_health(id,0.0)
		check(sprite.texture!=initial and sprite.texture==load("res://assets/"+item.destroyedFile),"ruins "+id)
		check(sprite.texture.get_size()==initial.get_size(),"rubble size "+id)
	check(variants.size()==11,"unique destruction variants")
	await process_frame
	await physics_frame
	for id in variants.values():
		check(city.buildings[id].body.collision_layer==0,"collision removal "+id)
	print("CHECK ",map.name," ",world.actors.size()," actors, ",map.sprites.size()," destructibles, 20 routes, ",failures," failures")
	quit(failures)
