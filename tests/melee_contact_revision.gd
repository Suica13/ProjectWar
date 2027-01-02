extends SceneTree
var failures := 0
var session
var world
var attacker
var opponent

func _initialize() -> void:
	call_deferred("run")

func check(value: bool, title: String) -> void:
	print("PASS " if value else "FAIL ", title)
	if not value: failures += 1

func prepare() -> void:
	attacker.configure(session.default_config("RX_78_3","kit_2"))
	opponent.configure(session.default_config("RGM_79"))
	for actor in [attacker, opponent]:
		actor.set_deployment_pending(false)
		actor.entry_remaining = 0
		actor.invulnerable = 0
		actor.shield_hp = 0
		actor.hp = 100000
		actor.stun_remaining = 0
		actor.knockback = Vector2.ZERO
		actor.dp = 0
		actor.slot = actor.model.main_slots[0]
		actor.arsenal.switch_remaining = 0
	attacker.position = Vector2(1830,1500)
	opponent.position = attacker.position + Vector2.RIGHT * 48
	attacker.facing = 0
	opponent.facing = PI
	world.spatial.rebuild(world.actors)

func run() -> void:
	session = root.get_node("Session")
	preload("res://scripts/training/training_session.gd").prepare()
	world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	world.ai_enabled = false
	world.suspended = false
	attacker = world.player
	opponent = world.actors[1]
	await physics_frame
	prepare()
	var system = world.melee_system
	for stage in 3:
		attacker.arsenal._begin_melee(attacker.slot,stage)
		var shot: Dictionary = attacker.arsenal.melee_payload
		var expected := 30000 if stage == 2 else 20000
		var dp := 1500 if stage == 2 else 1000
		check(shot.damage == expected and shot.damagePerShot == expected and shot.damageProfile.direct.dp == dp,"dual saber stage %d total damage and DP" % stage)
		var damage := 0.0
		for component in shot.damageComponents.values(): damage += component
		check(damage == expected,"strike components match actual contact %d" % stage)
		var before: float = opponent.hp
		world.projectile_system.melee(attacker,Vector2.RIGHT,shot)
		var after: float = opponent.hp
		world.projectile_system.melee(attacker,Vector2.RIGHT,shot)
		check(after < before and opponent.hp == after,"one hit per target in stage %d" % stage)
	for full in [false,true]:
		prepare()
		attacker.slot = attacker.model.main_slots[2]
		attacker.arsenal._begin_melee(attacker.slot,attacker.weapon_data().combos.size() + (0 if full else 1))
		attacker.arsenal.combo_age = 0.4
		opponent.arsenal._begin_melee(opponent.slot,0)
		opponent.arsenal.combo_age = 0.25
		check(system.eligible(attacker) == (not full),"clash eligibility only suppressed at full release "+str(full))
		if full:
			check(not system.try_clash(attacker,opponent) and not system.try_clash(opponent,attacker),"full release cannot start a clash in either direction")
		opponent.arsenal.reset()
		check(system.try_tackle(opponent),"tackle starts "+str(full))
		var hp_before: float = attacker.hp
		system.step_tackles(opponent)
		if full:
			check(attacker.hp < hp_before and attacker.dp == 0 and attacker.stun_remaining == 0 and attacker.knockback == Vector2.ZERO,"full release keeps tackle HP damage but resists interruption")
			check(not opponent.arsenal.melee_active() and attacker.arsenal.melee_active(),"no paired counter or canceled charge")
			var before: float = opponent.hp
			attacker.arsenal._step_melee(1.0/60)
			check(opponent.hp < before,"protected attack continues to hit after tackle")
		else:
			check(attacker.stun_remaining > 0 and not attacker.arsenal.melee_active() and not opponent.arsenal.special_stage.is_empty(),"partial release still gets countered")
	for kit in ["kit_3","kit_1"]:
		prepare()
		attacker.configure(session.default_config("RX_78XX",kit))
		attacker.set_deployment_pending(false)
		attacker.entry_remaining=0
		attacker.invulnerable=0
		attacker.shield_hp=0
		attacker.slot=attacker.weapon_ids.find("GBO2_Common_Kick_A_Extended")
		attacker.arsenal.switch_remaining=0
		attacker.order_fire=true
		attacker.arsenal.step(1.0/60)
		attacker.order_fire=false
		attacker.arsenal.combo_age=0.31
		opponent.arsenal._begin_melee(opponent.slot,0)
		opponent.arsenal.combo_age=0.25
		check(attacker.arsenal.melee_active() and not system.eligible(attacker) and not system.try_clash(opponent,attacker),kit+" kick bypasses clash")
		opponent.arsenal.reset()
		check(system.try_tackle(opponent),kit+" incoming tackle")
		var before:float=attacker.hp
		system.step_tackles(opponent)
		check(attacker.hp<before and attacker.dp==0 and attacker.stun_remaining==0 and attacker.knockback==Vector2.ZERO and attacker.arsenal.melee_active() and not opponent.arsenal.melee_active(),kit+" tackle damages but cannot interrupt kick")
	prepare()
	attacker.configure(session.default_config("RX_78XX","kit_3"))
	attacker.set_deployment_pending(false)
	attacker.entry_remaining = 0
	attacker.position = Vector2(1830,1500)
	attacker.facing = 0
	attacker.slot = attacker.weapon_ids.find("EF_BeamDagger_Double_DG")
	attacker.arsenal.reset()
	opponent.position = attacker.position + Vector2.RIGHT * 125
	world.city.add_obstacle({"id":"spin_wall","x":1890,"y":1500,"width":16,"height":90,"owner":-1,"hp":100000})
	await physics_frame
	await physics_frame
	world.spatial.rebuild(world.actors)
	world.projectile_system.probe_sight = false
	check(not world.line_clear(attacker.position,opponent.position),"wall between spinner and target")
	attacker.arsenal._begin_melee(attacker.slot,0)
	attacker.arsenal._step_melee(.66)
	check(opponent.hp==100000,"neither blade strikes an enemy behind the wall")
	var spin: Dictionary = attacker.arsenal.melee_payload
	check(spin.hit_ids.has("building:spin_wall") and spin.left_hit_ids.has("building:spin_wall"),"the wall receives each blade once")
	world.queue_free()
	await process_frame
	print("Melee contact failures=",failures)
	quit(int(failures > 0))
