extends SceneTree

var failures := 0
func _initialize(): call_deferred("run")
func check(ok: bool, message: String):
	print("PASS: " if ok else "FAIL: ",message)
	if not ok: failures += 1

func run():
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size=1
	session.room.enemies=1
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.ai_enabled=false
	await physics_frame
	var a=world.player
	var b=world.actors[1]
	for actor in [a,b]:
		actor.configure(session.default_config("RGM_79"))
		actor.set_deployment_pending(false)
		actor.entry_remaining=0
		actor.invulnerable=0
		actor.presentation_active=true
		actor.collision_mask=0
		actor.shield_hp=0
		actor.slot=actor.model.main_slots[0]
		actor.elevation=1
		actor.in_space=false
	a.position=Vector2(4000,3000)
	b.position=a.position+Vector2(60,0)
	a.facing=0
	b.facing=PI
	world.spatial.rebuild(world.actors)
	a.configure(session.default_config("RX_75"))
	a.entry_remaining=0
	a.position=Vector2(4000,3000)
	a.facing=PI
	var slot=a.model.main_slots[2]
	a.slot=slot
	var system=world.projectile_system
	var target=a.position+Vector2(1200,0)
	check(a.arsenal.request_artillery(slot,target),"accept target behind tank")
	a.tick(0.016)
	check(system.active.is_empty() and a.arsenal.aiming_artillery==slot,"turn before firing")
	for frame in 240:
		if not system.active.is_empty():break
		a.tick(1.0/60)
	check(not system.active.is_empty() and absf(angle_difference(a.facing,a.position.angle_to_point(target)))<0.002,"fire after turning in actor tick")
	var weapon=a.weapon_data(slot).duplicate(true)
	for kind in ["mortar","grenade"]:
		if kind=="grenade":
			weapon.erase("mortar")
			weapon.category=kind
			weapon.parameters={"kind":kind}
		weapon.explosionRadius=150
		weapon.explosionDamageComponents={"shell":1000}
		for env in ["air","ground","space"]:
			b.configure(session.default_config("RGM_79"))
			b.entry_remaining=0
			b.invulnerable=0
			b.shield_hp=0
			b.position=target
			b.abilities.flying=env=="air"
			b.elevation=1 if env=="ground" else 40
			b.in_space=env=="space"
			world.spatial.rebuild(world.actors)
			var hp=b.hp
			var record={"owner":a,"id":weapon.id,"weapon":weapon,"position":target,"direction":Vector2.RIGHT,"ground":true}
			system.impact(record,null,a.position)
			check((b.hp==hp)==(env=="air"),kind+" splash "+env)
			if env=="air":
				system.impact(record,b,a.position)
				check(b.hp==hp,kind+" direct hit rejected")
	a.configure(session.default_config("MS_07H"))
	a.entry_remaining=0
	a.in_space=true
	a.boost_heat=12
	a.order_flight=true
	a.abilities.step(0.1)
	check(not a.abilities.flying and a.boost_heat==12,"space flight input adds no thrust heat")
	var variant=root.get_node("Catalog").definition("MS_07H").variant(a.config.get("kit","")).duplicate(true)
	var alternate=variant.unit.duplicate(true)
	alternate.stats.cost=9999
	var swapped=variant.weapons.duplicate(true)
	swapped[0].id="space_only"
	variant.transformed={"unit":alternate,"weapons":swapped,"main_slots":[0],"secondary_slots":[]}
	var model=load("res://scripts/core/loadout_builder.gd").build(variant,{"transformed":true,"flight_weapons":true})
	check(model.unit.stats.cost==variant.unit.stats.cost and model.weapons[0].id=="space_only" and model.main_slots==[0],"alternate swaps weapons only")
	world.queue_free()
	await process_frame
	await process_frame
	print("GROUND FIRE failures=",failures)
	quit(failures)
