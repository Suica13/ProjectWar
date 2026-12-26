extends "res://tests/map_editor_revision.gd"

const Street=preload("res://scripts/maps/street_props.gd")
func run():
	var session=root.get_node("Session")
	for i in range(1,8):
		var pattern:=Street.HKFacade.layout(i)
		check(not pattern.panes.is_empty() and (not pattern.sign.has_area() or not pattern.letters.is_empty()),"glass and shop mask "+str(i))
		for pane in pattern.panes:
			if pattern.sign.intersects(pane):check(false,"overlapping sign on "+str(i))
	for kind in Street.Signs.RECTS:
		check(not Street.Signs.strokes(kind,false).is_empty() and not Street.Signs.strokes(kind,true).is_empty(),"original sign pair "+kind)
	ui=load(SCENE).instantiate()
	root.add_child(ui)
	board=ui.board
	var doc=ui.doc
	for i in 4:await process_frame
	ui.new_dialog()
	await capture("hk_choose")
	for id in ["NEWCITY_01","HK_NEWYEAR","HK_XMAS"]:
		var map=JSON.parse_string(FileAccess.get_file_as_string("res://data/maps/"+id+".json"))
		session.select_map(id)
		check(map.name.begins_with("[M]新都市") and session.map_catalog.any(func(row):return row.id==id and row.name==map.name),"map and catalog names "+id)
		check(session.city.id==id and session.room.capacity==18,"catalog and team size "+id)
		ui.choose_hk(id)
		for i in 4:await process_frame
		print("VALIDATION ",Bake.validate(doc))
		check(Bake.validate(doc)=="" and Doc.valid(doc.data),"valid "+id)
		check(doc.data.items.filter(func(o):return o.kind=="building").size()==87,"87 buildings")
		check(board.street.props.size()==map.decorations.size(),"prop count")
		var signs=board.street.props.filter(func(o):return o.kind in Street.Signs.RECTS)
		check(signs.size()==77 and signs.all(func(o):return o.has("host") and o in board.street.building_blocks[o.host].props),"signs use host destruction block")
		check(board.street.buildings.all(func(b):return b.windows and Street.HKFacade.family(b)>0),"all Hong Kong window layouts")
		if id=="NEWCITY_01":
			check(board.street.season=="" and not board.street.night.visible,"day lights off")
			await capture("hongkong")
			var total:int=doc.data.items.size()
			ui.choose("decor")
			board.prop="sign_gold"
			stroke(Vector2(1104,800),Vector2(1104,800))
			check(doc.data.items.size()==total+1 and doc.data.items.back().asset=="sign_gold","place original sign")
			ui.choose("select")
			stroke(Vector2(1104,800),Vector2(1152,800))
			check(doc.data.items.back().x==1152 and board.selected.get("asset")=="sign_gold","move sign")
			ui.update_field(board.selected,"color","d751af")
			check(board.street.props.back().get("color")=="d751af" and Doc.valid(doc.data),"custom neon colour")
			board.remove_selected()
			check(doc.data.items.size()==total and board.street.props.size()==536,"remove sign")
			ui.choose("tile")
			stroke(Vector2(240,240),Vector2(400,240))
			check(doc.data.hktiles[15*240+16]==60 and doc.dirty(),"legacy tile paint")
			ui.history(false)
			ui.get_node("Interface").hide()
			var ordinary=load("res://scripts/map_editor/playtest.gd").new()
			ui.add_child(ordinary)
			map.timeOfDay="night"
			map.timeMode="fixed"
			map.weather="clear"
			ordinary.begin(map,18)
			ordinary.layer.hide()
			ordinary.battle.world.ai_enabled=false
			for i in 65:await physics_frame
			check(ordinary.battle.world.actors.size()==36 and ordinary.battle.world.elapsed>0,"ordinary 18v18")
			check(ordinary.battle.world.city.street.season=="","no Christmas in regular")
			var player=ordinary.battle.world.player
			player.position=Vector2(4840,3590)
			for i in 45:await physics_frame
			check(ordinary.battle.world.city.street.darkness>0.95,"ordinary after dark")
			await capture("hk_night")
			player.position=Vector2(3900,1080)
			for i in 48:await physics_frame
			await capture("hk_harbour")
			var street_lights=ordinary.battle.world.city.street
			var host=street_lights.buildings.filter(func(b):return b.x==3560 and b.y==840)[0]
			ordinary.battle.world.city.apply_building_health(host.buildingId,0)
			await physics_frame
			await capture("hk_ruin")
			await ordinary.close()
			ui.get_node("Interface").show()
			continue
		if id=="HK_NEWYEAR":
			check(board.street.season=="newyear" and board.street.night.visible and doc.data.weather=="clear","new year lighting")
			check(board.street.props.size()==536 and not board.street.props.any(func(o):return o.kind=="fir"),"no Christmas trees")
			board.fitted=false
			board.zoom=1.6
			board.offset=board.size/2-Vector2(4700,2860)/2.5*board.zoom
			board.update_cursor()
			await process_frame
			await capture("hk_newyear")
			board.fit()
			ui.players=3
			await ui.launch()
			check(is_instance_valid(ui.play),"new year editor trial")
			if is_instance_valid(ui.play):
				var game=ui.play.battle
				for i in 76:await physics_frame
				check(game.weather==0 and game.world.city.street.season=="newyear" and game.world.city.street.darkness>0.95,"editor new year clear night")
				await ui.play.close()
				await process_frame
			ui.get_node("Interface").hide()
			var party=load("res://scripts/map_editor/playtest.gd").new()
			ui.add_child(party)
			party.begin(map,3)
			for i in 95:await physics_frame
			var town=party.battle.world.city
			check(party.battle.weather==0 and town.street.season=="newyear" and town.street.darkness>0.95,"playable new year")
			check(town.street.find_children("*","PointLight2D",true,false).is_empty(),"no realtime street lights")
			await capture("hk_newyear_play")
			await party.close()
			ui.get_node("Interface").show()
			continue
		check(board.street.season=="christmas" and board.street.night.visible,"Christmas enabled")
		await capture("christmas")
		board.fitted=false
		board.zoom=2.0
		board.offset=board.size/2-Vector2(4700,2860)/2.5*board.zoom
		board.update_cursor()
		await process_frame
		await capture("hk_festive")
		board.fit()
		var saved:="hk_test_"+str(Time.get_ticks_usec())
		check(doc.save_as(saved)=="" and doc.open_draft(saved),"save & reload")
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Doc.FOLDER.path_join(saved+".json")))
		doc.data.title=map.name
		ui.after_load()
		ui.choose("decor")
		board.prop="light"
		stroke(Vector2(1100,800),Vector2(1100,800))
		check(doc.data.items.back().asset=="light" and Doc.valid(doc.data),"place a light")
		ui.history(false)
		board.selected=doc.data.items.filter(func(o):return o.get("asset")=="custom_hk5")[0]
		ui.choose("select")
		ui.building_dialog()
		var form=ui.maker
		await process_frame
		form.tabs.button_pressed=true
		form.point_light(Vector2(0.25,0.8))
		check(form.model.lighting[0].u==0.25,"set window light")
		for i in 3:await process_frame
		await capture("hk_lights")
		form.close()
		ui.players=3
		await ui.launch()
		check(is_instance_valid(ui.play),"editor trial entry")
		if is_instance_valid(ui.play):
			check(ui.play.battle.weather==2 and ui.play.battle.world.city.street.season=="christmas","editor snow and holiday")
			await ui.play.close()
			await process_frame
		ui.get_node("Interface").hide()
		var trial=load("res://scripts/map_editor/playtest.gd").new()
		ui.add_child(trial)
		trial.begin(map,3)
		var battle=trial.battle
		var world=battle.world
		var street=world.city.street
		for i in 95:await physics_frame
		check(world.elapsed>0 and world.actors.size()==6 and not battle.deploying,"actual map 3v3")
		check(battle.weather==2 and street.darkness>0.95 and street.find_children("*","PointLight2D",true,false).is_empty(),"constant snow lighting")
		check(street.props.size()==542 and world.city.building_sprites.size()==93,"all map fixtures")
		await capture("hk_play")
		var sign=street.props.filter(func(o):return o.has("host"))[0]
		var target=street.buildings.filter(func(b):return b.buildingId==sign.host)[0]
		var repainted:=[]
		var affected=street.building_blocks[target.buildingId].lit
		for region in street.blocks.values():
			region.lit.draw.connect(func():repainted.append(region.lit))
		world.city.apply_building_health(target.buildingId,0)
		await physics_frame
		await RenderingServer.frame_post_draw
		check(street.dead.has(target.buildingId) and repainted==[affected],"destruction extinguishes only local block")
		map.holidays=[]
		street.configure(map)
		check(street.season=="" and street.props.size()==536,"map opt-out")
		await trial.close()
	print("HK FAILURES ",failures)
	quit(int(failures>0))

