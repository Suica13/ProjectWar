extends SceneTree
const Rules = preload("res://scripts/network/unit_paints.gd")
var failures := 0
var editor
func _initialize(): call_deferred("_run")
func check(ok,message):
	if not ok:
		failures+=1
		push_error(message)
func settle():
	for i in 5: await process_frame
func _run():
	var session = root.get_node("Session")
	session.save_path = "user://paint_test_profile.json"
	editor = load("res://scripts/ui/paint_editor.gd").new()
	editor.config = session.default_config("RGM_79")
	editor.config.paint_scheme = "none"
	editor.palette_file = "user://paint_test_swatches_%d.json"%Time.get_ticks_usec()
	session.hangar_units = [editor.config.duplicate(true),session.default_config("RGM_79F")]
	editor.hangar_index = 0
	root.add_child(editor)
	await settle()
	var d = editor.draft
	check(not d.parts.any(func(p):return str(p.name).to_lower().begins_with("armory_")),"armory templates in parts")
	var sabers = d.parts.filter(func(p):return p.path.get_file()=="EF_BeamSaber.png")
	check(sabers.size()==1 and sabers[0].name=="EF_BeamSaber_A","one regular beam saber")
	check(d.parts.any(func(p):return p.name=="Body_BeamSaberL"),"body saber missing")
	var view = editor.preview
	var body = d.parts.find_custom(func(p):return p.name=="Body")
	var weapon = d.parts.find_custom(func(p):return p.name=="EF_BeamSaber_A")
	var body_box = editor.part_buttons[body].get_parent().get_parent()
	var weapon_box = editor.part_buttons[weapon].get_parent().get_parent()
	check(body_box!=weapon_box and body_box.get_child(0).text=="单位本体" and weapon_box.get_child(0).text=="武器","part frames")
	var defaults = editor.palette_colors.duplicate()
	editor._palette_slot(1)
	check(editor.palette_colors.is_empty(),"empty alternate palette")
	editor._palette_slot(0)
	check(defaults.size()==20 and editor.palette_colors==defaults,"default palette survives switching")
	editor._select(body)
	check(not view.contours.is_empty(),"selected part outline")
	check(not d.ramp(["000000","999999"],"999999",Color.WHITE).is_empty(),"shade ramp")
	var alt = load("res://scripts/ui/paint_draft.gd").new()
	alt.collect("RX_79_G")
	for weapon_id in ["EF_GroundTypeBazooka","EF_100mmMG","EF_180mmCannon","EF_GroundTypeMissileLauncher"]:
		var entries = alt.parts.filter(func(p):return p.path.get_file()==weapon_id+".png")
		var has_stowed = weapon_id!="EF_GroundTypeMissileLauncher"
		check(entries.size()==(2 if has_stowed else 1) and entries[0].name==weapon_id,"deduplicate within each pose for "+weapon_id)
		if has_stowed:
			check(entries.size()==2 and entries[1].name==weapon_id+"_NotUsing" and entries[1].variant=="收纳","retain stowed "+weapon_id)
	var bazooka = alt.parts.filter(func(p):return p.name=="EF_GroundTypeBazooka")[0]
	var stowed = alt.parts.filter(func(p):return p.name=="EF_GroundTypeBazooka_NotUsing")[0]
	var alias = Rules.part_key(bazooka.path,"EF_GroundTypeBazooka_EF_GroundTypeBazooka_NotUsing")
	var source = alt.groups(bazooka.key,false,55)[0][0]
	alt.maps = alt.decode("RX_79_G",{"unit":"RX_79_G","parts":{alias:{source:"123456"}}})
	check(alt.maps.has(alias) and not alt.maps.has(bazooka.key),"old weapon layer retained")
	alt.begin()
	alt.edit(bazooka.members,{source:"ABCDEF"})
	alt.commit()
	check(bazooka.members.size()==2 and bazooka.members.keys().all(func(k):return alt.maps[k][source]=="ABCDEF") and alt.maps[alias][source]=="123456","held edits leave stowed aliases alone")
	alt.begin()
	alt.edit(stowed.members,{source:"456789"})
	alt.commit()
	check(stowed.members.size()==2 and stowed.members.keys().all(func(k):return alt.maps[k][source]=="456789") and alt.maps[bazooka.key][source]=="ABCDEF","stowed edits leave held aliases alone")
	alt.step(false)
	check(alt.maps[alias][source]=="123456" and alt.maps[bazooka.key][source]=="ABCDEF","independent stowed undo")
	alt.step(false)
	check(alt.maps.size()==1 and alt.maps[alias][source]=="123456","weapon alias undo")
	alt = load("res://scripts/ui/paint_draft.gd").new()
	alt.collect("RX_78XX")
	check(alt.parts.any(func(p):return p.path.ends_with("RX_78XX_LegR_2.png") and not Rules.source_for("RX_78XX",p.key).is_empty()),"alternate texture missing")
	alt = load("res://scripts/ui/paint_draft.gd").new()
	alt.collect("YMT_05")
	check(alt.parts.any(func(p):return p.variant=="变形"),"transformed art missing")
	await settle()
	var key = d.parts[body].key
	d.colors[key]["000000"] = true
	d.edit({key:true},{"000000":"ffffff"})
	check(d.maps.is_empty() and not d.groups(key,false,55).has(["000000"]),"pure black preserved")
	d.colors[key].erase("000000")
	var sprite = view.visual.sprites.Body
	var hit := {}
	var point := Vector2.ZERO
	for hex in d.colors[key]:
		var color := Color(hex)
		if color.r-color.g<0.2: continue
		for xy in Rules.pixels[key][hex]:
			point = sprite.to_global(sprite.get_rect().position+Vector2(xy)+Vector2.ONE*0.5)
			hit = view.hit(point)
			if hit.get("key")==key:break
		if hit.get("key")==key:break
	print("BODY ",hit," groups ",d.groups(key,true,55)," parts ",d.parts.size())
	check(hit.get("key")==key,"body hit")
	editor._pick_chip(15)
	for pressed in [true,false]:
		var click := InputEventMouseButton.new()
		click.position = view.global_position+point
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = pressed
		root.push_input(click,true)
	check(d.maps.is_empty() and not editor.tabs["替换"].disabled,"pick waits for confirmation")
	editor.tabs["替换"].pressed.emit()
	check(d.maps.size()==1 and d.maps.has(key) and d.undo.size()==1,"part isolation")
	var original_image := Rules.original(key)
	var result_image := Rules.render(key,d.maps[key])
	for y in original_image.get_height():
		for x in original_image.get_width():
			check(original_image.get_pixel(x,y).a==result_image.get_pixel(x,y).a,"source alpha")
	var synthetic := {"800328":"518de6","518de6":"fffefe"}
	check(Rules.render(key,synthetic).get_pixelv(Rules.pixels[key]["800328"][0]).to_html(false)=="518de6","non-cascading source")
	var doc = editor._document()
	editor._compare(true)
	editor._compare(false)
	check(editor._document()==doc,"compare changed document")
	editor._step(false)
	check(d.maps.is_empty(),"undo")
	editor._step(true)
	check(doc==editor._document(),"redo")
	editor._apply(doc)
	check(editor._document()==doc,"roundtrip")
	await settle()
	var shield = d.parts.filter(func(p):return p.name=="Shield")[0]
	var red = d.maps[key].keys().filter(func(h):return d.colors[shield.key].has(h))
	print("SHARED RED ",red)
	check(not red.is_empty(),"fixture must share a red source")
	check(d.maps[key].values().size()>=3 and d.maps[key][hit.hex]=="518de6","group anchor")
	var other = load("res://scripts/ui/unit_preview.gd").new()
	other.config = editor.config.duplicate()
	root.add_child(other)
	check(other.visual.sprites.Body.texture!=sprite.texture,"instance isolation")
	other.queue_free()
	editor._select(-1)
	var shared = red[0]
	editor._picked("Body",key,shared)
	editor._target(Color("123456"))
	editor.tabs["替换"].pressed.emit()
	check(editor.selected_scope=="unit" and d.maps[key][shared]=="123456" and not d.maps.has(shield.key),"body group isolation")
	editor._picked("Shield",shield.path,shared)
	editor._target(Color("abcdef"))
	editor.tabs["替换"].pressed.emit()
	check(editor.whole and editor.selected_scope=="weapon" and d.maps[shield.key][shared]=="abcdef" and d.maps[key][shared]=="123456","weapon group isolation")
	editor._mode("单色")
	var matches = editor.rows.filter(func(r):return r.group==[shared])
	check(matches.size()==2 and matches[0].scope!=matches[1].scope,"separate single color rows")
	check(editor.swatches.unit[shared][0].color.to_html(false)=="123456" and editor.swatches.weapon[shared][0].color.to_html(false)=="abcdef","independent swatches")
	matches.filter(func(r):return r.scope=="weapon")[0].button.pressed.emit()
	editor._restore()
	check(not d.maps.get(shield.key,{}).has(shared) and d.maps[key][shared]=="123456","weapon restore isolation")
	for i in 3: editor._step(false)
	check(editor._document()==doc,"batch undo")
	editor._target(Color("518de6"))
	editor._select(body)
	editor._mode("单色")
	editor._set_tool("选择")
	var high = "dc495e"
	var high_row = editor.rows.filter(func(r):return high in r.group)[0]
	high_row.button.pressed.emit()
	editor._target(Color("123456"))
	editor.tabs["替换"].pressed.emit()
	check(d.maps[key][high]=="123456" and d.maps[key][hit.hex]=="518de6" and d.redo.is_empty(),"single and redo branch")
	editor._mode("色组")
	var row = editor.rows.filter(func(r):return r.group.size()>1 and high in r.group)[0]
	row.line.get_child(0).pressed.emit()
	check(row.children.back().visible,"expand")
	editor.rows.filter(func(r):return r.group==[high])[0].button.pressed.emit()
	editor._target(Color("abcdef"))
	editor.tabs["替换"].pressed.emit()
	editor._mode("单色")
	check(d.maps[key][high]=="abcdef","expanded highlight")
	var scheme_id := str(Time.get_ticks_usec()).sha256_text().left(16)
	var scheme_path := Rules.scheme_path("RGM_79",scheme_id)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://paint_presets/"))
	editor.current_scheme = scheme_id
	editor.save_button.pressed.emit()
	check(FileAccess.file_exists(scheme_path) and d.saved==d.maps and session.hangar_units[0].paint_scheme==scheme_id,"save and assign")
	editor._apply({})
	editor._load(scheme_path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(scheme_path))
	editor.current_scheme = "none"
	check(d.maps[key][high]=="abcdef","persisted highlight")
	var feet = d.parts.filter(func(p):return p.name in ["LeftFoot","RightFoot"])
	var foot = feet[0]
	var original = d.colors[foot.key].keys()[0]
	var legacy = {"version":2,"unit":"RGM_79","parts":{foot.path:{original:"123456"}}}
	editor._apply(legacy)
	check(d.maps.size()==2,"legacy shared texture")
	editor._select(d.parts.find(foot))
	editor._change({original:"654321"})
	editor._apply(editor._document())
	check(d.maps[foot.key][original]=="654321" and d.maps[feet[1].key][original]=="123456","independent shared texture")
	editor._apply(doc)
	editor._select(body)
	editor._set_tool("吸管")
	point = view.size/2+(point-view.size/2)*1.5
	view.zoom_to(1.5)
	editor._terrain("space")
	check(view.visual.position.is_equal_approx(view.size/2),"fixed zoom center")
	view.begin(point)
	view.finish(point)
	check(editor.mix.to_html(false)=="518de6" and editor._document()==doc,"zoom terrain eyedropper")
	editor._eye(body)
	check(view.hit(point).get("key")!=key,"hidden layer")
	editor._eye(body)
	editor._set_tool("选择")
	editor._target(Color("88aabb"))
	view.begin(point)
	view.motion(point+Vector2(28,0))
	view.finish(point)
	view.begin(Vector2.ZERO)
	view.finish(Vector2.ZERO)
	check(editor._document()==doc and view.visual.position.is_equal_approx(view.size/2),"drag and background")
	for i in [0,1,1,0]:
		var e := InputEventScreenTouch.new()
		e.index = i
		e.pressed = not view.fingers.has(i)
		e.position = point+Vector2(i*40,0)
		view._gui_input(e)
	check(editor._document()==doc,"pinch cancellation")
	editor._terrain("ground")
	view.reset_view()
	editor._mode("色组")
	editor._set_tool("选择")
	editor._pick_chip(15)
	editor._picked("Body",key,"9d1834")
	editor.tabs["替换"].pressed.emit()
	view.clear_flash()
	await settle()

	for resolution in [Vector2i(1920,1080),Vector2i(1280,720),Vector2i(844,390)]:
		root.size = resolution
		await settle()
		print(resolution," editor ",editor.size," view ",view.size," strip ",editor.strip.size," list ",editor.color_scroll.size)
		for action in editor.palette_save.get_parent().get_children():
			check(action.size.x>=56 and action.size.y>=56 and editor.get_global_rect().encloses(action.get_global_rect()),"palette action hit area")
		check(editor.palette_save.size.x>=88 and editor.strip.size.x>=480,"palette width")
		for control in [editor.save_button,editor.palette_menu,editor.palette_save,editor.strip,editor.restore]:
			check(editor.get_global_rect().encloses(control.get_global_rect()),"cropped control")
		if DisplayServer.get_name()!="headless":
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("res://artifacts/paint-%dx%d.png"%[resolution.x,resolution.y])
	editor._set_tool("选择")
	editor._pick_chip(14)
	var before_strip = editor._document()
	for i in 12: editor._add_palette_color()
	await settle()
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.position = editor.strip.global_position+Vector2(30,25)
	press.pressed = true
	root.push_input(press,true)
	var move := InputEventMouseMotion.new()
	move.position = press.position+Vector2(100,0)
	move.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(move,true)
	press.pressed = false
	press.position = move.position
	root.push_input(press,true)
	await settle()
	check(editor._document()==before_strip,"strip drag does not paint")
	editor.palette_colors = editor.saved_palette.duplicate()
	editor._build_palette()
	var guarded := [false]
	editor._guard(func(): guarded[0]=true)
	check(editor.leave.visible and not guarded[0],"unsaved gate")
	editor.leave.hide()
	editor._continue(false)
	check(guarded[0] and d.maps==d.saved,"discard")
	editor._add_palette_color()
	editor._save_palette()
	editor._remove_palette_color()
	editor._load_palette()
	editor._palette_slot(2)
	editor._palette_slot(0)
	check(editor.palette_colors.size()==21,"palette roundtrip")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(editor.palette_file))
	editor._kit_selected(1)
	check(editor.preview.visual.model.kit==editor.kit_ids[1],"kit change")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(session.save_path))
	var previous_save_path: String = session.save_path
	session.save_path = "user://paint_scheme_management_smoke.json"
	session.reset_formation()
	session.hangar_units = [session.default_config("RGM_79")]
	session.formation[0] = session.hangar_units[0].duplicate(true)
	session.formation[0].hangar_index = 0
	session.formation_presets.clear()
	session.active_formation = "default"
	editor.hangar_index = 0
	editor._show_schemes()
	editor._new_scheme()
	editor.scheme_name_input.text = "Managed paint"
	editor.scheme_name_dialog.hide()
	editor._confirm_scheme_name()
	var managed_id: String = editor.current_scheme
	var managed_path: String = Rules.scheme_path("RGM_79", managed_id)
	if not FileAccess.file_exists(managed_path) or str(session.hangar_units[0].get("paint_scheme", "")) != managed_id or str(session.formation[0].get("paint_scheme", "")) != managed_id:
		push_error("New scheme was not assigned to hangar and formation")
		quit(1)
		return
	editor._rename_scheme()
	editor.scheme_name_input.text = "Renamed paint"
	editor.scheme_name_dialog.hide()
	editor._confirm_scheme_name()
	if not Rules.saved_schemes("RGM_79").any(func(entry): return entry.id == managed_id and entry.name == "Renamed paint"):
		push_error("Renamed scheme did not update saved list")
		quit(1)
		return
	editor._choose_scheme(0)
	if str(session.hangar_units[0].get("paint_scheme", "")) != "none":
		push_error("Choosing original paint did not update hangar")
		quit(1)
		return
	editor._refresh_scheme_list()
	var managed_index := -1
	for index in range(editor.scheme_entries.size()):
		if str(editor.scheme_entries[index].id) == managed_id:
			managed_index = index + 1
			break
	if managed_index < 1:
		push_error("Managed scheme missing from list")
		quit(1)
		return
	editor._choose_scheme(managed_index)
	if str(session.hangar_units[0].get("paint_scheme", "")) != managed_id:
		push_error("Choosing saved scheme did not update hangar")
		quit(1)
		return
	editor._delete_scheme()
	if FileAccess.file_exists(managed_path) or str(session.hangar_units[0].get("paint_scheme", "")) != "none":
		push_error("Deleting scheme did not restore original paint")
		quit(1)
		return
	session.save_path = previous_save_path
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://paint_scheme_management_smoke.json"))

	editor.queue_free()
	await settle()
	var large = load("res://scripts/ui/paint_editor.gd").new()
	# The current RGM_79F has 139 distinct colors. Exercise the longer two-section list.
	large.config = session.default_config("RX_79_G")
	large.config.paint_scheme = "none"
	root.add_child(large)
	large._select(-1)
	large._mode("单色")
	await settle()
	large.color_scroll.scroll_vertical = 99999
	await settle()
	var last = large.rows.back()
	check(large.rows.size()>=170 and last.line.get_global_rect().end.y<=large.color_scroll.get_global_rect().end.y+1,"last row")
	large._set_tool("选择")
	last.button.pressed.emit()

	var t := Time.get_ticks_usec()
	for i in 50: large.channels[0].value = i+1
	check(large.draft.maps.is_empty(),"slider did not wait for confirmation")
	large.tabs["替换"].pressed.emit()
	print("LONG LIST ",large.rows.size()," colors, 50 slider updates us=",Time.get_ticks_usec()-t)
	check(large.draft.undo.size()==1,"one confirmation one undo")
	var first = large._document()
	large._target(Color("123456") if large.mix.to_html(false)!="123456" else Color.WHITE)
	large.tabs["替换"].pressed.emit()
	check(large.draft.undo.size()==2 and large._document()!=first,"repeat replacement without reselecting")
	large._step(false)
	check(large._document()==first,"undo repeated replacement")
	large._step(false)
	check(large.draft.maps.is_empty(),"drag undo")
	large.queue_free()

	print("PAINT CHECKS failures=",failures)
	quit(1 if failures else 0)
