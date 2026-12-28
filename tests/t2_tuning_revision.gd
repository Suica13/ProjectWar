extends SceneTree

# A complete trigger, rather than just the first projectile. This catches
# "30 heat x 8" bursts, clip truncation and RTS total damage per pulse.
var failures := 0
var rounds_fired := 0
var emitted := []
var shield_checks := 0
var scatter_checks := 0
var seen := {}

func _initialize():
	call_deferred("run")

func check(value, label):
	if not value:
		failures += 1
		push_error("T2 tuning " + label)

func verify(world, a, slot):
	var arsenal = a.arsenal
	arsenal.reset()
	var w = arsenal.weapon(slot)
	var label = a.model.unit.id + " " + w.id
	a.position=Vector2(500,500)
	a.order_target=a.position+Vector2.RIGHT*1200
	a.facing=0
	var draw := float(w.tuning.switchTime)
	check(draw >= 0.35 and draw <= 0.65, label+" draw time")
	if slot in a.model.main_slots:
		a.slot = -1
		arsenal.switch_to(slot)
		check(a.slot == slot and is_equal_approx(arsenal.switch_remaining,draw), label+" primary switch")
		a.visual.weapon_slot = slot
	else:
		a.secondary_slot = -1
		arsenal.select_secondary(slot)
		check(a.secondary_slot == slot, label+" secondary switch")
	check(is_equal_approx(arsenal.weapon_ready[slot],draw), label+" slot timer")
	arsenal.step(draw - 0.001)
	check(not arsenal.trigger(slot), label+" no early fire")
	arsenal.step(0.002)
	check(arsenal.weapon_ready[slot] == 0.0, label+" draw complete")
	if w.has("combos"):
		for stage in w.combos:
			var clip = a.model.animations.get(stage.clip, {})
			var end_time = stage.sourceWindup + (stage.hitEnd - stage.hitStart + stage.returnRate * w.tuning.returnTime) * stage.playbackRate
			check(is_equal_approx(end_time, clip.get("duration", -1)), label+" final frame "+stage.clip)
	a.visual.pose_valid = false
	a.visual.update_pose(0.016)
	if w.get("requiresIntactShield",false):
		shield_checks += 1
		var hp = a.shield_hp
		a.shield_hp = 0
		check(arsenal.damage_blocked(slot) and not arsenal.trigger(slot),label+" destroyed shield")
		a.shield_hp = hp
		a.broken_parts.rightArm = true
		check(not arsenal.damage_blocked(slot),label+" wrong arm")
		a.broken_parts.clear()
		a.broken_parts.leftArm = true
		check(arsenal.damage_blocked(slot),label+" missing left arm")
		a.broken_parts.clear()
	if seen.has(w.id): return
	seen[w.id] = true
	var direct = w.damageProfile.direct
	check(is_equal_approx(direct.dp,w.nativePayload.DpDamage),label+" DP")
	var total := 0.0
	for amount in direct.components.values(): total += amount
	check(is_equal_approx(total,float(w.damage)),label+" damage")
	var mode = w.get("delivery",{}).get("kind","")
	check(total>0 or w.get("explosionDamage",0)>0 or mode in ["sonar","scan","flash"] or w.get("warhead",{}).get("kind")=="diffusion",label+" ineffective")
	if w.has("combos"):
		for stage in w.combos:
			check(w.tuning.returnTime >= 0.75 and is_equal_approx(stage.animationDuration-stage.hitEnd,w.tuning.returnTime),label+" recovery")
			check(is_equal_approx(stage.dpDamage,direct.dp),label+" combo DP")
		return
	if w.type=="beam":
		check(w.has("heat") and (w.get("lockSeconds",0)>0)==(mode=="bits"),label+" energy mode")
	if mode=="bits":
		check(not arsenal.trigger(slot),label+" cannot launch without a lock")
		var target=world.actors[1]
		target.team=1-a.team
		target.position=a.position+Vector2.RIGHT*100
		target.set_deployment_pending(false)
		arsenal.lock_targets[slot]=target
		arsenal.lock_progress[slot]=1.0
	if mode=="sonar":a.over_water=true
	if w.category=="missile":
		check(w.lockSeconds>0 and w.projectile.trackingSeconds>0,label+" unguided")
	if w.id=="Common_DoubleCannon_NoStop":
		check(not w.has("mortar") and w.volley.count==2,label+" direct cannons")
	var n = int(w.get("mortar",w.get("volley",w.get("burst",{}))).get("count",1))
	var reserve = arsenal.reserves[slot]
	var mag = a.ammo[slot]
	emitted.clear()
	check(arsenal.trigger(slot,w.get("chargeSeconds",0)>0),label+" trigger")
	var end = arsenal.plans[slot].offsets[-1]
	for i in ceili(end*60)+2: arsenal.step(1.0/60)
	check(emitted.size()==n,label+" expected "+str(n)+" fired "+str(emitted.size()))
	if w.id == "EF_RX_78GP01_BR":
		var v = a.visual
		var duration = a.model.animations[w.clip].duration
		v.attack_time = duration - w.tuning.returnTime * 0.5
		var rest = v.pose_for("Common_Idle",0.0).RightArm.y
		var raised = v.pose_for(w.clip,v.attack_time,false).RightArm.y
		v.update_pose(0.0)
		check(not is_equal_approx(rest,raised) and is_equal_approx(v.current_pose.RightArm.y,(rest+raised)*0.5), label+" eased shooting return")
		v.update_pose(w.tuning.returnTime)
		check(v.attack_clip.is_empty(), label+" shooting pose released")
	rounds_fired += emitted.size()
	if w.projectile.has("tether"):
		check(arsenal.capacity(slot)==0 and a.ammo[slot]==mag,label+" tether has no magazine")
	elif w.get("energyMode")=="hybrid":
		check(mag-a.ammo[slot]==n and reserve==arsenal.reserves[slot],label+" magazine usage")
		check(arsenal.heats[slot]>0 and not arsenal.locked[slot],label+" hybrid heat")
	elif w.has("heat"):
		check(reserve-arsenal.reserves[slot]==n,label+" reserve usage")
		check(w.heat.perShot*n<=100.01 and not arsenal.locked[slot],label+" heat")
	else:
		check(mag-a.ammo[slot]==n,label+" ammo usage")
	if w.has("fullCharge") and emitted.size()>0:
		check(emitted[0][2].damage==w.fullCharge.damage and emitted[0][2].damage*n<=50001,label+" pulse budget")
	if w.get("pellets",1)>1 and emitted.size()>0:
		scatter_checks += 1
		var before = world.projectiles.size()
		world.projectile_system.fire(a,emitted[0][0],emitted[0][1],emitted[0][2])
		check(w.pellets==8 and world.projectiles.size()-before==8,label+" pellets")
		check(w.projectile.spreadAngle>0,label+" spread")

func run():
	var s = root.get_node("Session")
	preload("res://scripts/training/training_session.gd").prepare()
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	world.ai_enabled = false
	var a = world.player
	for connection in a.fired.get_connections(): a.fired.disconnect(connection.callable)
	a.fired.connect(func(_actor,o,d,w): emitted.append([o,d,w]))
	var capacities := {}
	var units := 0
	var kits := 0
	for e in root.get_node("Catalog").entries:
		if not e.has("tags") or e.id in ["MS_06FZ","RX_78NT_1","RX_80PR_2"]: continue
		if not ("0079T2" in e.tags or "0083" in e.tags): continue
		units += 1
		for kit in e.kits:
			kits += 1
			a.configure(s.default_config(e.id,kit.id))
			a.set_deployment_pending(false)
			a.entry_remaining=0
			a.order_aim=Vector2.RIGHT
			var unit=a.model.unit
			capacities[unit.boostCapacity]=true
			check(unit.boostCapacity>0 and int(unit.stats.hp)%500==0,e.id+" stats")
			if e.id=="MS_06F2_EFSF":
				check(unit.defenses.shell.flat==50 and unit.mobility.boostSpeed==150 and unit.boostCapacity==130,e.id+" F2 reference")
			if e.get("vehicle")=="ship": continue
			check(a.model.main_slots.size()<=5 and a.model.secondary_slots.size()<=5,e.id+" slots")
			for slot in a.model.main_slots+a.model.secondary_slots:
				if a.weapon_data(slot).get("importGroup","")=="0079T2": verify(world,a,slot)
	check(capacities.size()>10 and seen.size()>210 and scatter_checks>=4 and shield_checks>=10,"coverage")
	print("T2 tuning units=",units," kits=",kits," capacities=",capacities.size()," weapons=",seen.size()," fired=",rounds_fired," shields=",shield_checks," shotguns=",scatter_checks," failures=",failures)
	world.queue_free()
	await process_frame
	await process_frame
	quit(1 if failures else 0)
