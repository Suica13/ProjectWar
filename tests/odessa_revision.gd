extends SceneTree
# --headless --script res://tests/odessa_revision.gd
var failures := 0

func _initialize():
	call_deferred("run")

func check(value, message):
	if not value:
		failures += 1
		print("FAIL ", message)

func run():
	var session = root.get_node("Session")
	session.save_path = "user://odessa_check.json"
	session.reset_formation()
	session.create_room()
	session.room.team_size = 18
	session.room.enemies = 18
	session.room.faction = false
	session.select_map("ODESSA_01")
	var city = session.city
	check(city.id == "ODESSA_01" and session.room.capacity == 18,"catalog")
	check(city.name=="[M]敖德萨矿山基地 [3D WIP]" and session.map_catalog.any(func(m):return m.id==city.id and m.name==city.name),"3D WIP label in lobby and battle")
	check(city.bases.size() == 4 and city.points.size() == 6,"anchors")
	check(city.terrainChunks.size() == 20 and city.sprites.size() >= 90,"baked layers")
	for item in city.terrainChunks + city.sprites:
		check(ResourceLoader.exists("res://assets/" + item.file),item.file)
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	var map = world.city
	for base in city.bases:
		var start = Vector2(base.x + (320 if base.owner == 0 else -320)*city.battleScale,base.y)
		for target in city.points:
			var pos = Vector2(target.x,target.y)
			check(not map.grid.is_point_solid(map.cell_for(pos)),target.name+" open")
			var route = map.route(start,pos)
			check(not route.is_empty() and route[-1].distance_to(pos)<80,base.name+" -> "+target.name)
	for side in [0,1]:
		for index in 18:
			var spawn = world.spawn_position(side,index)
			check(not map.grid.is_point_solid(map.cell_for(spawn)),"deployment cell")
			check(not map.route(spawn, Vector2(city.points[2].x,city.points[2].y)).is_empty(),"spawn route")
	for coords in [[300,416],[982,416],[352,749],[927,57]]:
		var p = Vector2(coords[0],coords[1])*10*city.battleScale
		check(not map.grid.is_point_solid(map.cell_for(p)),"bridge "+str(coords))
	check(map.grid.is_point_solid(map.cell_for(Vector2(6050,4040)*city.battleScale)),"central rock")
	var warehouse = city.sprites.filter(func(s):return s.width > 500*city.battleScale)[0]
	var key = warehouse.buildingId
	var center = map.cell_for(Vector2(warehouse.x,warehouse.y))
	check(map.grid.is_point_solid(center),"warehouse collision")
	var live = map.building_sprites[key].sprite.texture
	map.apply_building_health(key,0)
	check(map.building_sprites[key].sprite.texture != live,"rubble")
	check(not map.grid.is_point_solid(center),"warehouse footprint freed")
	world.suspended=false
	for i in 600:
		world._physics_process(1.0/60.0)
	check(world.actors.size()>=36 and world.elapsed>=9.9,"simulation advanced")
	print("CHECK Odessa ",city.sprites.size()," buildings, 24 routes, 36 spawn checks, actors ",world.actors.size()," failures ",failures)
	quit(failures)
