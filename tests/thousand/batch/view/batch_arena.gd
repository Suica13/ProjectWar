extends Node
const Arena = preload("res://scripts/batch/batch_world.gd")
var output := "user://batch"
var counts := "100,200,300,500,1000"
var seconds := 3.0
var warm := 30
var fixed := 90
var workers := 4
var cover := false
var capture := false
var play := false
var rigs := 0
var stride := 1
var cap := 0
var rows := []
var atlases := {}
var label:Label

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		var value := arg.get_slice("=",1)
		match arg.get_slice("=",0):
			"--out": output = value
			"--counts": counts = value
			"--seconds": seconds = value.to_float()
			"--warm": warm = value.to_int()
			"--frames": fixed = value.to_int()
			"--workers": workers = value.to_int()
			"--capture": capture = true
			"--rigs": rigs = value.to_int()
			"--stride": stride = maxi(1,value.to_int())
			"--cap": cap = value.to_int()
			"--play": play = true
			"--cover": cover = true
	if DisplayServer.get_name()=="headless" or workers<1 or warm<1 or fixed<1:
		get_tree().quit(2)
		return
	output = ProjectSettings.globalize_path(output)
	if DirAccess.make_dir_recursive_absolute(output)!=OK:
		get_tree().quit(2)
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 120 if play else cap
	Session.save_path = "user://isolated_batch_session.json"
	Session.reset_formation()
	Session.formation[0] = Session.default_config("RGM_79","machine_gun")
	Session.create_room()
	Session.room.merge({"team_size":1,"enemies":1,"player_team":0,"training":true,
		"duration":3600,"fog_of_war":false},true)
	Session.settings.performanceStats = false
	Session.settings.particles = true
	Session.settings.shadows = true
	var overlay := CanvasLayer.new()
	add_child(overlay)
	var bg := ColorRect.new()
	bg.color = Color("0b1827de")
	bg.size = Vector2(685,34)
	overlay.add_child(bg)
	label = Label.new()
	label.add_theme_color_override("font_color",Color("c9f2ff"))
	label.add_theme_font_size_override("font_size",17)
	label.position = Vector2(12,4)
	overlay.add_child(label)
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(),true)
	print("BATCH ",RenderingServer.get_video_adapter_name()," ",output)
	for item in counts.split(","):
		var n := item.to_int()
		if n<2 or n>1000 or n%2!=0:
			get_tree().quit(2)
			return
		if not await _case(n):
			get_tree().quit(3)
			return
	print("BATCH DONE ", rows.size())
	get_tree().quit()

func _input(event:InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode==KEY_ESCAPE: get_tree().quit()

func _case(n:int) -> bool:
	var title := "PROJECT WAR    /    %d 台   ·   C# 批量战斗    /    %s   ·   %d 线程"%[n,
		"掩体" if cover else "开阔地",workers]
	label.text = title + "    准备中"
	print("START ",n)
	seed(132739)
	Session.select_map("TRAINING")
	for key in ["terraces","ramps","waterRegions"]: Session.city.erase(key)
	var world := Arena.new()
	world.rig_count=rigs
	world.stride=stride
	world.count=n
	world.live_input=play
	add_child(world)
	var start := Time.get_ticks_usec()
	while world.prepare_deployment(20000)<1.0:
		await get_tree().process_frame
		if Time.get_ticks_usec()-start>90000000: return false
	if not await world.assemble(atlases,workers,cover):
		push_error("Blank atlas")
		return false
	var prep := (Time.get_ticks_usec()-start)/1000.0
	var stage = world.stage
	world.running = true
	if play:
		while is_inside_tree():
			label.text = title+"    %d FPS   ·   %d 发"%[Engine.get_frames_per_second(),world.player.ammo[world.player.slot]]
			await get_tree().process_frame
		return true
	label.text = title+"    /    "+("实时" if seconds>0 else "每帧一步")+"    /    骨骼 %d"%(world.rig_count+1)
	while world.simulated < warm: await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var visible_before:int=stage.count_visible()
	var before:Dictionary=stage.totals()
	var player_time:int=world.player_usec
	var rig_time:int=world.rig_usec
	var rig_poses:int=world.rig_poses
	var pilot_shots:int=world.pilot_shots
	var frames := PackedFloat64Array()
	var gpu:=0.0
	var gpu_valid:=RenderingServer.get_current_rendering_driver_name()!="opengl3_angle"
	var calls:=0
	var rid := get_viewport().get_viewport_rid()
	start=Time.get_ticks_usec()
	var last:=start
	var next_log:=30.0
	var last_sample:=start
	var prior_tick:=world.simulated
	var prior_count:=0
	var steady:=true
	var intervals:Array=[]
	while frames.size()<(10 if seconds>0 else fixed) or (last-start)<seconds*1000000:
		await RenderingServer.frame_post_draw
		var now:=Time.get_ticks_usec()
		frames.append((now-last)*.001)
		last=now
		if gpu_valid:
			var gpu_frame:=RenderingServer.viewport_get_measured_render_time_gpu(rid)
			if is_finite(gpu_frame) and gpu_frame>=0 and gpu_frame<1000: gpu+=gpu_frame
			else: gpu_valid=false
		calls+=int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		if (now-start)/1000000.0>=next_log:
			var state:Dictionary=stage.totals()
			var millis:float=(now-last_sample)*0.001
			var update_rate:float=(world.simulated-prior_tick)*1000.0/millis
			var rate:float=(frames.size()-prior_count)*1000.0/millis
			var visible_units:int=stage.count_visible()
			var interval:Dictionary={"second":next_log,"tps":update_rate,"fps":rate,"visible":visible_units,
				"shots":state.emitted,"hits":state.hits,"dropped":state.dropped,"memory":OS.get_static_memory_usage()}
			intervals.append(interval)
			steady=steady and state.dropped==0 and visible_units==n
			print("PROGRESS ",n," ",JSON.stringify(interval))
			last_sample=now
			prior_count=frames.size()
			prior_tick=world.simulated
			next_log+=30
	var duration:=(last-start)/1000000.0
	var after:Dictionary=stage.totals()
	var visible_after:int=stage.count_visible()
	var metrics:Dictionary={}
	for key in before:
		metrics[key]=after[key]-before[key]
	metrics.current=after.current
	var ticks:int=metrics.steps
	var count_frames:=frames.size()
	frames.sort()
	var valid:bool=steady and world.compiled_rigs==world.rig_count and visible_before==n and visible_after==n and metrics.dropped==0 and metrics.emitted>0 and metrics.hits>0 and ticks>0 and metrics.submitted==metrics.frames*(n-1-world.rig_count) and (world.rig_count==0 or (metrics.rig_transfers>0 and world.rig_poses>rig_poses)) and (seconds>0 or ticks==fixed)
	var row:Dictionary={"units":n,"valid":valid,"visible_before":visible_before,"visible_after":visible_after,
		"frames":count_frames,"ticks":ticks,"seconds":duration,"fps":count_frames/duration,
		"ticks_s":ticks/duration,"mean_ms":duration*1000/count_frames,"p95_ms":frames[ceili(count_frames*.95)-1],
		"p99_ms":frames[ceili(count_frames*.99)-1],"max_ms":frames[-1],
		"gpu_ms":gpu/count_frames if gpu_valid else null,"draw_calls":float(calls)/count_frames,
		"sim_ms":metrics.world/maxi(ticks,1),"presentation_ms":metrics.display/count_frames,
		"player_ms":(world.player_usec-player_time)*.001/maxi(ticks,1),"player_shots":world.pilot_shots-pilot_shots,
		"compiled":world.compiled_rigs,"rigs":world.rig_count,"stride":stride,"poses":world.rig_poses-rig_poses,"rig_ms":(world.rig_usec-rig_time)*.001/count_frames,
		"peak":after.peak,"intervals":intervals,"details":metrics,"prep_ms":prep}
	if capture:
		var image:=get_viewport().get_texture().get_image()
		if image==null or image.save_png(output.path_join("%04d_batch.png"%n))!=OK: return false
	rows.append(row)
	print("RESULT ",n," ",JSON.stringify(row))
	var file := FileAccess.open(output.path_join("batch.json"),FileAccess.WRITE)
	if file==null: return false
	file.store_string(JSON.stringify({"device":RenderingServer.get_video_adapter_name(),
		"renderer":RenderingServer.get_current_rendering_driver_name(),"debug":OS.is_debug_build(),
		"resolution":str(get_window().size),"cover":cover,"cap":cap,"warm":warm,"fixed":seconds==0,"workers":workers,"rows":rows},"\t"))
	file.close()
	world.running=false
	world.queue_free()
	for i in 3: await get_tree().process_frame
	return valid
