extends ColorRect
## In-window editor. All mutations are staged until Apply creates one history record.
const Lib = preload("building_library.gd")
const Doc = preload("document.gd")
var host
var key:String
var item:Dictionary
var model:Dictionary
var title:LineEdit
var view:Control
var display:Label
var info:Label
var buttons:={}
var clear_buttons:={}
var hit_fields:=[]
var slot:="day"
var chooser:FileDialog
var importing:=""
var overlay:=true
var tinted:=false
var box:=Rect2()
var drawing:=false
var start:=Vector2.ZERO
var original_hit:=[]

var tabs:Button
var light_box:VBoxContainer
var selected_light:=-1
var light_mode:=false
var holiday_preview:=""
var light_nodes:Node2D
const Street=preload("res://scripts/maps/street_props.gd")

func setup_lights(workspace:Control):
	light_box=column(workspace,220)
	light_box.hide()
	light_nodes=Street.new()
	view.add_child(light_nodes)
	if not model.has("lighting"):model.lighting=[]
	if not model.has("holidays"):model.holidays=[]
	holiday_preview=Street.holiday(host.doc.data)

func switch_panel(on:bool,right:Control):
	light_mode=on
	right.visible=not on
	light_box.visible=on
	drawing=false
	if on:
		selected_light=0 if model.lighting.size() else -1
		select_slot("night")
		make_lights()
	view.queue_redraw()

func make_lights():
	host.empty(light_box)
	var names:=["＋ 点击图像添加"]
	for i in model.lighting.size():names.append("灯点 %02d    %s"%[i+1,Street.MODES[model.lighting[i].mode]])
	host.option(light_box,names,selected_light+1,func(i):selected_light=i-1;make_lights();view.queue_redraw())
	if selected_light>=0:
		var light:Dictionary=model.lighting[selected_light]
		var row:HBoxContainer=host.row(light_box)
		var color:=ColorPickerButton.new()
		color.color=Color(light.color)
		color.edit_alpha=false
		color.custom_minimum_size=Vector2(50,30)
		row.add_child(color)
		color.color_changed.connect(func(c):light.color=c.to_html(false);view.queue_redraw())
		host.option(row,Street.MODES.values(),Street.MODES.keys().find(light.mode),func(i):
			light.mode=Street.MODES.keys()[i]
			make_lights()
			view.queue_redraw())
		host.number(light_box,"半径",light.radius,1,500,1,func(v):light.radius=v;view.queue_redraw())
		host.number(light_box,"亮度 %",light.power*100,0,300,5,func(v):light.power=v/100;view.queue_redraw())
		var edit:HBoxContainer=host.row(light_box)
		host.button(edit,"新增灯点",func():selected_light=-1;make_lights();view.queue_redraw())
		host.button(edit,"删除灯点",func():
			model.lighting.remove_at(selected_light)
			selected_light=-1
			make_lights()
			view.queue_redraw())
	host.toggle(light_box,"夜间窗灯",model.get("windows",false),func(v):model.windows=v;view.queue_redraw())
	host.label(light_box,"节日装饰",host.ACCENT,15)
	var events:HBoxContainer=host.row(light_box)
	for k in ["christmas","newyear"]:
		host.toggle(events,Street.PERIODS[k],k in model.holidays,func(on):
			if on:
				model.holidays.append(k)
				holiday_preview=k
			else:model.holidays.erase(k)
			make_lights()
			view.queue_redraw())
	host.option(light_box,["预览 · 常规","预览 · 圣诞节","预览 · 新年"],Street.PERIODS.keys().find(holiday_preview),func(i):
		holiday_preview=Street.PERIODS.keys()[i]
		view.queue_redraw())
	info.text="点击预览定位灯点，最多 24 个。预览可试装节日灯，实际显示还需地图启用该节日。"

func show_lights():
	light_nodes.visible=light_mode and not slot.ends_with("ruin")
	if not light_nodes.visible:return
	var w:float=model.w*Doc.SCALE
	var h:float=model.h*Doc.SCALE
	light_nodes.position=box.get_center()
	light_nodes.scale=box.size/Vector2(w,h)
	light_nodes.configure({"holidays":model.holidays,"holiday":holiday_preview,"sprites":[{"file":Lib.resolve(model,slot=="night",false),"buildingId":"demo","x":0,"y":0,"width":w,"height":h,
		"lighting":model.lighting,"windows":model.get("windows",false),"holidays":model.holidays}]})
	light_nodes.set_darkness(1 if slot=="night" else 0)
	if selected_light>=0:
		var l:Dictionary=model.lighting[selected_light]
		view.draw_arc(box.position+Vector2(l.u,l.v)*box.size,9,0,TAU,24,Color("65dfd4"),1.5)

func point_light(p:Vector2):
	if slot.ends_with("ruin"):
		info.text="损毁后自动熄灯，请切到完好贴图再定位。"
		return
	if selected_light<0:
		if model.lighting.size()>=24:return
		selected_light=model.lighting.size()
		model.lighting.append({"color":"ffce88","radius":90,"power":1.0,"mode":"night"})
	model.lighting[selected_light].u=p.x
	model.lighting[selected_light].v=p.y
	make_lights()
	view.queue_redraw()

func setup(editor,source:String,selected:Dictionary):
	host=editor
	key=source
	item=selected
	model=host.doc.template(key).duplicate(true)
	if not key in host.doc.data.templates:model.title+=" · 自定义"
	var previous_focus:=get_viewport().gui_get_focus_owner()
	if previous_focus:previous_focus.release_focus()
	$Center/Panel.add_theme_stylebox_override("panel",host.style("0e2030","448a92",16))
	var header:HBoxContainer=host.row(%Body)
	host.label(header,"建筑制作器",host.ACCENT,21)
	header.add_child(VSeparator.new())
	title=LineEdit.new()
	title.max_length=24
	title.text=model.title
	title.placeholder_text="建筑名称"
	title.custom_minimum_size.x=240
	header.add_child(title)
	host.stretch(title)
	host.label(header,"当前地图   /   "+str(host.doc.data.title).left(18),host.MUTED,14)
	host.line(%Body)
	var workspace:HBoxContainer=host.row(%Body)
	workspace.size_flags_vertical=SIZE_EXPAND_FILL
	workspace.add_theme_constant_override("separation",14)
	var left:=column(workspace,275)
	host.label(left,"外观贴图",host.ACCENT,16)
	for name in Lib.SLOTS:
		var row:HBoxContainer=host.row(left)
		var b:Button=host.button(row,Lib.SLOTS[name],select_slot.bind(name))
		b.toggle_mode=true
		b.custom_minimum_size=Vector2(162,61)
		b.alignment=HORIZONTAL_ALIGNMENT_LEFT
		b.expand_icon=true
		b.add_theme_constant_override("icon_max_width",46)
		b.texture_filter=TEXTURE_FILTER_NEAREST
		host.stretch(b)
		buttons[name]=b
		var edit:Button=host.button(row,"换图",pick_file.bind(name))
		edit.tooltip_text="选择本地 PNG"
		if name.begins_with("night"):
			var clear:Button=host.button(row,"还原",clear_slot.bind(name))
			clear.tooltip_text="重新沿用白天版本"
			clear_buttons[name]=clear
		else:edit.custom_minimum_size.x=100
	host.hint(left,"选择贴图查看预览。夜间未单独换图时沿用同状态的白天贴图。")
	host.hint(left,"PNG  ·  最长边 2048 px，最大 24 MiB。四张贴图共用同一个摆放范围。")
	workspace.add_child(VSeparator.new())
	var middle:=column(workspace,320)
	host.stretch(middle)
	display=host.label(middle,"",host.ACCENT,16)
	view=Control.new()
	view.texture_filter=TEXTURE_FILTER_NEAREST
	view.size_flags_vertical=SIZE_EXPAND_FILL
	view.custom_minimum_size.y=256
	view.mouse_default_cursor_shape=CURSOR_CROSS
	view.clip_contents=true
	view.draw.connect(draw_preview)
	view.gui_input.connect(draw_input)
	middle.add_child(view)
	var toggles:HBoxContainer=host.row(middle)
	host.toggle(toggles,"碰撞框",true,func(v):overlay=v;view.queue_redraw())
	host.toggle(toggles,"场景光照",false,func(v):tinted=v;view.queue_redraw())
	host.button(toggles,"重置碰撞",reset_hit)
	var controls_hint:Label=host.hint(middle,"在预览上按住左键框选实体区域。橙框内阻挡通行，建筑损毁后解除碰撞。")
	workspace.add_child(VSeparator.new())
	var right:=column(workspace,220)
	setup_lights(workspace)
	tabs=host.button(header,"灯光与节日",func():pass,true)
	tabs.toggle_mode=true
	tabs.toggled.connect(func(on):
		tabs.text="返回建筑参数" if on else "灯光与节日"
		controls_hint.text="点击预览放置当前灯点，夜景可预览亮灯效果。" if on else "在预览上按住左键框选实体区域。橙框内阻挡通行，建筑损毁后解除碰撞。"
		switch_panel(on,right))
	host.label(right,"建筑参数",host.ACCENT,16)
	for spec in [["w","宽度  px",32,512],["h","高度  px",32,512],["hp","默认耐久",1,200000],["shadow","投影长度",0,320]]:
		host.number(right,spec[1],model[spec[0]],spec[2],spec[3],1,change_field.bind(spec[0]))
	host.line(right)
	host.label(right,"碰撞范围  /  px",host.ACCENT,16)
	for i in 4:
		hit_fields.append(host.number(right,["左距","上距","宽度","高度"][i],model.hit[i],0,512,1,set_hit.bind(i)))
	host.line(%Body)
	info=host.label(%Body,"",host.GOLD,14)
	info.clip_text=true
	var footer:HBoxContainer=host.row(%Body)
	host.button(footer,"取消",close)
	var spacer:=Control.new()
	host.stretch(spacer)
	footer.add_child(spacer)
	var count:=0
	for o in host.doc.data.items:
		if o.kind=="building" and o.asset==key:count+=1
	if not item.is_empty():
		host.button(footer,"更新同款（%d 栋）"%count,apply.bind(true))
		host.button(footer,"只替换这一栋",apply.bind(false),true)
	else:
		if count>0 or key in host.doc.data.templates:
			host.button(footer,"更新同款（%d 栋）"%count,apply.bind(true))
		host.button(footer,"新建并放置",apply.bind(false),true)
	chooser=FileDialog.new()
	chooser.access=FileDialog.ACCESS_FILESYSTEM
	chooser.file_mode=FileDialog.FILE_MODE_OPEN_FILE
	chooser.use_native_dialog=false
	chooser.filters=PackedStringArray(["*.png,*.PNG ; PNG"])
	chooser.file_selected.connect(import_file)
	add_child(chooser)
	refresh_hit()
	select_slot("day")

func column(parent:Control,min_width:int) -> VBoxContainer:
	var c:=VBoxContainer.new()
	c.custom_minimum_size.x=min_width
	c.add_theme_constant_override("separation",6)
	parent.add_child(c)
	return c

func select_slot(name:String):
	slot=name
	drawing=false
	for state in buttons:
		var b:Button=buttons[state]
		var ref:=Lib.resolve(model,state.begins_with("night"),state.ends_with("ruin"))
		b.icon=host.board.tex(ref)
		b.set_pressed_no_signal(state==slot)
		if state in clear_buttons:clear_buttons[state].disabled=model[state]==""
	var tex:Texture2D=buttons[slot].icon
	display.text="%s   /   %d × %d px"%[Lib.SLOTS[slot],tex.get_width(),tex.get_height()]
	info.text="夜间沿用白天版本" if model[slot]=="" else "完成后请保存地图。单独调过的耐久会保留。"
	view.queue_redraw()

func pick_file(name:String):
	select_slot(name)
	importing=name
	chooser.title="替换贴图   /   "+Lib.SLOTS[name]
	chooser.popup_centered_ratio(0.76)

func import_file(path:String):
	var ref:=Lib.import_png(path)
	if ref.is_empty():
		info.text="无法读取这张图。请选择符合尺寸限制且含可见像素的 PNG。"
		return
	model[importing]=ref
	select_slot(importing)
	info.text="已载入  "+path.get_file()

func clear_slot(name:String):
	model[name]=""
	select_slot(name)

func draw_preview():
	view.draw_rect(Rect2(Vector2.ZERO,view.size),Color("091722"))
	var dims:=Vector2(model.w,model.h)
	var scale_factor:=minf((view.size.x-36)/dims.x,(view.size.y-36)/dims.y)
	var draw_size:=(dims*scale_factor).round()
	box=Rect2(((view.size-draw_size)*0.5).round(),draw_size)
	for x in range(0,view.size.x,16):
		for y in range(0,view.size.y,16):
			if (x+y)%32==0:view.draw_rect(Rect2(x,y,16,16),Color("102434"))
	var tint:=Color.WHITE
	if tinted and slot.begins_with("night"):
		var light:=Doc.RULES.BattleClock.NIGHT
		tint=Color(light.x,light.y,light.z)
	if not slot.ends_with("ruin"):
		var direction:=Doc.RULES.shadow_direction({"lightAngle":host.doc.data.angle})
		var shadow:=Rect2(box.position+direction*model.shadow*scale_factor/Doc.SCALE,box.size)
		view.draw_texture_rect(buttons[slot].icon,shadow,false,Color(0,0,0,0.35))
	view.draw_texture_rect(buttons[slot].icon,box,false,tint)
	view.draw_rect(box,Color("5b8293"),false,1)
	show_lights()
	if not light_mode and (overlay or drawing):
		var h:Array=model.hit
		var r:=Rect2(box.position+Vector2(h[0],h[1])*box.size/dims,Vector2(h[2],h[3])*box.size/dims)
		view.draw_rect(r,Color(1,0.5,0.15,0.09))
		view.draw_rect(r,Color("ffac57"),false,2)
		for p in [r.position,r.end,Vector2(r.end.x,r.position.y),Vector2(r.position.x,r.end.y)]:
			view.draw_rect(Rect2(p-Vector2.ONE*3,Vector2.ONE*6),Color("ffce80"))

func draw_input(event):
	if not (event is InputEventMouseButton or event is InputEventMouseMotion) or not box.has_area():return
	if light_mode:
		if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT and box.has_point(event.position):
			point_light((event.position-box.position)/box.size)
		return
	var dims:=Vector2(model.w,model.h)
	var p:Vector2=((event.position-box.position)*dims/box.size).round().clamp(Vector2.ZERO,dims)
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		if event.pressed and box.has_point(event.position):
			drawing=true
			start=p
			original_hit=model.hit.duplicate()
		elif not event.pressed and drawing:
			fit_drag(p)
			drawing=false
			view.queue_redraw()
	elif drawing:fit_drag(p)

func fit_drag(p:Vector2):
	var r:=Rect2(start,p-start).abs()
	if r.size.x<8 or r.size.y<8:model.hit=original_hit.duplicate()
	else:model.hit=[int(r.position.x),int(r.position.y),int(r.size.x),int(r.size.y)]
	refresh_hit()

func reset_hit():
	model.hit=[4,4,int(model.w)-8,int(model.h)-8]
	refresh_hit()

func change_field(value:float,field:String):
	if field=="w" or field=="h":
		var i:=int(field=="h")
		for j in [i,i+2]:model.hit[j]=roundi(model.hit[j]*value/model[field])
	model[field]=int(value)
	refresh_hit()

func set_hit(value:float,i:int):
	model.hit[i]=int(value)
	refresh_hit()

func refresh_hit():
	for i in 2:
		var limit:int=model.w if i==0 else model.h
		model.hit[i]=clampi(model.hit[i],0,limit-8)
		model.hit[i+2]=clampi(model.hit[i+2],8,limit-model.hit[i])
	for i in 4:hit_fields[i].set_value_no_signal(model.hit[i])
	view.queue_redraw()

func apply(all_matches:bool):
	model.title=title.text.strip_edges()
	if model.title.is_empty():
		info.text="请填写建筑名称。"
		return
	var created:String=host.doc.put_template(model,key,item,all_matches)
	if created=="":
		info.text="请检查建筑参数或贴图是否完整。"
		return
	host.building_done(created,item)
	close()

func close():
	host.maker=null
	hide()
	queue_free()

