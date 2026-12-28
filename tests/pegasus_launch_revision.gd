extends SceneTree

const Entry = preload("res://scripts/components/unit_entry.gd")
var failures := 0

func _initialize():
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

func run():
	var Screen = load("res://scenes/battle/battle_screen.tscn")
	var Online = load("res://scripts/network/online_battle.gd")
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size = 1
	session.room.enemies = 1
	session.room.faction = false
	var screen = Screen.instantiate()
	root.add_child(screen)
	screen.set_process(false)
	screen.set_physics_process(false)
	screen.world.set_physics_process(false)
	screen.selection_remaining = 0
	screen._deploy()
	var player = screen.world.player
	var shot = screen.launch
	check(shot.battlefield == screen.world.get_viewport().get_texture() and shot.aerial.is_current(), "flyover samples the live battle viewport")
	check(player.visibility_layer == 0 and screen.world.city.coverage.visibility_layer == 0 and screen.world.city.visibility_layer != 0, "only scenery visible in the distance")
	var start: Vector2 = shot.aerial.position
	var wide: float = shot.aerial.zoom.x
	check(shot and shot.faction == "EFSF" and not shot.rig.visible and shot.aperture.shader != null, "no rig before hangar release")
	check(shot.SHIP_SCALE == 2.0 and shot.rig.scale == Vector2.ONE, "2x ship with a 1x launch rig")
	check(shot.rig.model == player.visual.model and shot.rig.weapon_slot == player.slot, "selected kit and current weapon")
	check(shot.DOOR == Vector2(157.5, 40) * 2.0, "only the very front of the starboard hangar is open")
	check(shot.under_hull.get_child_count() == 10 and shot.over_hull.get_child_count() == 9, "all textured turrets mounted on correct sides of hull")
	check(shot.over_hull.has_node("PegasusClass_Turret_Cannon_M1") and shot.over_hull.has_node("PegasusClass_Turret_MegaBeamCannon_R1"), "center and side batteries present")
	check(shot.SHUTTERS.size() == 2 and shot.door_open == 0, "both hatches start closed")
	screen._process(0.65)
	check(shot.cutin.visible and not shot.cutin.launched and shot.cutin.portrait == load(player.model.unit.materials.icon), "standby shows the deployed unit portrait")
	check(shot.cutin.mouse_filter == Control.MOUSE_FILTER_IGNORE and shot.cutin.z_index > shot.over_hull.z_index and shot.cutin.z_index < shot.wash.z_index, "cut-in above the deck and below the flash, with no input capture")
	check(not shot.rig.visible and not shot.fired, "no exterior unit during enclosed acceleration")
	var rules := {"submode":"UC0079", "faction":true}
	check(shot.launch_faction(rules, 0, ["EFSF"]) == "EFSF" and shot.launch_faction(rules, 1, ["EFSF"]) == "ZEON", "Federation launch is restricted to Federation in faction battles")
	check(shot.launch_faction({}, 0, ["ZEON"]) == "ZEON" and shot.launch_faction({}, 1, ["EFSF"]) == "EFSF", "mixed battles use unit allegiance")
	var city := {"width":1000, "bases":[{"owner":0,"id":"L","x":100,"y":200},{"owner":0,"id":"R","x":900,"y":200}]}
	check(Entry.initial_facing(city, 0, "R", Vector2.ZERO) == PI and Entry.initial_facing(city, 0, "L", Vector2(950,200)) == 0, "selected base outranks landing offset and team")
	screen._process(0.38)
	check(is_equal_approx(shot.door_open, 0.5) and not shot.fired, "both hatches halfway open before release")
	screen._process(0.5)
	check(shot.door_open == 1, "hatches fully retracted before weapon tips emerge")
	var lip: Vector2 = shot.aperture.get_shader_parameter("mouth")
	check(lip.distance_to(shot.gate.to_global(shot.DOOR)) < 0.01, "aperture tracks the actual exit")
	check(shot.rig.visible and shot.travel < 0 and shot.travel > -shot.DEPTH and not shot.fired, "center visible inside recess before crossing bow")
	check(shot.direction > 0 and shot.rig.global_position.x < lip.x, "left base launches right")
	screen._process(0.42)
	check(shot.cutin.launched and shot.cutin.segments == shot.cutin.SEGMENTS, "ignition lights the entire launch strip")
	check(shot.travel > 20 and shot.rig.global_position.x > shot.gate.to_global(shot.DOOR).x, "unit clears starboard exit straight ahead")
	check(shot.door_open == 1, "doors remain open until the unit clears the exit")
	var origin: Vector2 = player.visual.position
	screen._process(0.24)
	check(shot.door_open > 0 and shot.door_open < 1, "the two panels return after launch")
	screen._process(0.31)
	check(shot.door_open == 0, "hangars closed again before descent")
	check(shot.aerial.position.x > start.x and shot.aerial.zoom.x > wide, "field scrolls past and grows during launch")
	check(shot.travel > 100 and shot.fired, "clears the bow before transition")
	check(player.visual.position == origin and screen.world.suspended, "no descent or simulation before launch completes")
	screen._process(Entry.LAUNCH - 2.5 + 0.005)
	check(not shot.cutin.visible, "cut-in clears before the descent")
	check(screen.world.camera.is_current() and not shot.aerial and not shot.battlefield, "game camera restored under the flash")
	check(player.visibility_layer != 0 and screen.world.city.coverage.visibility_layer != 0, "player and objectives restored for descent")
	screen._process(shot.REVEAL + 0.005)
	check(not screen.launch and player.visual.position != origin and not screen.entry_landed, "live descent continues after flash")
	screen._process(Entry.DROP)
	check(screen.entry_landed and screen.world.suspended, "landing before unlock")
	screen._process(2)
	check(not screen.world.suspended, "opening complete")
	screen.deploying = true
	screen.selected_formation = 1
	screen._finish_local_deployment(player.position)
	check(not screen.launch and player.entry_remaining == Entry.DROP, "no extra delay on redeploy")
	screen.queue_free()
	await process_frame
	var client = root.get_node("LobbyClient")
	var roster := []
	for id in [1, 2]:
		var config = session.default_config("RGM_79" if id == 1 else "MS_06F")
		roster.append({"id":id,"team":id-1,"name":str(id),"formation":[config,config,config,config]})
	client.battle = {"id":42,"authority":1,"members":roster,"room":{"map":"DENSE_FOREST","duration":180},"capacity":2,"seed":123}
	client.peer_id = 1
	Online.configure_session()
	var host = Screen.instantiate()
	root.add_child(host)
	client.peer_id = 2
	Online.configure_session()
	var guest = Screen.instantiate()
	root.add_child(guest)
	for battle in [host, guest]:
		battle.set_process(false)
		battle.set_physics_process(false)
		battle.world.set_physics_process(false)
		battle.world.network.set_physics_process(false)
	var net = host.world.network
	net.phase = "countdown"
	net.countdown = 0
	net._physics_process(0.02)
	net._physics_process(1.5)
	guest.world.network.apply_snapshot(net.make_snapshot())
	host._update_launch()
	guest._update_launch()
	check(guest.launch and host.launch and is_equal_approx(guest.launch.travel, host.launch.travel), "replica samples the same launch position")
	check(guest.launch.direction < 0 and host.launch.direction > 0, "opposing base directions on host and replica")
	check(is_equal_approx(host.world.player.entry_remaining, Entry.DROP) and not net.entry_landed, "network holds drop until release")
	var zeon = guest.launch
	check(host.launch.cutin.visible and not host.launch.cutin.mirrored and zeon.cutin.visible and zeon.cutin.mirrored, "host and replica place the cut-in behind the launch direction")
	check(host.launch.cutin.portrait == load(host.world.player.model.unit.materials.icon) and zeon.cutin.portrait == load(guest.world.player.model.unit.materials.icon) and host.launch.cutin.portrait != zeon.cutin.portrait, "each peer uses their own unit portrait")
	check(host.launch.faction == "EFSF" and zeon.faction == "ZEON", "each player sees their own carrier")
	check(host.launch.aerial.is_current() and zeon.aerial.is_current() and host.launch.battlefield != zeon.battlefield, "independent flyover cameras on both peers")
	check(zeon.door_open == 0 and zeon.mouth.x == zeon.hangar.x and zeon.rig.position.x == zeon.mouth.x, "Zanzibar uses centerline without shutters")
	check(zeon.gate.z_index < zeon.under_hull.z_index and zeon.under_hull.z_index < zeon.over_hull.z_index, "Zanzibar silhouette occludes exiting rig")
	check(zeon.under_hull.get_child_count() == 7 and zeon.over_hull.get_child_count() == 7, "Zanzibar batteries mounted")
	net._physics_process(Entry.LAUNCH - 1.5 + Entry.DROP * 0.5)
	check(is_equal_approx(host.world.player.entry_remaining, Entry.DROP * 0.5), "network descent time")
	net._physics_process(Entry.INTRO)
	guest.world.network.apply_snapshot(net.make_snapshot())
	guest._update_launch()
	check(guest.world.camera.is_current() and guest.world.player.visibility_layer != 0 and guest.world.city.coverage.visibility_layer != 0, "skipping the flash restores camera and layers on replica")
	check(net.phase == "playing" and net.entry_landed and not guest.launch and not guest.world.suspended, "replica clears overlay on play")
	host.queue_free()
	guest.queue_free()
	await process_frame
	print("PEGASUS LAUNCH ", failures, " failures")
	quit(int(failures > 0))
