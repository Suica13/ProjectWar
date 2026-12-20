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
	var hit={"type":"melee","damageComponents":{"meleeShell":1000},"melee_stage":{},"hit_ids":{}}
	var hp=a.hp
	var other_hp=b.hp
	b.abilities.flying=true
	world.projectile_system.melee(a,Vector2.RIGHT,hit)
	world.projectile_system.melee(b,Vector2.LEFT,hit)
	check(hit.hit_ids.is_empty() and a.hp==hp and b.hp==other_hp,"takeoff prevents melee in both directions")
	b.elevation=30
	var selected=load("res://scripts/ai/combat.gd").select(world.ai,a,{"weapon_until":100},b,60.0,0)
	check(a.arsenal.plans[selected].ranged,"AI switches to ranged fire against aircraft")
	b.apply_weapon_hit({"type":"shell","damage":1000},a.position,a)
	check(b.hp<other_hp,"ranged damage still crosses heights")
	other_hp=b.hp
	a.tackle_remaining=0.2
	world.melee_system.step_tackles(a)
	check(a.tackle_hits.is_empty() and b.hp==other_hp,"ground tackle cannot hit aircraft")
	a.tackle_remaining=0
	a.arsenal._begin_melee(a.slot,0)
	b.arsenal._begin_melee(b.slot,0)
	a.arsenal.combo_age=0.25
	b.arsenal.combo_age=0.25
	check(not world.melee_system.try_clash(a,b) and a.clash.is_empty(),"cross-height clash rejected")
	a.arsenal.combo=-1
	b.arsenal.combo=-1
	a.visual.attack_clip=""
	b.visual.attack_clip=""
	b.abilities.flying=false
	check(not a.UnitEnvironment.melee_contact(a,b),"still airborne while descending")
	a.elevation=30
	world.projectile_system.melee(a,Vector2.RIGHT,hit)
	check(hit.hit_ids.has(b.actor_id) and b.hp<other_hp,"air-to-air melee works")
	a.elevation=5
	b.elevation=1
	check(a.UnitEnvironment.melee_contact(a,b),"ordinary ground boost stays on ground")
	a.in_space=true
	b.in_space=true
	b.elevation=30
	check(a.UnitEnvironment.melee_contact(a,b),"space ignores relative height")
	a.in_space=false
	b.in_space=false
	a.configure(session.default_config("MS_07H"))
	a.entry_remaining=0
	a.order_move=Vector2.RIGHT
	a.order_aim=Vector2.RIGHT
	a.order_boost=true
	a.facing=0
	a.motor.adaptability={}
	a.collision_mask=0
	a.shield_hp=0
	for native in [false,true]:
		if native and a.motor.native_kernel==null:continue
		a.motor.use_native=native
		var speeds=[]
		for flight in [false,true]:
			a.abilities.flying=flight
			a.position=Vector2(4000,3000)
			a.velocity=Vector2.ZERO
			a.boost_heat=0
			a.boosting=true
			a.motor.boost_held=true
			a.motor.boost_impulse_pending=false
			for i in 180: a.motor.step(1.0/60)
			speeds.append(a.velocity.x)
		check(absf(speeds[1]-speeds[0]-120)<0.15,("C# " if native else "GDScript ")+"flight adds 50 panel points "+str(speeds))
	a.configure(session.default_config("RGM_79"))
	a.entry_remaining=0
	a.invulnerable=0
	a.shield_hp=0
	a.slot=a.model.main_slots[0]
	a.visual.weapon_slot=a.slot
	a.visual.update_pose(0.01)
	a.visual.update_pose(0.2)
	check(straight(a.visual),"GM equipped saber is lit before attack")
	a.arsenal._begin_melee(a.slot,0)
	a.visual.update_pose(0.1)
	a.apply_weapon_hit({"damage":1000,"statusStun":0.5},a.position-Vector2.RIGHT*100,null)
	a.visual.update_pose(0.01)
	check(a.stun_remaining>0 and straight(a.visual),"hit while swinging keeps a lit straight blade")
	a.die(null)
	a.visual.update_pose(0.05)
	check(not a.exploded and straight(a.visual),"death pose keeps blade until explosion")
	a.explode()
	check(not a.visual.visible,"explosion hides unit and saber together")
	world.queue_free()
	await process_frame
	quit(failures)

func straight(visual) -> bool:
	for blade in visual.energy_sabers.values():
		if blade.shape==Vector2(1,0) and blade.sprite.visible and blade.strip.visible: return true
	return false
