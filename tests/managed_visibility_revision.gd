extends SceneTree
## Compare terrain culling against direct physics rays, then check the recorded
## pre-migration visibility, fade and contact ordering for this exact scenario.
const VISIBILITY_DIGEST := 2708283385
## Run headless with --fixed-fps 60, optionally add -- --timings.
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if ok: return
	if failures < 6: push_error(label)
	failures += 1

func run() -> void:
	seed(9972)
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.select_map("NEWCITY_01")
	session.room.team_size = 50
	session.room.enemies = 50
	session.room.fog_of_war = true
	var w = load("res://scripts/battle_world.gd").new()
	root.add_child(w)
	w.set_physics_process(false)
	w.set_process(false)
	w.ai_enabled = false
	var fast = w.fog_of_war
	var original = load("res://scripts/components/fog_of_war.gd").new()
	var use_grid: bool = w.projectile_system.probe_terrain
	w.add_child(original)
	if fast._pass == null or w.city.relief != null:
		push_error("Requires a flat map and the managed assembly")
		quit(1)
		return
	var count: int = w.actors.size()
	var start := Vector2(3660,2920)
	var before := PackedFloat64Array()
	var signature := 0
	var expected := PackedFloat64Array()
	var flags := PackedInt32Array()
	before.resize(count)
	expected.resize(count)
	flags.resize(count)
	for actor in w.actors:
		actor.set_deployment_pending(false)
		actor.arsenal.sensor_reach = 1900.0 if actor.actor_id % 3 == 1 else 1380.0
		actor.position = start + Vector2(randi_range(-2750,2750),randi_range(-2200,2200))
	w.camera.position = start
	w.camera.zoom = Vector2.ONE
	await physics_frame
	for step in 160:
		if step == 40 or step == 80:
			w.strategic.jam_at(start+Vector2(2800 if step==40 else -2600,0))
		if step == 100:
			w.strategic.remaining = 0
			w.strategic.previous_remaining = 0
		if step == 120: w.camera_target = w.actors[7]
		if step == 130: w.camera_target = w.player
		if step == 138: w.actors.reverse()
		if step == 146: w.actors.reverse()
		for i in count:
			var actor = w.actors[i]
			actor.position += Vector2(randi_range(-12,12),randi_range(-15,15))
			actor.awaiting_deployment = (i+step)%32 == 0
			actor.parked_by = 4 if (step+i)%23 == 0 else -1
			if (step+i)%41 == 0: w.pilots.abandoned[actor.actor_id] = true
			else: w.pilots.abandoned.erase(actor.actor_id)
			before[i] = actor.fog_visibility
			flags[i] = int(actor.fog_hidden)
		w.projectile_system.probe_terrain = false
		original.refresh(w)
		w.projectile_system.probe_terrain = use_grid
		for i in count:
			var actor = w.actors[i]
			expected[i] = actor.fog_visibility
			if actor.fog_hidden: flags[i] |= 2
			actor.fog_visibility = before[i]
			actor.fog_hidden = (flags[i] & 1) != 0
		signature = hash([signature, flags, expected, original.contacts.map(func(a): return a.actor_id)])
		fast.refresh(w)
		check(original.contacts == fast.contacts,"contact ordering on step %d"%step)
		for i in count:
			var actor = w.actors[i]
			check(actor.fog_hidden == ((flags[i] & 2) != 0) and actor.fog_visibility == expected[i],
				"visibility mismatch on step %d, actor %d"%[step,i])
	check(signature == VISIBILITY_DIGEST,"pre-migration visibility digest %d" % signature)
	if "--timings" in OS.get_cmdline_user_args():
		for scenario in ["open","city"]:
			for actor in w.actors:
				actor.position = start + Vector2(randf_range(-60,60),randf_range(-60,60)) if scenario == "open" else start + Vector2(randf_range(-1800,1800),randf_range(-1800,1800))
			for pass_node in [original,fast,fast,original]:
				w.projectile_system.probe_terrain = use_grid and pass_node == fast
				for tick in 15: pass_node.refresh(w)
				var timer := Time.get_ticks_usec()
				for tick in 480: pass_node.refresh(w)
				print("FOG ",scenario," ",("rays" if pass_node == original else "grid")," us ", (Time.get_ticks_usec()-timer)/480.0)
	w.projectile_system.probe_terrain = use_grid
	print("FOG CHECKS ",checks," failures ",failures)
	w.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)
