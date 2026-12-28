extends SceneTree

var failures := 0
var checks := 0

func _initialize(): call_deferred("run")

func check(ok:bool, label:String):
	checks += 1
	if not ok: failures += 1
	print("PASS " if ok else "FAIL ",label)

func run():
	const Rules = preload("res://scripts/core/launcher_rules.gd")
	var legacy := {"lockSeconds":1.0,"projectile":{"homingTurnRate":2.8}}
	check(Rules.normalize(legacy).projectile.trackingSeconds==1.5 and not legacy.projectile.has("trackingSeconds"),"legacy default leaves original data intact")
	for duration in [0.0,0.75,2.5]:
		legacy.projectile.trackingSeconds = duration
		check(Rules.normalize(legacy).projectile.trackingSeconds==duration,"explicit tracking preserved %s"%duration)
	legacy.projectile.erase("trackingSeconds")
	legacy.lockSeconds=0
	check(not Rules.normalize(legacy).projectile.has("trackingSeconds"),"no new guidance on unguided launchers")
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size = 1
	session.room.enemies = 1
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.ai_enabled = false
	var a = world.player
	var b = world.actors[1]
	b.configure(session.default_config("RGM_79"))
	b.set_deployment_pending(false)
	b.entry_remaining = 0
	await physics_frame
	for spec in [["RX_75","EF_RX_75_MS"],["MS_06D","ZN_MS_06D_HandMS"],["RX_80PR_GroundType","EF_RX_80PR_LegMS"],["MS_06K","ZN_MS_06K_BigGun"]]:
		a.configure(session.default_config(spec[0]))
		a.set_deployment_pending(false)
		a.entry_remaining = 0
		a.position = Vector2(4000,3000)
		a.facing = 0
		a.visual.rotation = 0
		a.visual.update_pose(0)
		b.position = a.position + Vector2.RIGHT * 640
		b.fog_hidden = false
		world.spatial.rebuild(world.actors)
		var index:int = a.weapon_ids.find(spec[1])
		check(index>=0,spec[0]+" launcher available")
		if index<0: continue
		var secondary:bool = index in a.model.secondary_slots
		if spec[0] in ["MS_06D","RX_80PR_GroundType"]: check(secondary,"real secondary slot "+spec[0])
		if secondary: a.arsenal.select_secondary(index)
		else: a.arsenal.switch_to(index)
		var w:Dictionary = a.weapon_data(index)
		var label:String = spec[0]+(" secondary" if secondary else " primary")
		print(label," tracking=",w.projectile.get("trackingSeconds","missing")," turn=",w.projectile.get("homingTurnRate",0))
		world._apply_command(a,{"aim":Vector2.RIGHT,"target":b.position})
		for tick in 180: a.arsenal.step(1.0/60)
		check(a.arsenal.guided_target(index)==b,label+" lock ready")
		var before:int = world.projectiles.size()
		world._apply_command(a,{"aim":Vector2.RIGHT,"target":b.position,"secondary":secondary,"fire":not secondary})
		for tick in 90:
			a.arsenal.step(1.0/60)
			if world.projectiles.size()>before: break
		check(world.projectiles.size()>before,label+" fired")
		if world.projectiles.size()<=before: continue
		var p = world.projectiles[before]
		var prior := float(w.tuning.get("lifetime",float(w.tuning.range)/w.tuning.speed))
		if not w.get("explicitLifetime",false): prior*=1.25
		check(is_equal_approx(p.life,prior*1.25) and is_equal_approx(p.remaining,prior*1.25*w.tuning.speed),label+" longer missile flight")
		check(p.target==b and not p.straight_flight,label+" projectile retains target")
		var original:Vector2 = p.direction
		b.position.y+=240
		world.spatial.rebuild(world.actors)
		world.projectile_system.step(0.05)
		check(p.direction.y>original.y+0.01,label+" steers toward moving target")
		p.age = float(w.projectile.get("trackingSeconds",0)) + 0.01
		var expired:Vector2 = p.direction
		b.position.y-=480
		world.projectile_system.step(0.05)
		check(p.direction.is_equal_approx(expired),label+" tracking expires")
		a.arsenal.lock_progress[index]=0.5
		var free_shot:Dictionary=w.duplicate()
		free_shot.runtime_slot=index
		world.projectile_system.fire(a,a.position,Vector2.RIGHT,free_shot)
		check(world.projectiles.back().target==null,label+" partial lock cannot home")
		a.order_fire=false
		a.order_secondary=false
	world.queue_free()
	await process_frame
	print("GUIDANCE ",checks," checks, ",failures," failures")
	quit(1 if failures else 0)
