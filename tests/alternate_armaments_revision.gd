extends SceneTree

const Rules = preload("res://scripts/core/launcher_rules.gd")
const Builder = preload("res://scripts/core/loadout_builder.gd")
const Forms = preload("res://scripts/core/unit_form.gd")
const Store = preload("res://scripts/core/authored_catalog.gd")
var failures := 0
var checks := 0

func _initialize(): call_deferred("run")

func check(ok: bool, label: String):
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func run():
	var ui = load("res://scenes/developer/developer.tscn").instantiate()
	root.add_child(ui)
	while not ui.session.ready_catalog: await process_frame
	var editor = ui.session
	ui.page = 1
	var picker = ui.get_node("Margin/Layout/Body/Left/Form")
	for id in ["MS_06V", "YMT_05", "RTX_440", "RX_79_BD_1", "RX_80PR"]:
		editor.load_unit(id)
		var base = editor.base_variant()
		var normal_hp = base.unit.stats.hp
		var normal_slots = base.main_slots.duplicate()
		check(picker.visible and picker.item_count == 2, id+" has second form")
		if picker.item_count < 2: continue
		picker.item_selected.emit(1)
		var form = editor.variant()
		var before = form.main_slots[0]
		var other = form.secondary_slots[0]
		check(editor.preview_model().main_slots[0]==before, id+" preview")
		form.unit.stats.hp = normal_hp+750
		editor.touch_unit()
		var menu = ui.right.find_child("Swap",true,false).get_popup()
		var swapped := false
		for i in menu.item_count:
			if menu.get_item_metadata(i)==["default_secondary",0]:
				menu.index_pressed.emit(i)
				swapped = true
				break
		check(swapped and form.main_slots[0]==other and form.secondary_slots[0]==before, id+" swap via editor")
		check(not editor.swap_slots("default_main",99,"default_main",0),id+" empty slot rejected")
		var alt = Builder.build(base,{"transformed":true}) if base.has("transformed") else Forms.apply(Builder.build(base,{}),base.unit.abilities[0].form)
		check(alt.main_slots[0]==other and alt.secondary_slots[0]==before and alt.unit.stats.hp==normal_hp+750,id+" applied by battle")
		picker.item_selected.emit(0)
		check(editor.variant().main_slots==normal_slots and editor.variant().unit.stats.hp==normal_hp,id+" unchanged base")
		picker.item_selected.emit(1)
		check(editor.variant().main_slots[0]==other and editor.variant().unit.stats.hp==normal_hp+750,id+" reselect")
		var doc = editor.documents[id]
		var errors = Store.validate(doc)
		check(errors.is_empty(),id+" validation "+str(errors))
		if OS.get_environment("PW_EXPORT_FORM_TEST")=="1":
			var f=FileAccess.open("user://form-test-"+id+".json",FileAccess.WRITE)
			f.store_string(JSON.stringify(doc,"",false,true))
			f.close()
	editor.load_unit("RGM_79SC")
	check(not picker.visible and editor.active_form.is_empty(),"regular kit resets form")
	for variant in editor.documents.RGM_79SC.variants:
		var w = variant.weapons[variant.main_slots[0]]
		check(w.id=="Common_ArmBeamSaber_AF" and w.combos.map(func(c):return c.clip)==["Common_Melee_A","Common_Melee_F"],"arm combo "+variant.id)
		var blade = variant.unit.layers.filter(func(l):return l.name=="Common_ArmBeamSaber_AF")
		check(blade.size()==1 and blade[0].offset.y==17 and blade[0].frame==1,"pink wrist mount "+variant.id)
	for old in ["ZN_TwinBeamSword_AF_A","ZN_HeatSword_BF_B"]:
		check(not editor.weapon_templates.has(old),old+" no duplicate")
	for id in ["MS_14A","MS_14C"]:
		editor.load_unit(id)
		var variants = editor.documents[id].variants
		var exercised := 0
		for n in variants.size():
			editor.kit_index=n
			editor.select_form("")
			var base=editor.variant()
			var index=base.main_slots.find_custom(func(slot):return base.weapons[int(slot)].id=="ZN_TwinBeamSword_A")
			if index<0:continue
			exercised+=1
			editor.slot_context={"defaults":"default_main","index":index}
			editor.slot_selected={"ZN_TwinBeamSword_AF":true}
			editor.apply_slot()
			var model=editor.preview_model()
			var visible=model.unit.layers.filter(func(l):return not l.get("hidden",false) and "ZN_TwinBeamSword_AF" in l.get("equipmentOwners",[]))
			check(model.weapons[model.main_slots[index]].id=="ZN_TwinBeamSword_AF" and visible.size()==1 and model.animations.has("Common_Melee_F"),id+" switching A to AF on "+base.id)
		check(exercised>0,id+" exercised A to AF equipment change")
	editor.load_unit("RX_80PR")
	picker.item_selected.emit(1)
	var standard_count=editor.base_variant().weapons.size()
	# Restore the main/sub swap from the form selector test above.
	if editor.variant().weapons[editor.variant().main_slots[0]].id!="EF_BeamSaber_Double_AALDF":
		check(editor.swap_slots("default_main",0,"default_secondary",0),"restore form slots")
	editor.slot_context={"defaults":"default_main","index":1}
	editor.slot_selected={"ZN_MS_14JG_BMG_Sniper":true}
	editor.apply_slot()
	picker.item_selected.emit(0)
	check(editor.variant().weapons.size()==standard_count,"system weapon stays out of base")
	picker.item_selected.emit(1)
	var modified=editor.preview_model()
	check(modified.weapons[modified.main_slots[1]].id=="ZN_MS_14JG_BMG_Sniper","system weapon replacement persists")
	check(modified.weapons[modified.main_slots[0]].id=="EF_BeamSaber_Double_AALDF","HADES keeps the dual sabers when editing the rifle")
	if OS.get_environment("PW_EXPORT_FORM_TEST")=="1":
		var path = "user://form-test-saved.json"
		check(Store.save(path,editor.documents.RX_80PR)==OK,"save alternate loadout")
		var saved = Store.read(path)
		var kit = saved.variants[editor.kit_index]
		var skill = kit.unit.abilities.filter(func(s):return s.id=="HADES")[0]
		var after = Builder.build(Forms.apply(kit,skill.form),{})
		check(kit.weapons.size()==standard_count and kit.weapons[kit.main_slots[1]].id!="ZN_MS_14JG_BMG_Sniper","normal armament unchanged after save")
		check(after.weapons[after.main_slots[1]].id=="ZN_MS_14JG_BMG_Sniper" and after.weapons[after.main_slots[0]].id=="EF_BeamSaber_Double_AALDF","reopen distinct system weapons")
		check(after.unit.layers.any(func(l):return not l.get("hidden",false) and "EF_BeamSaber_Double_AALDF" in l.get("equipmentOwners",[])),"reopen active dual blade visuals")
		var out=FileAccess.open("user://form-test-RX_80PR.json",FileAccess.WRITE)
		out.store_string(JSON.stringify(editor.documents.RX_80PR,"",false,true))
		out.close()
	var missile = "ZN_MS_06K_BigGun"
	var original = editor.weapon(missile)
	var seconds = editor.effective_lifetime(original)
	check(is_equal_approx(seconds,1.875),"explicit missile lifetime")
	editor.change_bullet(missile,"revision_missile",["tuning","lifetime"],seconds)
	check(is_equal_approx(editor.effective_lifetime(editor.weapon(missile)),seconds),"no compounded lifetime")
	ui.queue_free()
	await process_frame
	var session = root.get_node("Session")
	preload("res://scripts/training/training_session.gd").prepare()
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	world.ai_enabled = false
	var a = world.player
	for id in ["MS_14JG","MS_14JG_MsgCustom","RX_78_3"]:
		a.configure(session.default_config(id,"kit_0" if id=="RX_78_3" else "standard"))
		a.set_deployment_pending(false)
		a.entry_remaining=0
		a.presentation_active=true
		a.visible=true
		if id=="RX_78_3":break
		for name in ["ZN_MS_14JG_BMG","ZN_MS_14JG_BMG_Sniper"]:
			var index = a.weapon_ids.find(name)
			check(index in a.model.main_slots,id+" equipped "+name)
			if index<0:continue
			a.slot=index
			a.visual.weapon_slot=index
			a.visual.update_pose(0.2)
			var expected = name.ends_with("_Sniper")
			check((Rules.kind(a.model.weapons[index])=="sniper")==expected,id+" scope "+name)
			check(a.visual.sprites.ZN_MS_14JG_BMG.visible and not a.visual.sprites.ZN_MS_14JG_BMG_NotUsing.visible,id+" one held gun "+name)
			check(a.model.weapons[index].get("volley",{}).get("count",1)==(1 if expected else 5),id+" volley "+name)
	var slot = a.slot
	var before_count = world.projectiles.size()
	var bazooka = a.model.weapons[slot]
	check(bazooka.id=="EF_HypeBazooka_Double" and a.ammo[slot]==10 and a.arsenal.reserves[slot]==20,"dual launcher ammo")
	var normal = root.get_node("Catalog").model({"unit":"RGM_79SC","kit":"kit_2"})
	var standard = normal.weapons.filter(func(w):return w.id=="EF_HypeBazooka")[0]
	check(bazooka.damagePerShot==standard.damagePerShot*0.75,"effective single-round damage")
	for field in ["direct","area"]:
		check(bazooka.damageProfile[field].components.shell==standard.damageProfile[field].components.shell*0.75,"dual damage "+field)
	a.order_fire=true
	a.order_aim=Vector2.RIGHT
	for i in 220:
		a.arsenal.step(1.0/60)
		a.visual.update_pose(1.0/60)
	check(a.ammo[slot]==8 and world.projectiles.size()==before_count+2,"held trigger launches two rounds, ammo="+str(a.ammo[slot]))
	if world.projectiles.size()==before_count+2:
		check(world.projectiles[before_count].position.distance_to(world.projectiles[before_count+1].position)>10,"two separate muzzles")
	print("Alternate armaments ",checks," checks, ",failures," failures")
	quit(1 if failures else 0)
