extends SceneTree

const Store = preload("res://scripts/core/authored_catalog.gd")
const Builder = preload("res://scripts/core/loadout_builder.gd")
var failures := 0

func _initialize():
	call_deferred("run")

func check(ok, what):
	if not ok:
		failures += 1
		push_error(what)

func run():
	var ui = load("res://scenes/developer/developer.tscn").instantiate()
	root.add_child(ui)
	while not ui.session.ready_catalog: await process_frame
	var session = root.get_node("Session")
	var editor = ui.session
	var rx = session.model(session.default_config("RX_78_2"))
	var hp = rx.unit.shield.hp
	check(hp > 0, "RX-78-2 shield reference")
	editor.load_unit("RX_78_3")
	ui.page = 1
	ui.selected_action = "shield"
	for i in editor.documents.RX_78_3.variants.size():
		editor.kit_index = i
		var v = editor.variant()
		editor.ensure_loadout(v)
		ui.render()
		await process_frame
		await process_frame
		var visual = ui.preview.visual
		var model = session.model(session.default_config("RX_78_3",v.id))
		var order := ["EF_BeamSaber_Double_AALDF","EF_RX_78_3_BR","EF_BeamSaber_AF_Charge"] if v.id=="kit_2" else ["EF_BeamSaber_Double_AALDF","EF_HypeBazooka_Double","EF_BeamJavelin_BF_B"]
		for selected in [visual.model,model]:
			check(selected.main_slots.map(func(slot):return selected.weapons[slot].id)==order,"editor and battle order "+v.id)
		print("G3 ",v.id," editor ",visual.model.unit.shield.hp," battle ",model.unit.shield.hp," RX-78-2 ",hp)
		check(visual.model.unit.shield.hp == hp and model.unit.shield.hp == hp, "editor and battle shield HP "+v.id)
		for unit in [visual.model.unit,model.unit]:
			check(unit.equipmentBoostSpeedPenalty==v.boostSpeedDelta-15 and unit.equipmentTurnSpeedPenalty==v.turnSpeedDelta-5, "shield and kit mobility stack once "+v.id)
		check(visual.sprites.has("Shield") and visual.sprites.Shield.visible, "shield in developer preview "+v.id)
		var shield = v.loadout.shields.get(v.loadout.default_shield,{})
		check(shield.get("art","").ends_with("EF_EarlyStandardTypeShield_Purple_B.png") and ResourceLoader.exists(shield.get("art","")), "G3 purple shield resource "+v.id)
		if "--capture" in OS.get_cmdline_user_args():
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("res://Tester/WeaponReturnAudit/shield-"+v.id+".png")
	var native = Store.read("res://data/units/RX_78_3.json").variants[0]
	editor.ensure_loadout(native)
	check(Builder.build(native,{}).unit.shield.hp == hp,"first edit preserves imported shield")
	native.loadout.default_shield = ""
	editor.ensure_loadout(native)
	var bare = Builder.build(native,{}).unit
	check(bare.shield.hp == 0 and bare.equipmentBoostSpeedPenalty==native.boostSpeedDelta and bare.equipmentTurnSpeedPenalty==native.turnSpeedDelta,"manual removal clears shield and its penalties")
	var covered := 0
	for entry in root.get_node("Catalog").entries:
		if not ("0079T2" in entry.tags or "0083" in entry.tags): continue
		var path = "res://data/units/"+entry.id+".json"
		for kit in Store.read(path).get("variants",[]):
			if kit.has("loadout") or kit.unit.get("shield",{}).get("hp",0)<=0: continue
			var before = Builder.build(kit,{}).unit
			editor.ensure_loadout(kit)
			var after = Builder.build(kit,{}).unit
			var count = func(u):return u.layers.filter(func(l):return l.get("visibleWhen",{}).get("shieldVisible",false)).size()
			var label = entry.id+"/"+kit.id
			check(before.shield.hp==after.shield.hp and count.call(before)==count.call(after),"native shield after import "+label)
			for unit in [before,after]:
				var hc=kit.loadout.default_shield=="EF_HCShield"
				check(unit.equipmentBoostSpeedPenalty==kit.get("boostSpeedDelta",0)+(-30 if hc else -15) and unit.equipmentTurnSpeedPenalty==kit.get("turnSpeedDelta",0)+(-15 if hc else -5),"imported shield mobility "+label)
			covered += 1
	print("Native shield kits checked ",covered)
	check(covered>=132,"shield conversion coverage")
	check(not editor.pending(),"previews do not dirty the documents")
	var shield_id := "EF_EarlyStandardTypeShield_Red_B"
	editor.load_unit("RGM_79")
	check(editor.preview_model().unit.shield.hp==8000,"GM uses level 1 shield")
	editor.change_shield(shield_id,"hp",8456)
	check(editor.pending() and editor.preview_model().unit.shield.hp==8456,"preview shared shield edit")
	editor.load_unit("RGM_79_Commander")
	check(editor.preview_model().unit.shield.hp==8456,"newly opened kit shares pending level 1 edit")
	var packed=preload("res://scripts/core/unit_resources.gd").pack({"default_shield":shield_id,"shields":{shield_id:editor.shield_preset(shield_id)}})
	check(packed.shields[shield_id]=={"$resource":"res://data/library/shields/"+shield_id+".json"},"unit saves only shield reference")
	editor.load_unit("RX_78_2")
	check(editor.preview_model().unit.shield.hp==12000,"level 2 shield is independent")
	editor.reset()
	editor.load_unit("RGM_79")
	check(not editor.pending() and editor.preview_model().unit.shield.hp==8000,"discarding restores shared preset")
	ui.queue_free()
	await process_frame
	print("G3 shield failures=",failures)
	quit(int(failures>0))
