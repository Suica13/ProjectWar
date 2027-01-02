extends SceneTree

# Editor-only data checks. Do not enable unfinished units for public matches.
const NON_GUN := ["Apsaras","Dodai2","FatUncleKai","FF_X7Bst_II","MedeaKai"]
var failures := 0
var units := 0
var kits := 0
var starts := 0
var forms := 0

func _initialize():
	call_deferred("run")

func check(ok, context):
	if not ok:
		failures += 1
		print("FAIL ",context)

func multiples(data: Dictionary, fields: Array, label: String):
	for k in fields:
		if data.has(k) and data[k] != null:
			check(is_zero_approx(fmod(float(data[k]),5.0)),label+" "+k+" "+str(data[k]))

func test_kit(a, model: Dictionary, tag: String):
	var u = model.unit
	check(u.wip and a.model.unit.id==u.id and a.model.kit==model.kit,tag+" configured")
	check(int(u.stats.hp)%500==0,tag+" HP")
	multiples(u.stats,["hp","cost"],tag)
	multiples(u.stats.adaptability,u.stats.adaptability.keys(),tag)
	for sprite in a.visual.sprites:
		check(a.visual.sprites[sprite].texture!=null,tag+" texture "+str(sprite))
	multiples(model,["kit_cost","cost"],tag)
	multiples(u,["boostCapacity"],tag)
	multiples(u.mobility,["moveSpeed","moveRotateSpeed","boostSpeed","boostRotateSpeed"],tag)
	multiples(u.duel,["dpMax","boostFuelUsePerSecond","boostFuelStartUse","dpRecoverySpeed"],tag)
	check(is_equal_approx(u.duel.boostRecoverSpeed * 7.5, float(u.boostCapacity)),tag+" normal recovery")
	check(is_equal_approx(u.duel.boostOverHeatRecoverSpeed * 5.0, float(u.boostCapacity)),tag+" overheat recovery")
	multiples(u.get("shield",{}),["hp"],tag)
	multiples(u.attackBonuses,u.attackBonuses.keys(),tag)
	for group in [u.defenses,u.get("shield",{}).get("defenses",{})]:
		for kind in group: multiples(group[kind],["flat","percent"],tag+" "+kind)
	if u.id not in NON_GUN: check(not model.main_slots.is_empty(),tag+" main slot")
	for index in model.main_slots+model.secondary_slots:
		var w = model.weapons[int(index)]
		var name := tag+" "+str(w.id)
		check(not w.get("disabled",false) and w.id!="none" and not w.get("binding_unavailable",false),name+" binding")
		multiples(w,["damage","damagePerShot","explosionDamage","explosionDp","explosionRadius","explosionInnerRadius","dpDamage"],name)
		multiples(w.get("nativePayload",{}),["DpDamage"],name)
		multiples(w.get("heat",{}),["perShot"],name)
		multiples(w.get("tuning",{}),["range","speed","minRange"],name)
		for k in ["damageComponents","explosionDamageComponents"]:
			var part: Dictionary = w.get(k,{})
			multiples(part,part.keys(),name)
		for k in w.get("damageProfile",{}):
			var profile: Dictionary=w.damageProfile[k]
			multiples(profile,["dp"],name)
			var components: Dictionary=profile.get("components",{})
			multiples(components,components.keys(),name)
		if str(w.get("clip","")) not in ["","<null>"]: check(model.animations.has(w.clip),name+" clip "+str(w.clip))
		var muzzle=w.get("muzzle",{})
		for mount in muzzle.get("mounts",[muzzle]):
			if mount.has("layer"):check(a.visual.sprites.has(mount.layer),name+" layer "+str(mount.layer))
			if mount.has("bone"):check(u.skeleton.has(mount.bone),name+" bone "+str(mount.bone))
		a.arsenal.reset()
		if index in model.main_slots:a.slot=int(index)
		else:a.secondary_slot=int(index)
		a.visual.weapon_slot=a.slot
		a.visual.update_pose(0)
		a.order_target=a.position+Vector2.RIGHT*1250
		a.facing=0
		var ok=a.arsenal.trigger(int(index))
		check(ok,name+" trigger")
		if ok:starts+=1
		if ok and w.get("combos",[]).is_empty() and not w.has("mortar"):
			check(a.visual.muzzle_position(index,0).is_finite(),name+" muzzle")

func run():
	create_timer(100).timeout.connect(func():quit(2))
	var c=root.get_node("Catalog")
	var s=root.get_node("Session")
	s.reset_formation()
	s.create_room()
	s.room.team_size=1
	s.room.enemies=1
	s.select_map("TRAINING")
	var world=load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.suspended=true
	var a=world.player
	var tree=load("res://scripts/core/technology.gd").data()
	for p in tree.projects:
		if p.era=="UC0079":
			for id in p.units:check(c.index.has(id),"missing "+id)
	check(c.index.RX_80PR_2.wip,"Cavalry stays WIP")
	for e in c.entries:
		if not e.get("wip",false) or not "0079T1" in e.tags:continue
		units+=1
		for v in c.definition(e.id).data.variants:
			var cfg={"unit":e.id,"kit":v.id}
			var m=c.model(cfg)
			a.configure(cfg)
			a.set_deployment_pending(false)
			a.presentation_active=true
			a.entry_remaining=0
			a.position=Vector2(1800,1400)
			a.visual.update_pose(0)
			kits+=1
			test_kit(a,m,e.id+"/"+v.id)
			if v.has("transformed"):
				var alt=c.model({"unit":e.id,"kit":v.id,"transformed":true})
				a.apply_runtime_model(alt)
				test_kit(a,alt,e.id+"/"+v.id+" deployed")
				forms+=1
			if e.id=="RX_80PR_2":
				var form=m.unit.abilities[0].form
				var hades=preload("res://scripts/core/unit_form.gd").apply(m,form)
				a.apply_runtime_model(hades)
				test_kit(a,hades,e.id+"/"+v.id+" HADES")
				check(not form.layers.is_empty(), "missing HADES layers")
				for layer in form.layers:
					check(a.visual.sprites.has(layer.name), "missing HADES sprite "+layer.name)
					check(ResourceLoader.exists(hades.unit.materials.textures[layer.texture]), "missing HADES art "+layer.texture)
				forms+=1
			if kits%12==0:await process_frame
	check(kits>0 and starts>0,"empty test")
	print("WIP T1 units=",units," kits=",kits," forms=",forms," triggers=",starts," failures=",failures)
	quit(1 if failures else 0)
