extends SceneTree
## Autonomous encounter test. Run with --headless --fixed-fps 60 --script
## res://tests/ai_crowd_revision.gd -- --map=NEWCITY_01 --seconds=120 --side=50.
## Use a clean user directory. Default is autonomous, with normal HP.
## --orders issues overlapping commands during live combat.
## --sectors=0 or 1 advances the first two sectors at fixed deadlines to
## test mass withdrawals. This does not test normal capture timing.
var failed := false
var owners := {}
var last := {}
var observers := {}
var models := {}
var stats := {"retreat":0,"supply":0,"engage":0,"path":0,"move":0,"orders":0,"melee":0,
	"target_changes":0,"weapon_changes":0,"returns":0,"captures":0,"contested":0,"samples":0}
var high_shots := 0
var high_buckets := 0
var digest := 0
var attack_side := -1
var withdrawals := {}
var retreat_checks := {"stages":0,"isolated":0,"escaped":0}
var scripted_orders := "--orders" in OS.get_cmdline_user_args()
var commanded := {}
var ai_us := PackedInt64Array()
var adopted := {}
var orders_issued := 0

# Exercise bounded order queues and objective fallback under live enemy pressure.
# The player never gives the AI a target or position it couldn't navigate to.
func wave(world, serial: int) -> void:
	if world.control_points.is_empty(): return
	var points: Array = world.control_points
	for bot in world.actors:
		if bot.is_player or bot.team != 0 or bot.hp <= 0 or bot.awaiting_deployment: continue
		var id: int = bot.actor_id
		var p: Dictionary = points[(id + serial)%points.size()]
		var q: Dictionary = points[(id + serial + 1)%points.size()]
		var goal := Vector2(p.x,p.y)
		var cmd := {"kind":"patrol","waypoints":[goal,Vector2(q.x,q.y)],"ttl":24.0}
		check(world.ai.issue_order(id,"platoon",cmd),"patrol rejected")
		cmd = {"kind":"hold" if (serial+id)%2 == 0 else "move","position":goal,"priority":2,"ttl":8.0}
		check(world.ai.issue_order(id,"rally",cmd),"movement rejected")
		if id%3 == 0:
			for enemy in world.actors:
				if enemy.team != bot.team and enemy.hp > 0 and not enemy.awaiting_deployment:
					check(world.ai.issue_order(id,"focus",{"kind":"attack","target":enemy.actor_id,"priority":3,"ttl":3.0}),"target rejected")
					break
		commanded[id] = true
		orders_issued += 1

func _initialize():
	call_deferred("run")

func check(ok: bool, reason: String):
	if not ok and not failed:
		failed = true
		push_error(reason)

func sample(world):
	for point in world.control_points:
		if point.get("locked",false): continue
		var key = point.id
		if owners.has(key) and owners[key] != point.owner and point.owner >= 0:
			stats.captures += 1
		owners[key] = point.owner
		var teams := 0
		for bot in world._capture_occupants(point): teams |= 1 << int(bot.team)
		if teams == 3: stats.contested += 1
	high_shots = maxi(high_shots,world.projectiles.size())
	high_buckets = maxi(high_buckets,world.ai.threat_cells)
	for bot in world.actors:
		if bot.is_player: continue
		var id:int = bot.actor_id
		var previous:Dictionary = last.get_or_add(id,{"active":false,"slot":-1,"target":-1,"seen":false})
		check(bot.position.is_finite() and bot.velocity.is_finite() and is_finite(bot.facing),"nonfinite movement #%d"%id)
		if bot.hp <= 0 or bot.awaiting_deployment:
			previous.active = false
			continue
		var slots:int = bot.arsenal.active_weapons.size()
		check(bot.slot >= 0 and bot.slot < slots and bot.secondary_slot >= -1 and bot.secondary_slot < slots,"invalid weapon slot #%d"%id)
		if not previous.active:
			if previous.seen: stats.returns += 1
			previous.target = -1
			previous.slot = bot.slot
			previous.seen = true
			previous.active = true
		var state:Dictionary = world.ai.memory.get(id,{})
		if scripted_orders and commanded.has(id):
			var order:Dictionary = state.get("order",{})
			adopted[order.get("kind","free")] = true
		var target = state.get("target")
		var target_id := -1
		if is_instance_valid(target) and target.hp > 0:
			check(target.team != bot.team,"friendly selected as enemy #%d"%id)
			target_id = target.actor_id
			stats.engage += 1
			if previous.target >= 0 and previous.target != target_id: stats.target_changes += 1
			previous.target = target_id
		if previous.slot != bot.slot: stats.weapon_changes += 1
		previous.slot = bot.slot
		if not bot.path.is_empty(): stats.path += 1
		if bot.velocity.length_squared() > 4: stats.move += 1
		if state.get("retreat",false): stats.retreat += 1
		if bot.supplying: stats.supply += 1
		if bot.order_fire or bot.order_secondary: stats.orders += 1
		if bot.arsenal.combo >= 0: stats.melee += 1
		stats.samples += 1
		models[bot.config.unit] = true
		if not state.is_empty(): observers[id] = true
		# Deterministic diagnostic, not a platform-independent golden hash.
		digest = (digest*31 + hash([id,bot.position,bot.hp,bot.slot,target_id,bot.arsenal.combo])) & 0x7fffffff

func advance_front(world, ticks: int) -> void:
	var front = world.breakthrough
	# Move the flags only. Units must still make it to safety on their own.
	if front.retreat_until <= 0 and front.stage < 2 and ticks >= (7+front.stage*30)*Engine.physics_ticks_per_second:
		for point in world.control_points:
			if point.sector == front.stage:
				point.owner = attack_side
				point.progress = 1.0
		front.tick(world)
	if ticks%15 != 0: return
	if front.retreat_until > 0 and front.stage > retreat_checks.stages:
		withdrawals.clear()
		retreat_checks.stages = front.stage
		for a in world.actors:
			if not a.is_player and a.hp > 0 and not a.awaiting_deployment and front.behind(a):
				withdrawals[a.actor_id] = true
				retreat_checks.isolated += 1
	check(world.gauge[1-attack_side] == front.budget(),"defense lost reinforcements")
	for a in world.actors:
		if a.is_player: continue
		if a.hp <= 0 or a.awaiting_deployment or a.parked_by >= 0:
			withdrawals.erase(a.actor_id)
			continue
		if front.retreat_until > 0 and withdrawals.has(a.actor_id) and not front.behind(a):
			withdrawals.erase(a.actor_id)
			retreat_checks.escaped += 1
		if front.retreat_until <= 0:
			check(not front.behind(a),"defender active in a closed sector")
		if a.team == attack_side:
			var limit: float = front.boundaries[front.stage if front.retreat_until > 0 else front.stage+1]
			check(front.depth(a.position.x) <= limit+0.01,"attacker crossed a closed boundary")

func run():
	var map_id := "NEWCITY_01"
	var side := 50
	var seconds := 90
	var expected_digest := -1
	for option in OS.get_cmdline_user_args():
		if option.begins_with("--expect-digest="):
			var raw := option.trim_prefix("--expect-digest=")
			check(raw.is_valid_int() and int(raw) >= 0,"invalid comparison digest")
			expected_digest = int(raw)
		if option.begins_with("--map="): map_id = option.trim_prefix("--map=")
		if option.begins_with("--seconds="): seconds = clampi(int(option.trim_prefix("--seconds=")),30,1500)
		if option.begins_with("--side="): side = clampi(int(option.trim_prefix("--side=")),4,50)
		if option.begins_with("--sectors="): attack_side = clampi(int(option.trim_prefix("--sectors=")),0,1)
	if attack_side >= 0:
		if scripted_orders or seconds < 60:
			push_error("Sector exercise needs 60 or more seconds without --orders")
			quit(2)
			return
		map_id = preload("res://scripts/core/battle_modes.gd").ADVANCE_MAP
	seed(1818)
	var session = root.get_node("Session")
	session.save_path = "user://crowd_test.json"
	session.reset_formation()
	session.create_room()
	if attack_side >= 0:
		session.room.merge({"variant":"breakthrough","attacker":attack_side,"faction":false},true)
	session.select_map(map_id)
	session.room.team_size = side
	session.room.enemies = side
	session.room.duration = maxi(600,seconds+30)
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.projectile_system.rng.seed = 1818
	for bot in world.actors:
		bot.position = bot.initial_position
		bot.set_deployment_pending(false)
	world.suspended = false
	check(session.city.id == map_id and world.actors.size() == side*2,"wrong map or roster")
	var start := Time.get_ticks_usec()
	var ticks := 0
	var last_ai: int = world.profile_totals.ai
	while not failed and not world.ended and ticks < seconds * Engine.physics_ticks_per_second:
		await physics_frame
		var now_ai: int = world.profile_totals.ai
		if ticks > 0: ai_us.append(now_ai - last_ai)
		last_ai = now_ai
		if attack_side >= 0: advance_front(world,ticks)
		if scripted_orders and ticks%1800 == 180: wave(world,floori(ticks/1800.0))
		if ticks%15 == 0: sample(world)
		ticks += 1
	var kills := 0
	for entry in world.match_stats.values(): kills += int(entry.kills)
	check(not world.suspended and world.elapsed > 0.0,"battle paused")
	check(observers.size() >= side*2-1 and stats.move > 0,"some bots never entered combat logic")
	if seconds >= 90 and side >= 18 and map_id in ["NEWCITY_01","PVP_RIVER_DAY","ORBITAL_FRONT_3BASE"]:
		check(stats.path > 0 and stats.orders > 0 and stats.engage > 0 and high_shots > 0,"no autonomous combat")
		check(kills > 0 and stats.target_changes > 0 and models.size() > 1,"no combat turnover")
		if seconds >= 150: check(stats.returns > 0 and stats.retreat > 0,"no reinforcements or withdrawals")
	if attack_side >= 0:
		if side >= 18:
			check(retreat_checks.stages == 2 and retreat_checks.isolated > 0 and retreat_checks.escaped > 0,"missing withdrawal wave")
		print("RETREAT ",JSON.stringify(retreat_checks))
	if scripted_orders and seconds >= 90 and side >= 18:
		check(orders_issued > 0 and adopted.has_all(["move","hold","patrol","attack","free"]),"missing orders or no fallback")
	# Opt in only when comparing identical engine, platform, data and options.
	if expected_digest >= 0:
		check(digest == expected_digest, "expected digest %d, got %d" % [expected_digest,digest])
	# Same scope as the live battle profiler: reinforcement, spatial rebuild,
	# threat index and decisions. Report wall time separately from fixed steps.
	var wall_ms := (Time.get_ticks_usec()-start)/1000.0
	ai_us.sort()
	var total := 0
	for time in ai_us: total += time
	var mean_ai := float(total)/maxi(1,ai_us.size())
	var p95_ai := ai_us[floori(0.95*ai_us.size())] if not ai_us.is_empty() else -1
	print("CROWD ",JSON.stringify({"ai_mean_us":mean_ai,"ai_p95_us":p95_ai,"map":map_id,"commands":orders_issued,"orders":adopted.keys(),"elapsed":world.elapsed,"wall_ms":wall_ms,
		"bots":observers.size(),"units":models.size(),"decisions":world.ai_updates,"digest":digest,"shots_peak":high_shots,
		"threat_cells_peak":high_buckets,"kills":kills,"events":stats,"failed":failed}))
	world.queue_free()
	for _i in 3: await process_frame
	quit(1 if failed else 0)
