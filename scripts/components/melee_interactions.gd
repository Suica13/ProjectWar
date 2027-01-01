extends Node
const DURATION := 3.0
const PRESS_GAIN := 0.159375
const AI_PRESS_INTERVAL := 0.65
var world
var clashes: Array = []
const CLASH_DISTANCE := 88.0
const TACKLE_DISTANCE := WarCombatActor.RADIUS * 1.35
const TACKLE_DURATION := 1.0
const TACKLE_COOLDOWN := 3.0
var tackle_grades: Dictionary = {}
var clash_serial := 0

func _ready() -> void:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://data/tackle_grades.json"))
	if parsed is Dictionary: tackle_grades = parsed

func tackle_grade(actor) -> int:
	var source:Dictionary = actor.model.unit if actor.sfs_unit.is_empty() else actor.sfs_unit
	for skill in source.get("abilities",[]):
		if skill.id=="tackle":return clampi(int(skill.get("level",1)),1,2)
	return 0
func _reachable_anchor(actor, point: Vector2) -> Vector2:
	var dest := point.clamp(Vector2(32,32),actor.motor.bounds)
	if not (actor.collision_mask & 1) or dest.is_equal_approx(actor.position): return dest
	# Only sweep against scenery. The opponent still occupies the old position.
	var query := PhysicsShapeQueryParameters2D.new()
	query.collision_mask = 1
	query.shape = actor.get_node("BodyCollision").shape
	query.transform = actor.global_transform
	query.motion = dest - actor.position
	var fraction: float = actor.get_world_2d().direct_space_state.cast_motion(query)[0]
	return actor.position + query.motion * fraction

func _align_pair(a, b, distance: float) -> void:
	var direction: Vector2 = (b.position-a.position).normalized()
	if direction.is_zero_approx(): direction=Vector2.from_angle(a.facing)
	var center: Vector2=(a.position+b.position)*0.5
	var span := direction * distance
	var left := center - span * 0.5
	var right := center + span * 0.5
	if distance == CLASH_DISTANCE:
		# At a wall, move the free participant by the balance of the gap.
		left = _reachable_anchor(a,left)
		right = _reachable_anchor(b,left+span)
		if not right.is_equal_approx(left+span):
			left = _reachable_anchor(a,right-span)
	a.position=left; b.position=right
	a.velocity=Vector2.ZERO; b.velocity=Vector2.ZERO
	a.reset_physics_interpolation(); b.reset_physics_interpolation()

func eligible(actor) -> bool:
	if actor.hp <= 0 or actor.stun_remaining > 0 or actor.invulnerable > 0 or not actor.clash.is_empty() or actor.clash_ready > world.elapsed or not actor.arsenal.melee_active(): return false
	if not actor.model.unit.get("vehicleController", {}).is_empty(): return false
	var weapon: Dictionary = actor.weapon_data(actor.arsenal.combo_slot)
	if not weapon.has("clashFinish") or not actor.arsenal.special_stage.is_empty(): return false
	var stage: Dictionary = actor.arsenal.current_stage()
	return actor.arsenal.combo_age >= maxf(0, float(stage.get("hitStart", 0.2)) - 0.22) and actor.arsenal.combo_age < float(stage.get("hitEnd", 0.4)) + 0.12
func try_clash(a, b) -> bool:
	if not eligible(a) or not eligible(b) or not a.UnitEnvironment.melee_contact(a, b): return false
	if absf(wrapf(a.facing - b.facing + PI, -PI, PI)) >= PI / 6: return false
	var id := ""
	if world.network != null and world.network.melee.local_actor(a):
		id = world.network.melee.report_pair("clash",a,b,a.arsenal.combo_slot,b.arsenal.combo_slot)
	start_clash(a,b,a.arsenal.combo_slot,b.arsenal.combo_slot,id)
	return true
func start_clash(a,b,slot_a:int,slot_b:int,id:String="") -> void:
	clash_serial += 1
	if id.is_empty(): id="authority:"+str(clash_serial)
	_align_pair(a,b,CLASH_DISTANCE)
	var record := {"id":id,"aliases":[],"a": a, "b": b, "elapsed": 0.0, "progress": 0.0, "spark": 0.0}
	clashes.append(record)
	for pair in [[a, b, 1], [b, a, -1]]:
		var actor = pair[0]
		var facing: float = actor.position.angle_to_point(pair[1].position)
		if pair[2] < 0: facing -= deg_to_rad(40.0)
		actor.clash = {"record": record, "side": pair[2], "slot": slot_a if actor==a else slot_b, "accepted": 0, "held": actor.order_fire, "next_ai_press": 0.45 + float(actor.actor_id % 4) * 0.08, "position": actor.position, "facing": facing}
		actor.stun_remaining=0
		actor.visual.attack_clip = ""; actor.visual.state_clip = ""; actor.visual.pose_valid = false
		actor.arsenal.combo = -1; actor.arsenal.special_stage = {}; actor.arsenal.melee_payload = {}
		actor.arsenal.clear_pending(); actor.arsenal.charge = 0; actor.arsenal.charge_slot = -1
		actor.arsenal.combo_buffered = false
		hold(actor)
		actor.reset_physics_interpolation()
		world.spatial.relocate(actor.actor_id)
		for index in range(actor.arsenal.reloads.size()): actor.arsenal.reloads[index] = 0
	world.combat_event.emit(a, "clash", {})
	world.combat_event.emit(b, "clash", {})
func hold(actor) -> void:
	var moved: bool = not actor.position.is_equal_approx(actor.clash.position) or not actor.visual.replica_lead.is_zero_approx()
	actor.position=actor.clash.position;actor.facing=float(actor.clash.facing)
	actor.velocity=Vector2.ZERO;actor.knockback=Vector2.ZERO
	actor.order_move=Vector2.ZERO;actor.order_boost=false;actor.order_guard=false
	actor.boosting=false;actor.guarding=false
	actor.motor.boost_impulse_pending=false;actor.motor.boost_held=false
	actor.motor.boost_age=0.0;actor.motor.boost_initial_speed=0.0
	actor.visual.moving=false;actor.visual.boosting=false;actor.visual.guarding=false
	actor.visual.rotation=actor.facing
	actor.visual.weapon_slot=int(actor.clash.slot)
	if moved:
		actor.visual.replica_lead=Vector2.ZERO
		actor.visual.position=Vector2(0,-actor.elevation)
		actor.reset_physics_interpolation()
func step_client(delta:float) -> void:
	step_tackles(world.player)
	_step_clashes(delta,true)
func step(delta: float) -> void:
	step_tackles()
	_step_clashes(delta,false)
func step_tackles(only_actor=null) -> void:
	if only_actor != null:
		_resolve_tackle(only_actor)
		return
	var grid = world.spatial.native_grid
	var row: int = grid.next_tackler(0)
	while row >= 0:
		_resolve_tackle(world.actors[row])
		row = grid.next_tackler(row + 1)

func _resolve_tackle(actor) -> void:
	if actor.tackle_remaining<=0 or actor.hp<=0:return
	if world.network!=null and world.network.melee.remote_actor(actor):return
	for victim in world.spatial.nearby_damage(actor.position,WarCombatActor.RADIUS*2.5):
		if victim==actor or victim.team==actor.team or victim.exploded or victim.awaiting_deployment or actor.tackle_hits.has(victim.actor_id):continue
		if actor.position.distance_to(victim.position)>WarCombatActor.RADIUS*2.5:continue
		if not actor.UnitEnvironment.melee_contact(actor,victim) or not world.line_clear(actor.position,victim.position):continue
		actor.tackle_hits[victim.actor_id]=true
		var force_counter:bool=world.training!=null and world.training.force_tackle
		if victim.hp>0 and (force_counter or (victim.arsenal.melee_active() and victim.arsenal.special_stage.is_empty())):
			if _tackle_counter(actor,victim):break
		if world.network!=null and world.network.melee.local_actor(actor):
			world.network.melee.report_pair("tackle_hit",actor,victim)
			actor.tackle_remaining=0
		else:tackle_damage(actor,victim)
		break
	if actor.tackle_remaining>0: tackle_wall(actor)

func tackle_wall(actor,origin:Vector2=Vector2.INF) -> void:
	if not origin.is_finite(): origin=actor.position
	var direction:=Vector2.from_angle(actor.tackle_direction)
	var reach:=WarCombatActor.RADIUS*1.5
	var closest:=Vector2.INF
	var target:Dictionary={}
	for building in world.city.nearby_buildings(origin,reach):
		if building.hp<=0 or (building.headquarters and building.owner==actor.team):continue
		var point:Vector2=world.projectile_system.melee_wall_contact(origin,direction,building,reach)
		if not point.is_finite() or direction.dot(point-origin)<0:continue
		if not target.is_empty() and origin.distance_squared_to(point)>=origin.distance_squared_to(closest):continue
		closest=point
		target=building
	if target.is_empty():return
	if world.network!=null and world.network.melee.local_actor(actor):
		world.network.owners.queue(["tackle_wall",origin])
		actor.tackle_remaining=0
		return
	world.city.damage_building(target.body,tackle_weapon(actor),actor)
	tackle_impact(actor,closest,-1)

func tackle_weapon(actor) -> Dictionary:
	var grade:=tackle_grade(actor)
	var damage:=2500.0 if grade==2 else 2000.0
	var dp_damage:=3500.0 if grade==2 else 2500.0
	return {"id":"Common_Push_A_Lv2" if grade==2 else "Common_Push_A","name":"冲撞","type":"melee","damageComponents":{"meleeShell":damage},"damageProfile":{"direct":{"dp":dp_damage}}}

func tackle_impact(actor,contact:Vector2,victim_id:int) -> void:
	actor.tackle_remaining=0
	actor.invulnerable=0
	world.asset_effect("Cqb_Hit_1",contact,actor.tackle_direction,false,true,
		{"tackle_contact":[actor.actor_id,victim_id]})

func tackle_damage(actor,victim) -> void:
	var contact:Vector2=(actor.position+victim.position)*0.5
	contact.y-=(actor.elevation+victim.elevation)*0.5
	victim.apply_weapon_hit(tackle_weapon(actor),actor.position,actor)
	if victim.hp>0:victim.knockback=Vector2.from_angle(actor.tackle_direction)*315.0
	tackle_impact(actor,contact,victim.actor_id)

func accept_press(actor,count:int,age:float) -> void:
	if actor.clash.is_empty():return
	var state:Dictionary=actor.clash
	var allowed:=mini(maxi(0,count),int(clampf(age,0,DURATION)*12)+1)
	var taps:=maxi(0,allowed-int(state.accepted))
	state.accepted+=taps
	state.record.progress=clampf(float(state.record.progress)+taps*clash_press_gain(actor)*int(state.side),-1,1)
func _pair_active(record: Dictionary) -> bool:
	# A respawn or interruption can clear just one side. Never release a
	# replacement clash when cleaning up the previous encounter.
	var first := is_same(record.a.clash.get("record"), record)
	var second := is_same(record.b.clash.get("record"), record)
	if first and second: return true
	if first: _release(record.a)
	if second: _release(record.b)
	clashes.erase(record)
	return false

func resolve_record(record:Dictionary,winner) -> void:
	if not _pair_active(record):return
	_resolve(record,winner);clashes.erase(record)
func _step_clashes(delta:float,client:bool) -> void:
	for record in clashes.duplicate():
		var a=record.a;var b=record.b
		if not _pair_active(record):continue
		if a.hp<=0 or b.hp<=0 or a.stun_remaining>0 or b.stun_remaining>0 or not a.UnitEnvironment.melee_contact(a,b) or a.arsenal.damage_blocked(a.clash.slot) or b.arsenal.damage_blocked(b.clash.slot):
			_release(a);_release(b);clashes.erase(record);continue
		record.elapsed+=delta;record.spark+=delta
		for actor in [a,b]:
			hold(actor)
			var state:Dictionary=actor.clash
			var taps:=0
			if client and actor!=world.player:continue
			if not client and world.network!=null and world.network.melee.remote_actor(actor):continue
			if not actor.is_player and actor.owner_peer==0:
				if record.elapsed>=float(state.next_ai_press):
					taps=1;state.next_ai_press=record.elapsed+AI_PRESS_INTERVAL+float(actor.actor_id%3)*0.12
			elif actor.order_fire and not state.held:taps=1
			state.held=actor.order_fire
			if taps>0:
				var count:int=mini(int(state.accepted)+taps,int(record.elapsed*12)+1)
				if count>int(state.accepted):
					if client:world.network.melee.press(actor,count,float(record.elapsed))
					accept_press(actor,count,float(record.elapsed))
		if absf(record.progress)>=1:
			resolve_record(record,a if record.progress>0 else b)
		elif record.elapsed>=DURATION:resolve_record(record,null)
func clash_press_gain(actor) -> float:
	var base_bonus := float(actor.model.unit.get("attackBonuses", {}).get("melee", 0))
	var skill_bonus: float = float(actor.abilities.attack_bonus("melee"))
	return PRESS_GAIN * maxf(0.1, 1.0 + (base_bonus + skill_bonus) / 100.0)

func _release(actor) -> void:
	actor.clash.clear(); actor.clash_ready = world.elapsed + 1.5; actor.order_fire = false
	actor.arsenal.primary_held = true; actor.visual.attack_clip = ""; actor.visual.weapon_slot = actor.slot; actor.visual.pose_valid = false
func _resolve(record: Dictionary, winner) -> void:
	if world.network!=null and not world.is_authority:world.network.melee.finish(record,winner)
	var a = record.a; var b = record.b
	var slot_a := int(a.clash.slot); var slot_b := int(b.clash.slot)
	_release(a); _release(b)
	if winner == null:
		for actor in [a, b]:
			actor.stun_remaining = 0.6; actor.knockback = (b.position.direction_to(a.position) if actor == a else a.position.direction_to(b.position)) * 315
			if actor.knockback.is_zero_approx(): actor.knockback = Vector2.LEFT * 315 if actor == a else Vector2.RIGHT * 315
			actor.visual.state_clip = "Common_Daze"
			if world.network != null: world.network.events.append(["impulse", actor.actor_id, actor.knockback])
		return
	var loser = b if winner == a else a
	var slot := slot_a if winner == a else slot_b
	var weapon: Dictionary = winner.weapon_data(slot)
	winner.facing = winner.position.angle_to_point(loser.position)
	winner.arsenal.begin_special(slot, weapon.clashFinish, loser, 1.5, 2.0)
	winner.arsenal.melee_payload["clash_finisher"] = true
	winner.arsenal.melee_payload["clash_knockback"] = 420.0
	loser.stun_remaining = float(weapon.clashFinish.get("animationDuration", 1.6)) + 0.3
	loser.visual.state_clip = "Common_Daze"
	world.combat_event.emit(winner, "clashWin", {})
func try_counter(defender, attacker) -> bool:
	if not defender.UnitEnvironment.melee_contact(defender,attacker): return false
	var weapon: Dictionary = defender.weapon_data()
	var counter: Dictionary = weapon.get("counter", {})
	if defender.arsenal.damage_blocked(defender.slot) or not defender.arsenal.counter_stance or not counter.get("enabled", false) or not counter.get("active", false) or defender.stun_remaining > 0: return false
	if world.network!=null and world.network.melee.local_actor(attacker):world.network.melee.report_pair("counter",attacker,defender)
	apply_counter(defender,attacker,counter)
	return true
func apply_counter(defender,attacker,counter:Dictionary) -> void:
	defender.arsenal.counter_stance = false
	attacker.arsenal.combo = -1; attacker.arsenal.clear_pending(); attacker.stun_remaining = float(counter.get("stunSeconds", 1.5))
	attacker.visual.state_clip = "Common_Stagger"; attacker.health.knocked_down = true
	defender.facing = defender.position.angle_to_point(attacker.position)
	defender.arsenal.begin_special(defender.slot, counter.stage, attacker, 1, 1)
const TACKLE_HEAT := preload("res://scripts/core/unit_balance.gd").ACTION_HEAT

func try_tackle(actor) -> bool:
	if tackle_grade(actor) <= 0 and not (actor.sfs_unit.is_empty() and world.training!=null and world.training.force_tackle): return false
	if actor.hp<=0 or actor.entry_remaining>0 or actor.stun_remaining>0 or actor.tackle_remaining>0 or actor.tackle_cooldown>0 or not actor.clash.is_empty() or actor.arsenal.action_locked() or actor.boost_exhausted: return false
	actor.tackle_remaining=TACKLE_DURATION
	actor.tackle_cooldown=TACKLE_COOLDOWN
	actor.tackle_direction=actor.facing
	actor.tackle_hits.clear()
	actor.order_fire=false; actor.order_secondary=false; actor.order_guard=false; actor.order_boost=false
	actor.arsenal.clear_pending(); actor.arsenal.combo=-1
	actor.boost_heat = minf(actor.motor.boost_capacity, actor.boost_heat + TACKLE_HEAT)
	actor.boost_exhausted = actor.boost_heat >= actor.motor.boost_capacity
	actor.visual.play_attack("Common_Push_A")
	actor.feedback.emit(actor,"boostStart",{})
	if world.network!=null:world.network.melee.tackle_started(actor)
	return true

func _tackle_counter(winner, loser) -> bool:
	var slot := -1
	for raw in winner.model.main_slots:
		var index:=int(raw)
		if winner.weapon_data(index).get("type","")=="melee" and winner.weapon_data(index).has("clashFinish"):
			if winner.arsenal.damage_blocked(index): continue
			slot=index;break
	if slot<0:
		if winner.arsenal.damage_blocked(winner.slot): return false
		slot=winner.slot
	if world.network!=null and world.network.melee.local_actor(winner):world.network.melee.report_pair("tackle_counter",winner,loser)
	_align_pair(winner,loser,TACKLE_DISTANCE)
	winner.tackle_remaining=0
	winner.facing=winner.position.angle_to_point(loser.position)
	loser.facing=loser.position.angle_to_point(winner.position)
	winner.visual.rotation=winner.facing;loser.visual.rotation=loser.facing
	loser.arsenal.combo=-1; loser.arsenal.clear_pending()
	var weapon:Dictionary=winner.weapon_data(slot)
	winner.arsenal.begin_special(slot,weapon.get("clashFinish",{"clip":"Common_Push_A","animationDuration":1.0,"hitStart":0.1,"hitEnd":0.4,"damageComponents":{"melee":2000},"dpDamage":500}),loser,1.5,2.0)
	winner.arsenal.melee_payload["clash_knockback"]=420.0
	loser.stun_remaining=float(weapon.get("clashFinish",{}).get("animationDuration",1.6))+0.3
	loser.visual.state_clip="Common_Daze"
	world.combat_event.emit(winner,"clashWin",{})
	return true
