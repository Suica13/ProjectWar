extends Node
const DURATION := 3.0
const PRESS_GAIN := 0.159375
var world
var clashes: Array = []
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
	var record := {"a": a, "b": b, "elapsed": 0.0, "progress": 0.0, "spark": 0.0}
	clashes.append(record)
	for pair in [[a, b, 1], [b, a, -1]]:
		var actor = pair[0]
		actor.clash = {"record": record, "side": pair[2], "slot": actor.arsenal.combo_slot, "accepted": 0, "used": 0, "held": actor.order_fire}
		actor.arsenal.combo = -1; actor.arsenal.jobs.clear(); actor.arsenal.charge = 0; actor.arsenal.charge_slot = -1
		actor.velocity = Vector2.ZERO; actor.guarding = false; actor.boosting = false
		actor.facing = actor.position.angle_to_point(pair[1].position) - PI / 10 * int(pair[2])
		actor.visual.rotation = actor.facing
		for index in range(actor.arsenal.reloads.size()): actor.arsenal.reloads[index] = 0
	world.combat_event.emit(a, "clash", {})
	world.combat_event.emit(b, "clash", {})
	return true
func step(delta: float) -> void:
	for index in range(clashes.size() - 1, -1, -1):
		var record: Dictionary = clashes[index]
		var a = record.a; var b = record.b
		if a.hp <= 0 or b.hp <= 0 or a.stun_remaining > 0 or b.stun_remaining > 0:
			_release(a); _release(b); clashes.remove_at(index); continue
		record.elapsed += delta; record.spark += delta
		for actor in [a, b]:
			var state: Dictionary = actor.clash
			var taps := 0
			if not actor.is_player and actor.owner_peer==0:
				var desired := int(record.elapsed * 5.4)
				taps = maxi(0, desired - int(state.used)); state.used = desired
			elif actor.order_fire and not state.held: taps = 1
			state.held = actor.order_fire
			taps = mini(taps, maxi(0, int(record.elapsed * 12) + 1 - int(state.accepted)))
			state.accepted += taps
			var power := maxf(0.1, 1 + (float(actor.model.unit.get("attackBonuses", {}).get("melee", 0)) + actor.abilities.attack_bonus("melee")) / 100)
			record.progress = clampf(record.progress + taps * PRESS_GAIN * power * int(state.side), -1, 1)
		# Clash feedback is emitted on contact, not continuously while locked.
		if absf(record.progress) >= 1:
			_resolve(record, a if record.progress > 0 else b); clashes.remove_at(index)
		elif record.elapsed >= DURATION:
			_resolve(record, null); clashes.remove_at(index)
func _release(actor) -> void:
	actor.clash.clear(); actor.clash_ready = world.elapsed + 1.5; actor.order_fire = false
	actor.arsenal.primary_held = true; actor.visual.attack_clip = ""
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