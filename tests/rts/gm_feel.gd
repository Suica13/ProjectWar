extends Node
## Run gm_feel.tscn with --headless. With a display, -- --capture=... also
## saves one live frame. The control run instantiates the stock training screen.
const Arena = preload("res://scenes/rts/gm_arena.tscn")
const Setup = preload("res://scripts/rts/gm_arena.gd")
const TICKS := 618
var baseline := []
var failures := 0
var shots := [0, 0]
var shooters := {}
var tick := 0
var events := {}
var shot_frames := []
var reference_shots := []
var image_path := ""
var samples: Array[int] = []
var last_frame := 0

func _process(_delta: float) -> void:
	if last_frame == 0: return
	var now := Time.get_ticks_usec()
	samples.append(now-last_frame)
	last_frame = now

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture="): image_path = arg.trim_prefix("--capture=")
	call_deferred("_run")

func _check(ok: bool, description: String) -> void:
	if ok: return
	if failures < 5: push_error(description)
	failures += 1

func _run() -> void:
	if "--live-only" in OS.get_cmdline_user_args():
		var local_arena = Arena.instantiate()
		add_child(local_arena)
		Engine.max_fps = 0
		while not local_arena.skirmish.active: await get_tree().physics_frame
		for i in (30 if "--sustain" in OS.get_cmdline_user_args() else 240): await get_tree().physics_frame
		await _live(local_arena)
		local_arena.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
		print("GM_LIVE mismatches=", failures)
		get_tree().quit(int(failures > 0))
		return
	Setup.prepare_range()
	var training = Setup.Battle.instantiate()
	add_child(training)
	await _replay(training, false)
	training.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	var arena = Arena.instantiate()
	add_child(arena)
	while not arena.skirmish.active: await get_tree().physics_frame
	var sim = arena.skirmish.director
	var world = arena.world
	_check(sim.count == 200 and world.actors.size() == 1 and world.network == null, "Roster or offline mode")
	_check(world.actors.filter(func(a): return a.is_player).size() == 1 and world.player == world.actors[0], "Player ownership")
	_check(not arena.screen.deploying and not world.suspended, "Auto deployment")
	await _replay(arena.screen, true)
	for id in sim.count:
		var n: int = sim.shots(id)
		shots[int(id >= 100)] += n
		if n > 0: shooters[id] = true
	print("AI shots=", shots, " shooters=", shooters.size(), " losses=", sim.losses(0),"/",sim.losses(1))
	_check(shots.min() > 100 and shooters.size() >= 150, "Not enough AI firing")
	await _handover(arena)
	# Score after the live swap checks, before _live deliberately kills its pilot.
	_check(mini(sim.losses(0),sim.losses(1)) > 0, "No mutual kills")
	await _live(arena)
	arena.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	print("GM_FEEL ", "PASS" if failures == 0 else "FAIL", " mismatches=", failures)
	get_tree().quit(int(failures > 0))

func _handover(arena) -> void:
	var sim = arena.skirmish.director
	var p: WarCombatActor = arena.world.player
	var gun: int = arena.skirmish.gun
	var seat := -1
	for frame in 540:
		await get_tree().physics_frame
		for i in range(1,100):
			if sim.can_take(i) and sim.kit(i)==0 and sim.reload_left(i)>0.4 and sim.stun(i)==0 and sim.grace(i)==0 and sim.inspect_seat(i).stage==0:
				seat = i
				break
		if seat >= 0: break
	_check(seat >= 0,"No AI in reload")
	if seat < 0: return
	var secondary: int = p.ammo[p.secondary_slot]
	var old: Dictionary = sim.inspect_seat(seat)
	var ready: float = sim.reload_left(seat)
	var stock: int = sim.stock(seat)
	var heat: float = sim.boost(seat)
	arena.screen.touch_mode = true
	arena.screen.held_aim_position = sim.position_of(seat)
	var event := InputEventKey.new()
	event.keycode = KEY_F7
	event.pressed = true
	arena.screen._input(event)
	_check(sim.pilot == seat and p.ammo[gun] == 0 and p.arsenal.reserves[gun] == stock and is_equal_approx(p.reload_remaining,ready),"F7 midway through reload")
	if sim.pilot != seat: return
	_check(arena.skirmish._clock(p,p.secondary_slot)==old.sub, "AI secondary feed or reload changed on takeover")
	_check(is_equal_approx(p.boost_heat,heat) and p.boost_exhausted==sim.exhausted(seat),"F7 thrust lost")
	_check(arena.skirmish.take_control(0) and p.ammo[p.secondary_slot] == secondary,"Returning to original GM lost secondary ammo")
	for i in 6: await get_tree().physics_frame
	_check(arena.skirmish.take_control(seat) and absf(p.reload_remaining-ready+0.1)<0.002,"Reload lost on swap")
	p.invulnerable = 6.0
	print("SWAP seat=",seat," rounds=",p.ammo[gun],"/",p.arsenal.reserves[gun]," reload=",ready," -> ",p.reload_remaining)
	for i in ceili(p.reload_remaining*60)+3: await get_tree().physics_frame
	_check(p.ammo[gun]==p.capacity(gun) and p.arsenal.reserves[gun]==stock-p.capacity(gun),"Stock after takeover reload")
	print("RELOAD rounds=",p.ammo[gun],"/",p.arsenal.reserves[gun])
	for attempt in 90:
		if sim.can_take(0) and sim.stun(0)==0: break
		await get_tree().physics_frame
	if not arena.skirmish.take_control(0):
		_check(false,"Return to pilot")
		return
	await _swap_state(arena)

func _swap_state(arena) -> void:
	var sk = arena.skirmish
	var sim = sk.director
	var p: WarCombatActor = arena.world.player
	var heated := -1
	for frame in 480:
		for i in range(2,100,3):
			if sim.can_take(i) and sim.stun(i)==0:
				var current: Dictionary = sim.inspect_seat(i)
				if current.main[5]>0 and current.main[4]>25 and current.stage==0:
					heated=i
					break
		if heated>=0: break
		await get_tree().physics_frame
	_check(heated>=0,"No actual AI beam lockout")
	if heated < 0: return
	var hot: Dictionary = sim.inspect_seat(heated)
	# Keep the subject away from enemy hits during the exact timer assertions.
	p.position = sim.position+Vector2(4200,3550)
	p.invulnerable = 3
	p.velocity = Vector2.ZERO
	p.broken_parts = {"leftLeg":true,"backpack":true}
	p.parts.refresh(p)
	p.abilities.active = sk.buff
	p.abilities.remaining = 8.0
	p.abilities.age = 7.0
	p.abilities.cooldown = 98.0
	p.tackle_cooldown = 3.0
	p.dp = 125
	p.state_kernel.dp_delay = 1.5
	p.ammo[p.secondary_slot] = 5
	p.arsenal.reserves[p.secondary_slot] = 29
	p.arsenal.reloads[p.secondary_slot] = 1.3
	p.arsenal._bind_columns()
	_check(sk.take_control(heated) and p.config.kit=="beam_spray","Swap to beam GM")
	if sim.pilot != heated: return
	_check(p.arsenal.locked[sk.gun] and is_equal_approx(p.arsenal.heats[sk.gun],hot.main[4]) and p.arsenal.reserves[sk.gun]==int(hot.main[1]),"Beam lock and ammo from AI")
	_check(sk._clock(p,p.secondary_slot)==hot.sub,"Secondary state across kit change")
	p.invulnerable = 2.0
	for frame in 12: await get_tree().physics_frame
	var heat: float = p.arsenal.heats[sk.gun]
	_check(absf(heat-hot.main[4]+2)<.01,"Player overheat recovery rate")
	if not sk.take_control(0):
		_check(false,"Swap out of beam GM")
		return
	_check(p.dp==125 and absf(p.state_kernel.dp_delay-1.3)<.01,"DP recovery delay reset")
	_check(p.broken_parts.has("backpack") and p.broken_parts.has("leftLeg") and p.broken_parts.size()==2,"Damaged parts lost")
	_check(p.abilities.active.get("id","")==sk.buff.id and absf(p.abilities.remaining-7.8)<.01 and absf(p.abilities.cooldown-97.8)<.01,"Buff lost or refreshed")
	_check(absf(p.tackle_cooldown-2.8)<.01 and p.ammo[p.secondary_slot]==5 and p.arsenal.reserves[p.secondary_slot]==29 and absf(p.arsenal.reloads[p.secondary_slot]-1.1)<.01,"Secondary reload or tackle clock")
	print("HANDOVER beam=",heated," heat=",hot.main[4]," -> ",heat," sub=",sk._clock(p,p.secondary_slot)," parts=",p.broken_parts," buff=",p.abilities.remaining)
	for frame in 12: await get_tree().physics_frame
	_check(absf(sim.inspect_seat(heated).main[4]-heat+2)<.01,"AI overheat recovery after swap")
	# Take over a live buffered combo in the middle of its hit window.
	var standin := -1
	for i in range(1,100):
		if sim.can_take(i) and sim.stun(i)==0 and sim.inspect_seat(i).stage==0:
			standin=i
			break
	_check(standin>0,"No available test seat")
	p.slot = sk.blade
	p.boosting = false
	p.arsenal._begin_melee(sk.blade,0,.25)
	p.arsenal.melee_payload.hit_ids[101] = true
	_check(sk.take_control(standin) and sk.take_control(0),"In-flight swing takeover")
	_check(p.arsenal.combo==0 and p.arsenal.melee_payload.hit_ids.has(101) and absf(p.arsenal.combo_age-.25)<.018,"First swing hit set or age lost")
	for i in 36:
		await get_tree().physics_frame
		if p.arsenal.combo==1: break
	_check(p.arsenal.combo==1 and not p.arsenal.melee_payload.get("hit_ids",{}).has(101),"Combo finisher not entered or stale hit set")
	print("COMBO pass to AI and back stage=",p.arsenal.combo+1," prior id cleared=",not p.arsenal.melee_payload.get("hit_ids",{}).has(101))
	for i in 110: await get_tree().physics_frame
	_check(p.arsenal.combo==-1 and p.abilities.remaining>0,"Combo recovery or buff duration")
	# Swap into a real AI vulcan volley, yield it and resume on the same tick.
	# The next discharge must still happen once, at the original deadline.
	for i in 100:
		if not sim.can_take(i) or sim.stun(i)>0: continue
		var snap: Dictionary = sim.inspect_seat(i)
		var sub: PackedFloat64Array = snap.sub
		if sub[6]<2 or sub[0]<3 or sub[7]<=0 or snap.stage>0: continue
		if not sk.take_control(i): continue
		p.invulnerable = 2
		_check(p.arsenal.has_pending() and sk._clock(p,p.secondary_slot)==sub,"AI burst missing after takeover")
		_check(sk.take_control(0) and sk.take_control(i) and sk._clock(p,p.secondary_slot)==sub,"Interrupted volley lost its next round")
		for frame in ceili(sub[7]*60)+1: await get_tree().physics_frame
		_check(p.ammo[p.secondary_slot]==int(sub[0])-1,"Vulcan double-fired or vanished")
		print("VOLLEY seat=",i," next=",sub[6]," remaining=",sub[7]," rounds=",sub[0]," -> ",p.ammo[p.secondary_slot])
		_check(sk.take_control(0),"Return from volley")
		return
	_check(false,"No active secondary volley")

func _mark(action: String, active: bool) -> void:
	if active and not events.has(action): events[action] = tick

# Inject at the battle screen, above the production command transport. A quiet
# corridor gives the two runs identical contacts while all other sectors fight.
func _replay(screen, populated: bool) -> void:
	var world: WarBattleWorld = screen.world
	var pilot: WarCombatActor = world.player
	_check(pilot.config.unit == "RGM_79" and pilot.config.kit == "machine_gun" and pilot.is_player, "Wrong loadout")
	screen.touch_mode = true
	pilot.position = Vector2(3100, 2600)
	pilot.initial_position = pilot.position
	world.spatial.relocate(0)
	world.camera.position = pilot.position
	world.camera.reset_smoothing()
	pilot.reset_physics_interpolation()
	pilot.fired.connect(_on_pilot_shot)
	var gun: int = pilot.model.main_slots[1]
	var sword: int = pilot.model.main_slots[0]
	events = {}
	shot_frames = []
	await get_tree().physics_frame
	for i in TICKS:
		tick = i
		screen.touch_mode = true
		screen.held_aim_position = pilot.position + (Vector2.UP if i >= 40 and i < 85 else Vector2.RIGHT) * 600
		screen.move_input = Vector2.RIGHT if i < 32 else (Vector2.DOWN if i < 65 else Vector2.ZERO)
		screen.boost_input = i >= 12 and i < 32
		screen.guard_input = i >= 72 and i < 88
		screen.fire_input = (i >= 100 and i < 132) or (i >= 342 and i < 346)
		screen.secondary_input = i >= 244 and i < 256
		if i == 145: _key(screen, "reload")
		if i == 300: _key(screen, "slot1")
		if i == 404: _key(screen, "slot2")
		if i == 440: _key(screen, "slot2")
		if i == 476: screen.requested_evade = true
		if i == 575: _key(screen, "tackle")
		await get_tree().physics_frame
		_mark("move", pilot.velocity.length() > 0.1)
		_mark("boost", pilot.boosting)
		_mark("turn", absf(pilot.facing) > 0.4)
		_mark("guard", pilot.guarding)
		_mark("primary", int(pilot.ammo[gun]) < pilot.capacity(gun))
		_mark("reload", pilot.reload_remaining > 0)
		_mark("secondary", int(pilot.ammo[pilot.secondary_slot]) < pilot.capacity(pilot.secondary_slot))
		_mark("sword", pilot.slot == sword)
		_mark("melee", i >= 342 and pilot.slot == sword and not pilot.visual.attack_clip.is_empty())
		_mark("locked", i == 404 and pilot.slot == sword)
		_mark("back", i >= 440 and pilot.slot == gun)
		_mark("evade", pilot.state_kernel.evasion > 0)
		_mark("tackle", pilot.tackle_remaining > 0)
		var sample := [pilot.position, pilot.velocity, pilot.facing, pilot.boost_heat, pilot.boosting,
			pilot.guarding, pilot.slot, pilot.ammo[gun], pilot.ammo[pilot.secondary_slot],
			pilot.cooldown, pilot.reload_remaining, pilot.tackle_remaining, pilot.visual.attack_clip,
			pilot.hp, pilot.shield_hp, pilot.state_kernel.evasion]
		if populated:
			_check(sample == baseline[i], "Tick %d actual %s vs reference %s" % [i, sample, baseline[i]])
		else: baseline.append(sample)
	print("REPLAY ",world.actors.size()," ticks=",TICKS," events=",events," signals=",shot_frames.size())
	for action in ["move", "boost", "turn", "guard", "primary", "reload", "secondary", "sword", "melee", "locked", "back", "evade", "tackle"]:
		_check(events.has(action), "Missing input action " + action)
	if populated: _check(shot_frames == reference_shots and not shot_frames.is_empty(), "Firing cadence differs")
	else: reference_shots = shot_frames
	pilot.fired.disconnect(_on_pilot_shot)

func _key(screen, action: String) -> void:
	var key := InputEventKey.new()
	key.physical_keycode = screen.keys[action]
	key.pressed = true
	screen._input(key)
	key.pressed = false
	screen._input(key)

func _on_pilot_shot(_actor, _origin, _dir, _data) -> void:
	shot_frames.append(tick)

func _live(arena) -> void:
	var world: WarBattleWorld = arena.world
	var pilot: WarCombatActor = world.player
	var screen = arena.screen
	var sim = arena.skirmish.director
	var sustained := "--sustain" in OS.get_cmdline_user_args()
	if not sustained:
		pilot.invulnerable = 0
		pilot.take_damage(1000000, pilot.position + Vector2.RIGHT*400, null)
		_check(pilot.hp <= 0 and screen.deploying, "Missing pilot death")
		for i in 188: await get_tree().physics_frame
		_check(pilot.hp > 0 and not screen.deploying and not screen.spectating and world.player == pilot, "Did not regain control")
		_check(world.actors.size() == 1 and sim.hp_of(sim.pilot)>0, "Stale respawn")
		_check(pilot.broken_parts.is_empty() and pilot.abilities.active.is_empty() and pilot.arsenal.jobs.is_empty(),"Stale state carried into new life")
	var wide := "--wide" in OS.get_cmdline_user_args()
	if wide:
		screen.zoom_level = 0.108
		screen.displayed_zoom = screen.zoom_level
	if sustained:
		for i in 12: await get_tree().physics_frame
	var origin := pilot.position
	var frames := Engine.get_process_frames()
	var started := Time.get_ticks_usec()
	var bot_times := []
	var visible := 0
	var least := 200
	var total_visible := 0
	var fired: int = sim.fired
	samples.clear()
	last_frame = started
	var times := []
	var locked := false
	var hit := float(world.last_confirm.get(0, -1.0))
	var duration := 1200 if sustained else 360
	var confirmed := false
	for i in duration:
		screen.touch_mode = i < 45
		screen.move_input = Vector2.RIGHT if i < 45 else Vector2.ZERO
		screen.fire_input = i >= 45 and (i < 178 or (sustained and i%240<175))
		if screen.fire_input and screen.lock_target == null and pilot.hp>0:
			var id: int = sim.nearest(pilot.position,1,2000,2000)
			if id >= 0: screen._lock_request = sim.position_of(id)
		await get_tree().physics_frame
		locked = locked or is_instance_valid(screen.lock_target)
		confirmed = confirmed or float(world.last_confirm.get(0,-1.0))>hit
		times.append(world.physics_usec + arena.skirmish.step_usec)
		bot_times.append(arena.skirmish.step_usec)
		visible = maxi(visible,sim.visible_units)
		least = mini(least,sim.visible_units)
		total_visible += sim.visible_units
		if i == 102:
			_check(pilot.position.distance_to(origin) > 10 and int(pilot.ammo[pilot.slot]) < pilot.capacity(pilot.slot), "Pilot unresponsive")

	_check(locked, "Unable to lock on")
	_check(confirmed, "No hit confirmed from pilot")
	last_frame = 0
	times.sort()
	bot_times.sort()
	var seconds := (Time.get_ticks_usec() - started) * 0.000001
	var fps := "headless" if DisplayServer.get_name() == "headless" else str((Engine.get_process_frames() - frames)/seconds)
	samples.sort()
	if not samples.is_empty():
		print("FRAME us median=",samples[samples.size()/2]," p95=",samples[int(samples.size()*.95)]," p99=",samples[int(samples.size()*.99)]," above 8.33ms=",samples.size()-samples.bsearch(8334),"/",samples.size()," wide=",wide)
	if image_path != "" and DisplayServer.get_name() != "headless":
		get_viewport().get_texture().get_image().save_png(image_path)
	print("AI depth=",arena.skirmish.depth," ",sim.counters())
	print("LIVE ",seconds," sec, FPS=",fps, " lock=",locked," hit=",world.last_confirm.get(0),
		" simulation us median=",times[duration>>1]," p95=",times[int(duration*.95)]," losses=",sim.losses(0),"/",sim.losses(1),
		" step us=",bot_times[duration>>1],"/",bot_times[int(duration*.95)]," seen min/avg/max=",least,"/",float(total_visible)/duration,"/",visible," fired=",sim.fired-fired," hits=",arena.skirmish.hits," received=",arena.skirmish.received," cap=",Engine.max_fps)
