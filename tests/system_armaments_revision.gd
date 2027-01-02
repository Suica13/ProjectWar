extends SceneTree

const DUAL := "EF_BeamSaber_Double_AALDF"
const HEAT := "ZN_HeatSword_Double_DBDF"
var failures := 0
var checks := 0

func _initialize(): call_deferred("run")

func check(ok: bool, label: String):
	checks += 1
	if not ok:
		print("FAIL ",label)
		failures += 1

func held_blades(a) -> Array:
	a.visual.weapon_slot = a.slot
	a.visual.pose_valid = false
	a.visual.update_pose(0.1)
	var held := []
	for key in a.visual.sprites:
		if ("BeamSaber" in key or "HeatSword" in key) and a.visual.sprites[key].visible:
			held.append(key)
	return held

func run():
	var session = root.get_node("Session")
	var catalog = root.get_node("Catalog")
	preload("res://scripts/training/training_session.gd").prepare()
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	world.ai_enabled = false
	var a = world.player
	var cases := 0
	for entry in catalog.entries:
		if entry.get("wip",false): continue
		for kit in entry.kits:
			var cfg = session.default_config(entry.id,kit.id)
			var normal = catalog.model(cfg)
			if normal.unit.get("wip",false) or not normal.unit.get("abilities",[]).any(func(s):return s.id in ["EXAM","HADES"]): continue
			cases += 1
			var label = entry.id+"/"+kit.id
			var heat: bool = entry.id == "MS_08TX_Kai"
			a.configure(cfg)
			a.set_deployment_pending(false)
			a.entry_remaining = 0
			a.presentation_active = true
			a.visible = true
			a.slot = normal.main_slots[0]
			var original = a.weapon_ids[a.slot]
			var idle = held_blades(a)
			a.order_system = true
			for frame in 65: a.abilities.step(1.0/60)
			a.order_system = false
			check(not a.abilities.active.is_empty(),label+" activation")
			var weapon = a.weapon_data(a.model.main_slots[0])
			var expected = {"RX_79_BD_2":"EF_BeamSaber_Double_BBLDF","RX_79_BD_2_NMBS":"EF_BeamSaber_Double_BBLDF","RX_79_BD_3":"EF_BeamSaber_BF_B"}.get(entry.id,HEAT if heat else DUAL)
			check(weapon.id == expected,label+" system weapon "+weapon.id)
			check(a.slot == a.model.main_slots[0],label+" switched from drawn saber")
			for hit in weapon.combos:
				check(a.model.animations.has(hit.clip),label+" animation "+hit.clip)
			var drawn = held_blades(a)
			print(label," ",original," ",idle," -> ",weapon.id," ",drawn)
			check(drawn.size()==(1 if expected=="EF_BeamSaber_BF_B" else 2),label+" equipped blade count")
			if heat:
				for form in ["EXAM","normal"]:
					var de = a.model.main_slots[2]
					a.slot = de
					check(a.weapon_ids[de]=="ZN_HeatSword_Double_DE",form+" dual DE slot")
					check(held_blades(a)==drawn,form+" DE shares both unsheathed swords")
					for hit in a.weapon_data(de).combos:
						check(a.model.animations.has(hit.clip),form+" DE animation "+hit.clip)
					a.slot = a.model.main_slots[0]
					if form=="EXAM": a.abilities.finish_system()
			else:
				a.abilities.finish_system()
			check(a.weapon_ids[a.slot]==original,label+" restored melee slot")
			check(held_blades(a)==idle,label+" restored normal layers")
	check(cases>=9,"missing release kits")
	print("SYSTEM ARMAMENTS ",cases," kits ",checks," checks, ",failures," failures")
	quit(int(failures>0))
