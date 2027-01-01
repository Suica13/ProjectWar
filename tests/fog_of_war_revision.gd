extends SceneTree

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
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	var room = load("res://scenes/main_menu/pages/lobby/room.tscn").instantiate()
	root.add_child(room)
	var switcher: OptionButton = room.settings.get_node("FogRow/FogOfWar")
	check(session.room.fog_of_war and switcher.selected == 1, "fog enabled on fresh room")
	switcher.item_selected.emit(0)
	check(not session.room.fog_of_war, "default fog can be disabled")
	switcher.item_selected.emit(1)
	check(session.room.fog_of_war, "offline room can enable fog")
	switcher.item_selected.emit(0)
	check(not session.room.fog_of_war, "offline room can disable fog")
	room.queue_free()
	await process_frame
	session.select_map("NEWCITY_01")
	session.room.team_size = 2
	session.room.enemies = 1
	session.room.player_team = 0
	var w = load("res://scripts/battle_world.gd").new()
	root.add_child(w)
	check(w.fog_of_war == null, "no pass on rooms with fog off")
	w.queue_free()
	await process_frame
	session.room.fog_of_war = true
	w = load("res://scripts/battle_world.gd").new()
	root.add_child(w)
	w.set_physics_process(false)
	w.set_process(false)
	w.suspended = false
	w.ai_enabled = false
	var fog = w.fog_of_war
	var viewer = w.player
	var friend = w.actors[1]
	var enemy = w.actors[2]
	var origin := Vector2(3660,2920)
	w.camera.zoom = Vector2(0.35,0.35)
	for unit in w.actors:
		unit.configure(session.default_config("RGM_79"))
		unit.set_deployment_pending(false)
		unit.entry_remaining = 0
		unit.invulnerable = 0
		unit.shield_hp = 0
		unit.velocity = Vector2.ZERO
	viewer.position = origin
	w.camera.position = origin
	friend.position = origin + Vector2(350,-50)
	enemy.position = origin + Vector2(350,50)
	enemy.set_viewer_lock(true)
	var wall := StaticBody2D.new()
	var shape := CollisionShape2D.new()
	shape.shape = RectangleShape2D.new()
	shape.shape.size = Vector2(30,250)
	wall.add_child(shape)
	wall.position = origin + Vector2(160,0)
	w.add_child(wall)
	await physics_frame
	await physics_frame
	w._physics_process(1.0/60)
	check(not viewer.fog_hidden and viewer.visible and viewer.plate_visible(), "self remains visible")
	check(not friend.fog_hidden and not enemy.fog_hidden and enemy.visible, "connected friend reveals itself and its target through cover")
	check(fog.material.shader.code.contains("render_mode unshaded"), "night tint does not dim silhouettes")
	var saved_friend: Vector2 = friend.position
	viewer.arsenal.sensor_reach = 1380.0
	friend.position = origin + Vector2(600,-50)
	fog.refresh(w)
	check(not friend.fog_hidden, "linked teammate at half range is a full unit behind cover")
	friend.position.x += 1.0
	fog.refresh(w)
	check(not friend.fog_hidden and not fog.contacts.has(friend), "linked friend stays visible beyond half range behind cover")
	check(not enemy.fog_hidden, "distant linked friend still shares enemy sightings")
	friend.position = saved_friend
	fog.refresh(w,0.25)
	w._init_strategic_support()
	var field = w.strategic
	field.jam_at(origin + Vector2(3340,-50))
	check(field.jammed(friend.position) and not field.jammed(viewer.position),"only ally inside particle field")
	w._physics_process(1.0/60)
	check(friend.fog_hidden and enemy.fog_hidden and enemy.visible and enemy.modulate.a < 1.0, "losing sight starts a fade, locks stop immediately")
	for i in 12: w._physics_process(1.0/60)
	check(not friend.visible and not enemy.visible and enemy.modulate.a == 0, "both teams hidden after fade")
	check(not friend.plate_visible() and not enemy.plate_visible(), "no allied or locked plate")
	check(not friend.presentation_active and not enemy.presentation_active, "no shadow or character submission")
	check(enemy.collision_layer != 0 and friend.collision_layer != 0 and enemy.hp > 0, "contact keeps collision and health")
	check(fog.contacts.size()==2 and fog.contacts.has(friend) and fog.contacts.has(enemy), "two silhouettes")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		check(fog.masks != null and fog.masks.tiles.has(friend) and fog.masks.tiles.has(enemy),"two hidden models in the shared atlas")
		var atlas: Image = fog.masks.get_texture().get_image()
		var blue_slot: Rect2 = fog.masks.tiles[friend][1]
		var red_slot: Rect2 = fog.masks.tiles[enemy][1]
		check(not blue_slot.intersects(red_slot) and not atlas.get_region(Rect2i(blue_slot)).is_invisible() and not atlas.get_region(Rect2i(red_slot)).is_invisible(), "separate non-empty masks for hidden equipment")
	check(fog.signal_color(w,friend)==fog.BLUE and fog.signal_color(w,enemy)==fog.RED, "near jammed silhouettes show both teams")
	friend.position = origin + Vector2(750,-50)
	check(fog.signal_color(w,friend)==fog.UNKNOWN,"jammed distant friend is white")
	friend.position = saved_friend
	field.remaining = 0.0
	friend.parked_by = 0
	w._physics_process(1.0/60)
	check(not friend.fog_hidden, "parked friendly hull stays identifiable without sharing sight")
	check(enemy.fog_hidden and fog.signal_color(w,friend)==fog.BLUE and fog.signal_color(w,enemy)==fog.RED, "parked hull cannot share, absolute team colors")
	var saved_enemy: Vector2 = enemy.position
	viewer.arsenal.sensor_reach = 1380.0
	enemy.position = origin
	check(is_equal_approx(fog.signal_opacity(enemy),0.25), "near opacity is capped at a quarter")
	enemy.position = origin + Vector2(690,0)
	var midpoint: float = fog.signal_opacity(enemy)
	enemy.position = origin + Vector2(1380,0)
	check(midpoint<0.25 and midpoint>fog.signal_opacity(enemy) and is_equal_approx(fog.signal_opacity(enemy),0.125), "opacity steadily falls with world distance")
	check(fog.signal_color(w,enemy)==fog.RED, "distant enemy keeps team color outside interference")
	enemy.position = origin + Vector2(2760,0)
	check(fog.signal_opacity(enemy)>0.0 and fog.signal_opacity(enemy)<0.125, "falloff continues past full range")
	field.jam_at(origin)
	enemy.position = origin + Vector2(600,337.5)
	check(fog.signal_color(w,enemy)==fog.RED, "standard half-extent includes corner")
	enemy.position.x += 1.0
	check(fog.signal_color(w,enemy)==fog.UNKNOWN, "beyond half-width is unidentified")
	enemy.position = origin + Vector2(0,-338)
	check(fog.signal_color(w,enemy)==fog.UNKNOWN, "beyond half-height is unidentified")
	viewer.arsenal.sensor_reach = 1800.0
	enemy.position = origin + Vector2(540,720)
	check(fog.signal_color(w,enemy)==fog.RED, "half of long-range circle includes boundary")
	enemy.position.y += 1.0
	check(fog.signal_color(w,enemy)==fog.UNKNOWN, "outside half of long sensor is white")
	enemy.position = saved_enemy
	field.remaining = 0.0
	viewer.arsenal.sensor_reach = 1380.0
	w.pilots.abandoned[enemy.actor_id] = enemy.team
	check(fog.signal_color(w,enemy)==fog.UNKNOWN, "abandoned machine is unidentified")
	w.pilots.abandoned.clear()
	friend.parked_by = -1
	for i in 9: w._physics_process(1.0/60)
	check(not enemy.fog_hidden and enemy.visible and enemy.modulate.a>0.0 and enemy.modulate.a<1.0 and fog.contacts.has(enemy), "regaining allied vision crossfades an outline into a unit")
	for i in 16: w._physics_process(1.0/60)
	check(enemy.modulate.a==1.0 and fog.contacts.is_empty(), "reveal completes cleanly")
	w.elapsed = 3.0
	check(w.radar.markers(w).any(func(m):return m.team==1),"radar sees the shared contact")
	field.jam_at(origin + Vector2(-2800,0))
	w._physics_process(1.0/60)
	check(field.jammed(viewer.position) and not field.jammed(friend.position) and enemy.fog_hidden, "jammed receiver cannot use friendly sight or a radar echo")
	check(fog.signal_color(w,enemy)==fog.RED, "jammed receiver identifies a near enemy")
	enemy.position = origin + Vector2(601,0)
	check(fog.signal_color(w,enemy)==fog.UNKNOWN and not field.jammed(enemy.position), "jammed receiver loses distant identity outside the field")
	enemy.position = saved_enemy
	field.jam_at(origin + Vector2(3340,-50))
	w.camera_target = friend
	w._physics_process(1.0/60)
	check(friend.visible and enemy.visible and not enemy.fog_hidden and viewer.fog_hidden, "spectator uses the followed unit")
	check(w.radar.markers(w).size()==1 and w.radar.markers(w)[0].position==friend.position,"spectator radar uses followed pilot and interference")
	w.camera_target = null
	w._physics_process(1.0/60)
	check(viewer.visible and enemy.fog_hidden and not enemy.visible, "switch back to own view without previous observer's fade")
	var guest_cover := wall.duplicate() as StaticBody2D
	wall.queue_free()
	await physics_frame
	await physics_frame
	w._physics_process(1.0/60)
	check(enemy.visible and friend.visible and enemy.plate_visible() and friend.plate_visible(), "cover removed restores eligible plates")
	check(enemy.modulate.a < 1.0 and fog.contacts.has(enemy), "direct sight works inside interference")
	for i in 16: w._physics_process(1.0/60)
	check(fog.contacts.is_empty(), "no old signal left behind")
	check(fog.masks == null or fog.masks.tiles.is_empty(), "last outline removed from atlas")
	field.remaining = 0.0
	friend.position = origin + Vector2(1350,0)
	viewer.arsenal.sensor_reach = 1380.0
	w._physics_process(1.0/60)
	check(not friend.fog_hidden and friend.visible and friend.plate_visible() and not fog.contacts.has(friend), "clear ally beyond sensor range shows model and plate")
	field.jam_at(origin)
	fog.refresh(w,0.25)
	check(field.jammed(friend.position) and field.jammed(viewer.position) and not friend.fog_hidden and not fog.contacts.has(friend), "interference does not hide a directly visible distant ally")
	field.remaining = 0.0
	friend.position = saved_friend
	friend.set_deployment_pending(true)
	enemy.set_viewer_lock(false)
	check(not enemy.plate_visible(),"normal enemy identity rules still apply")
	enemy.position = origin + Vector2(1350,0)
	viewer.arsenal.sensor_reach = 1380.0
	w._physics_process(1.0/60)
	check(not enemy.fog_hidden and enemy.visible and not fog.contacts.has(enemy), "clear distant enemy visible beyond ordinary sensor")
	field.jam_at(origin + Vector2(4000,0))
	fog.refresh(w,0.25)
	check(not field.jammed(origin) and field.jammed(enemy.position) and not enemy.fog_hidden and not fog.contacts.has(enemy), "clear distant target in interference stays visible")
	field.jam_at(origin + Vector2(-2800,0))
	fog.refresh(w)
	check(field.jammed(origin) and not field.jammed(enemy.position) and not enemy.fog_hidden, "jammed viewer still sees clear distant target")
	field.jam_at(origin)
	fog.refresh(w)
	check(field.jammed(origin) and field.jammed(enemy.position) and not enemy.fog_hidden and not fog.contacts.has(enemy), "both inside field with clear line of sight")
	viewer.arsenal.sensor_reach = 1800.0
	w._physics_process(1.0/60)
	check(not enemy.fog_hidden and enemy.visible, "longer sensor from current loadout")
	var base_alpha: float = fog.signal_opacity(enemy)
	w.camera.zoom = Vector2(3,3)
	fog.refresh(w)
	check(is_equal_approx(fog.signal_opacity(enemy),base_alpha),"zoom does not change opacity")
	check(not enemy.fog_hidden,"camera zoom does not change sensor range")
	w.camera.zoom = Vector2(0.35,0.35)
	field.remaining = 0.0
	enemy.set_deployment_pending(true)
	w._physics_process(1.0/60)
	check(not fog.contacts.has(enemy) and not enemy.visible,"no contact for an undeployed slot")
	enemy.set_deployment_pending(false)
	enemy.position = origin + Vector2(1900,0)
	enemy.hp = 0
	w._physics_process(1.0/60)
	check(not fog.contacts.has(enemy),"no contact after death")
	w.queue_free()
	await process_frame
	var client = root.get_node("LobbyClient")
	var cfg = session.default_config("RGM_79")
	var roster := [{"id":1,"team":0,"name":"Host","formation":[cfg,cfg,cfg,cfg]},
		{"id":2,"team":1,"name":"Guest","formation":[cfg,cfg,cfg,cfg]},
		{"id":-1,"team":1,"name":"Wingman","bot":true}]
	client.battle = {"id":43,"authority":1,"members":roster,"room":{"map":"NEWCITY_01","duration":180,"fog_of_war":true},"capacity":4,"seed":41}
	client.peer_id = 2
	load("res://scripts/network/online_battle.gd").configure_session()
	w = load("res://scripts/battle_world.gd").new()
	root.add_child(w)
	w.set_process(false)
	w.set_physics_process(false)
	var net = w.network
	net.set_physics_process(false)
	net.phase = "playing"
	w.suspended = false
	net.interest_ids = {0:true,1:true,2:true}
	net.owners.initialized = true
	for unit in w.actors:
		unit.set_deployment_pending(false)
		unit.entry_remaining = 0
	w.camera.zoom = Vector2(0.35,0.35)
	var wingman = w.actors[2]
	wingman.set_deployment_pending(true)
	w.player.position = origin
	w.camera.position = origin
	w.player.arsenal.sensor_reach = 1380.0
	fog = w.fog_of_war
	await physics_frame
	var host_unit = w.actors[0]
	host_unit.position = origin + Vector2(1350,0)
	fog.refresh(w)
	net.present(0.05)
	check(not w.is_authority and fog.observer == w.player and w.player.team == 1, "red guest uses own sensor")
	check(host_unit.visible and not host_unit.fog_hidden and fog.contacts.is_empty(), "red guest sees unobstructed distant host outside interference")
	net.interest_ids.erase(0)
	fog.refresh(w)
	net.present(0.05)
	check(not host_unit.visible and fog.contacts.is_empty(), "no stale silhouettes outside replicated interest")
	net.interest_ids[0] = true
	host_unit.position = origin + Vector2(240,0)
	fog.refresh(w,0.25)
	net.present(0.05)
	check(host_unit.visible and not host_unit.fog_hidden and fog.contacts.is_empty(), "guest restores nearby replica")
	wingman.set_deployment_pending(false)
	wingman.position = origin + Vector2(1350,0)
	fog.refresh(w,0.25)
	net.present(0.05)
	check(wingman.visible and not wingman.fog_hidden and not fog.contacts.has(wingman), "guest sees a clear distant ally beyond sensor range")
	guest_cover.position = origin + Vector2(600,0)
	w.add_child(guest_cover)
	await physics_frame
	await physics_frame
	fog.refresh(w,0.25)
	check(wingman.visible and not wingman.fog_hidden and not fog.contacts.has(wingman), "guest sees linked distant ally through cover")
	wingman.set_deployment_pending(true)
	host_unit.position = origin + Vector2(1350,0)
	fog.refresh(w,0.25)
	check(host_unit.fog_hidden and fog.contacts.has(host_unit) and fog.signal_color(w,host_unit)==fog.BLUE, "distant host behind cover stays a blue silhouette")
	w._init_strategic_support()
	w.strategic.jam_at(origin)
	fog.refresh(w)
	check(host_unit.fog_hidden and fog.contacts.has(host_unit) and fog.signal_color(w,host_unit)==fog.UNKNOWN, "interference conceals distant identity behind cover")
	w.strategic.remaining = 0.0
	wingman.set_deployment_pending(false)
	wingman.position = origin + Vector2(1200,0)
	wingman.arsenal.sensor_reach = 1380.0
	fog.refresh(w)
	check(not host_unit.fog_hidden, "guest receives wingman sight")
	w.player.hp = 0
	w.camera_target = wingman
	fog.refresh(w)
	net.present(0.05)
	check(fog.observer == wingman and host_unit.visible and not host_unit.fog_hidden, "guest spectator sees through followed pilot")
	w.strategic.jam_at(wingman.position)
	check(fog.signal_color(w,host_unit)==fog.BLUE, "spectator identifies relative to wingman, not old camera")
	host_unit.position = wingman.position + Vector2(610,0)
	check(fog.signal_color(w,host_unit)==fog.UNKNOWN, "spectator half range follows new sensor")
	w.queue_free()
	client.battle = {}
	await process_frame
	print("FOG ",checks," checks, ",failures," failures")
	quit(int(failures>0))
