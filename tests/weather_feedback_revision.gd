extends SceneTree

var failures := 0
var captures := 0

func _initialize():
	call_deferred("run")

func check(value: bool, label: String):
	if not value: failures += 1
	print("PASS " if value else "FAIL ",label)

func run():
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size = 2
	session.room.enemies = 1
	session.room.faction = false
	var rules=preload("res://scripts/core/map_rules.gd")
	for id in ["ODESSA_01","TRAINING","ORBITAL_FRONT_3BASE"]:
		session.select_map(id)
		check(session.city.id == id and rules.BattleClock.new(session.city).cycle_seconds == 0 and rules.battle_weather(session.city,{}) == "clear",id+" keeps original sky")
	for id in ["NEWCITY_01","DENSE_FOREST","DOANS_ISLAND","PVP_RIVER_DAY","PVP_NY_1"]:
		session.select_map(id)
		var seen:Dictionary={}
		var same:=true
		var times := {}
		var pairs := {}
		for n in 512:
			var sky=rules.battle_weather(session.city,{"seed":n})
			seen[sky]=true
			var clock = rules.BattleClock.new(session.city,{"seed":n})
			var peer = rules.BattleClock.new(session.city,{"seed":float(n),"authority":2})
			same = same and clock.start_hour == peer.start_hour and clock.cycle_seconds == 1200
			same = same and is_equal_approx(clock.hour(1200),clock.hour(0))
			times[clock.start_hour] = true
			pairs[sky + clock.period(0)] = true
			same=same and sky==rules.battle_weather(session.city,{"seed":float(n),"authority":2})
		var expected := ["clear","fog","rain","snow"]
		check(pairs.size() == 16 and times.size() > 100,id+" independent weather and starting times")
		check(same and seen.size()==expected.size() and seen.has_all(expected),id+" shared skies")
		if id=="PVP_RIVER_DAY":check(session.city.name=="[M]河岸都市","river display name")
	check(rules.battle_weather({"weather":"snow"},{})=="snow","single weather stays fixed")
	check(rules.battle_weather({"environment":"space","weather":"fog,rain"},{})=="clear","space ignores pool")
	var screen = load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	screen.set_process(false)
	screen.set_physics_process(false)
	var world = screen.world
	world.set_physics_process(false)
	screen.selection_remaining = 0
	screen._deploy()
	var me = world.player
	var ally = world.actors.filter(func(a):return a != me and a.team == me.team)[0]
	var point: Dictionary = world.control_points[0]
	for actor in world.actors:
		actor.position = Vector2.ZERO
	for actor in [me,ally]:
		actor.set_deployment_pending(false)
		actor.entry_remaining = 0
		actor.position = Vector2(point.x,point.y)
	point.owner = -1
	point.progress = 0.975
	point.capturing = me.team
	world.score_changed.connect(func(): captures += 1)
	world._step_objectives(0.1)
	check(point.owner == -1 and world.stats_for(me).points == 0,"neutral while capturing")
	world._step_objectives(0.1)
	check(point.owner == me.team and world.stats_for(me).points == 1000 and world.stats_for(ally).points == 1000 and captures == 1,"award both occupants on ownership tick")
	check(world.economy.accounts[me.actor_id].income == 1000 and screen.score_popup.rows[0].value == "+1000","budget and score popup on same tick")
	world._step_objectives(0.1)
	check(captures == 1 and world.stats_for(me).points == 1000,"no repeated award")
	var map: Dictionary = session.city
	var first: int = map.waterTileMask.find("1")
	var wet := Vector2(first%int(map.columns)+0.5,floori(float(first)/map.columns)+0.5)*float(map.tileWidth)
	var dry := Vector2(point.x,point.y)
	var projectiles = world.projectile_system
	var p = load("res://scripts/components/projectile_system.gd").Shot.new()
	p.position = wet
	p.initial_elevation = 1.0
	p.elevation = 1.0
	p.direction = Vector2.RIGHT
	p.life = 3
	p.speed = 10
	p.remaining = 100
	projectiles.advance_flight(p,0.1,true)
	check(p.elevation == -9,"batched projectile reaches the water floor")
	p.position = dry
	projectiles._update_altitude(p,0.1)
	check(p.elevation == 1 and projectiles._shadow_point(p,1).is_equal_approx(dry+world.city.shadow_direction*7.45),"dry projectile and map light")
	p.in_space = true
	p.position = wet
	projectiles._update_altitude(p,0.1)
	check(p.elevation == 1,"space ignores water")
	var audio = root.get_node("GameAudio")
	check(screen.weather in [0,1,2,3],"city starts with a supported sky")
	var particles = session.settings.particles
	session.settings.particles = false
	screen.set_weather("fog",0.85)
	screen._update_view_filter(0.1)
	var clock: float = screen.water_material.get_shader_parameter("seconds")
	screen._update_view_filter(0.3)
	check(screen.water_material.get_shader_parameter("seconds") > clock,"fog moves with particles off")
	screen.set_weather("snow",0.85)
	screen._update_view_filter(0.1)
	var city = world.city
	var street = city.get_children().filter(func(n):return n is Sprite2D and n.region_enabled)[0]
	var roof = city.building_sprites.values()[0].sprite
	check(street.material == city.snow_ground and roof.material == city.snow_roofs and street.material != roof.material,"snow distinguishes streets from rooftops")
	check(not screen.water_material.get_shader_parameter("precipitation"),"winter ground stays when flakes disabled")
	var mask: Image = city.snow_ground.get_shader_parameter("water_cells").get_image()
	check(mask.get_pixel(first%int(map.columns),floori(float(first)/map.columns)).r == 1 and mask.get_pixel(0,0).r == 0,"water mask excludes river")
	session.settings.particles = particles
	screen.set_weather("rain",1)
	check(street.material == null and roof.material == null,"switching weather clears snow")
	me.submerged = true
	screen._update_view_filter(0.1)
	check(screen.water_filter_active and not screen.weather_surface.visible and audio.underwater,"dive suppresses weather and enables ambient audio")
	me.submerged = false
	screen._update_view_filter(0.1)
	check(not screen.water_filter_active and not audio.underwater and (not session.settings.particles or screen.weather_surface.visible),"surfacing restores weather")
	map.environment = "space"
	screen.set_weather("rain",1)
	check(screen.weather == 0,"no rain in space")
	map.environment = "ground"
	var lobby = root.get_node("LobbyClient")
	var state = {"host":1,"state":"waiting","members":[{"id":1},{"id":2,"ready":false}]}
	check(not lobby._ready_room(state),"not ready")
	state.members[1].ready = true
	check(lobby._ready_room(state),"host does not need ready flag")
	state.members.append({"id":3,"bot":true,"ready":false})
	check(lobby._ready_room(state),"AI does not block the ready cue")
	for unit in ["MS_06F","MS_09","RGM_79"]:
		ally.configure(session.default_config(unit))
		ally.visual.play_attack("EnterPilot")
		world.pilots.present(world,ally,true)
		# Several transitions share this test tick. Prior vents are queued for deletion.
		var exhaust = ally.visual.pilot_exhaust
		var zeon: bool = unit != "RGM_79"
		var expected := "Effect_ExhaustGas_1.png" if zeon else "Effect_ExhaustGas_Double_1.png"
		check(exhaust.texture.resource_path.ends_with(expected),unit+" startup exhaust")
		if audio.enabled:
			var sound := "MS_Start_2.ogg" if zeon else "MS_Start_1.ogg"
			check(audio.pool.any(func(voice): return voice.stream != null and voice.stream.resource_path.ends_with(sound)),unit+" startup audio")
	var ok := true
	for name in ["error","open","panel","close","kill","room","deploy","loading","warning","squad","menu","kit","water","ready","lock","button","hit"]:
		var clip = load("res://assets/audio/feedback/%s.ogg"%name)
		ok = ok and clip != null and clip.get_length() > 0
	check(ok,"all feedback clips decoded")
	if audio.enabled:
		var cursor: int = audio.local_cursor
		screen._combat_event(me,"hitConfirm",{"silent":true})
		check(audio.local_cursor == cursor,"melee confirmation stays silent")
		screen._combat_event(me,"hitConfirm",{"silent":false})
		check(audio.pool.any(func(voice):return voice.stream != null and voice.stream.resource_path.ends_with("feedback/hit.ogg")),"ranged confirmation plays hit clip")
		var button := Button.new()
		var tooltip := PopupPanel.new()
		root.add_child(button)
		root.add_child(tooltip)
		await process_frame
		var before: int = audio.feedback_index
		button.mouse_entered.emit()
		tooltip.about_to_popup.emit()
		await process_frame
		check(audio.feedback_index == before, "hover and tooltip are silent")
		button.pressed.emit()
		await process_frame
		check(audio.feedback_index == (before+1)%audio.feedback.size(), "one click plays one cue")
		button.queue_free()
		tooltip.queue_free()
	print("WEATHER failures=",failures)
	quit(failures)
