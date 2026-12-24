extends SceneTree
var failures := 0
var bursts := []
var finals := []

func _initialize(): call_deferred("run")

func check(ok: bool, label: String):
	print("PASS " if ok else "FAIL ",label)
	if not ok: failures+=1

func run():
	var session = root.get_node("Session")
	session.save_path="user://test-ship-loss.json"
	session.reset_formation()
	session.create_room()
	session.select_map("ORBITAL_FRONT_3BASE")
	session.room.team_size=1
	session.room.enemies=1
	var w=load("res://scripts/battle_world.gd").new()
	root.add_child(w)
	w.set_physics_process(false)
	w.ai_enabled=false
	w.suspended=false
	var city=w.city
	var b=city.buildings["rift-1"]
	var center: Vector2=b.body.position
	w.camera.position=center
	w.camera.force_update_scroll()
	w.render_rect=Rect2(center-Vector2(950,540),Vector2(1900,1080))
	w.player.set_deployment_pending(true)
	var a=w.actors[1]
	a.set_deployment_pending(true)
	await physics_frame
	await physics_frame
	var space=w.get_world_2d().direct_space_state
	check(city.buildings.values().filter(func(v):return v.has("hulls") and not v.headquarters).size()==8,"eight wrecks with alpha hulls")
	# Sample the same transparent and solid parts of the scaled Salamis bow.
	var zoom := float(city.building_sprites["rift-1"].sprite.scale.x) / (350.0 / 108.0)
	var ray := PhysicsRayQueryParameters2D.create(center+Vector2(-130,-245)*zoom,center+Vector2(-130,-110)*zoom,1)
	check(space.intersect_ray(ray).is_empty(),"transparent corner passes a shot")
	var unit := PhysicsShapeQueryParameters2D.new()
	unit.shape=CircleShape2D.new()
	unit.shape.radius=40
	unit.collision_mask=1
	unit.transform=Transform2D(0,center+Vector2(-125,-190)*zoom)
	check(space.intersect_shape(unit).is_empty(),"MS fits the transparent corner")
	ray.from=center+Vector2(-200,-190)*zoom
	ray.to=center+Vector2(230,-190)*zoom
	check(space.intersect_ray(ray).get("collider")==b.body,"bow blocks a shot")
	unit.transform=Transform2D(0,center+Vector2(75,-190)*zoom)
	check(not space.intersect_shape(unit).is_empty(),"bow blocks MS")
	check(city.nearby_buildings(center+Vector2(-125,-190)*zoom,40).is_empty(),"transparent corner ignores splash")
	w.visual_effect.connect(func(id,pos,_angle,extra):
		if extra.has("ship_burst"):
			bursts.append(pos)
			if id!="Explosion_Space_1": check(false,"space secondary should be pink")
		elif id=="Explosion_Space_1": finals.append(pos))
	var drift=city.get_node_or_null("OrbitalDrift")
	if drift: drift.set_process(false)
	city.apply_building_health("rift-1",0)
	for i in 90:
		w.ship_loss.tick(w,1.0/60)
		if drift: drift.advance(1.0/60)
		w.advance_lifetimes(w.effects,1.0/60,w.effect_pool)
		w.elapsed+=1.0/60
		if i in [10,42,87] and "--shots" in OS.get_cmdline_user_args():
			w.combat_fx.invalidate()
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			var img=root.get_texture().get_image()
			img.save_png("res://Tester/Ruins/pink-%d.png"%i)
			img.resize(800,450,Image.INTERPOLATE_BILINEAR)
			img.save_png("res://Tester/Ruins/pink-%d-sm.png"%i)
	check(bursts.size()==6 and finals.size()==1,"wreck secondary and final bursts")
	check(bursts.all(func(point): return point.distance_to(city.building_contact(b,point))<0.1),"all bursts on hull")
	await physics_frame
	await physics_frame
	check(space.intersect_ray(ray).is_empty(),"destroyed wreck clears")
	bursts.clear()
	finals.clear()
	a.configure(session.default_config("SalamisClass"))
	a.set_deployment_pending(false)
	a.position=center
	a.in_space=true
	a.entry_remaining=0
	a.invulnerable=0
	a.hp=-a.attributes.hp
	a.die(null)
	for i in 160: a.tick(1.0/60)
	print("actor bursts ",bursts.size()," delay ",a.model.presentation.get("deathDelay",2))
	check(bursts.size()>=3 and finals.size()==1 and a.exploded,"ship secondaries even on overkill")
	bursts.clear()
	finals.clear()
	w.is_authority=false
	city.apply_building_health("rift-2",0)
	w.ship_loss.ship(w,a,0.0)
	check(w.ship_loss.wrecks.is_empty() and bursts.is_empty(),"replica does not restart secondary bursts")
	w.is_authority=true
	var hq="hq-"+session.city.bases.back().id
	city.apply_building_health(hq,0)
	for i in 120: w.ship_loss.tick(w,1.0/60)
	check(bursts.size()==9 and finals.size()==1 and w.ship_loss.wrecks.is_empty(),"base ship 9 bursts and one terminal explosion")
	print("CHECK loss ",failures," failures")
	quit(failures)
