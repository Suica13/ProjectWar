extends SceneTree
## Run with a rendering backend. This measures the actual light reaching the screen.
var failures := 0

func _initialize(): call_deferred("run")

func check(ok:bool, label:String):
	if not ok:
		printerr("FAIL ",label)
		failures += 1

func run():
	var session = root.get_node("Session")
	session.create_room()
	var camera := Camera2D.new()
	camera.process_callback=Camera2D.CAMERA2D_PROCESS_PHYSICS
	root.add_child(camera)
	camera.make_current()
	var tint := CanvasModulate.new()
	tint.color = Color(0.19,0.255,0.395)
	root.add_child(tint)
	for id in ["DENSE_FOREST","HK_NEWYEAR","PVP_NY_1"]:
		session.select_map(id)
		var city = load("res://scripts/city_map.gd").new()
		city.z_index = -100
		root.add_child(city)
		var defense = load("res://scripts/maps/ground_defense.gd").new()
		city.add_child(defense)
		defense.setup({"city":city,"headless_worker":false},city.tower_sites)
		var street = city.street
		var records = street.buildings.filter(func(b): return b.file == street.FORTRESS)
		check(records.size() == session.city.bases.size(),id+" runtime lights")
		var host: Dictionary = records.front()
		var sprite: Sprite2D = city.building_sprites[host.buildingId].sprite
		for canopy in city.canopies: canopy.hide()
		camera.position = sprite.position
		camera.reset_physics_interpolation()
		camera.force_update_scroll()
		var block = street.building_blocks[host.buildingId]
		street.set_darkness(0.0)
		await RenderingServer.frame_post_draw
		var dark := root.get_texture().get_image()
		street.set_darkness(1.0)
		await RenderingServer.frame_post_draw
		var lit := root.get_texture().get_image()
		if "--test-shots" in OS.get_cmdline_user_args():
			lit.save_png("res://Tester/EditorCheck/fortress_"+id+".png")
		var tower: Dictionary = defense.towers[0]
		var led: Vector2 = tower.gun.to_global(Vector2(0,-7))
		var led_pixel := Vector2i(root.get_final_transform()*city.get_global_transform_with_canvas()*led)
		var sample_area := Rect2i(led_pixel-Vector2i(2,2),Vector2i(5,5))
		var max_green := 0.0
		for x in range(sample_area.position.x,sample_area.end.x):
			for y in range(sample_area.position.y,sample_area.end.y):
				max_green = maxf(max_green,lit.get_pixel(x,y).g)
		check(max_green>0.88,id+" turret LED remains emissive at night")
		var unit := sprite.texture.get_size()/1254.0
		var xf := (root.get_final_transform()*sprite.get_global_transform_with_canvas()).scaled_local(unit)
		for light in street.LAMPS:
			var pixel := Vector2i(xf*(light.get_center()-Vector2(627,627)))
			check(lit.get_pixelv(pixel).r > dark.get_pixelv(pixel).r + 0.3,id+" illuminates "+str(pixel))
		var at := Vector2i(xf*Vector2(0,565))
		check(lit.get_pixelv(at).r > dark.get_pixelv(at).r + 0.01,id+" spills onto ramp")
		# An opaque unit-sized plate must occlude the emitter but accept diffuse spill.
		var plate := Polygon2D.new()
		plate.polygon = PackedVector2Array([Vector2(-42,-42),Vector2(42,-42),Vector2(42,42),Vector2(-42,42)])
		plate.position = sprite.to_global(Vector2(-219.5,-227)*unit)
		plate.color = Color("141414")
		root.add_child(plate)
		var sample := Vector2i(xf*Vector2(-219.5,-227))
		await RenderingServer.frame_post_draw
		var covered := root.get_texture().get_image().get_pixelv(sample)
		block.spill.hide()
		await RenderingServer.frame_post_draw
		var unlit := root.get_texture().get_image().get_pixelv(sample)
		check(covered.b < 0.4 and covered.b > unlit.b + 0.025,id+" only diffuse reaches actors")
		block.spill.show()
		city.apply_building_health(host.buildingId,0)
		await RenderingServer.frame_post_draw
		var ruined := root.get_texture().get_image().get_pixelv(sample)
		check(absf(ruined.b-unlit.b)<0.01,id+" extinguished")
		check(not street.dead.has(records.back().buildingId),id+" other base lit")
		print(id," covered=",covered," blocked=",unlit," destroyed=",ruined)
		plate.queue_free()
		city.queue_free()
		await process_frame
	print("FORTRESS LIGHTING ",failures," failures")
	quit(failures)
