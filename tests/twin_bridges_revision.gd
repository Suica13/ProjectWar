extends SceneTree

var failures := 0

func _initialize():
	call_deferred("run")

func check(ok: bool, label: String):
	if not ok:
		print("FAIL ", label)
		failures += 1

func run():
	var terrain = load("res://scripts/components/unit_environment.gd")
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size = 3
	session.room.enemies = 3
	session.select_map("PVP_NY_1")
	var city = session.city
	check(city.id=="PVP_NY_1" and session.room.capacity==18, "room selection")
	check(city.bases.size()==4 and city.points.size()==6,"object layers")
	for site in city.points:
		for suffix in ["_Light",""]:
			check(city.sprites.any(func(item):return item.file.ends_with("/ControlPoint_A"+suffix+".png") and item.x==site.x and item.y==site.y),"point art "+site.id+suffix)
	check(city.width==16000 and city.height==10000 and city.tileWidth==100 and city.tileHeight==100,"scaled city")
	check(city.waterTileMask.length()==city.columns*city.rows, "mask dimensions")
	var tile := float(city.tileWidth)
	for side in [0,1]:
		for cell in [Vector2i(17,2),Vector2i(28,26),Vector2i(33,42),Vector2i(40,70),Vector2i(40,78)]:
			var x: int = cell.x if side==0 else 159-cell.x
			check(terrain.water_at(city,Vector2(x+0.5,cell.y+0.5)*tile),"river %s / %s" % [x,cell.y])
		var start := 28 if side==0 else 108
		for y in range(72,76):
			for u in range(start-1,start+25):
				check(not terrain.water_at(city,Vector2(u+0.5,y+0.5)*tile),"bridge continuity")
		for x in [start+1,start+22]:
			check(not terrain.water_at(city,Vector2(x+0.5,70.5)*tile),"dry quay")
	check(not terrain.water_at(city,Vector2(80,90)*tile),"peninsula terminus")
	check(terrain.water_at(city,Vector2(80,95)*tile),"southern bay")
	for base in city.bases:
		check(not terrain.water_at(city,Vector2(base.x,base.y)),"dry HQ "+base.id)
	check(city.sprites.size()>=180,"dense urban blocks")
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	var map = world.city
	var rules = preload("res://scripts/core/map_rules.gd")
	check(city.has("lightAngle"), "Tiled light angle exported")
	check(map.shadow_direction.is_equal_approx(rules.shadow_direction(city)), "map projection direction")
	check(rules.shadow_direction({}).is_equal_approx(Vector2.UP.rotated(deg_to_rad(-10.0))), "legacy light angle")
	check(rules.shadow_direction({"lightAngle":90.0}).is_equal_approx(Vector2.RIGHT), "clockwise light angle")
	for point in city.points:
		var target := Vector2(point.x,point.y)
		check(not terrain.water_at(city,target),"dry point")
		for wall in map.walls:
			check(not wall.grow(180*city.battleScale).has_point(target),"point clearance "+point.id)
		for hq in city.bases:
			var spawn := Vector2(hq.x,hq.y) + Vector2(320 if hq.owner==0 else -320,0)*float(city.battleScale)
			check(not map.route(spawn,target).is_empty(),"route "+hq.id+" - "+point.id)
	check(city.sprites.filter(func(s):return s.get("label")=="ControlPoint_A").size()==12,"six control points with lights")
	for item in city.sprites:
		if item.get("label")=="ControlPoint_A":continue
		check(map.buildings.has(item.buildingId),"collision for "+item.file)
		var sprite: Sprite2D = map.building_sprites[item.buildingId].sprite
		check(sprite.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST, "pixel sampling for "+item.file)
		check(ResourceLoader.exists("res://assets/"+item.destroyedFile),"ruins")
	if DisplayServer.get_name()!="headless":
		var shadows = world.get_children().filter(func(n):return n.get_script()==load("res://scripts/components/unit_shadows.gd"))[0]
		var previous: bool = session.settings.shadows
		for enabled in [false, true, previous]:
			session.settings.shadows = enabled
			shadows._process(1.0/30)
			check(shadows.visible==enabled and map.building_shadows.visible==enabled, "shared shadow visibility")
		for i in 6: await process_frame
		await RenderingServer.frame_post_draw
		root.get_node("MapCache").texture().get_image().save_png("res://Tester/TwinBridges.png")
		var key = city.sprites[0].buildingId
		var original = map.building_sprites[key].sprite.texture
		map.apply_building_health(key,0.0)
		check(map.building_sprites[key].sprite.texture!=original,"destruction swaps sprite")
		check(map.building_sprites[key].sprite.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST, "pixel sampling for ruins")
	print("NY CHECKS: ", city.sprites.size()," buildings, ",failures," failures")
	quit(failures)
