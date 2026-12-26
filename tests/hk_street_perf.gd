extends SceneTree
## Measure only map rendering. The two passes follow the same path with no units or combat.
func _initialize():call_deferred("run")
func run():
	var session=root.get_node("Session")
	session.create_room()
	session.select_map("HK_XMAS")
	var camera=Camera2D.new()
	camera.process_callback=Camera2D.CAMERA2D_PROCESS_PHYSICS
	root.add_child(camera)
	camera.make_current()
	var city=load("res://scripts/city_map.gd").new()
	root.add_child(city)
	var tint=CanvasModulate.new()
	tint.color=Color("566e93")
	root.add_child(tint)
	city.street.set_darkness(1.0)
	for enabled in [true,false,true]:
		city.street.visible=enabled
		var frames:=[]
		var calls:=[]
		var previous=Time.get_ticks_usec()
		for i in 400:
			var s:=float(i)/400*TAU
			camera.position=Vector2(4800+3100*sin(s),3000+1650*cos(2*s))
			if enabled:city.street.tick(i/30.0)
			await RenderingServer.frame_post_draw
			var now=Time.get_ticks_usec()
			if i>39:
				frames.append((now-previous)*0.001)
				calls.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
			previous=now
		frames.sort()
		calls.sort()
		print("STREET ",enabled," median_ms=",frames[180]," p95_ms=",frames[342]," calls=",calls[180])
	quit()

