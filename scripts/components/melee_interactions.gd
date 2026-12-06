extends Node
const DURATION := 3.0
const PRESS_GAIN := 0.159375
const AI_PRESS_INTERVAL := 0.65
var world
var clashes: Array = []
const CLASH_SPACING := 0.675
const TACKLE_DURATION := 1.0
const TACKLE_COOLDOWN := 3.0
var tackle_grades: Dictionary = {}

func _ready() -> void:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://data/tackle_grades.json"))
	if parsed is Dictionary: tackle_grades = parsed

func tackle_grade(actor) -> int:
	var grade := int(tackle_grades.get(str(actor.model.unit.id), 0))
	if grade <= 0: return 0
	for raw_slot in actor.model.main_slots:
		if not actor.weapon_data(int(raw_slot)).get("combos", []).is_empty(): return grade
	return 0
func _align_pair(a, b) -> void:
	var direction: Vector2 = (b.position-a.position).normalized()
	if direction.is_zero_approx(): direction=Vector2.from_angle(a.facing)
	var center: Vector2=(a.position+b.position)*0.5
	var offset: Vector2=direction*WarCombatActor.RADIUS*CLASH_SPACING
	a.position=center-offset; b.position=center+offset
	a.velocity=Vector2.ZERO; b.velocity=Vector2.ZERO
	a.reset_physics_interpolation(); b.reset_physics_interpolation()

func eligible(actor) -> bool:
	if actor.hp <= 0 or actor.stun_remaining > 0 or actor.invulnerable > 0 or not actor.clash.is_empty() or actor.clash_ready > world.elapsed or not actor.arsenal.melee_active(): return false
	if not actor.model.unit.get("vehicleController", {}).is_empty(): return false
	var weapon: Dictionary = actor.weapon_data(actor.arsenal.combo_slot)
	if not weapon.has("clashFinish") or not actor.arsenal.special_stage.is_empty(): return false
	var stage: Dictionary = weapon.combos[actor.arsenal.combo]
	return actor.arsenal.combo_age >= maxf(0, float(stage.get("hitStart", 0.2)) - 0.22) and actor.arsenal.combo_age < float(stage.get("hitEnd", 0.4)) + 0.12
func try_clash(a, b) -> bool:
	if not eligible(a) or not eligible(b): return false
	if absf(wrapf(a.facing - b.facing + PI, -PI, PI)) >= PI / 6: return false
	_align_pair(a,b)
	var record := {"a": a, "b": b, "elapsed": 0.0, "progress": 0.0, "spark": 0.0}
	clashes.append(record)
	for pair in [[a, b, 1], [b, a, -1]]:
		var actor = pair[0]
		actor.clash = {"record": record, "side": pair[2], "slot": actor.arsenal.combo_slot, "accepted": 0, "held": actor.order_fire, "next_ai_press": 0.45 + float(actor.actor_id % 4) * 0.08, "position": actor.position, "facing": actor.position.angle_to_point(pair[1].position) - PI / 10 * int(pair[2])}
		actor.visual.weapon_slot = actor.arsenal.combo_slot
		actor.visual.attack_clip = ""; actor.visual.state_clip = ""; actor.visual.pose_valid = false
		actor.arsenal.combo = -1; actor.arsenal.jobs.clear(); actor.arsenal.charge = 0; actor.arsenal.charge_slot = -1
		actor.velocity = Vector2.ZERO; actor.guarding = false; actor.boosting = false
		actor.facing = float(actor.clash.facing)
		actor.visual.rotation = actor.facing
		for index in range(actor.arsenal.reloads.size()): actor.arsenal.reloads[index] = 0
	world.combat_event.emit(a, "clash", {})
	world.combat_event.emit(b, "clash", {})
	return true
func step(delta: float) -> void:
	for actor in world.actors:
		if actor.tackle_remaining <= 0 or actor.hp <= 0: continue
		for victim in world.spatial.nearby(actor.position, WarCombatActor.RADIUS*2):
			if victim==actor or victim.team==actor.team or victim.hp<=0 or actor.tackle_hits.has(victim.actor_id): continue
			if actor.position.distance_to(victim.position)>WarCombatActor.RADIUS*2: continue
			actor.tackle_hits[victim.actor_id]=true
			if victim.arsenal.melee_active() and victim.arsenal.special_stage.is_empty() and _tackle_counter(actor,victim): break
			var grade := tackle_grade(actor)
			var damage := 2500.0 if grade == 2 else 2000.0
			var dp_damage := 3500.0 if grade == 2 else 2500.0
			victim.apply_weapon_hit({"id":"Common_Push_A_Lv2" if grade == 2 else "Common_Push_A","name":"冲撞","type":"melee","damageComponents":{"meleeShell":damage},"damageProfile":{"direct":{"dp":dp_damage}}},actor.position,actor)
			victim.knockback=Vector2.from_angle(actor.tackle_direction)*315.0
			actor.tackle_remaining=0
			break
	for index in range(clashes.size() - 1, -1, -1):
		var record: Dictionary = clashes[index]
		var a = record.a; var b = record.b
		if a.hp <= 0 or b.hp <= 0 or a.stun_remaining > 0 or b.stun_remaining > 0:
			_release(a); _release(b); clashes.remove_at(index); continue
		record.elapsed += delta; record.spark += delta
		for actor in [a,b]:
			actor.position=actor.clash.position
			actor.facing=float(actor.clash.facing)
			actor.velocity=Vector2.ZERO
		for actor in [a, b]:
			var state: Dictionary = actor.clash
			var taps := 0
			if not actor.is_player and actor.owner_peer==0:
				if record.elapsed >= float(state.next_ai_press):
					taps = 1
					state.next_ai_press = record.elapsed + AI_PRESS_INTERVAL + float(actor.actor_id % 3) * 0.12
			elif actor.order_fire and not state.held: taps = 1
			state.held = actor.order_fire
			taps = mini(taps, maxi(0, int(record.elapsed * 12) + 1 - int(state.accepted)))
			state.accepted += taps
			record.progress = clampf(record.progress + taps * clash_press_gain(actor) * int(state.side), -1, 1)
		# Clash feedback is emitted on contact, not continuously while locked.
		if absf(record.progress) >= 1:
			_resolve(record, a if record.progress > 0 else b); clashes.remove_at(index)
		elif record.elapsed >= DURATION:
			_resolve(record, null); clashes.remove_at(index)
func clash_press_gain(actor) -> float:
	var base_bonus := float(actor.model.unit.get("attackBonuses", {}).get("melee", 0))
	var skill_bonus: float = float(actor.abilities.attack_bonus("melee"))
	return PRESS_GAIN * maxf(0.1, 1.0 + (base_bonus + skill_bonus) / 100.0)

func _release(actor) -> void:
	actor.clash.clear(); actor.clash_ready = world.elapsed + 1.5; actor.order_fire = false
	actor.arsenal.primary_held = true; actor.visual.attack_clip = ""; actor.visual.weapon_slot = actor.slot; actor.visual.pose_valid = false
func _resolve(record: Dictionary, winner) -> void:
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
	winner.arsenal.melee_payload["clash_knockback"] = 420.0
	loser.stun_remaining = float(weapon.clashFinish.get("animationDuration", 1.6)) + 0.3
	loser.visual.state_clip = "Common_Daze"
	world.combat_event.emit(winner, "clashWin", {})
func try_counter(defender, attacker) -> bool:
	var weapon: Dictionary = defender.weapon_data()
	var counter: Dictionary = weapon.get("counter", {})
	if not defender.arsenal.counter_stance or not counter.get("enabled", false) or not counter.get("active", false) or defender.stun_remaining > 0: return false
	defender.arsenal.counter_stance = false
	attacker.arsenal.combo = -1; attacker.arsenal.jobs.clear(); attacker.stun_remaining = float(counter.get("stunSeconds", 1.5))
	attacker.visual.state_clip = "Common_Stagger"; attacker.health.knocked_down = true
	defender.facing = defender.position.angle_to_point(attacker.position)
	defender.arsenal.begin_special(defender.slot, counter.stage, attacker, 1, 1)
	return true
func try_tackle(actor) -> bool:
	if tackle_grade(actor) <= 0: return false
	if actor.hp<=0 or actor.entry_remaining>0 or actor.stun_remaining>0 or actor.tackle_remaining>0 or actor.tackle_cooldown>0 or not actor.clash.is_empty() or actor.arsenal.action_locked() or actor.boost_exhausted: return false
	actor.tackle_remaining=TACKLE_DURATION
	actor.tackle_cooldown=TACKLE_COOLDOWN
	actor.tackle_direction=actor.facing
	actor.tackle_hits.clear()
	actor.order_fire=false; actor.order_secondary=false; actor.order_guard=false; actor.order_boost=false
	actor.arsenal.jobs.clear(); actor.arsenal.combo=-1
	actor.boost_heat=actor.motor.boost_capacity
	actor.boost_exhausted=true
	actor.visual.play_attack("Common_Push_A")
	actor.feedback.emit(actor,"boostStart",{})
	return true

func _tackle_counter(winner, loser) -> bool:
	var slot := -1
	for raw in winner.model.main_slots:
		var index:=int(raw)
		if winner.weapon_data(index).get("type","")=="melee" and winner.weapon_data(index).has("clashFinish"):
			slot=index;break
	if slot<0: return false
	_align_pair(winner,loser)
	winner.tackle_remaining=0
	winner.facing=winner.position.angle_to_point(loser.position)
	loser.facing=loser.position.angle_to_point(winner.position)
	loser.arsenal.combo=-1; loser.arsenal.jobs.clear()
	var weapon:Dictionary=winner.weapon_data(slot)
	winner.arsenal.begin_special(slot,weapon.clashFinish,loser,1.5,2.0)
	winner.arsenal.melee_payload["clash_knockback"]=420.0
	loser.stun_remaining=float(weapon.clashFinish.get("animationDuration",1.6))+0.3
	loser.visual.state_clip="Common_Daze"
	world.combat_event.emit(winner,"clashWin",{})
	return true
