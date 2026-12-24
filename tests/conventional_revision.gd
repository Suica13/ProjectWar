extends SceneTree
const Adapter = preload("res://scripts/core/vehicle_rig_adapter.gd")
const Aim = preload("res://scripts/ui/battle_aim.gd")
var failures := 0

func _initialize(): call_deferred("run")
func check(ok: bool, message: String):
	if not ok:
		failures += 1
		print("FAIL ",message)

func run():
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size = 1
	session.room.enemies = 1
	session.select_map("PVP_NY_1")
	var w = load("res://scripts/battle_world.gd").new()
	root.add_child(w)
	w.set_physics_process(false)
	w.suspended = true
	await physics_frame
	var a = w.player
	for id in ["Type61","Type61_SPG","Dopp","FF_B2"]:
		a.configure(session.default_config(id))
		a.set_deployment_pending(false)
		a.entry_remaining = 0
		a.collision_mask = 0
		a.terrain_kind = "ground"
		a.submerged = false
		check(Adapter.fixed_gun(a.model.unit)==(id=="Type61_SPG"),id+" category")
		for native in [true,false]:
			a.motor.use_native = native
			a.position = Vector2(3000,3000)
			a.facing = 0
			a.velocity = Vector2.ZERO
			w._apply_command(a,{"drive_axes":true,"move":Vector2.UP})
			for i in 180: a.motor.step(1.0/60)
			print(id," native=",native," forward=",a.velocity," expected=",a.motor.speeds[0])
			check(absf(a.velocity.x-a.motor.speeds[0])<1.0 and absf(a.velocity.y)<0.01,id+" forward")
			w._apply_command(a,{"drive_axes":true,"move":Vector2.DOWN})
			for i in 180: a.motor.step(1.0/60)
			check(a.velocity.x < -1 and absf(a.facing)<0.001,id+" reverse")
			a.velocity = Vector2.ZERO
			w._apply_command(a,{"drive_axes":true,"move":Vector2.RIGHT})
			a.motor.step(0.1)
			check(a.facing>0 and a.velocity.is_zero_approx(),id+" rotate")
			w._apply_command(a,{"drive_axes":true,"move":Vector2(-1,-1)})
			a.motor.step(0.1)
			check(absf(a.facing)<0.001 and a.velocity.x>0,id+" throttle + steer")
			w._apply_command(a,{"move":Vector2.RIGHT})
			check(not a.drive_axes,id+" stick retains world axes")
	for id in ["RX_75","RX_75R"]:
		a.configure(session.default_config(id))
		a.presentation_active = true
		a.visual.boosting = true
		a.boosting = true
		var fx = w.propulsion_fx
		check(fx.mounts(a).size()==2 and a.motor.boost_capacity>0,id+" exhausts")
		fx.jet_tick = -1
		fx._process(0)
		check(fx.jet_batch.visible_instance_count>=2,id+" jets")
		var before: int = fx.trail_count
		for i in 3:
			a.position.x += 15
			fx.step(0.04)
		check(fx.trail_count>before,id+" trails")
	check(not w.projectile_system.mortar_layer.use_parent_material,"mortar receives daylight")
	a.configure(session.default_config("Dopp"))
	var meter = Aim.WeaponMeter.new(false)
	var slot: int = a.model.main_slots[0]
	var plan = a.arsenal.plans[slot]
	plan.cooldown = 5.0
	plan.reload_time = 3.5
	var previous := 0
	for i in 301:
		a.arsenal.weapon_ready[slot] = 5.0-i/60.0
		a.arsenal.reloads[slot] = maxf(0.0,3.5-(i-18)/60.0) if i>=18 else 0.0
		meter.update_state(a,slot,a.weapon_data(slot),false,false,ThemeDB.fallback_font)
		check(meter.bar_pixels>=previous and meter.bar_pixels-previous<=1,"overlap frame "+str(i))
		previous = meter.bar_pixels
	check(previous==meter.BAR_WIDTH,"ready at end")
	meter.free()
	if DisplayServer.get_name()!="headless":
		var base = session.city.bases[0]
		var camera := Camera2D.new()
		camera.process_callback = Camera2D.CAMERA2D_PROCESS_PHYSICS
		w.add_child(camera)
		camera.position = Vector2(base.x,base.y)
		camera.make_current()
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().get_region(Rect2i(Vector2i(root.size/2)-Vector2i(300,300),Vector2i(600,600))).save_png("res://Tester/fortress49.png")
	print("CONVENTIONAL failures=",failures)
	quit(failures)
