extends Node
const DURATION := 3.0
const PRESS_GAIN := 0.159375
const AI_PRESS_INTERVAL := 0.65
const TACKLE_DURATION := 1.0
const TACKLE_COOLDOWN := 3.0
var native = preload("res://scripts/core/battle_backend.gd").required("WarMeleeController")
var world
var clashes: Array = []
const CLASH_DISTANCE := 88.0
const TACKLE_DISTANCE := WarCombatActor.RADIUS * 1.35
var tackle_grades: Dictionary = {}
var clash_serial := 0

func _ready() -> void:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://data/tackle_grades.json"))
	if parsed is Dictionary: tackle_grades = parsed

func tackle_grade(actor) -> int:
	return native.tackle_grade(actor.model.unit if actor.sfs_unit.is_empty() else actor.sfs_unit)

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
	if not actor.arsenal.melee_active(): return false
	return native.eligible(actor.state_kernel, actor.clash_ready, world.elapsed,
		not actor.model.unit.get("vehicleController", {}).is_empty(),
		actor.weapon_data(actor.arsenal.combo_slot).has("clashFinish"), actor.arsenal.current_stage())

func try_clash(a, b) -> bool:
	if not eligible(a) or not eligible(b) or not a.UnitEnvironment.melee_contact(a, b): return false
	if not native.opposed(a.state_kernel, b.state_kernel): return false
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
	_begin_side(a, b, record, 1, slot_a)
	_begin_side(b, a, record, -1, slot_b)
	world.combat_event.emit(a, "clash", {})
	world.combat_event.emit(b, "clash", {})
func _begin_side(actor, other, record: Dictionary, side: int, slot: int) -> void:
	native.begin(actor.state_kernel, record, other.position, side, slot)
	world.spatial.relocate(actor.actor_id)
	native.cancel_reloads(actor.state_kernel)

func hold(actor) -> void:
	native.hold(actor.state_kernel)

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
		if not native.hit_candidate(actor.state_kernel, victim.state_kernel, actor.tackle_hits, WarCombatActor.RADIUS*2.5): continue
		if not actor.UnitEnvironment.melee_contact(actor,victim) or not world.line_clear(actor.position,victim.position):continue
		actor.tackle_hits[victim.actor_id]=true
		var force_counter:bool=world.training!=null and world.training.force_tackle
		if native.counter_eligible(victim.state_kernel, force_counter):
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
		if not native.nearer_wall(origin, direction, point, closest): continue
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
	return native.tackle_weapon(tackle_grade(actor))

func tackle_impact(actor,contact:Vector2,victim_id:int) -> void:
	actor.tackle_remaining=0
	actor.invulnerable=0
	world.asset_effect("Cqb_Hit_1",contact,actor.tackle_direction,false,true,
		{"tackle_contact":[actor.actor_id,victim_id]})

func tackle_damage(actor,victim) -> void:
	var contact: Vector2 = native.hit(actor.state_kernel, victim.state_kernel, tackle_grade(actor))
	tackle_impact(actor,contact,victim.actor_id)

func accept_press(actor,count:int,age:float) -> void:
	native.accept_press(actor.state_kernel, count, age, clash_press_gain(actor))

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
		if native.interrupted(a.state_kernel, b.state_kernel, a.UnitEnvironment.melee_contact(a,b)):
			_release(a);_release(b);clashes.erase(record);continue
		var time: float = native.advance(record, delta)
		_step_side(a, time, client)
		_step_side(b, time, client)
		match native.outcome(record):
			1: resolve_record(record, a)
			-1: resolve_record(record, b)
			2: resolve_record(record, null)

func _step_side(actor, time: float, client: bool) -> void:
	hold(actor)
	if client and actor != world.player: return
	if not client and world.network != null and world.network.melee.remote_actor(actor): return
	var count: int = native.press(actor.state_kernel, time)
	if count <= 0: return
	if client: world.network.melee.press(actor, count, time)
	accept_press(actor, count, time)

func clash_press_gain(actor) -> float:
	var base_bonus := float(actor.model.unit.get("attackBonuses", {}).get("melee", 0))
	var skill_bonus: float = float(actor.abilities.attack_bonus("melee"))
	return native.gain(base_bonus, skill_bonus)

func _release(actor) -> void:
	native.release(actor.state_kernel, world.elapsed)

func _resolve(record: Dictionary, winner) -> void:
	if world.network!=null and not world.is_authority:world.network.melee.finish(record,winner)
	var a = record.a; var b = record.b
	var slot_a := int(a.clash.slot); var slot_b := int(b.clash.slot)
	_release(a); _release(b)
	if winner == null:
		for actor in [a, b]:
			native.draw_side(actor.state_kernel, (b if actor == a else a).state_kernel, -1 if actor == a else 1)
			if world.network != null: world.network.events.append(["impulse", actor.actor_id, actor.knockback])
		return
	var loser = b if winner == a else a
	var slot := slot_a if winner == a else slot_b
	_finish(winner, loser, slot, false)

func _finish(winner, loser, slot: int, tackle: bool) -> void:
	native.finish(winner.state_kernel, loser.state_kernel, slot, winner.weapon_data(slot),
		winner.model.main_slots, winner.model.unit.get("counterMode", "weapon_f") == "push", tackle)
	world.combat_event.emit(winner, "clashWin", {})

func try_counter(defender, attacker) -> bool:
	if not defender.UnitEnvironment.melee_contact(defender,attacker): return false
	var weapon: Dictionary = defender.weapon_data()
	var counter: Dictionary = weapon.get("counter", {})
	if not native.can_counter(defender.state_kernel, counter): return false
	if world.network!=null and world.network.melee.local_actor(attacker):world.network.melee.report_pair("counter",attacker,defender)
	apply_counter(defender,attacker,counter)
	return true
func apply_counter(defender,attacker,counter:Dictionary) -> void:
	native.apply_counter(defender.state_kernel, attacker.state_kernel, counter, defender.model.main_slots,
		defender.model.unit.get("counterMode", "weapon_f") == "push")

const TACKLE_HEAT := preload("res://scripts/core/unit_balance.gd").ACTION_HEAT

func try_tackle(actor) -> bool:
	if not native.try_tackle(actor.state_kernel, tackle_grade(actor),
		world.training != null and world.training.force_tackle, actor.motor.boost_capacity,
		TACKLE_HEAT, actor.tackle_hits): return false
	actor.feedback.emit(actor,"boostStart",{})
	if world.network!=null:world.network.melee.tackle_started(actor)
	return true

func _tackle_counter(winner, loser) -> bool:
	var slot: int = native.counter_slot(winner.state_kernel, winner.model.main_slots)
	if slot < 0: return false
	if world.network!=null and world.network.melee.local_actor(winner):world.network.melee.report_pair("tackle_counter",winner,loser)
	_align_pair(winner,loser,TACKLE_DISTANCE)
	_finish(winner, loser, slot, true)
	return true
