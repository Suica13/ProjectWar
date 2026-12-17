extends PanelContainer
signal paint_saved
signal switch_unit(index: int)
const W = preload("res://scripts/ui/menu_widgets.gd")
const PaintRules = preload("res://scripts/network/unit_paints.gd")
const STORE := "user://paint_presets/"
const NAMES := {"Body":"躯干","Head":"头部","Head_Close":"头部 · 闭合","ArmL":"左臂","ArmR":"右臂","ShoulderL":"左肩甲","ShoulderR":"右肩甲","LeftFoot":"左脚","RightFoot":"右脚","LeftLeg":"左腿","RightLeg":"右腿","Shield":"盾牌","Crotch":"腰部","Backpack":"背包"}
var draft = preload("res://scripts/ui/paint_draft.gd").new()
var config: Dictionary
var hangar_index := -1
var preview
var kit_picker := OptionButton.new()
var kit_ids := []
var selected_part := 0
var whole := false
var grouped := true
var similarity := 55
var selected := []
var selected_scope := ""
var anchor := ""
var selected_button: Button
var tool := "选择"
var comparing := false
var part_buttons := {}
var eyes := {}
var rows := []
var tabs := {}
var terrain_buttons := {}
var part_box := VBoxContainer.new()
var color_rows := VBoxContainer.new()
var color_scroll := ScrollContainer.new()
var part_scroll := ScrollContainer.new()
var zoom_label := Label.new()
var status := Label.new()
var title := Label.new()
var save_button: Button
var reset_dialog := ConfirmationDialog.new()
var leave := ConfirmationDialog.new()
var pending := Callable()
var channels := []
var numbers := []
var captions := []
var hsv := true
var hue := 0.0
var saturation := 0.0
var mix := Color("518de6")
var hex_input := LineEdit.new()
var preview_color := ColorRect.new()
var restore: Button
var palette_file := STORE+"palette.json"
var default_palette_file: String
const DEFAULT_COLORS := "111820 36444c 697a84 99a9ae c7d1cf f7f7ee 7c1739 c02a49 f25561 ef8935 f4c449 c6db54 69be64 27b8a8 39bbda 518de6 284691 774cc5 d881ba f68bb2"
var palette_colors := PackedStringArray()
var saved_palette := PackedStringArray()
var palette_index := 15
var palette_grid := HBoxContainer.new()
var strip := ScrollContainer.new()
var strip_start := Vector2.ZERO
var strip_origin := 0
var strip_drag := false
var strip_tracking := false
var palette_menu := OptionButton.new()
var palette_save: Button
var palette_slot := 0
var swatches := {}
var textures := {}
var dialog: FileDialog
var action := ""
var current_scheme := "default"
var current_scheme_name := "默认方案"
var scheme_dialog: AcceptDialog
var scheme_list: ItemList
var scheme_entries: Array = []
var scheme_name_dialog: ConfirmationDialog
var scheme_name_input: LineEdit
var delete_dialog: ConfirmationDialog
var name_action := ""
var pending_close := false

func _ready():
	add_to_group("paint_editors")
	theme = preload("res://assets/ui/themes/project_war.tres")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_theme_stylebox_override("panel",_style("081f2a","355a69"))
	draft.collect(config.unit)
	resized.connect(_safe_area)
	_safe_area()
	var root := VBoxContainer.new()
	add_child(root)
	var head := _bar(root,7)
	_button(head,"←  返回",func(): _guard(_close))
	var heading := _text(head,"机体涂装")
	heading.add_theme_font_size_override("font_size",22)
	if hangar_index>=0 and Session.hangar_units.size()>1:
		var units := OptionButton.new()
		units.fit_to_longest_item = false
		units.clip_text = true
		units.custom_minimum_size.x = 190
		for i in Session.hangar_units.size():
			var id: String = Session.hangar_units[i].unit
			units.add_item("%s  #%03d" % [Catalog.index.get(id,{}).get("name",id),i+1])
		units.select(hangar_index)
		units.item_selected.connect(func(i):
			units.select(hangar_index)
			if i!=hangar_index: _guard(_switch_unit.bind(i)))
		head.add_child(units)
	head.add_child(title)
	title.clip_text = true
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	_button(head,"加载方案",func(): _guard(_show_schemes))
	for label in ["导入","导出"]: _button(head,label,_command.bind(label))
	save_button = _button(head,"保存涂装",_save_clicked)
	_mark(save_button,true)
	var columns := HBoxContainer.new()
	root.add_child(columns)
	columns.size_flags_vertical = SIZE_EXPAND_FILL
	columns.size_flags_stretch_ratio = 73
	var left := _column(columns,17)
	_text(left,"部件列表").add_theme_font_size_override("font_size",17)
	_scroll(left,part_scroll,part_box)
	_parts()
	var center := _column(columns,49)
	var top := _bar(center)
	for terrain in ["ground","space"]:
		terrain_buttons[terrain] = _button(top,"地面" if terrain=="ground" else "宇宙",_terrain.bind(terrain))
	top.add_child(kit_picker)
	kit_picker.fit_to_longest_item = false
	kit_picker.clip_text = true
	kit_picker.size_flags_horizontal = SIZE_EXPAND_FILL
	for variant in Catalog.definition(config.unit).data.variants:
		kit_ids.append(variant.id)
		kit_picker.add_item(variant.get("name",variant.id))
		if variant.id == config.get("kit"): kit_picker.select(kit_ids.size()-1)
	kit_picker.item_selected.connect(_kit_selected)
	preview = preload("res://scripts/ui/paint_view.gd").new()
	preview.raw_kit_preview = true
	preview.show_terrain_badges = false
	preview.keys = draft.keys
	preview.config = _preview_config()
	preview.picked.connect(_picked)
	preview.zoom_changed.connect(func(percent): zoom_label.text = str(percent)+"%")
	preview.size_flags_vertical = SIZE_EXPAND_FILL
	center.add_child(preview)
	var nav := _bar(center)
	nav.add_child(status)
	status.clip_text = true
	status.size_flags_horizontal = SIZE_EXPAND_FILL
	status.add_theme_color_override("font_color",Color("9bdcea"))
	_button(nav,"↻",func(): _rotate(PI/2))
	_button(nav,"−",_zoom.bind(-0.25))
	nav.add_child(zoom_label)
	_button(nav,"+",_zoom.bind(0.25))
	_button(nav,"适配",preview.reset_view)
	var right := _column(columns,34)
	var modes := _bar(right)
	for label in ["当前部件","整机","色组","单色"]:
		tabs[label] = _button(modes,label,_mode.bind(label))
		tabs[label].size_flags_horizontal = SIZE_EXPAND_FILL
	var line := _bar(right)
	_text(line,"原色 → 替换色").size_flags_horizontal = SIZE_EXPAND_FILL
	_text(line,"相似度")
	var range_input := HSlider.new()
	range_input.custom_minimum_size.x = 86
	range_input.value = similarity
	range_input.scrollable = false
	line.add_child(range_input)
	var amount := _text(line,str(similarity))
	var debounce := Timer.new()
	debounce.one_shot = true
	line.add_child(debounce)
	debounce.timeout.connect(_rows)
	range_input.value_changed.connect(func(v): similarity=int(v); amount.text=str(similarity))
	range_input.value_changed.connect(func(_v): debounce.start(0.14))
	_scroll(right,color_scroll,color_rows)
	_mixer(right)
	_tools(root)
	_palette(root)
	_dialogs()
	current_scheme = str(config.get("paint_scheme","default"))
	var file := PaintRules.scheme_path(config.unit,current_scheme)
	if not file.is_empty() and FileAccess.file_exists(file): _load(file)
	else: _apply({})
	_terrain("ground")
	_set_tool(tool)
	_target(mix)
	_update()
	get_window().focus_exited.connect(_cancel_inputs)

func _safe_area():
	var safe := preload("res://scripts/ui/ui_layout.gd").safe_insets(size)
	var box = get_theme_stylebox("panel")
	for i in 4: box.set_content_margin(i,maxf(4,safe[i]))

func _style(bg,border):
	var box = W.style(bg,border)
	box.set_content_margin_all(4)
	return box

func _bar(parent,ratio:=0) -> HBoxContainer:
	var box := HBoxContainer.new()
	parent.add_child(box)
	box.add_theme_constant_override("separation",5)
	if ratio:
		box.size_flags_vertical = SIZE_EXPAND_FILL
		box.size_flags_stretch_ratio = ratio
	return box

func _column(parent,ratio) -> VBoxContainer:
	var frame := PanelContainer.new()
	parent.add_child(frame)
	frame.size_flags_horizontal = SIZE_EXPAND_FILL
	frame.size_flags_stretch_ratio = ratio
	frame.add_theme_stylebox_override("panel",_style("0d2935","416979"))
	var box := VBoxContainer.new()
	frame.add_child(box)
	box.add_theme_constant_override("separation",4)
	return box

func _scroll(parent,scroll,box):
	parent.add_child(scroll)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	var gutter := MarginContainer.new()
	gutter.add_theme_constant_override("margin_right",18)
	gutter.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(gutter)
	gutter.add_child(box)
	box.size_flags_horizontal = SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation",4)
	preload("res://scripts/ui/drag_scroll.gd").install(scroll)
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS

func _text(parent,value) -> Label:
	var l := _label(value)
	parent.add_child(l)
	return l

func _label(value) -> Label:
	var l := Label.new()
	l.text = value
	return l

func _button(parent,value,callback) -> Button:
	var b := Button.new()
	b.text = value
	b.custom_minimum_size = Vector2(33,34)
	b.pressed.connect(callback)
	parent.add_child(b)
	_mark(b,false)
	return b

func _mark(b,active):
	var box = _style("135068" if active else "102e3b","6de8ff" if active else "385e70")
	if active: box.set_border_width_all(2)
	b.add_theme_stylebox_override("normal",box)
	b.add_theme_stylebox_override("hover",box if active else _style("1c4657","75b8ca"))

func _parts():
	var sections := {}
	for index in range(-1,draft.parts.size()):
		var part: Dictionary = draft.parts[index] if index>=0 else {}
		if index>=0 and not sections.has(part.scope):
			var section := _column(part_box,1)
			var title := _text(section,"单位本体" if part.scope=="unit" else "武器")
			title.add_theme_stylebox_override("normal",_style("1b4352","416979"))
			title.add_theme_color_override("font_color",Color("bde8f2"))
			sections[part.scope] = section
		var row := _bar(part_box if index<0 else sections[part.scope])
		var id := str(part.get("name","整机"))
		var label := str(NAMES.get(id,id))
		if not str(part.get("variant","")).is_empty(): label = str(part.variant)+" · "+label
		var b := _button(row,label,_select.bind(index))
		b.tooltip_text = id+"\n"+str(part.get("bone",""))+"\n"+str(part.get("path",""))
		b.clip_text = true
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 46
		var icon := str(part.get("path",Catalog.model(config).unit.materials.get("icon",""))) if index<0 else str(part.path)
		b.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		if not icon.is_empty() and ResourceLoader.exists(icon): b.icon = load(icon)
		b.expand_icon = true
		b.add_theme_constant_override("icon_max_width",36)
		part_buttons[index] = b
		var eye := _button(row,"",_eye.bind(index))
		eyes[index] = eye
		eye.draw.connect(func():
			var center := eye.size/2
			var ink := Color("bde8f2")
			var shape := PackedVector2Array()
			for j in 25:
				var t := TAU*j/24.0
				shape.append(center+Vector2(10*cos(t),6*sin(t)))
			eye.draw_polyline(shape,ink,1.6,true)
			if eye.get_meta("hidden",false): eye.draw_line(center-Vector2(9,9),center+Vector2(9,9),ink,2,true)
			else: eye.draw_circle(center,3,ink))
		eyes[index].tooltip_text = "切换预览显隐"

func _eye(i):
	var keys: Array = draft.colors.keys() if i<0 else draft.parts[i].members.keys()
	var hide := keys.any(func(k): return not preview.hidden_parts.has(k))
	for k in keys:
		if hide: preview.hidden_parts[k] = true
		else: preview.hidden_parts.erase(k)
	for n in eyes:
		eyes[n].set_meta("hidden",preview.hidden_parts.size()==draft.colors.size() if n<0 else preview.hidden_parts.has(draft.parts[n].key))
		eyes[n].queue_redraw()
	preview.apply_hidden()

func _select(i):
	whole = i<0
	if not whole: selected_part = i
	_rows()
	part_scroll.ensure_control_visible(part_buttons[i])
	if i>=0:
		var part: Dictionary = draft.parts[i]
		preview.flash(_targets(),draft.colors[part.key].keys())
		if preview.contours.is_empty(): status.text = "当前姿态未显示该贴图，可在右侧编辑"

func _mode(label):
	if label in ["色组","单色"]: grouped = label=="色组"
	else: whole = label=="整机"
	_rows()
	part_scroll.ensure_control_visible(part_buttons[-1 if whole else selected_part])

func _targets(scope: String = "") -> Dictionary:
	if not whole: return draft.parts[selected_part].members
	return draft.scopes.get(scope,draft.colors)

func _rows():
	selected_scope = ""
	selected = []
	selected_button = null
	rows.clear()
	swatches.clear()
	preview.clear_flash()
	for i in part_buttons: _mark(part_buttons[i],i==(-1 if whole else selected_part))
	for name in ["当前部件","整机","色组","单色"]: _mark(tabs[name],name in ["整机" if whole else "当前部件","色组" if grouped else "单色"])
	for child in color_rows.get_children():
		color_rows.remove_child(child)
		child.queue_free()
	color_scroll.scroll_vertical = 0
	if whole:
		for scope in draft.scopes:
			var groups: Array = draft.groups("",grouped,similarity,scope)
			if groups.is_empty(): continue
			var section := _column(color_rows,1)
			var header := _text(section,"单位本体" if scope=="unit" else "武器")
			header.add_theme_stylebox_override("normal",_style("1b4352","416979"))
			header.add_theme_color_override("font_color",Color("bde8f2"))
			for group in groups: _row(section,scope,group)
	elif not draft.parts.is_empty():
		for group in draft.groups(draft.parts[selected_part].key,grouped,similarity):
			_row(color_rows,"",group)
	_refresh_rows()
	_update()

func _row(section: VBoxContainer, scope: String, group: Array, parent=null):
	var line := _bar(section)
	var expand := _button(line,"▸" if group.size()>1 else "·",func(): pass)
	if group.size()==1:
		expand.text = "#"
		expand.tooltip_text = "复制原色 HEX"
		expand.pressed.connect(func(): DisplayServer.clipboard_set("#"+group[0].to_upper()); status.text = "已复制原色")
	var b := Button.new()
	line.add_child(b)
	b.size_flags_horizontal = SIZE_EXPAND_FILL
	b.custom_minimum_size.y = 40
	_mark(b,false)
	var content := _bar(b)
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT,Control.PRESET_MODE_MINSIZE,5)
	content.mouse_filter = MOUSE_FILTER_IGNORE
	var entry := {"scope":scope,"button":b,"group":group,"line":line,"parent":parent,"children":[]}
	rows.append(entry)
	b.pressed.connect(func(): _choose(entry,group[group.size()/2]))
	b.tooltip_text = "  ".join(group.map(func(h):return "#"+h.to_upper()))
	for side in 2:
		if side: _text(content,"→")
		var colors := _bar(content)
		colors.size_flags_horizontal = SIZE_EXPAND_FILL
		colors.mouse_filter = MOUSE_FILTER_IGNORE
		colors.add_theme_constant_override("separation",2)
		var count := mini(5,group.size())
		for j in count:
			var hex: String = group[roundi(j*(group.size()-1.0)/maxi(1,count-1))]
			var cell := ColorRect.new()
			cell.mouse_filter = MOUSE_FILTER_IGNORE
			cell.size_flags_horizontal = SIZE_EXPAND_FILL
			colors.add_child(cell)
			if count==1:
				var caption := _text(cell,"")
				caption.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			if side:
				if not swatches.has(scope): swatches[scope] = {}
				if not swatches[scope].has(hex): swatches[scope][hex] = []
				swatches[scope][hex].append(cell)
			_swatch(cell,hex)
	if parent:
		line.hide()
		parent.children.append(line)
	elif group.size()>1:
		expand.pressed.connect(func():
			var opened: bool = expand.text=="▸"
			expand.text = "▾" if opened else "▸"
			for child in entry.children: child.visible = opened)
		for h in group: _row(section,scope,[h],entry)

func _swatch(cell,hex):
	cell.color = Color(hex)
	if cell.get_child_count():
		var caption = cell.get_child(0)
		caption.text = "#"+hex.to_upper()
		caption.add_theme_color_override("font_color",Color.BLACK if cell.color.srgb_to_linear().get_luminance()>0.18 else Color.WHITE)

func _choose(entry,hex):
	if selected_button: _mark(selected_button,false)
	selected_button = entry.button
	selected_scope = entry.scope
	selected = entry.group
	anchor = hex
	_mark(selected_button,true)
	_reveal_selection.call_deferred()
	preview.flash(_targets(selected_scope),selected)
	_update()
func _reveal_selection():
	if is_instance_valid(selected_button) and color_scroll.is_ancestor_of(selected_button):
		color_scroll.ensure_control_visible(selected_button)

func _tools(root):
	var bar := _bar(root,9)
	for name in ["选择","吸管"]:
		tabs[name] = _button(bar,name,_set_tool.bind(name))
		tabs[name].size_flags_horizontal = SIZE_EXPAND_FILL
	tabs["替换"] = _button(bar,"替换",_confirm_replace)
	_mark(tabs["替换"],true)
	_text(bar," │ ")
	var compare := _button(bar,"原色对比",func(): pass)
	compare.button_down.connect(_compare.bind(true))
	compare.button_up.connect(_compare.bind(false))
	tabs["撤销"] = _button(bar,"撤销",_step.bind(false))
	tabs["重做"] = _button(bar,"重做",_step.bind(true))
	_button(bar,"重置",_ask_reset)
	var icons := {"选择":"➤","吸管":"◩","替换":"◈","原色对比":"◧","撤销":"↶","重做":"↷","重置":"↻"}
	for child in bar.get_children():
		if child is Button and icons.has(child.text):
			child.tooltip_text = child.text
			child.text = icons[child.text]+"  "+child.text
	for child in bar.get_children():
		if child is Button: child.size_flags_horizontal = SIZE_EXPAND_FILL

func _set_tool(value):
	tool = value
	for key in ["选择","吸管"]: _mark(tabs[key],key==tool)
	_update()

func _picked(id,path,hex):
	var key: String = draft.keys.get(PaintRules.part_key(path,id),path)
	if not draft.colors.has(key) or comparing: return
	if tool=="吸管":
		_target(Color(draft.maps.get(key,{}).get(hex,hex)))
		status.text = "已吸取 #"+mix.to_html(false).to_upper()
		return
	if hex=="000000":
		_rows()
		status.text = "纯黑轮廓已保护"
		return
	if not _targets().has(key):
		_select(draft.parts.find_custom(func(p): return p.members.has(key)))
	for row in rows:
		if row.parent==null and row.group.has(hex) and _targets(row.scope).has(key):
			_choose(row,hex)
			return

func _confirm_replace():
	if selected.is_empty() or comparing: return
	_change(draft.ramp(selected,anchor,mix))
	# Keep the selection and target ready for another explicit replacement.
	status.text = "已替换 · #"+mix.to_html(false).to_upper()+" · 可继续替换"
	status.tooltip_text = status.text

func _change(replacements: Dictionary):
	draft.begin()
	var targets := _targets("" if replacements.is_empty() else selected_scope)
	draft.edit(targets,replacements)
	draft.commit()
	_refresh(targets,replacements.keys())

func _step(forward):
	draft.step(forward)
	_refresh()

func _restore():
	_change(_identity())

func _identity():
	var values := {}
	for hex in selected: values[hex] = hex
	return values

func _ask_reset():
	reset_dialog.dialog_text = "恢复%s的全部原色？可撤销。" % ("整机（含装备）" if whole else part_buttons[selected_part].text)
	reset_dialog.popup_centered()

func _compare(value):
	comparing = value
	if value: preview.clear_flash()
	_draw_layers()

func _draw_layers(targets: Dictionary = {}, changed: Array = []):
	for id in preview.visual.sprites:
		var key: String = preview.key_for(id)
		if not targets.is_empty() and not targets.has(key): continue
		if not changed.is_empty() and not changed.any(func(h): return draft.colors.get(key,{}).has(h)): continue
		var sprite: Sprite2D = preview.visual.sprites[id]
		if not comparing and textures.has(key): sprite.texture = textures[key]
		else: sprite.texture = load(preview.visual.last_texture_paths[id])
	preview.viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func _refresh(targets: Dictionary = {}, changed: Array = []):
	for key in (draft.colors if targets.is_empty() else targets):
		if not changed.is_empty() and not changed.any(func(h): return draft.colors[key].has(h)): continue
		if not draft.maps.has(key):
			textures.erase(key)
			continue
		var image := PaintRules.render(key,draft.maps[key])
		if textures.has(key): textures[key].update(image)
		else: textures[key] = ImageTexture.create_from_image(image)
	_draw_layers(targets,changed)
	_refresh_rows(changed)
	_update()

func _refresh_rows(changed:=[]):
	for scope in swatches:
		var targets := _targets(scope)
		var cells: Dictionary = swatches[scope]
		for hex in (cells.keys() if changed.is_empty() else changed):
			var found := ""
			var mixed := false
			for k in targets:
				if not draft.colors[k].has(hex): continue
				var value: String = draft.maps.get(k,{}).get(hex,hex)
				if found!="" and value!=found: mixed = true
				found = value
			for cell in cells.get(hex,[]):
				_swatch(cell,found)
				if mixed and cell.get_child_count(): cell.get_child(0).text = "多种"

func _update():
	title.text = ("" if hangar_index>=0 and Session.hangar_units.size()>1 else str(Catalog.index[config.unit].get("name",config.unit))+"  ·  ")+("原色" if current_scheme=="none" else current_scheme_name)+("  * 未保存" if draft.maps!=draft.saved else "")
	tabs["撤销"].disabled = draft.undo.is_empty()
	tabs["重做"].disabled = draft.redo.is_empty()
	restore.disabled = selected.is_empty()
	restore.text = "恢复本组" if selected.size()>1 else "恢复本色"
	tabs["替换"].disabled = selected.is_empty()
	status.text = "点选原色，调色后按替换" if selected.is_empty() else "待替换 #"+anchor.to_upper()+" → #"+mix.to_html(false).to_upper()
	if tool=="吸管": status.text = "点机体吸取当前颜色"
	status.tooltip_text = status.text

func _mixer(right):
	var head := _bar(right)
	_text(head,"颜色编辑").size_flags_horizontal = SIZE_EXPAND_FILL
	for label in ["HSV","RGB"]:
		tabs[label] = _button(head,label,func(): hsv=label=="HSV"; _sync_mix())
		tabs[label].custom_minimum_size.x = 64
	for i in 3:
		var bar := _bar(right)
		var caption := _text(bar,"")
		caption.custom_minimum_size.x = 48
		captions.append(caption)
		var slider := HSlider.new()
		slider.scrollable = false
		slider.size_flags_horizontal = SIZE_EXPAND_FILL
		slider.custom_minimum_size.y = 30
		bar.add_child(slider)
		channels.append(slider)
		var number := SpinBox.new()
		number.custom_minimum_size.x = 80
		bar.add_child(number)
		numbers.append(number)
		slider.value_changed.connect(_channel.bind(i))
		number.value_changed.connect(_channel.bind(i))
	var line := _bar(right)
	preview_color.custom_minimum_size = Vector2(42,34)
	line.add_child(preview_color)
	line.add_child(hex_input)
	hex_input.size_flags_horizontal = SIZE_EXPAND_FILL
	hex_input.custom_minimum_size.x = 95
	hex_input.text_changed.connect(func(value):
		var h: String = value.strip_edges().trim_prefix("#")
		if PaintRules.valid_hex(h): _target(Color(h),false))
	hex_input.focus_exited.connect(_sync_mix)
	hex_input.text_submitted.connect(func(_v):hex_input.release_focus())
	restore = _button(line,"恢复本组",_restore)

func _channel(v,i):
	if hsv:
		if i==0: hue = v/360.0
		if i==1: saturation = v/100.0
		mix = Color.from_hsv(hue,saturation,v/100.0 if i==2 else mix.v)
	else: mix[i] = v/255.0
	_target(mix,true,hsv)

func _target(value: Color, text:=true, keep_hsv:=false):
	mix = value
	if not keep_hsv:
		if mix.s>0: hue = mix.h
		saturation = mix.s
	_sync_mix(text)
	_update()

func _sync_mix(text:=true):
	_mark(tabs.HSV,hsv)
	_mark(tabs.RGB,not hsv)
	preview_color.color = mix
	if palette_index>=0 and palette_index<palette_grid.get_child_count(): _chip(palette_index)
	if text: hex_input.text = "#"+mix.to_html(false).to_upper()
	for i in 3:
		captions[i].text = ["色相","饱和度","明度"][i] if hsv else ["红","绿","蓝"][i]
		for control in [channels[i],numbers[i]]:
			control.set_block_signals(true)
			control.max_value = [360,100,100][i] if hsv else 255
			control.set_value_no_signal(roundi([hue*360,saturation*100,mix.v*100][i] if hsv else mix[i]*255))
			control.set_block_signals(false)
		var grad := Gradient.new()
		var points := PackedColorArray()
		for j in 7:
			var c := mix
			var f := float(j)/6
			if hsv: c = [Color.from_hsv(f,1,1),Color.from_hsv(hue,f,1),Color.from_hsv(hue,saturation,f)][i]
			else: c[i]=f
			points.append(c)
		grad.colors = points
		grad.offsets = PackedFloat32Array([0,0.1667,0.3333,0.5,0.6667,0.8333,1])
		var texture := GradientTexture1D.new()
		texture.gradient = grad
		var style := StyleBoxTexture.new()
		style.texture = texture
		style.content_margin_top = 5
		style.content_margin_bottom = 5
		channels[i].add_theme_stylebox_override("slider",style)
		channels[i].add_theme_stylebox_override("grabber_area",StyleBoxEmpty.new())
		channels[i].add_theme_stylebox_override("grabber_area_highlight",StyleBoxEmpty.new())

func _palette(root):
	var bar := _bar(root,10)
	bar.add_theme_constant_override("separation",8)
	palette_menu.custom_minimum_size = Vector2(148,56)
	palette_menu.size_flags_vertical = SIZE_SHRINK_CENTER
	bar.add_child(palette_menu)
	for label in ["我的调色板","调色板 2","调色板 3"]: palette_menu.add_item(label)
	palette_menu.item_selected.connect(_palette_slot)
	bar.add_child(strip)
	strip.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	strip.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	strip.size_flags_horizontal = SIZE_EXPAND_FILL
	strip.add_child(palette_grid)
	palette_grid.size_flags_vertical = SIZE_EXPAND_FILL
	palette_grid.add_theme_constant_override("separation",4)
	strip.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index in [4,5]:
			strip.scroll_horizontal += 96 if e.button_index==5 else -96)
	var actions := _bar(bar)
	actions.add_theme_constant_override("separation",7)
	var add := _button(actions,"+",_add_palette_color)
	var remove := _button(actions,"−",_remove_palette_color)
	var read := _button(actions,"读取",func(): _guard(_load_palette,true))
	palette_save = _button(actions,"保存",_save_palette)
	add.tooltip_text = "加入目标色"
	remove.tooltip_text = "删除选中色卡"
	read.tooltip_text = "读取调色板"
	palette_save.tooltip_text = "保存调色板"
	for button in [add,remove,read,palette_save]:
		var symbol: bool = button==add or button==remove
		button.custom_minimum_size = Vector2(56 if symbol else 88,56)
		button.size_flags_vertical = SIZE_SHRINK_CENTER
		if symbol: button.add_theme_font_size_override("font_size",24)
	default_palette_file = palette_file
	_switch_palette(0)

func _palette_slot(index):
	if palette_colors!=saved_palette:
		palette_menu.select(palette_slot)
		_guard(_switch_palette.bind(index),true)
	else: _switch_palette(index)

func _switch_palette(index):
	palette_slot = index
	palette_menu.select(index)
	palette_file = default_palette_file if index==0 else default_palette_file.get_basename()+str(index)+".json"
	_load_palette()

func _build_palette():
	for child in palette_grid.get_children():
		palette_grid.remove_child(child)
		child.queue_free()
	palette_index = mini(palette_index,palette_colors.size()-1)
	for i in palette_colors.size():
		var b := _button(palette_grid,"",_pick_chip.bind(i))
		b.custom_minimum_size = Vector2(48,48)
		b.size_flags_vertical = SIZE_SHRINK_CENTER
		b.tooltip_text = "#"+palette_colors[i].to_upper()
		_chip(i)
	palette_save.text = "保存*" if palette_colors!=saved_palette else "保存"

func _chip(i):
	var b = palette_grid.get_child(i)
	var active: bool = i==palette_index and palette_colors[i]==mix.to_html(false)
	var style = _style(palette_colors[i],"ffffff" if active else "52717b")
	style.set_border_width_all(3 if active else 1)
	for key in ["normal","hover","pressed","focus"]: b.add_theme_stylebox_override(key,style)
	b.text = "✓" if active else ""
	b.add_theme_color_override("font_color",Color.BLACK if Color(palette_colors[i]).get_luminance()>0.65 else Color.WHITE)

func _pick_chip(i):
	if strip_drag: return
	var previous := palette_index
	palette_index = i
	if previous>=0: _chip(previous)
	_chip(i)
	_target(Color(palette_colors[i]))

func _add_palette_color():
	if palette_colors.size()>=100: return
	palette_index = palette_colors.size()
	palette_colors.append(mix.to_html(false))
	_build_palette()
	strip.set_deferred("scroll_horizontal",10000)

func _remove_palette_color():
	if palette_index<0 or palette_colors[palette_index]!=mix.to_html(false): return
	palette_colors.remove_at(palette_index)
	palette_index = -1
	_build_palette()

func _save_palette() -> bool:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(STORE))
	var f := FileAccess.open(palette_file,FileAccess.WRITE)
	if not f: return false
	f.store_string(JSON.stringify({"version":1,"colors":Array(palette_colors)}))
	f.flush()
	if f.get_error()!=OK: return false
	saved_palette = palette_colors.duplicate()
	palette_save.text = "保存"
	status.text = "调色板已保存"
	return true

func _load_palette():
	var colors := DEFAULT_COLORS.split(" ") if palette_slot==0 else PackedStringArray()
	if FileAccess.file_exists(palette_file):
		var doc = JSON.parse_string(FileAccess.get_file_as_string(palette_file))
		if doc is Dictionary and doc.get("colors") is Array:
			colors.clear()
			for c in doc.colors.slice(0,100):
				var h := str(c).trim_prefix("#")
				if PaintRules.valid_hex(h): colors.append(h)
			status.text = "调色板已读取"
		else:
			status.text = "调色板文件格式错误"
	else:
		status.text = "已载入默认调色板" if palette_slot==0 else "尚无已保存的调色板"
	palette_colors = colors
	saved_palette = colors.duplicate()
	palette_index = colors.find(mix.to_html(false))
	strip.scroll_horizontal = 0
	_build_palette()

func _switch_unit(index):
	switch_unit.emit(index)
	_close()

func _guard(next: Callable, only_palette:=false):
	var paint_dirty: bool = not only_palette and draft.maps!=draft.saved
	var palette_dirty := palette_colors!=saved_palette
	if not paint_dirty and not palette_dirty:
		next.call()
		return
	pending = next
	leave.dialog_text = ("涂装" if paint_dirty else "")+("和" if paint_dirty and palette_dirty else "")+("调色板" if palette_dirty else "")+"有未保存修改"
	leave.set_meta("paint",paint_dirty)
	leave.set_meta("palette",palette_dirty)
	leave.popup_centered()

func _continue(save: bool):
	leave.hide()
	if leave.get_meta("palette"):
		if save and not _save_palette(): return
		if not save:
			palette_colors = saved_palette.duplicate()
			_build_palette()
	if leave.get_meta("paint"):
		if save:
			if not _save():
				pending_close = current_scheme=="none"
				return
		else:
			draft.maps = draft.saved.duplicate(true)
			draft.undo.clear()
			draft.redo.clear()
			_refresh()
	_run_pending()

func _run_pending():
	var next := pending
	pending = Callable()
	if next.is_valid(): next.call()

func _save_clicked():
	if _save(): status.text = "涂装已保存"
	elif current_scheme!="none": status.text = "保存失败，请检查存储空间"

func _cancel_inputs():
	strip_tracking = false
	strip_drag = false
	preview.cancel_input()
	_compare(false)

func _notification(what):
	if what==NOTIFICATION_WM_GO_BACK_REQUEST and is_node_ready(): _guard(_close)

func _input(event):
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.device!=InputEvent.DEVICE_ID_EMULATION:
		if event.pressed:
			strip_tracking = strip.get_global_rect().has_point(event.position)
			strip_start = event.position
			strip_origin = strip.scroll_horizontal
			strip_drag = false
		else:
			strip_tracking = false
			set_deferred("strip_drag",false)
	elif strip_tracking and event is InputEventMouseMotion:
		if absf(event.position.x-strip_start.x)>7: strip_drag = true
		if strip_drag: strip.scroll_horizontal = strip_origin+roundi(strip_start.x-event.position.x)

	if comparing and event is InputEventScreenTouch and (event.canceled or not event.pressed): _compare(false)
	if not event is InputEventKey or not event.pressed or event.echo: return
	if leave.visible or scheme_dialog.visible or scheme_name_dialog.visible or reset_dialog.visible or dialog.visible: return
	if get_viewport().gui_get_focus_owner() is LineEdit: return
	if event.keycode==KEY_ESCAPE: _guard(_close)
	elif event.ctrl_pressed and event.keycode in [KEY_Z,KEY_Y]: _step(event.keycode==KEY_Y)
	else: return
	get_viewport().set_input_as_handled()

func _terrain(value):
	preview.terrain_background = value
	preview.fit()
	for k in terrain_buttons: _mark(terrain_buttons[k],k==value)

func _rotate(amount):
	preview.preview_rotation += amount
	preview.fit()

func _zoom(amount):
	preview.zoom_to(preview.preview_zoom+amount)

func _document():
	return {"version":2,"unit":config.unit,"name":current_scheme_name,"parts":draft.maps.duplicate(true)}

func _apply(doc: Dictionary):
	draft.maps = draft.decode(config.unit,doc)
	draft.saved = draft.maps.duplicate(true)
	draft.undo.clear()
	draft.redo.clear()
	draft.before = null
	_rows()
	_refresh()

func _dialogs():
	add_child(reset_dialog)
	reset_dialog.title = "重置涂装"
	reset_dialog.confirmed.connect(_change.bind({}))
	add_child(leave)
	leave.title = "保存修改？"
	leave.ok_button_text = "保存"
	leave.cancel_button_text = "取消"
	leave.add_button("放弃",true,"discard")
	leave.confirmed.connect(_continue.bind(true))
	leave.custom_action.connect(func(_id): _continue(false))
	dialog = FileDialog.new()
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.add_filter("*.json", "涂装方案")
	add_child(dialog)
	dialog.file_selected.connect(_file_selected)
	scheme_dialog = AcceptDialog.new()
	scheme_dialog.title = "涂装方案"
	scheme_dialog.get_ok_button().text = "关闭"
	add_child(scheme_dialog)
	var scheme_box := VBoxContainer.new()
	scheme_box.custom_minimum_size = Vector2(440, 320)
	scheme_dialog.add_child(scheme_box)
	scheme_box.add_child(_label("选择方案后立即用于当前格纳库单位"))
	scheme_list = ItemList.new()
	scheme_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scheme_box.add_child(scheme_list)
	scheme_list.item_selected.connect(_choose_scheme)
	var actions := HBoxContainer.new()
	scheme_box.add_child(actions)
	_button(actions, "新建", _new_scheme)
	_button(actions, "改名", _rename_scheme)
	_button(actions, "删除", _ask_delete_scheme)
	scheme_name_dialog = ConfirmationDialog.new()
	scheme_name_dialog.title = "涂装方案名称"
	scheme_name_input = LineEdit.new()
	scheme_name_input.placeholder_text = "输入方案名称"
	scheme_name_dialog.add_child(scheme_name_input)
	scheme_dialog.add_child(scheme_name_dialog)
	scheme_name_dialog.confirmed.connect(_confirm_scheme_name)
	delete_dialog = ConfirmationDialog.new()
	delete_dialog.title = "删除涂装方案"
	delete_dialog.dialog_text = "删除后，所有使用该方案的格纳库单位将恢复原色。"
	scheme_dialog.add_child(delete_dialog)
	delete_dialog.confirmed.connect(_delete_scheme)
	scheme_name_dialog.canceled.connect(func(): pending_close = false)

func _preview_config() -> Dictionary:
	var result := config.duplicate(true)
	result.paint_scheme = "none"
	for key in ["main_slots", "secondary_slots", "shield_id", "ai_preset"]:
		result.erase(key)
	return result

func _kit_selected(index: int) -> void:
	if index < 0 or index >= kit_ids.size():
		return
	config.kit = kit_ids[index]
	preview.configure(_preview_config())
	preview.capture_layers()
	preview.reset_view()
	_draw_layers()

func _save() -> bool:
	if current_scheme == "none":
		_open_name_dialog("save_new")
		return false
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(STORE))
	var filename := PaintRules.scheme_path(str(config.unit), current_scheme)
	if filename.is_empty() or not _write(filename):
		return false
	PaintRules.clear_local(str(config.unit))
	if hangar_index >= 0 and not Session.set_hangar_paint_scheme(hangar_index, current_scheme):
		return false
	LobbyClient.sync_paint(str(config.unit))
	draft.saved = draft.maps.duplicate(true)
	_update()
	paint_saved.emit()
	_refresh_scheme_list()
	return true

func _show_schemes() -> void:
	_refresh_scheme_list()
	scheme_dialog.popup_centered(Vector2i(480, 400))

func _refresh_scheme_list() -> void:
	if scheme_list == null:
		return
	scheme_entries = PaintRules.saved_schemes(str(config.unit))
	scheme_list.clear()
	scheme_list.add_item("原色（不使用涂装）")
	for entry in scheme_entries:
		scheme_list.add_item(str(entry.name))
	var selected := 0
	for index in range(scheme_entries.size()):
		if str(scheme_entries[index].id) == current_scheme:
			selected = index + 1
			break
	scheme_list.select(selected)

func _choose_scheme(index: int) -> void:
	var scheme := "none" if index == 0 else str(scheme_entries[index - 1].id) if index <= scheme_entries.size() else ""
	if scheme.is_empty():
		return
	if hangar_index >= 0 and not Session.set_hangar_paint_scheme(hangar_index, scheme):
		return
	current_scheme = scheme
	current_scheme_name = "原色" if scheme == "none" else str(scheme_entries[index - 1].name)
	if scheme == "none":
		_apply({"unit": str(config.unit), "parts": {}})
	else:
		_load(PaintRules.scheme_path(str(config.unit), scheme))
	config.paint_scheme = scheme
	paint_saved.emit()

func _open_name_dialog(mode: String) -> void:
	name_action = mode
	if mode=="save_new" and scheme_name_dialog.get_parent()!=self: scheme_name_dialog.reparent(self)
	elif mode!="save_new" and scheme_name_dialog.get_parent()!=scheme_dialog: scheme_name_dialog.reparent(scheme_dialog)
	scheme_name_input.text = current_scheme_name if mode == "rename" else ""
	scheme_name_dialog.popup_centered(Vector2i(320, 130))

func _new_scheme() -> void:
	_open_name_dialog("new")

func _rename_scheme() -> void:
	if current_scheme == "none":
		return
	_open_name_dialog("rename")

func _confirm_scheme_name() -> void:
	var title := scheme_name_input.text.strip_edges().left(40)
	if title.is_empty():
		return
	if name_action == "new" or name_action == "save_new":
		var preserve_current := name_action == "save_new"
		current_scheme = str(Time.get_ticks_usec()).sha256_text().left(16)
		current_scheme_name = title
		config.paint_scheme = current_scheme
		if not preserve_current:
			_apply({"unit": str(config.unit), "parts": {}})
		if _save() and pending_close:
			pending_close = false
			_run_pending()
	elif name_action == "rename" and current_scheme != "none":
		var filename := PaintRules.scheme_path(str(config.unit), current_scheme)
		var doc = JSON.parse_string(FileAccess.get_file_as_string(filename))
		if not doc is Dictionary:
			return
		doc.name = title
		var file := FileAccess.open(filename, FileAccess.WRITE)
		if file == null:
			return
		file.store_string(JSON.stringify(doc, "	"))
		file.flush()
		file = null
		current_scheme_name = title
		_update()
		_refresh_scheme_list()

func _ask_delete_scheme() -> void:
	if current_scheme == "none":
		return
	delete_dialog.popup_centered()

func _delete_scheme() -> void:
	if current_scheme == "none":
		return
	var deleted := current_scheme
	var filename := PaintRules.scheme_path(str(config.unit), deleted)
	if filename.is_empty() or not Session.clear_saved_paint_scheme(str(config.unit), deleted):
		return
	if DirAccess.remove_absolute(ProjectSettings.globalize_path(filename)) != OK:
		return
	PaintRules.clear_local(str(config.unit))
	current_scheme = "none"
	current_scheme_name = "原色"
	config.paint_scheme = "none"
	_apply({"unit": str(config.unit), "parts": {}})
	LobbyClient.sync_paint(str(config.unit))
	paint_saved.emit()
	_refresh_scheme_list()

func _command(value: String) -> void:
	action = value
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE if value == "导入" else FileDialog.FILE_MODE_SAVE_FILE
	dialog.popup_centered_ratio(0.75)

func _file_selected(filename: String) -> void:
	if action == "导入":
		var doc = JSON.parse_string(FileAccess.get_file_as_string(filename))
		if doc is Dictionary and doc.get("unit")==config.unit:
			draft.begin()
			draft.maps = draft.decode(config.unit,doc)
			draft.commit()
			_refresh()
	else:
		_write(filename)

func _write(filename: String) -> bool:
	if filename.is_empty():
		return false
	var file := FileAccess.open(filename, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(_document(), "	"))
	return file.get_error() == OK

func _load(filename: String) -> void:
	var doc = JSON.parse_string(FileAccess.get_file_as_string(filename))
	if doc is Dictionary and doc.get("unit")==config.unit:
		if filename.begins_with(STORE):
			current_scheme_name = str(doc.get("name", current_scheme_name))
		_apply(doc)
	else:
		current_scheme = "none"
		_apply({})
		status.text = "方案读取失败，原文件已保留"

func _close() -> void:
	if get_parent().get_parent() is CanvasLayer: get_parent().get_parent().queue_free()
	else: queue_free()
