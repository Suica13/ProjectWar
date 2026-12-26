extends SceneTree
var failed := 0
func _initialize():call_deferred("run")
func check(ok:bool,title:String):
	print("PASS: " if ok else "FAIL: ",title)
	if not ok:failed+=1
func run():
	create_timer(55).timeout.connect(func():quit(1))
	var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1
	session.select_map("HK_NEWYEAR")
	session.city.timeOfDay="night"
	session.city.weather="clear"
	var screen=load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	screen.deploying=false;screen.deployment.hide();screen.intro_remaining=0;screen.world.suspended=false;screen.message_panel.hide()
	screen.world.ai_enabled=false
	await process_frame
	var player=screen.world.player
	player.configure(session.default_config("RX_78NT_1"))
	player.set_deployment_pending(false)
	player.entry_remaining=0
	player.position=Vector2(1410,1630)
	screen.scope_pan=Vector2.ZERO

	for i in 65: await process_frame
	var hot:=InputEventKey.new()
	hot.keycode=KEY_TAB
	hot.pressed=true
	root.push_input(hot,true)
	var wheel=screen.weapon_wheel
	check(wheel.visible,"visible immediately via viewport")
	wheel.advance(.10)
	screen._update_player_marker()
	check(not screen.player_marker.visible,"clear hub")
	var motion:=InputEventMouseMotion.new()
	motion.position=wheel.global_position+wheel.size/2+Vector2.UP*95
	root.push_input(motion,true)
	check(wheel.selected==0,"mouse selects")
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("user://hud_wheel720.png")
	hot.pressed=false
	root.push_input(hot,true)
	check(not wheel.visible and screen.requested_slot==player.model.main_slots[0],"release via viewport")
	screen.world.gauge[0]=3970
	screen.world.gauge[1]=2480
	player.health.knocked_down=true
	player.stun_remaining=2.0
	for i in 21:await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("user://hud_stun720.png")
	var street=screen.world.city.street
	var tip:=Vector2(1550,1337) # Street lamp at (1540,1360).
	var block=street.blocks[Vector2i(1,1)]
	check(street.night.z_as_relative and screen.world.city.z_index<player.visual.z_index and street.signals.z_as_relative,"bulbs inherit map depth")
	check(block.spill.z_index>player.visual.z_index and block.spill.z_index<player.plate.z_index and not block.spill.z_as_relative,"only soft spill above actor, below plate")
	check(screen.hud.get_node("MatchFrame").totals==Vector2i(3970,2480),"gauge refresh")
	player.stun_remaining=0
	player.health.knocked_down=false
	player.position=Vector2(1580,1342)
	player.invulnerable=0
	for i in 58:await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("user://hud_lighting.png")
	check(screen.player_marker.visible and screen.hud.get_node("ScreenEffects").shock_previous==0.0,"marker restored and warning cleared")
	screen.zoom_level=1.5
	screen.displayed_zoom=1.5
	player.position=tip
	for i in 45:await process_frame
	await RenderingServer.frame_post_draw
	var dir:="res://Tester/EditorCheck/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	root.get_texture().get_image().save_png(dir+"hk_lamp_actor.png")
	# A flat, opaque receiver isolates the light contribution at the actual
	# lamp position, regardless of changes in the player's animated pose.
	tip=Vector2(1830,1337) # The adjacent unoccupied lamp.
	var plate:=Polygon2D.new()
	plate.polygon=PackedVector2Array([Vector2(-40,-40),Vector2(40,-40),Vector2(40,40),Vector2(-40,40)])
	plate.color=Color("141414")
	plate.position=tip
	block=street.blocks[Vector2i(2,1)]
	screen.world.add_child(plate)
	await RenderingServer.frame_post_draw
	var lit:=sample(screen.world,tip)
	block.spill.hide()
	await RenderingServer.frame_post_draw
	var dark:=sample(screen.world,tip)
	block.spill.show()
	plate.hide()
	await RenderingServer.frame_post_draw
	var exposed:=sample(screen.world,tip)
	print("Lamp exposed ",exposed," covered ",lit," spill off ",dark)
	check(exposed.r>0.8 and lit.r<0.4 and lit.r>dark.r+0.025,"lamp is occluded but still illuminates a passing unit")
	quit(failed)

func sample(world:Node2D,p:Vector2) -> Color:
	var vp:=world.get_viewport()
	var pixel:Vector2=vp.get_final_transform()*world.get_global_transform_with_canvas()*p
	return vp.get_texture().get_image().get_pixelv(Vector2i(pixel))
