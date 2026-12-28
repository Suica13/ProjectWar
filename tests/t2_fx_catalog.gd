extends "res://tests/t2_fx_revision.gd"

func verify_blade(slot: int, label: String):
	var c = a.arsenal
	c.reset()
	if slot in a.model.main_slots:
		a.slot = slot
		a.visual.weapon_slot = slot
	else: a.secondary_slot = slot
	a.visual.pose_valid = false
	a.visual.attack_clip = ""
	a.visual.update_pose(0.25)
	c.switch_remaining = 0
	check(not c.cycle_mode(slot) and c.plans[slot].charge > 0,label+" dedicated charge")
	var plan = c.plans[slot]
	var w = a.weapon_data(slot)
	a.order_fire = slot == a.slot
	a.order_secondary = slot == a.secondary_slot
	c.step(DT)
	if slot == a.slot: c.charge = w.chargeSeconds
	else: c.secondary_charge = w.chargeSeconds
	for i in 4: a.visual.update_pose(0.1)
	world.blade_trails.step(DT)
	var lit := 0
	for saber in a.visual.energy_sabers.values():
		if saber.charge_aura!=null and saber.charge_aura.visible: lit+=1
	if a.visual.heat_charge != null and a.visual.heat_charge.is_visible_in_tree(): lit+=1
	check(lit>0,label+" no held charge")
	if not plan.ranged:
		check(plan.charged_release.clip in a.visual.model.animations,label+" missing "+plan.charged_release.clip)
		world.blade_trails.records.clear()
		ticks(1,slot,false)
		check(c.melee_active() and c.current_stage().get("chargedMelee",false),label+" no charge release")
		ticks(11,slot,false)
		check(not world.blade_trails.records.is_empty(),label+" no ribbon")
	a.order_fire = false
	a.order_secondary = false
	c.reset()

func run():
	var batch = load("res://scripts/components/beam_batch.gd")
	var fields = load("res://scripts/components/warhead_fields.gd")
	var modules = load("res://scripts/core/weapon_modules.gd")
	var s = root.get_node("Session")
	preload("res://scripts/training/training_session.gd").prepare()
	world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	world.ai_enabled = false
	s.settings.particles = true
	a = world.player
	var blades = {}
	var guns = {}
	for e in root.get_node("Catalog").entries:
		var t2 = "0079T2" in e.get("tags",[]) or "0083" in e.get("tags",[])
		for kit in e.kits:
			a.configure(s.default_config(e.id,kit.id))
			a.set_deployment_pending(false)
			a.entry_remaining = 0
			a.presentation_active = true
			a.visible = true
			a.broken_parts.clear()
			a.invulnerable = 0
			a.set_fog(false,1,true)
			for slot in a.model.main_slots+a.model.secondary_slots:
				var w = a.weapon_data(slot)
				var label = e.id+"/"+kit.id+" "+w.id
				if w.has("meleeCharge"):
					check({"RX_78_3":"EF_BeamSaber_AF_Charge","MS_06FZ":"ZN_HeatHawk_AF_Charge"}.get(e.id)==w.id,label+" unexpected charge mode")
					blades[w.id] = true
					verify_blade(slot,label)
				elif t2 and w.type!="melee" and not w.has("irradiation") and w.id!="none":
					# These modules bypass the projectile batch and render a field.
					var kind = modules.kind(w)
					if kind in ["sonar","scan","mine","chain"]:
						check(kind in modules.LAUNCHERS and fields.COLORS.has(kind) and w.delivery.get("radius",0)>0,label+" missing field effect")
						continue
					guns[w.id] = true
					if not w.has("visualFx"):
						check(false,label+" missing preset")
						continue
					var shot = batch.prepare_shot(w)
					check(shot.projectile.has("fxStyle"),label+" missing projectile profile")
					if w.type=="beam": check(batch.bolt_color(shot).a>0,label+" missing beam")
				if t2 and w.has("irradiation"): check(w.irradiation.ticks>0,label+" stream")
	check(blades.size()==2 and blades.has("EF_BeamSaber_AF_Charge") and blades.has("ZN_HeatHawk_AF_Charge"),"only G3 and Zaku II FZ have high output")
	print("T2 runtime guns ",guns.size()," high output ",blades.size()," failures ",failures)
	quit(int(failures!=0))
