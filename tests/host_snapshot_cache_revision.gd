extends SceneTree
## Compare transport snapshots with independent snapshots from identical live actors.
var failed := false
var repeats := 15

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, problem: String) -> void:
	if not ok:
		failed = true
		push_error(problem)

func sample(net, shared: bool) -> int:
	var start := Time.get_ticks_usec()
	for i in repeats:
		net.make_snapshot(shared)
	return Time.get_ticks_usec()-start

func run() -> void:
	var bench := "--bench" in OS.get_cmdline_user_args()
	if bench: repeats = 120
	var side := 50 if bench else 6
	var session = root.get_node("Session")
	session.save_path = "user://rts_freeze_test.json"
	session.reset_formation()
	session.create_room()
	session.room.team_size = side
	session.room.enemies = side
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	var net = load("res://scripts/network/online_battle.gd").new()
	net.world = world
	net.phase = "playing"
	for i in world.actors.size():
		var actor = world.actors[i]
		actor.set_deployment_pending(false)
		if i%4 == 0:
			actor.configure(session.default_config("RGM_79"))
			actor.arsenal._begin_melee(int(actor.model.main_slots[0]),0)
	var first: Dictionary = net.make_snapshot(true)
	var a = world.player
	var payload: Dictionary = a.arsenal.melee_payload
	check(not payload.is_empty() and a.arsenal.melee_active(),"Missing test swing")
	var state = first.authority_state.actions[a.actor_id]
	var unchanged: Dictionary = net.make_snapshot(true)
	check(is_same(first.actors[a.actor_id][2],unchanged.actors[a.actor_id][2]) and is_same(state.payload,unchanged.authority_state.actions[a.actor_id].payload),"Unchanged data copied")
	payload.hit_ids[3] = true
	a.config["authored_form"] = "test"
	var second: Dictionary = net.make_snapshot(true)
	check(not is_same(first.actors[a.actor_id][2],second.actors[a.actor_id][2]) and not is_same(state.payload,second.authority_state.actions[a.actor_id].payload),"Change did not detach")
	check(not first.actors[a.actor_id][2].has("authored_form") and not state.payload.hit_ids.has(3),"Worker input changed during next tick")
	check(second.actors[a.actor_id][2].get("authored_form")=="test" and second.authority_state.actions[a.actor_id].payload.hit_ids.has(3),"Missing form or hit")
	var private_copy: Dictionary = net.make_snapshot()
	private_copy.actors[a.actor_id][2].erase("authored_form")
	private_copy.authority_state.actions[a.actor_id].payload.hit_ids.clear()
	check(not payload.hit_ids.is_empty() and a.config.has("authored_form") and second.actors[a.actor_id][2].has("authored_form") and second.authority_state.actions[a.actor_id].payload.hit_ids.has(3),"Private snapshot not detached")
	a.config.erase("authored_form")
	a.arsenal.combo = -1
	var fresh: Dictionary = net.make_snapshot(true)
	check(fresh.authority_state.actions[a.actor_id].payload.is_empty() and not fresh.actors[a.actor_id][2].has("authored_form"),"Stale strike or config after switch")
	var control: Dictionary = net.make_snapshot()
	fresh.seq = control.seq
	check(fresh == control,"Snapshot mismatch")
	var plain := 0
	var cached := 0
	var count := 4 if bench else 1
	for i in count:
		if i%2 == 0:
			plain += sample(net,false)
			cached += sample(net,true)
		else:
			cached += sample(net,true)
			plain += sample(net,false)
	print("SNAPSHOTS actors=",world.actors.size()," frames=",count*repeats," plain_us=",plain," cached_us=",cached," failed=",failed)
	net.free()
	world.queue_free()
	for i in 3: await process_frame
	quit(1 if failed else 0)
