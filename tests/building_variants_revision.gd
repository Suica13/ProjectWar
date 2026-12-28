extends SceneTree

var failures := 0
func _initialize():
	call_deferred("run")

func check(ok: bool, label: String):
	if not ok:
		print("FAIL ", label)
		failures += 1

func run():
	var session = root.get_node("Session")
	session.save_path = "user://map-variants.json"
	session.reset_formation()
	session.create_room()
	var rules = preload("res://scripts/core/map_rules.gd")
	check(rules.base_ruin({"id":"ODESSA_01"},{"id":"base-A"})==rules.FORTRESS_RUIN,"generic HQ ruin on Odessa")
	var variants := {}
	for id in ["NEWCITY_01","HK_XMAS","HK_NEWYEAR","PVP_NY_1","PVP_RIVER_DAY","DOANS_ISLAND","DENSE_FOREST","ORBITAL_FRONT_3BASE"]:
		session.select_map(id)
		var data: Dictionary = session.city
		check(data.id==id,"selection "+id)
		var city = load("res://scripts/city_map.gd").new()
		root.add_child(city)
		var orbit: bool = id=="ORBITAL_FRONT_3BASE"
		check(city.point_beacons.size()==data.points.size(),"one beacon per point "+id)
		for point in data.points:
			var pad = city.point_beacons[point.id].get_parent()
			check(pad.position==Vector2(point.x,point.y),"point center "+point.id)
			check(pad.texture==city.props.texture(rules.CONTROL_POINT),"point texture "+id)
		city.control_points = data.points.duplicate(true)
		var capture = city.control_points[0]
		var lamp = city.point_beacons[capture.id]
		var colors := []
		for owner in [-1,0,1]:
			capture.owner = owner
			city._draw_coverage()
			colors.append(lamp.modulate)
		check(colors[0]!=colors[1] and colors[1]!=colors[2] and colors[0]!=colors[2],"three LED states "+id)
		check(lamp.position==Vector2(0,-11.5),"LED centered in socket "+id)
		if orbit:
			check(city.get_children().filter(func(n):return str(n.name).begins_with("StarChunk_")).size()==6,"six star pages")
			check(data.sprites.size()>=data.obstacles.size() and data.obstacles.size()==86,"orbit cover")
			for item in data.sprites:
				check(ResourceLoader.exists("res://assets/"+item.file),"orbital asset "+item.file)
				if item.has("atlasCell"): check(item.atlasCell>=0 and item.atlasCell<16,"orbital atlas")
		var count := 0
		for item in data.sprites:
			if not item.has("buildingId") or orbit: continue
			check(item.destroyedFile==item.file.get_basename()+"-ruin.png","unique art "+item.file)
			variants[item.file]=true
		for key in city.building_sprites:
			var entry: Dictionary = city.building_sprites[key]
			if orbit and not str(key).begins_with("hq-"):
				check(entry.destroyed.is_empty(),"no space ruin")
				continue
			var sprite: Sprite2D = entry.sprite
			if city.buildings[key].get("kind","")=="wall1v":
				check(sprite.visible and entry.destroyed.is_empty(),"intact base wall "+key)
				city.apply_building_health(key,0.0)
				check(not sprite.visible,"destroyed base wall hidden "+key)
				continue
			var original := sprite.texture
			var rect := sprite.get_rect()
			var transform_before := sprite.transform
			check(ResourceLoader.exists("res://assets/"+entry.destroyed),"missing "+entry.destroyed)
			city.apply_building_health(key,0.0)
			check(sprite.texture!=original and sprite.texture==city.props.texture(entry.destroyed),"swap "+key)
			# Ground fortresses use different source resolutions for the two states.
			# The four transformed corners must still occupy the same world positions.
			var after := sprite.get_rect()
			for corner in [Vector2.ZERO,Vector2.RIGHT,Vector2.ONE,Vector2.DOWN]:
				var before_point: Vector2 = transform_before * (rect.position + rect.size * corner)
				var after_point: Vector2 = sprite.transform * (after.position + after.size * corner)
				check(before_point.distance_to(after_point)<0.01,"footprint "+key)
			count+=1
		await process_frame
		await physics_frame
		if not orbit:
			for key in city.building_sprites:
				check(city.buildings[key].body.collision_layer==0,"destroyed collision "+key)
		print("CHECK ",id," destroyed ",count)
		city.queue_free()
		await process_frame
	check(variants.size()==36,"ground assets")
	print("CHECK ",variants.size()," building styles, ",failures," failures")
	quit(failures)
