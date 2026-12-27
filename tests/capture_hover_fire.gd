extends SceneTree
# Standalone visual check. Render the real ground and unit passes, with simulation paused.
func _initialize():
	call_deferred("capture")

func capture():
	var session = root.get_node("Session")
	preload("res://scripts/training/training_session.gd").prepare()
	session.settings.particles = true
	var view = SubViewport.new()
	view.size = Vector2i(960,450)
	view.world_2d = World2D.new()
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var world = load("res://scripts/battle_world.gd").new()
	view.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	world.ai_enabled = false
	var a = world.player
	var b = world.actors[1]
	var center = Vector2(1830,1500)
	world.camera.position = center
	world.camera.zoom = Vector2.ONE
	world.camera.reset_smoothing()
	world.camera.force_update_scroll()
	for actor in world.actors:
		if actor!=a and actor!=b:
			actor.visible=false
			continue
		actor.configure(session.default_config("MS_09" if actor==a else "RGM_79"))
		actor.set_deployment_pending(false)
		actor.entry_remaining=0
		actor.Entry.reset(actor)
		actor.invulnerable=0
		actor.presentation_active=true
		actor.position=center+Vector2(-210 if actor==a else -5,0)
		actor.facing=0 if actor==a else PI
		actor.visual.update_pose(0.01)
		actor.reset_physics_interpolation()
	a.velocity=Vector2(185,0)
	var fx=world.environment_fx
	var fields=world.projectile_system.modules.fields
	var w=JSON.parse_string(FileAccess.get_file_as_string("res://data/library/weapons/Common_Grenade_B_Burned/weapon.json"))
	world.projectile_system.impact({"weapon":w,"owner":a,"position":center+Vector2(260,0),"direction":Vector2.RIGHT,"start":a.position},null,a.position)
	b.health.ignite(3,a,w)
	print("hover scale ",a.motor.hover_skirt)
	for i in 3: await process_frame
	b.silhouette=false
	b.visible=true
	b.set_fog(false,0,true)
	b.visual.visible=true
	b.visual.modulate=Color.WHITE
	b.visual.update_pose(0.01)
	print("draw ",fields.is_visible_in_tree()," ",fields.zones.size()," ",b.visual.is_visible_in_tree()," ",view.get_canvas_transform().affine_inverse()*view.get_visible_rect())
	for i in 7:
		fx.clock=i*0.11
		a.position=center+Vector2(-210,0)-a.velocity*((6-i)*0.11+0.05)
		fx.emit_skirt(a)
	a.position=center+Vector2(-210,0)
	a.reset_physics_interpolation()
	fx.clock+=0.05
	var result=0
	for sample in [[0.17,"ignition"],[0.9,"hover-fire"],[3.6,"fire-bed"]]:
		world.elapsed=sample[0]
		fields.zones[0].age=sample[0]
		world.combat_fx.queue_redraw()
		fields.queue_redraw()
		for i in 3: await process_frame
		await RenderingServer.frame_post_draw
		var image=view.get_texture().get_image()
		result|=image.save_png("res://Tester/WeaponReturnAudit/"+sample[1]+".png")
		print(sample[1]," saved ",result)
	view.queue_free()
	await process_frame
	quit(result)
