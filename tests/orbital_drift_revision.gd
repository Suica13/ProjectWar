extends SceneTree
var failures := 0
func _initialize(): call_deferred("run")

func check(ok: bool, msg: String) -> void:
	if not ok: failures += 1
	print("PASS " if ok else "FAIL ", msg)

func run():
	var session = root.get_node("Session")
	session.save_path="user://test-drift.json"
	session.reset_formation()
	session.create_room()
	session.select_map("ORBITAL_FRONT_3BASE")
	session.room.team_size=1
	session.room.enemies=1
	var battle=load("res://scripts/battle_world.gd").new()
	root.add_child(battle)
	battle.set_physics_process(false)
	battle.ai_enabled=false
	battle.suspended=true
	var city=battle.city
	var drift=city.get_node_or_null("OrbitalDrift")
	if not drift:
		drift=load("res://scripts/maps/orbital_drift.gd").new()
		city.add_child(drift)
		drift.setup(battle,session.city)
	var a=battle.player
	a.set_deployment_pending(false)
	a.entry_remaining=0
	a.position=Vector2(9600,6400)
	a.velocity=Vector2(220,0)
	battle.camera.position=a.position
	battle.camera.force_update_scroll()
	await physics_frame
	await physics_frame
	var solid=city.building_sprites.values().filter(func(it):return it.sprite.material==city.orbital_cover)
	if DisplayServer.get_name()!="headless":check(solid.all(func(it):return it.sprite.has_node("CoverEdge")),"shared silhouettes for solid orbital cover")
	# Base depots have collision but are drawn by FieldEngineering, outside the map.
	var depots=city.buildings.values().filter(func(b):return b.get("base_depot",false))
	check(city.orbital_cover!=null and solid.size()==session.city.obstacles.size()+session.city.bases.size() and solid.size()+depots.size()==city.buildings.size(),"all solid cover outlined")
	if DisplayServer.get_name()!="headless":
		var sheets: Dictionary = {}
		var aligned := true
		for item in session.city.sprites:
			if not item.has("buildingId"): continue
			var sprite: Sprite2D = city.building_sprites[item.buildingId].sprite
			var footprint := sprite.get_rect().size * sprite.scale
			aligned = aligned and footprint.is_equal_approx(Vector2(item.width,item.height))
			if item.has("atlasCell"):
				var size := 64 if item.width / 192.0 < 2.3 else 96
				aligned = aligned and sprite.frame==int(item.atlasCell) and sprite.get_rect().size==Vector2(size,size)
				sheets[sprite.texture] = true
			else:
				aligned = aligned and sprite.texture==load("res://assets/"+item.file)
		for base in session.city.bases:
			aligned = aligned and city.building_sprites["hq-"+base.id].sprite.texture==load("res://assets/"+base.file)
		check(aligned and sheets.size()==2,"two shared cell grids, original footprints and native ship art")
	check(city.get_children().filter(func(n):return n is Sprite2D and n.material==city.orbital_cover).size()==solid.size(),"decorations not outlined")
	var count=drift.pieces.size()
	var origin:Vector2=city.buildings["rift-1"].body.position
	city.apply_building_health("rift-1",0)
	city.apply_building_health("rift-1",0)
	check(drift.pieces.size()==count+drift.WRECK_PIECES,"one debris spray per wreck")
	var debris=drift.pieces.slice(count)
	check(debris.all(func(bit):return bit.velocity.dot(bit.point-origin)>0 and absf(bit.spin)>1),"outward spinning fragments")
	for i in 300: drift.advance(1.0/60)
	check(debris.all(func(bit):return bit.velocity.length()>0 and bit.velocity.length()<13),"fragments settle into free drift")
	if DisplayServer.get_name()!="headless":check(not city.building_sprites["rift-1"].sprite.get_node("CoverEdge").visible,"no contour after breakup")
	check(city.building_sprites["rift-1"].sprite.material==null,"outline removed after destruction")
	var piece=debris[0]
	piece.point=a.position+Vector2(10,0)
	piece.velocity=Vector2.ZERO
	drift.advance(0.016)
	check(piece.velocity.x>220 and piece.point.x>a.position.x+10,"direct push")
	piece.point=a.position+Vector2(10,10)
	piece.velocity=Vector2.ZERO
	piece.spin=0.0
	drift.advance(0.016)
	check(piece.velocity.y>0 and absf(piece.spin)>0.1,"glancing contact imparts spin")
	check(a.position==Vector2(9600,6400) and a.velocity==Vector2(220,0),"no impulse to unit")
	check(not drift is CollisionObject2D and drift.find_children("*","CollisionObject2D",true,false).is_empty(),"no colliders on movement or shot layers")
	if DisplayServer.get_name()!="headless":
		for child in city.get_children():
			if child is CanvasItem and child!=drift: child.hide()
		for child in battle.get_children():
			if child is CanvasItem and child!=city and child!=battle.camera: child.hide()
		drift.pieces.clear()
		drift.queue_redraw()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var img=root.get_texture().get_image()
		drift.advance(3.0)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var other=root.get_texture().get_image()
		var diff=img.compute_image_metrics(other,false)
		print("star change ",diff)
		check(diff.max>0.0 and diff.mean<0.001,"sparse twinkle in stationary view")
	print("CHECK drift ",failures," failures")
	quit(failures)
