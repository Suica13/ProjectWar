extends SceneTree
func _initialize():call_deferred("run")
func run():
	var session=root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.select_map("HK_XMAS")
	session.room.team_size=18
	session.room.enemies=18
	seed(9192)
	var screen=load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	var world=screen.world
	screen.deploying=false
	screen.deployment.hide()
	screen.intro_remaining=0
	screen.message_panel.hide()
	world.suspended=false
	world.projectile_system.rng.seed=9192
	var used:=[0,0]
	for a in world.actors:
		var i:int=used[a.team]
		used[a.team]+=1
		a.set_deployment_pending(false)
		a.entry_remaining=0
		a.position=Vector2(4800+(1 if a.team else -1)*(290+105*(i%6)),3100+80*(floori(i/6.0)-1))
		a.reset_physics_interpolation()
	var frames:=[]
	var calls:=[]
	var peak:=0
	var cpu:=[]
	var previous=Time.get_ticks_usec()
	for i in 600:
		await RenderingServer.frame_post_draw
		var now=Time.get_ticks_usec()
		peak=maxi(peak,world.projectiles.size())
		if i>=90:
			frames.append((now-previous)*0.001)
			cpu.append(world.physics_usec*0.001)
			calls.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		previous=now
	frames.sort()
	cpu.sort()
	calls.sort()
	print("HK combat actors=",world.actors.size()," peak_projectiles=",peak," kills=",world.kills," sim_time=",world.elapsed," median_ms=",frames[255]," p95_ms=",frames[484]," cpu_med=",cpu[255]," cpu_p95=",cpu[484]," calls=",calls[255]," sections=",world.profile_totals)
	quit(int(peak==0))

