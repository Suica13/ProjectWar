extends SceneTree
## Run on a graphical backend. Compare the same camera, zoom and destroyed
## buildings with standalone sprites and with the shared prop page.
var passed := true
var reference: Array[Image] = []
var nodes := 0

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	if DisplayServer.get_name() == "headless":
		print("SKIP: map_render_parity needs a rendering device")
		quit()
		return
	var session = root.get_node("Session")
	session.create_room()
	var view := SubViewport.new()
	view.world_2d = World2D.new()
	view.size = Vector2i(1280, 720)
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	for id in ["NEWCITY_01", "DENSE_FOREST", "PVP_NY_1", "PVP_RIVER_DAY", "DOANS_ISLAND", "ORBITAL_FRONT_3BASE"]:
		session.select_map(id)
		reference.clear()
		for batched in [false, true]:
			var city = load("res://scripts/city_map.gd").new()
			city.use_prop_atlas = batched
			view.add_child(city)
			if not batched:
				nodes = city.get_child_count()
			else:
				print(id, " nodes ", nodes, " -> ", city.get_child_count(), " regions ", city.props.regions.size())
				if id == "DENSE_FOREST" and city.get_child_count() >= nodes-500: passed = false
			var extent := Vector2(session.city.width, session.city.height)
			var focus := extent / 2
			var winter := "snow" in str(session.city.get("weather","")).split(",")
			for i in (4 if winter else 3):
				if i == 3:
					city.set_snow_cover(0.85)
					focus = extent / 2
					for tree in city.canopies:
						if tree.material != city.snow_trees or tree.material == null: passed = false
				if i == 2:
					for key in city.building_sprites:
						if city.buildings.has(key) and not city.building_sprites[key].destroyed.is_empty():
							focus = city.buildings[key].wall.get_center()
							city.apply_building_health(key, 0.0)
							break
				var zoom := 0.8 if i in [0,2] else minf(view.size.x/extent.x, view.size.y/extent.y)
				view.canvas_transform = Transform2D(0, Vector2.ONE*zoom, 0, Vector2(view.size)/2-focus*zoom)
				for frame in 3:
					await process_frame
					await RenderingServer.frame_post_draw
				var image := view.get_texture().get_image()
				if not batched: reference.append(image)
				else:
					var diff := image.compute_image_metrics(reference[i], false)
					print(id, " view ", i, " mae=", diff.mean, " max=", diff.max)
					if diff.mean > 0.00025: passed = false
			if winter:
				city.set_snow_cover(0)
				for tree in city.canopies:
					if tree.material != null: passed = false
			city.queue_free()
			await process_frame
	view.queue_free()
	await process_frame
	print("Map render parity ", "PASS" if passed else "FAIL")
	quit(0 if passed else 1)
