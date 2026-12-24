extends SceneTree

const Clock = preload("res://scripts/core/map_rules.gd").BattleClock
const Paints = preload("res://scripts/network/unit_paints.gd")
var failures := 0
var checks := 0

func _initialize():
	call_deferred("run")

func check(ok: bool, label: String):
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func run():
	var fixed := Clock.new({"timeOfDay":"23:30"})
	check(fixed.hour(3600) == 23.5 and fixed.tint(3600) == Clock.NIGHT,"fixed HH:MM")
	var cycle := Clock.new({"timeOfDay":"23:30","timeMode":"cycle","dayLengthSeconds":240})
	check(cycle.hour(10) == 0.5 and cycle.hour(240) == 23.5,"cycle wraps at midnight")
	check(Clock.new({}).tint(600) == Vector3.ONE,"legacy maps stay neutral")
	check(Clock.new({"timeOfDay":"24:60"}).hour(0) == 12,"invalid time falls back to noon")
	check(Clock.new({"timeMode":"cycle","dayLengthSeconds":0}).cycle_seconds == 600,"invalid cycle duration")
	check(Clock.new({"environment":"space","timeOfDay":"night","timeMode":"cycle"}).tint(150) == Vector3.ONE,"space has no solar tint")
	for h in [4,6,8,16,18,20,24]:
		var t := (float(h)+0.5)*10.0
		check(cycle.tint(t-0.01).distance_to(cycle.tint(t+0.01)) < 0.001,"continuous boundary at %d" % h)

	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.select_map("PVP_RIVER_DAY")
	check(Clock.new(session.city).cycle_seconds == 1200,"river cycles at half speed")
	session.select_map("PVP_NY_1")
	session.room.team_size = 1
	session.room.enemies = 1
	var screen = load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	screen.set_process(false)
	screen.set_physics_process(false)
	var world = screen.world
	world.set_physics_process(false)
	screen.set_weather("clear",1)
	var view = screen.get_node("WorldView")
	check(screen.battle_clock.cycle_seconds == 1200 and view.material == null,"city starts clear without a filter")
	screen.battle_clock.start_hour = 12.0
	screen.last_clock_sample = -INF
	for t in [300,600,900,1200]:
		world.elapsed = t
		screen._update_view_filter()
		var period: String = ["day","dusk","night","dawn"][int(t/300)%4]
		var reference := Clock.new({"timeOfDay":period})
		check(screen.battle_clock.period(t) == period and screen.sky_tint.is_equal_approx(reference.tint(0)),period)
		check(view.material == null,"no fullscreen pass for clear weather " + period)
		check(screen.sunlight.color.is_equal_approx(Color(screen.sky_tint.x,screen.sky_tint.y,screen.sky_tint.z)),"world illumination " + period)
	world.elapsed = 600
	screen.set_weather("rain",0.7)
	screen._update_view_filter()
	check(view.material == screen.water_material and view.material.get_shader_parameter("weather") == 1 and screen.sky_tint == Clock.NIGHT,"night rain")
	screen._update_view_filter(45.0)
	check(screen.sky_tint == Clock.NIGHT,"render time cannot advance the game clock")
	var night_gain: float = world.sensor_material.get_shader_parameter("gain")
	check(night_gain > 0.36 and night_gain < 1.0,"night LED lift stays below full strength")
	var fx = world.combat_fx.flashes
	var shots = world.projectile_system.bolts
	check(fx.darkness == 1.0 and shots.darkness == 1.0,"both batches track midnight")
	check(world.combat_fx.material.light_mode == CanvasItemMaterial.LIGHT_MODE_UNSHADED and world.projectile_system.material.light_mode == CanvasItemMaterial.LIGHT_MODE_UNSHADED,"emissive cels bypass ambient tint")
	if DisplayServer.get_name() != "headless":
		var point: Vector2 = world.camera.position
		fx.begin(18)
		fx.flash(point,0,0.025,Color("ff78c7"),false,true)
		fx.impact(point,0,0.03,{"tint":Color("55ccff"),"size":Vector2.ONE,"contact":true,"elevation":0,"stop":false,"drain":0.1},true)
		fx.destruction(point,0.15,0,true)
		fx.finish()
		check(fx.lights_used == 3 and fx.lights[0].color.r > fx.lights[0].color.g and fx.lights[1].color.b > fx.lights[1].color.r,"muzzle, hit and destruction pool")
		shots.begin(32)
		shots.bolt(point,point-Vector2(120,0),0.1,Vector2.ONE,Color("ff78c7"),true,1600)
		for i in 20: shots.tracer(point,Vector2.RIGHT,36,1)
		shots.finish()
		check(shots.count == 21 and shots.lights_used == shots.lights.size() and shots.lights_used <= 3,"light cap preserves shots")
		fx.begin(0)
		fx.finish()
		check(fx.lights.all(func(l): return not l.visible),"lights clear with effects")
		world.elapsed = 1200
		screen._update_view_filter()
		check(shots.lights.all(func(l): return not l.visible) and shots.darkness == 0,"no lingering daylight pools")
		world.elapsed = 600
		screen._update_view_filter()
	var a = world.player
	var gm_mask: Texture2D
	for id in ["RGM_79","RX_78_2","MS_06F2","RGM_79"]:
		a.configure(session.default_config(id))
		a.set_deployment_pending(false)
		a.entry_remaining = 0
		a.presentation_active = true
		a.visible = true
		var v = a.visual
		v.update_pose(0)
		var layer := "Eye" if id == "MS_06F2" else "Head"
		var led = v.sensor_leds.get(layer)
		check(led != null and led.texture != null and led.get_parent() == v.sprites[layer] and led.is_visible_in_tree(),id+" attached")
		if led == null or led.texture == null: continue
		var mask: Image = led.texture.get_image()
		var peak := 0.0
		for y in mask.get_height():
			for x in mask.get_width(): peak = maxf(peak,mask.get_pixel(x,y).v)
		check(peak > 0 and peak <= (0.115 if layer == "Eye" else 0.205),id+" bounded LED peak")
		if id == "RGM_79":
			for part in ["Body","ShoulderL","ShoulderR"]:
				check(not v.sensor_leds.has(part),"GM armor is not an emitter: "+part)
			if gm_mask: check(gm_mask == led.texture,"shared GM mask after redeploy")
			gm_mask = led.texture
		if id == "MS_06F2":
			var path: String = v.last_texture_paths.Eye
			var mapping := {}
			for hex in Paints.colors_for(path): mapping[hex]="30ef65"
			v.paint_overrides[path] = Paints.battle_texture(path,Paints.render(path,mapping))
			v.refresh_layer_textures()
			var img: Image = led.texture.get_image()
			var c := img.get_pixel(img.get_width()/2,img.get_height()/2)
			check(c.g > c.r and c.g > c.b,"painted mono-eye changes emission")
			v.paint_overrides.clear()
			v.refresh_layer_textures()
		v.dead = true
		check(not led.is_visible_in_tree(),"death extinguishes "+id)
		v.dead = false
		a.broken_parts["head"] = true
		v.apply_pose()
		check(not led.is_visible_in_tree(),"broken head extinguishes "+id)
		a.broken_parts.clear()
	screen.queue_free()
	await process_frame
	print("CLOCK LED ",checks," checks, ",failures," failures")
	quit(1 if failures else 0)
