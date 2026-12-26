extends SceneTree
const Codec := preload("res://scripts/network/battle_codec.gd")
var failures := 0

func _initialize(): call_deferred("run")

func check(ok:bool, title:String):
	if not ok:
		push_error(title)
		failures += 1
	else: print("PASS ",title)

func run():
	preload("res://scripts/training/training_session.gd").prepare()
	var w = load("res://scripts/battle_world.gd").new()
	root.add_child(w)
	w.set_physics_process(false)
	w.suspended = false
	w.ai_enabled = false
	var cache = root.get_node("MapCache")
	cache.set_process(false)
	var eng = w.engineering
	var origin := Vector2(2200,1500)
	var target = w.actors[1]
	for actor in w.actors:
		actor.set_deployment_pending(actor != w.player and actor != target)
		actor.entry_remaining = 0
	w.player.position = origin - Vector2(1100,0)
	target.position = origin + Vector2(2000,0)
	w.camera.position = origin
	w.camera.zoom = Vector2(2,2)
	w.camera.reset_smoothing()
	eng.spawn_site("900000000","radar",0,origin)
	eng.serial += 1
	var site: Dictionary = eng.sites["900000000"]
	w.elapsed = 1.0
	check(w.radar.scan(w)[target.actor_id].z < 0,"uncommissioned radar silent")
	w.elapsed = 2.0
	site.hp = site.max_hp
	eng.commission(site)
	var pulse = site.body.get_node("RadarPulse")
	pulse.set_process(false)
	var pedestal := origin + Vector2(2.8,4.2)
	check(pulse.global_position.is_equal_approx(pedestal),"scan originates at the pedestal cap, not the dish")
	pulse._process(0)
	cache.refresh()
	check(pulse.visible and is_zero_approx(pulse.sweep.get_shader_parameter("phase")) and load(pulse.SOUND).get_length() > 0,"radar first frame and original sound")
	var seen = cache.snapshot.filter(func(m):return m.team == 1)
	check(seen.size()==1 and seen[0].position==target.position,"shared map marker")
	w.elapsed = 2.39
	pulse._process(0)
	check(is_equal_approx(pulse.sweep.get_shader_parameter("phase"),0.39/pulse.DURATION),"continuous shader sweep follows scan epoch")
	if "--test-shots" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://Tester/EditorCheck/radar_pulse.png")
	var previous: Vector2 = target.position
	target.position += Vector2(100,0)
	w.elapsed = 3.0
	pulse._process(0)
	var echo: Vector3 = w.radar.scan(w)[target.actor_id]
	check(pulse.visible and echo.x == previous.x and echo.z > 0,"trailing sweep cannot grant extra tracking")
	if "--test-shots" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://Tester/EditorCheck/radar_echo.png")
	w.elapsed = 3.55
	pulse._process(0)
	check(not pulse.visible,"no persistent disk between scans")
	w.elapsed = 5.0
	pulse._process(0)
	var next: Vector3 = w.radar.scan(w)[target.actor_id]
	check(pulse.visible and next.x == target.position.x and next.z == 0,"second sweep at three seconds")
	var packet = Codec.unpack(Codec.pack({"engineering":eng.snapshot(),"radar_contacts":w.radar.contacts}))
	w.strategic.jam_at(target.position + Vector2(2000,0))
	w.elapsed = 8.0
	pulse._process(0)
	check(pulse.visible and w.radar.scan(w)[target.actor_id].z < 0,"target inside particle field not marked")
	w.strategic.jam_at(origin - Vector2(2200,0))
	w.elapsed = 11.0
	pulse._process(0)
	check(not pulse.visible and w.radar.scan(w)[target.actor_id].z < 0 and not eng.detects(0,target.position),"radar inside field disabled")
	w.strategic.remaining = 0
	w.elapsed = 14.0
	target.position = origin + Vector2(2201,0)
	check(w.radar.scan(w)[target.actor_id].z < 0,"outside detection radius")
	eng.reset()
	w.is_authority = false
	w.elapsed = 5.0
	eng.restore(packet.engineering)
	w.radar.receive(packet.radar_contacts,w.actors.size())
	var copy = eng.sites["900000000"].body.get_node("RadarPulse")
	copy._process(0)
	check(copy.global_position.is_equal_approx(pedestal),"guest scan shares the pedestal anchor")
	check(copy.visible and copy.last_cycle == 1,"guest pulse time restored")
	cache.refresh()
	seen = cache.snapshot.filter(func(m): return m.team == 1)
	check(seen.size()==1 and seen[0].position.x==next.x,"guest uses authoritative mark")
	w.city.apply_building_health("900000000",0)
	copy._process(0)
	check(copy.global_position.is_equal_approx(pedestal),"guest scan shares the pedestal anchor")
	check(not copy.visible,"destruction extinguishes pulse")
	print("RADAR PULSE ",failures," failures")
	quit(failures)
