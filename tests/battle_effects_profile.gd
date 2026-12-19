extends SceneTree

## Run with a real graphics device and --disable-vsync --fixed-fps 60.
## Each pair printed is [median, p95]. No wall-time thresholds in CI.
func _initialize():
	if DisplayServer.get_name() == "headless":
		push_error("Battle effect profiling needs a graphics device")
		quit(2)
		return
	call_deferred("run")

func stats(a:Array):
	a.sort()
	return [a[a.size()/2],a[int(a.size()*0.95)]]

func run():
	create_timer(150).timeout.connect(func(): quit(2))
	var session=root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size=8
	session.room.enemies=8
	session.settings.particles=true
	var view=SubViewport.new()
	view.size=Vector2i(1920,1080)
	view.world_2d=World2D.new()
	view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var Layer=load("res://scripts/components/beam_batch.gd")
	var layer=Layer.new()
	view.add_child(layer)
	var rid=view.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid,true)
	for scene in ["salvo","death","salvo","death"]:
		var gpu=[]
		var cpu=[]
		var frames=[]
		for frame in 340:
			var start=Time.get_ticks_usec()
			layer.begin(128)
			for i in 24:
				var p=Vector2(165+316*(i%6),135+270*(i/6))
				var t=fmod(frame/60.0+i*0.03125,1.0)
				if scene=="death":
					layer.destruction(p,t,i%3,true)
					layer.electrical(p+Vector2(113,-90),t+i,true,true)
				else:
					layer.shell(p,0,t*Layer.BLAST_SECONDS,{"blast_size":160,"shell_hit":2},true)
					layer.reaction(p+Vector2(-70,-70),t,"stagger",true)
					layer.rocket_jet(p+Vector2(70,70),Vector2.RIGHT,t)
			layer.finish()
			var submitted=Time.get_ticks_usec()
			await process_frame
			await RenderingServer.frame_post_draw
			var elapsed=RenderingServer.viewport_get_measured_render_time_gpu(rid)
			if frame>=90:
				gpu.append(elapsed)
				cpu.append(submitted-start)
				frames.append((Time.get_ticks_usec()-start)/1000.0)
		print("FX ",scene," gpu ms ",stats(gpu)," frame ms ",stats(frames)," submit us ",stats(cpu))
	layer.queue_free()
	await process_frame
	var w=load("res://scripts/battle_world.gd").new()
	view.add_child(w)
	w.set_physics_process(false)
	w.ai_enabled=false
	w.render_rect=Rect2(3200,2400,1920,1080)
	w.camera.position=w.render_rect.get_center()
	w.combat_fx.set_process(false)
	for actor in w.actors:
		actor.awaiting_deployment=false
		actor.entry_remaining=0
		actor.position=w.camera.position+Vector2((actor.actor_id%4-2)*150,(actor.actor_id/4-2)*180)
		actor.presentation_active=true
		actor.invulnerable=0
	await process_frame
	for visible_count in [16,96]:
		w.effects.clear()
		for j in 96:
			var point=w.camera.position+Vector2(0,1300) if j>=visible_count else w.camera.position+Vector2(j%8*180-640,j/8*75-440)
			w.asset_effect("Explosion_Hit_1",point,0,false,false,{"shell_hit":2,"blast_size":105})
		var cpu=[]
		# Repeat submission inside a valid CanvasItem draw callback. The world is
		# paused, so every sample uses the same effects at the same age.
		var sample=func():
			var start=Time.get_ticks_usec()
			for j in 12:w.combat_fx._draw()
			cpu.append((Time.get_ticks_usec()-start)/12.0)
		w.combat_fx.draw.connect(sample)
		for i in 130:
			w.elapsed+=1.0/60
			w.combat_fx.queue_redraw()
			await process_frame
			await RenderingServer.frame_post_draw
		w.combat_fx.draw.disconnect(sample)
		if w.combat_fx.flashes.count!=visible_count:
			push_error("Unexpected number of visible effects")
			quit(1)
			return
		print("SUBMIT ",visible_count,"/96 ",stats(cpu)," us ",w.combat_fx.flashes.count," instances")
	view.queue_free()
	await process_frame
	quit()
