extends Node
## The training world owns exactly one real actor. All other seats live in FleetBattle.
const SIDE := 100
const Arsenal = preload("res://scripts/components/weapon_controller.gd")
var world: WarBattleWorld
var director = preload("res://scripts/rts/GmDirector.cs").new()
var gun: int
var blade: int
var enemy_blade: Dictionary
var depth := 3
var enemy_weapon: Dictionary
const PARTS := ["head","backpack","leftArm","rightArm","leftLeg","rightLeg"]
var buff: Dictionary
var step_usec := 0
var received := 0
var hits := 0
var active := false
signal pilot_restored

func _gun_plan(w: Dictionary) -> Dictionary:
	var plan := Arsenal.SlotPlan.new(w,Arsenal.initial_reserve(w))
	return {"times":plan.offsets, "cooldown":plan.cooldown, "reload":plan.reload_time,
		"capacity":Arsenal.magazine_capacity(w), "reserve":plan.reserve_limit, "direct":plan.reserve_feed,
		"heat":w.get("heat",{}).get("perShot",0), "recovery":plan.recovery,"hot":plan.hot_recovery,
		"damage":_damage(w),"dp":_dp(w),"stress":_stress(w),"range":w.tuning.range,
		"speed":w.tuning.speed,"spread":deg_to_rad(float(w.get("projectile",{}).get("spreadAngle",0)))}

func _loadout(model: Dictionary, stats: Dictionary) -> Dictionary:
	var unit: Dictionary = model.unit
	var index: int = model.main_slots[0]
	var secondary := {}
	if not model.secondary_slots.is_empty():
		secondary = _gun_plan(model.weapons[model.secondary_slots[0]])
	var evade := 0.0
	for skill in unit.get("abilities",[]):
		if skill.get("id","") == "emergency_evasion": evade = preload("res://scripts/core/unit_balance.gd").ACTION_HEAT
	return {"unit":unit, "blade_slot":index, "blade":Arsenal.timed_melee_weapon(model.weapons[index],model.animations),
		"primary":_gun_plan(model.weapons[model.main_slots[1]]), "secondary":secondary,
		"hp":stats.hp, "boost":stats.boost,"shield":stats.shield, "evade":evade, "parts":63,
		"strength":unit.duel.get("structuralStrength",unit.get("sourceStats",{}).get("partStructuralStrength",100))}

# Keep the test ability local to this actor. Session.model caches the original.
func _bind_loadout(p: WarCombatActor) -> void:
	blade = p.model.main_slots[0]
	gun = p.model.main_slots[1]
	p.model = p.model.duplicate()
	p.model.unit = p.model.unit.duplicate()
	p.model.unit.abilities = p.model.unit.get("abilities",[]).duplicate()
	if not p.abilities.by_id.has(buff.id): p.model.unit.abilities.append(buff)
	p.abilities.refresh_specs()

func _ready() -> void:
	process_physics_priority = 5
	var p := world.player
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ai-trial="): depth = clampi(int(arg.get_slice("=",1)),0,3)
	buff = JSON.parse_string(FileAccess.get_file_as_string("res://data/library/abilities/Common_FullBoost.json"))
	var config := Session.default_config("MS_06F", "machine_gun")
	var enemy := Session.model(config)
	var zaku := _loadout(enemy,Session.model_stats(enemy,config))
	config = Session.default_config("RGM_79","beam_spray")
	var beam := Session.model(config)
	var kits := [_loadout(p.model,p.attributes),zaku,_loadout(beam,Session.model_stats(beam,config))]
	enemy_blade = zaku.blade
	enemy_weapon = enemy.weapons[enemy.main_slots[1]]
	_bind_loadout(p)
	director.position = Vector2(Session.city.width, Session.city.height) * 0.5
	world.add_child(director)
	director.setup(world.camera,kits,buff,depth)
	world.gauge = [5000 * SIDE, 5000 * SIDE]
	p.destroyed.connect(_destroyed)
	p.fired.connect(_fired)
	_place()
	active = director.baked
	world.suspended = not active

func _place() -> void:
	var p := world.player
	var id: int = director.pilot
	p.set_deployment_pending(false)
	p.position = director.position_of(id)
	p.initial_position = p.position
	p.velocity = director.velocity_of(id)
	p.facing = director.angle(id)
	p.order_aim = Vector2.RIGHT.rotated(p.facing)
	p.order_target = p.position + p.order_aim * 1200.0
	p.order_move = Vector2.ZERO
	p.order_boost = false
	p.order_fire = false
	p.entry_remaining = 0.0
	p.hp = director.hp_of(id)
	p.shield_hp = director.shield_of(id)
	p.dp = director.dp_of(id)
	p.invulnerable = director.grace(id)
	p.visual.shield_visible = p.shield_hp > 0
	p.visual.weapon_slot = p.slot
	p.visual.rotation = p.facing
	p.visual.update_pose(0.0)
	p.reset_physics_interpolation()
	world.spatial.relocate(0)
	world._refresh_motion = true
	world.camera.position = p.position
	world.camera.reset_smoothing()
	world.camera.reset_physics_interpolation()

func _destroyed(_unit, _attacker) -> void:
	director.pilot_down()

func _sync() -> void:
	var p := world.player
	director.sync_player(p.position,p.velocity,p.facing,p.hp,p.shield_hp,p.dp,p.invulnerable)

func _clock(p: WarCombatActor, slot: int) -> PackedFloat64Array:
	var a := p.arsenal
	# These three loadouts schedule at most one sequence per trigger. Preserve
	# the next round and its deadline, without retaining the actor's live jobs.
	var left := 0
	var due := 0.0
	if a.has_pending():
		for job in a.jobs:
			if job.slot != slot: continue
			if left==0 or job.remaining<due: due = job.remaining
			left += 1
	var next := a.plans[slot].offsets.size()-left+1 if left else 0
	return PackedFloat64Array([p.ammo[slot],a.reserves[slot],a.weapon_ready[slot],a.reloads[slot],
		a.heats[slot],int(a.locked[slot]),next,due,a.barrels[slot]])

func _restore_clock(p: WarCombatActor, slot: int, clock: PackedFloat64Array) -> void:
	var a := p.arsenal
	p.ammo[slot] = int(clock[0])
	a.reserves[slot] = int(clock[1])
	a.weapon_ready[slot] = clock[2]
	a.reloads[slot] = clock[3]
	a.heats[slot] = clock[4]
	a.locked[slot] = clock[5] > 0
	a.barrels[slot] = int(clock[8])
	var start := int(clock[6])-1
	if start<0: return
	var offsets := a.plans[slot].offsets
	var payload := p.weapon_data(slot).duplicate()
	var jobs := a.jobs
	for i in range(start,offsets.size()):
		jobs.append({"slot":slot,"round_index":i,"payload":payload,
			"remaining":clock[7]+(offsets[i]-offsets[start])})

func _seat_state(p: WarCombatActor) -> Dictionary:
	var a := p.arsenal
	var broken := 0
	for bit in PARTS.size():
		if p.broken_parts.has(PARTS[bit]): broken |= 1<<bit
	return {"main":_clock(p,gun),"sub":_clock(p,p.secondary_slot),"broken":broken,
		"dp_delay":p.state_kernel.dp_delay,"boost":p.boost_heat,"exhausted":p.boost_exhausted,"tackle":p.tackle_cooldown,
		"blade":a.weapon_ready[blade],"buff":p.abilities.remaining,"cooldown":p.abilities.cooldown,
		"stage":a.combo+1,"age":a.combo_age,"lunge":a.melee_payload.get("boost_lunge",false),
		"hits":PackedInt32Array(a.melee_payload.get("hit_ids",{}).keys())}

func take_control(id: int) -> bool:
	var p := world.player
	var a := p.arsenal
	if not active or world.suspended or p.hp <= 0 or p.stun_remaining > 0 or p.tackle_remaining > 0 or p.state_kernel.evasion > 0: return false
	if a.channeling() or a.switch_remaining > 0: return false
	_sync()
	if not director.transfer(id,_seat_state(p)): return false
	var saved: Dictionary = director.inspect_seat(id)
	var kit := "beam_spray" if director.kit(id)==2 else "machine_gun"
	if p.config.kit != kit:
		p.configure(Session.default_config("RGM_79",kit))
		_bind_loadout(p)
	else:
		p.restore()
	var parts := {}
	for bit in PARTS.size():
		if int(saved.broken) & (1<<bit): parts[PARTS[bit]] = true
	p.broken_parts = parts
	p.parts.refresh(p)
	if saved.buff>0:
		p.abilities.active = buff
		p.abilities.remaining = saved.buff
		p.abilities.age = buff.duration-saved.buff
	p.abilities.cooldown = saved.cooldown
	p.boost_heat = director.boost(id)
	p.boost_exhausted = director.exhausted(id)
	p.stun_remaining = director.stun(id)
	p.tackle_cooldown = saved.tackle
	p.state_kernel.dp_delay = saved.dp_delay
	a.weapon_ready[blade] = saved.blade
	p.slot = blade if saved.stage>0 else gun
	_restore_clock(p,gun,saved.main)
	_restore_clock(p,p.secondary_slot,saved.sub)
	p.cooldown = a.weapon_ready[p.slot]
	p.reload_remaining = a.reloads[p.slot]
	p.reload_slot = p.slot if p.reload_remaining > 0 else -1
	a._bind_columns()
	_place()
	if saved.stage>0:
		a._begin_melee(blade,saved.stage-1,saved.age)
		a.combo_buffered = true
		a.melee_payload.boost_lunge = saved.lunge
		for victim in saved.hits: a.melee_payload.hit_ids[victim] = true
		p.visual.attack_time = a.native_kernel.swing_time()
	pilot_restored.emit()
	return true

func _stress(w: Dictionary) -> float:
	var factor := float(w.get("partBreakModifier",w.get("nativePayload",{}).get("PartBreakModifier",1)))
	if w.get("melee_stage",{}).has("partBreakMultiplierPercent"):
		factor = float(w.melee_stage.partBreakMultiplierPercent)*0.01
	return factor*float(w.get("hitPartBreakMultiplier",1))

func _damage(w: Dictionary) -> float:
	var amount := 0.0
	for n in w.get("damageComponents",{}).values(): amount += float(n)
	return amount if amount > 0 else float(w.get("damage",0))

func _dp(w: Dictionary) -> float:
	return float(w.get("damageProfile",{}).get("direct",{}).get("dp",w.get("nativePayload",{}).get("DpDamage",0)))

func _fired(actor, _origin, direction: Vector2, w: Dictionary) -> void:
	if not w.has("melee_stage"): return
	var stage: Dictionary = w.melee_stage
	var ids: Dictionary = w.get("hit_ids",{})
	var reach := (float(w.tuning.range)*1.35 + 32)*0.81*float(stage.get("sweepScale",1))+38
	var strikes := float(stage.get("strikes",1))
	for i in range(SIDE, SIDE*2):
		if ids.size() >= int(stage.get("maxTargets",2)): break
		if ids.has(i) or director.hp_of(i) <= 0: continue
		var pos: Vector2 = director.position_of(i)
		if not world.projectile_system.native_query.close_combat(pos-actor.position,direction,reach,81.0,false): continue
		ids[i] = true
		director.hit_direct(i,direction,_damage(w)*strikes,float(stage.get("dpDamage",_dp(w)))*strikes,_stress(w))
		world.confirm_hit(actor,w,i)
		world.weapon_impact(w,pos,direction.angle(),true)

func _resolve_contacts(delta: float) -> void:
	var p := world.player
	for n in director.incoming_count():
		if p.hp <= 0: break
		var contact: Vector2 = director.contact(n)
		var ray: Vector2 = director.ray(n)
		var start := contact-ray*120
		var blocked: bool = world.projectile_system.shield_ray(p,start,contact+ray*85) <= 1.0
		var stage: int = director.incoming_stage(n)
		var weapon := enemy_weapon
		if stage>=0:
			weapon = enemy_blade.duplicate()
			weapon.melee_stage = enemy_blade.combos[stage]
			weapon.damageComponents = weapon.melee_stage.get("damageComponents",weapon.get("damageComponents",{}))
		p.apply_weapon_hit(weapon,start,null,blocked)
		world.weapon_impact(weapon,contact,ray.angle(),true)
		received += 1
	# Keep real player projectiles and their launch/impact effects. Only the
	# extra candidate query is against the RTS spatial index.
	for i in range(world.projectiles.size()-1,-1,-1):
		var shot = world.projectiles[i]
		if shot.owner != p: continue
		var w: Dictionary = shot.weapon
		var predict := roundi(shot.age/delta)%6 == 1
		var id: int = director.hit_ray(shot.position,shot.direction,shot.speed*delta,_damage(w),_dp(w),shot.remaining if predict else 0.0,_stress(w))
		if id < 0: continue
		hits += 1
		world.confirm_hit(p,w,id)
		world.weapon_impact(w,director.impact_point,shot.direction.angle(),true)
		world.projectile_system._retire_shot(i,shot)
	if p.tackle_remaining > 0:
		var id: int = director.nearest(p.position,1,76,76)
		if id >= 0:
			var w: Dictionary = world.melee_system.tackle_weapon(p)
			director.hit_direct(id,Vector2.from_angle(p.facing),_damage(w),_dp(w),_stress(w))
			world.confirm_hit(p,w,id)
			world.melee_system.tackle_impact(p,director.position_of(id),-1)

func _physics_process(delta: float) -> void:
	if not active:
		if not director.baked: return
		active = true
		world.suspended = false
	if world.suspended or world.ended: return
	var started := Time.get_ticks_usec()
	if director.respawn_due():
		director.revive()
		world.player.restore()
		_place()
		pilot_restored.emit()
	_sync()
	director.advance()
	_resolve_contacts(delta)
	step_usec = Time.get_ticks_usec() - started
