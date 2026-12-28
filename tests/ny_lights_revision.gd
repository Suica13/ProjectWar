extends "res://tests/map_editor_revision.gd"

const Facade=preload("res://scripts/maps/ny_facade.gd")

func run():
	var map=JSON.parse_string(FileAccess.get_file_as_string("res://data/maps/PVP_NY_1.json"))
	map.timeOfDay="night"
	map.timeMode="fixed"
	map.weather="clear"
	var trial=load("res://scripts/map_editor/playtest.gd").new()
	root.add_child(trial)
	trial.begin(map,1)
	trial.layer.hide()
	var battle=trial.battle
	var world=battle.world
	world.ai_enabled=false
	var street=world.city.street
	var grid=street.grid
	for i in 95:await physics_frame
	battle.entry_zoom_active=false
	battle.zoom_level=0.68
	world.player.position=Vector2(5600,2960)
	for i in 55:await physics_frame
	check(street.darkness>0.95 and grid.is_visible_in_tree(),"night lighting in battle")
	var counts:=[0,0,0]
	var examples:={}
	var covered:=true
	for b in map.sprites:
		if not b.has("buildingId"):continue
		var mode:=Facade.power(b.buildingId)
		counts[mode]+=1
		examples[mode]=b.buildingId
		covered=covered and Facade.LAMPS.has(b.file.get_file().get_basename())
		covered=covered and grid.fixtures.has(b.buildingId)==(mode!=Facade.Power.OFF)
		covered=covered and grid.faults.has(b.buildingId)==(mode==Facade.Power.FAULT)
	check(covered and counts.min()>0,"all skins covered, off / stable / fault "+str(counts))
	await capture("ny_night")
	var stable=examples[Facade.Power.STABLE]
	var faulty=examples[Facade.Power.FAULT]
	var source=grid.fixtures[stable]
	check(source.get_child(0).z_index==350 and source.z_as_relative and source.z_index==0,"only diffuse above actors")
	var steady:=true
	var staggered:=true
	var independent:=0
	var levels:={}
	for group in grid.faults.values():
		if group.size()>1:independent+=1
		for channel in group:levels[channel.bulb]={}
	for i in 145:
		grid.tick(i*0.2)
		steady=steady and source.modulate.a==1.0
		for id in grid.faults:
			steady=steady and grid.fixtures[id].modulate.a==1.0
			var dim:=0
			for channel in grid.faults[id]:
				var a:float=channel.bulb.modulate.a
				levels[channel.bulb][a]=true
				if a<1.0:dim+=1
			if dim>1:staggered=false
	check(steady and staggered and independent>0,"steady facades and staggered lamps in "+str(independent)+" multi-fault buildings")
	check(levels.values().all(func(v):return v.has(0.0) and v.has(1.0) and v.size()>2),"independent outage and recovery of "+str(levels.size())+" bulbs")
	street.set_darkness(0.0)
	check(not source.is_visible_in_tree(),"day off")
	street.set_darkness(1.0)
	var failed_bulb=grid.faults[faulty][0].bulb
	var removed=grid.fixtures[faulty]
	var live_edges=world.city.building_sprites.values().filter(func(it):return it.sprite.has_node("CoverEdge"))
	check(live_edges.size()==world.city.building_sprites.size(),"all blocking building sprites outlined")
	check(world.city.outlines.shapes.size()<live_edges.size(),"same art shares cached geometry")
	var intact=world.city.building_sprites[faulty].sprite
	var neighbor=world.city.building_sprites[stable].sprite
	world.city.set_snow_cover(0.4)
	check(intact.get_node("CoverEdge").visible,"snow does not replace silhouette")
	world.city.apply_building_health(faulty,0)
	var first_snow: Tween = get_processed_tweens().back()
	first_snow.custom_step(22.5)
	check(not intact.get_node("CoverEdge").visible and neighbor.get_node("CoverEdge").visible,"no stroke on rubble, intact neighbor still outlined")
	world.city.apply_building_health(stable,0)
	var next_snow: Tween = get_processed_tweens().back()
	check(intact.material!=neighbor.material and is_equal_approx(intact.material.get_shader_parameter("settled"),0.525) and is_equal_approx(neighbor.material.get_shader_parameter("settled"),0.05),"separate snow ages on neighboring ruins")
	world.city.set_snow_cover(0.75)
	check(is_equal_approx(intact.material.get_shader_parameter("strength"),0.75),"weather changes reach fresh rubble")
	first_snow.custom_step(23.0)
	check(intact.material==world.city.snow_ruins and neighbor.material!=intact.material,"only settled rubble returns to shared snow")
	world.city.set_snow_cover(0.0)
	next_snow.custom_step(46.0)
	check(intact.material==null and neighbor.material==null,"finishing a tween cannot restore cleared snow")
	street.tick(37.0)
	check(not is_instance_valid(failed_bulb) and not is_instance_valid(removed) and not is_instance_valid(source) and not grid.faults.has(faulty),"destroy removes both kinds of source and spill")
	battle.sunlight.color=Color.WHITE
	street.set_darkness(0.0)
	await process_frame
	await capture("ny_day_intact")
	for key in ["ny-76","ny-101","ny-133","ny-289"]:
		world.city.apply_building_health(key,0)
		var entry=world.city.building_sprites[key]
		check(entry.get("rubble",false) and entry.sprite.draw.has_connections(),"rubble on damaged facade "+key)
		check(world.city.walls[world.city.buildings[key].index]==Rect2(),"open ruin "+key)
		check(not world.city.building_sprites[key].sprite.get_node("CoverEdge").visible,"cleared edge "+key)
	# Let the collapse flash and smoke clear before comparing the silhouettes.
	for i in 145:await physics_frame
	await capture("ny_day_ruin")
	world.city.set_snow_cover(0.7)
	for i in 3:await process_frame
	await capture("ny_snow_ruin")
	var burst = world.city.building_sprites.keys().filter(func(id):return str(id).begins_with("ny-") and world.city.buildings[id].hp>0).slice(0,3)
	var tween_count := get_processed_tweens().size()
	for key in burst:
		world.city.apply_building_health(key,0)
	var shared = world.city.building_sprites[burst[0]].sprite.material
	check(get_processed_tweens().size()==tween_count+1 and shared!=world.city.snow_ruins and burst.all(func(id):return world.city.building_sprites[id].sprite.material==shared),"simultaneous collapses share one fresh snow material and tween")
	var shared_snow: Tween = get_processed_tweens().back()
	shared_snow.custom_step(46.0)
	check(burst.all(func(id):return world.city.building_sprites[id].sprite.material==world.city.snow_ruins and not world.city.building_sprites[id].has("settling")),"whole group returns to settled snow")
	world.city.set_snow_cover(0.0)
	street.configure(map,true)
	check(street.grid==null,"ruin preview dark")
	await trial.close()
	print("NY FAILURES ",failures)
	quit(int(failures>0))
