extends "res://tests/map_editor_revision.gd"
const Lib=preload("res://scripts/map_editor/building_library.gd")
const NY="res://assets/maps/PVP_NY_1/"

func run():
	ui=load(SCENE).instantiate()
	root.add_child(ui)
	board=ui.board
	var doc=ui.doc
	for i in 6:await process_frame
	var first:Dictionary=doc.data.items.filter(func(o):return o.kind=="building")[0]
	ui.choose("select")
	board.selected=first
	ui.sync()
	ui.building_dialog()
	var form=ui.maker
	for i in 4:await process_frame
	await capture("maker")
	check(form.get_node("Center/Panel").get_global_rect().end.x<=ui.size.x and form.get_node("Center/Panel").get_global_rect().end.y<=ui.size.y,"panel fits")
	check(form.model.day==Doc.art(first) and form.buttons.day.icon==form.buttons.night.icon,"night fallback")
	form.pick_file("night")
	await process_frame
	check(form.chooser.visible and form.importing=="night","file dialog opens for night slot")
	form.chooser.hide()
	await process_frame
	var rect:Rect2=form.box
	var pos:Vector2=form.view.global_position+rect.position
	mouse(pos+rect.size*0.125,true)
	mouse(pos+rect.size*0.875,false)
	check(form.model.hit==[16,16,96,96],"draw collision box")
	form.change_field(160,"w")
	form.change_field(96,"h")
	check(form.model.hit==[20,12,120,72],"scaled collision")
	form.importing="day"
	form.import_file(NY+"warehouse.png")
	check(Lib.imported(form.model.day) and Lib.allowed(form.model.day),"import day")
	form.importing="night"
	form.import_file(NY+"telecom.png")
	var intact:String=form.model.night
	check(intact!=form.model.day and Lib.imported(intact),"import night")
	form.clear_slot("night")
	check(form.buttons.night.icon==form.buttons.day.icon,"clear independent night")
	form.import_file(NY+"telecom.png")
	form.importing="night_ruin"
	form.import_file(NY+"telecom-ruin.png")
	var debris:String=form.model.night_ruin
	check(Lib.imported(debris) and debris!=intact,"import night debris")
	form.importing="ruin"
	form.import_file(NY+"warehouse-ruin.png")
	var day_ruin:String=form.model.ruin
	check(Lib.imported(day_ruin) and day_ruin!=debris,"import day debris")
	form.import_file("res://project.godot")
	check(form.model.ruin==day_ruin,"bad file refused")
	form.title.text="夜间测试"
	form.apply(false)
	await process_frame
	var edited:String=first.asset
	check(edited in doc.data.templates and doc.picture(first,true)==day_ruin,"apply one")
	ui.history(false)
	check(not edited in doc.data.templates and not doc.dirty(),"undo template")
	ui.history(true)
	check(edited in doc.data.templates and ui.card_buttons.has(edited),"redo template and shelf")
	ui.place_asset(edited)
	stroke(Vector2(128,144),Vector2(128,144))
	check(doc.data.items.back().asset==edited and doc.dimensions(doc.data.items.back())==Vector2(160,96),"place custom building")
	ui.choose("select")
	ui.building_dialog()
	ui.maker.change_field(30500,"hp")
	ui.maker.apply(true)
	check(doc.data.items.filter(func(o):return o.get("hp")==30500).size()==2,"edit matching instances")
	ui.setting("time","night")
	check(doc.picture(doc.data.items.back())==intact and doc.picture(doc.data.items.back(),true)==debris,"switch both night variants")
	var draft:="maker_"+str(Time.get_ticks_usec())
	check(doc.save_as(draft)=="" and doc.open_draft(draft),"reopen with imports")
	ui.after_load()
	check(doc.picture(doc.data.items.back())==intact,"night after reload")
	var legacy=doc.data.duplicate(true)
	legacy.templates[edited].night="_editor_buildings/../other.png"
	check(not Doc.valid(legacy),"invalid path refused")
	ui.players=3
	await ui.launch()
	await process_frame
	check(is_instance_valid(ui.play),"night trial")
	if is_instance_valid(ui.play):
		var city=ui.play.battle.world.city
		var id:="draft-"+str(doc.data.items.back().id)
		var entry=city.building_sprites[id]
		check(entry.sprite.texture.get_image().get_data()==board.tex(intact).get_image().get_data(),"runtime night texture")
		check(entry.sprite.texture.get_size()*entry.sprite.scale==Vector2(400,240),"runtime non-square extent")
		city.apply_building_health(id,0)
		await physics_frame
		check(entry.sprite.texture.get_image().get_data()==board.tex(debris).get_image().get_data() and city.buildings[id].body.collision_layer==0,"runtime night destruction")
		ui.play.close()
		for i in 4:await process_frame
	doc.reset(Doc.SIZES[1],"河港演习",true)
	ui.after_load()
	ui.copy_building()
	var fields=ui.get_node("%Fields")
	var footer=fields.get_child(-1)
	footer.get_child(-1).pressed.emit()
	check(doc.data.templates.size()>0 and board.tool=="building","reuse from saved draft")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Doc.FOLDER.path_join(draft+".json")))
	ui.choose("select")
	board.inside=false
	board.zoom=1.5
	board.fitted=false
	board.offset=board.size*0.5-Vector2(1250,480)*board.zoom
	board.update_cursor()
	await process_frame
	await capture("bridge_detail")
	print("BUILDING FAILURES ",failures)
	quit(int(failures!=0))

