extends SceneTree
# tools/check_ai_simulation.ps1 records and compares separate fixed-step processes.
# Only primitive values go into the trace. Do not round timers for JSON or compare
# by tolerance: a single crossing of zero can change the order of fire events.
const Schema = preload("res://scripts/network/snapshot_schema.gd")
var trace_path := OS.get_environment("PW_AI_SIM_TRACE")
const DT := 1.0 / 60.0
const SEED_VALUE := 782599
const EXTRA := ["position","sim_time","order_move","order_fire","order_secondary","order_boost",
	"order_guard","order_tackle","knockback","flash","burst_left","path","path_refresh","target_id",
	"health.dp_delay","health.burn_tick","health.protection","health.knocked_down",
	"abilities.form_cooldown","abilities.held","abilities.boost_held","motor.boost_age","motor.boost_held",
	"motor.boost_cooldown","motor.boost_initial_speed","motor.foot_clock","arsenal.primary_held",
	"arsenal.secondary_held","arsenal.empty_notified","arsenal.barrels","arsenal.battery_clock",
	"arsenal.reload_candidates","arsenal.queue"]
var args := OS.get_cmdline_user_args()
var compare := "--compare" in args
var trace: FileAccess
var digest := HashingContext.new()
var world
var failed := false
var frame := -1
var pulses := []
var active_ai := {}
var moved := {}
var engaged := {}
var probes := {}
var shots := 0
var reloads := 0
var recovered := 0
var cooled := 0
var thermal := []
var managed := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, reason: String) -> void:
	if not ok and not failed:
		failed = true
		push_error("AI parity frame %d: %s" % [frame,reason])

func observe(a, event: String) -> void:
	check(a.state_kernel.simulation_steps > 0, "%s #%d outside simulation" % [event,a.actor_id])
	managed += 1
	if frame < 0: probes[[frame,a.actor_id]] = true

func feedback(a, event, data) -> void:
	pulses.append([a.actor_id,event,data.get("slot",-1)])
	if event == "reloadEnd":
		reloads += 1
		observe(a,event)

func shot(a, origin, direction, data) -> void:
	pulses.append([a.actor_id,"shot",origin,direction,data.id,data.get("runtime_slot",-1)])
	shots += 1
	observe(a,"shot")

func arm_reload(a, remaining: float, replace_arrays := false) -> void:
	var w = a.arsenal
	for i in w.simulated_slots:
		if w.capacities[i] <= 0 or w.plans[i].reserve_feed: continue
		if replace_arrays:
			a.ammo = a.ammo.duplicate()
			w.weapon_ready = w.weapon_ready.duplicate()
			w.reloads = w.reloads.duplicate()
			w.reserves = w.reserves.duplicate()
		a.ammo[i] = 0
		w.reserves[i] = w.capacities[i] * 2
		w.reloads[i] = remaining
		w.weapon_ready[i] = remaining + 0.003
		return
	check(false,"no magazine for " + str(a.config.unit))

func setup() -> void:
	var session = root.get_node("Session")
	session.save_path = "user://ai_sim_fixture.json"
	session.reset_formation()
	session.create_room()
	session.select_map("TRAINING")
	for key in ["terraces","ramps","waterRegions"]: session.city.erase(key)
	session.room.merge({"training":true,"player_team":0,"team_size":50,"enemies":50,"fog_of_war":false},true)
	world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	world.projectile_system.rng.seed = SEED_VALUE
	world.suspended = false
	check(world.actors.size() == 100 and world.is_authority,"expected 100 local actors")
	for a in world.actors:
		var i: int = a.actor_id
		if i < 50:
			var loadout: Dictionary = session.default_config("RGM_79","beam_spray") if i%2 else session.default_config("RGM_79_E")
			a.configure(loadout)
		for k in a.arsenal.simulated_slots:
			if a.arsenal.plans[k].has_heat: thermal.append([a,k])
		a.set_deployment_pending(false)
		var x := 850.0 + (i % 5) * 246.0
		a.position = Vector2(x if i < 50 else 4800.0 - x, 315.0 + floori((i%50)/5.0)*263.0)
		a.initial_position = a.position
		a.facing = 0.0 if i < 50 else PI
		a.visual.rotation = a.facing
		a.order_aim = Vector2.from_angle(a.facing)
		a.order_target = a.position + a.order_aim * 1250.0
		a.entry_remaining = 0
		a.invulnerable = 0
		a.hp = 1000000
		a.visual.clock = float(i%53) * DT
		a.visual.update_pose(0.0)
		a.feedback.connect(feedback)
		a.fired.connect(shot)
		a.reset_physics_interpolation()
	world.spatial.rebuild(world.actors)
	check(not thermal.is_empty(),"missing heat weapon")
	check(world.simulation != null and world.player.arsenal.native_kernel != null and world.player.motor.native_kernel != null,"missing battle modules")

# Exercise real owner replication without opening a connection. Before the
# first peer sample, the authority must also exclude that owner's fallback tick.
func ownership() -> void:
	var net = load("res://scripts/network/online_battle.gd").new()
	net.world = world
	net.phase = "playing"
	net.authority = true
	net.owners.initialized = true
	world.network = net
	var remote = world.actors[1]
	remote.owner_peer = 98988
	frame = -3
	for a in [world.player,remote]: arm_reload(a,DT*0.5)
	world._physics_process(DT)
	check(probes.has([-3,0]) and probes.has([-3,1]),"player or peer fallback did not tick")
	frame = -2
	net.owners.remote_age[1] = 0.0
	arm_reload(remote,DT*0.5)
	var prior: Array = remote.arsenal.reloads.duplicate()
	world._physics_process(DT)
	check(net.owners.remote_age[1] > 0 and prior == remote.arsenal.reloads,"remote owner weapon advanced")
	frame = -1
	var bot = world.actors[2]
	var before: float = bot.sim_time
	world.is_authority = false
	net.authority = false
	arm_reload(world.player,DT*0.5)
	world._physics_process(DT)
	check(probes.has([-1,0]) and bot.sim_time == before,"replica predicted another peer or skipped local player")
	world.is_authority = true
	world.network = null
	net.free()
	remote.owner_peer = 0
	world.player.is_player = false
	pulses.clear()

func inject() -> void:
	# Use a coprime permutation, including writes to a low index after a high
	# index. Alternate whole-array replacement with in-place edits.
	if not thermal.is_empty():
		var pair: Array = thermal[(frame*7)%thermal.size()]
		var w = pair[0].arsenal
		var k: int = pair[1]
		if frame%4 == 0:
			w.heats = w.heats.duplicate()
			w.locked = w.locked.duplicate()
		w.heats[k] = w.plans[k].hot_recovery*DT*0.5 if frame%2 else 17.5
		w.locked[k] = frame%2 == 1
	for j in 3:
		var i := ((frame*3+j)*73+97)%100
		var a = world.actors[i]
		if j == 0: arm_reload(a,0.005 + (frame%7)*DT, frame%2 == 0)
		if j == 1:
			a.stun_remaining = 0.093
			a.health.dp_delay = 0.082
			a.dp = 142.5
			a.knockback = Vector2(12,-8)
			a.tackle_cooldown = 0.375
			a.abilities.cooldown = 0.125
			a.abilities.form_cooldown = 0.005
			a.flash = 0.027
			a.invulnerable = 0.013
		if j == 2 and frame%5 == 0:
			a.burn_remaining = 0.21
			a.health.burn_tick = 0.02
			a.invulnerable = 0.035
			a.flash = 0.13

func row(a) -> Array:
	var state: Dictionary = world.ai.memory.get(a.actor_id,{})
	var target = state.get("target")
	var target_id: int = target.actor_id if is_instance_valid(target) else -1
	if not state.is_empty(): active_ai[a.actor_id] = true
	if target_id >= 0: engaged[a.actor_id] = true
	if a.position != a.initial_position: moved[a.actor_id] = true
	if frame >= 5 and a.actor_id == (((frame-5)*3+1)*73+97)%100 and a.stun_remaining == 0: recovered += 1
	check(a.position.is_finite() and a.velocity.is_finite() and is_finite(a.facing),"nonfinite movement")
	var w = a.arsenal
	var queue := []
	for job in w.jobs:
		queue.append([job.slot,job.remaining,job.get("station",-1),job.get("round_index",-1),job.get("charge_elapsed",0)])
	var extra := [a.position,a.sim_time,a.order_move,a.order_fire,a.order_secondary,a.order_boost,
		a.order_guard,a.order_tackle,a.knockback,a.flash,a.burst_left,a.path,a.path_refresh,target_id,
		a.health.dp_delay,a.health.burn_tick,a.health.protection,a.health.knocked_down,
		a.abilities.form_cooldown,a.abilities.held,a.abilities.boost_held,a.motor.boost_age,a.motor.boost_held,
		a.motor.boost_cooldown,a.motor.boost_initial_speed,a.motor.foot_clock,w.primary_held,
		w.secondary_held,w.empty_notified,w.barrels,w.battery_clock,w.reload_candidates,queue]
	return [extra,a.snapshot_columns(),w.snapshot_columns(),a.abilities.snapshot_columns(),a.visual.snapshot_columns()]

func mismatch(expected: Array, actual: Array) -> void:
	var labels := [EXTRA,Schema.ACTOR_FIELDS,Schema.ARSENAL_FIELDS,Schema.ABILITY_FIELDS,Schema.VISUAL_FIELDS]
	var sections := ["extra","actor","arsenal","abilities","visual"]
	for i in world.actors.size():
		for group in labels.size():
			for k in labels[group].size():
				var x = expected[i][group][k]
				var y = actual[i][group][k]
				if var_to_bytes(x) != var_to_bytes(y):
					check(false,"#%d %s.%s reference=%s actual=%s (%s vs %s)" % [i,sections[group],labels[group][k],x,y,var_to_bytes(x).hex_encode().left(80),var_to_bytes(y).hex_encode().left(80)])
					return
	check(false,"world events/order differ, reference %s vs %s" % [str(expected.back()).left(250),str(actual.back()).left(250)])

func capture() -> void:
	if frame%2 == 1 and not thermal.is_empty():
		var pair: Array = thermal[(frame*7)%thermal.size()]
		if not pair[0].arsenal.locked[pair[1]]: cooled += 1
	var rows := []
	for a in world.actors: rows.append(row(a))
	rows.append([world.ai_updates,world.elapsed,world.projectiles.size(),pulses])
	var bytes := var_to_bytes(rows)
	digest.update(bytes)
	if compare:
		var baseline := trace.get_buffer(trace.get_32())
		if bytes != baseline: mismatch(bytes_to_var(baseline),rows)
	elif trace:
		trace.store_32(bytes.size())
		trace.store_buffer(bytes)
	pulses.clear()

func run() -> void:
	seed(SEED_VALUE)
	if compare or "--record" in args:
		if trace_path.is_empty(): trace_path = "res://Tester/AiSimParity/reference.bin"
		trace = FileAccess.open(trace_path,FileAccess.READ if compare else FileAccess.WRITE)
		if not trace:
			push_error("AI parity: missing trace or directory " + trace_path)
			quit(2)
			return
	digest.start(HashingContext.HASH_SHA256)
	setup()
	await physics_frame
	# Keep shots, cover and movement. Avoid non-deterministic actor contact order.
	for a in world.actors: a.collision_mask = 1
	ownership()
	for i in 120:
		if failed: break
		frame = i
		inject()
		world._physics_process(DT)
		capture()
		await physics_frame
	if compare: check(trace.get_position() == trace.get_length(),"reference length")
	if trace: trace.close()
	check(active_ai.size() == 100 and world.ai_updates > 100,"not all AI made decisions")
	check(moved.size() > 25 and engaged.size() > 20 and shots > 10,"missing combat")
	check(reloads > 40 and recovered > 30 and cooled > 30,"missing timer transitions")
	check(managed > 0, "no weapon callback")
	print("AI_SIM_PARITY ", JSON.stringify({"compare":compare,"steps":frame+1,"actors":active_ai.size(),
		"ai_updates":world.ai_updates,"moved":moved.size(),"targets":engaged.size(),"shots":shots,"reloads":reloads,
		"recovered":recovered,"cooled":cooled,"managed_events":managed,"sha256":digest.finish().hex_encode(),"failed":failed}))
	world.queue_free()
	for i in 3: await process_frame
	quit(1 if failed else 0)
