extends Control

const Maker = preload("res://scenes/map_editor/building_maker.tscn")
var maker
const Doc = preload("document.gd")
const Board = preload("canvas.gd")
const Bake = preload("bake.gd")
const Trial = preload("playtest.gd")
const NAMES := {"select":"选择移动","erase":"移除物件","paving":"铺砖","grass":"草地","water":"水域","river":"弯河",
	"road":"直路","curve":"弯路","bridge":"桥梁","decor":"街景与灯光","tile":"原图地块","building":"建筑","tree":"树木","west":"西侧基地","east":"东侧基地","point":"据点"}
const HINTS := {
	"water":"水面独立覆盖地表。擦除水面会露出原地砖或草地。弯河用选择工具单独移动或移除。",
	"grass":"在底层画草地，水面不变。隐藏水面可以查看河底。",
	"paving":"在底层铺砖，水面不变。隐藏水面可以查看河底。",
	"decor":"选类型后点地图放置。切到选择移动可拖动、调光或删除。装饰物不挡路。",
	"tile":"保留原图的细网格，左键拖动替换地块。自绘草地、铺砖覆盖区域会恢复原底图。",
	"select":"点选后拖动。黄点调整路段，弯路中间的黄点控制弧度。",
	"erase":"点选建筑、道路或标记删除。要填平水域，请用草地或铺砖。",
	"river":"拖出河道后，切到选择移动调整黄点。沿岸路随河道变化。",
	"road":"拖出一条直路。水域会盖住普通道路，过河时请铺桥。",
	"curve":"拖出起点和终点。切回选择移动，拖黄色控制点调整弧度。",
	"bridge":"从岸边拖到对岸。桥面自动通行，移走桥后恢复水域。",
	"building":"从下方选楼，再点地图放置。选择移动可调整位置和耐久。",
	"tree":"单击种树，按住拖动可连种一排。树木不阻挡机体。",
	"west":"蓝方从基地右侧出击，请在前方留出空间。",
	"east":"红方从基地左侧出击，请在前方留出空间。",
	"point":"单击放置中立据点，按放置顺序自动编号。"}
const FG := Color("ddebf3")
const MUTED := Color("91afc4")
const ACCENT := Color("64e1dc")
const GOLD := Color("ffc875")
var doc := Doc.new()
@onready var board:Board = %Canvas
var tools := {}
var undo_button:Button
var redo_button:Button
var title_label:Label
var position_label:Label
var detail:VBoxContainer
var counts:Label
var season_button:Button
var decor_toggle:Button
var weather:OptionButton
var hour:OptionButton
var angle:SpinBox
var players := 5
var busy := false
var play:Trial
var bake:Bake
var popup_error:Label
var card_buttons := {}
var layer_buttons := {}
const PATH_LAYER := {"bridge":"bridges","river":"water","water":"water","road":"roads","curve":"roads"}

func style(bg:String, outline:String, margin:=6) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color=Color(bg)
	s.border_color=Color(outline)
	s.set_border_width_all(1)
	s.set_corner_radius_all(3)
	s.content_margin_left=margin
	s.content_margin_right=margin
	s.content_margin_top=4
	s.content_margin_bottom=4
	return s

func label(parent:Control, text:String, color:=FG, px:=15) -> Label:
	var l:=Label.new()
	l.text=text
	l.add_theme_font_size_override("font_size",px)
	l.add_theme_color_override("font_color",color)
	parent.add_child(l)
	return l

func hint(parent:Control,text:String) -> Label:
	var l:=label(parent,text,MUTED,14)
	l.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x=155
	return l

func button(parent:Control,text:String,fn:Callable,primary:=false) -> Button:
	var b:=Button.new()
	b.text=text
	b.custom_minimum_size=Vector2(0,29)
	b.focus_mode=Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size",15)
	b.add_theme_stylebox_override("normal",style("176263" if primary else "152b3c","48c9c2" if primary else "2a485c",9))
	b.add_theme_stylebox_override("hover",style("234860","559bb4",9))
	b.add_theme_stylebox_override("pressed",style("14505b","53d7d3",9))
	b.add_theme_stylebox_override("hover_pressed",style("166271","87fff6",9))
	b.add_theme_stylebox_override("disabled",style("111f2e","213549",9))
	b.pressed.connect(fn)
	parent.add_child(b)
	return b

func stretch(c:Control):
	c.size_flags_horizontal=Control.SIZE_EXPAND_FILL

func row(parent:Control) -> HBoxContainer:
	var r:=HBoxContainer.new()
	parent.add_child(r)
	return r

func line(parent:Control):
	parent.add_child(HSeparator.new())

func option(parent:Control,choices:Array,index:int,fn:Callable) -> OptionButton:
	var o:=OptionButton.new()
	for t in choices:o.add_item(str(t))
	if not choices.is_empty():o.select(index)
	o.item_selected.connect(fn)
	o.custom_minimum_size.y=31
	o.add_theme_font_size_override("font_size",15)
	o.focus_mode=Control.FOCUS_NONE
	parent.add_child(o)
	stretch(o)
	return o

func number(parent:Control,caption:String,value:float,lo:int,hi:int,step:int,fn:Callable) -> SpinBox:
	var r:=row(parent)
	label(r,caption,MUTED,14)
	var n:=SpinBox.new()
	n.min_value=lo
	n.max_value=hi
	n.step=step
	n.value=value
	n.custom_minimum_size=Vector2(85,32)
	n.value_changed.connect(fn)
	r.add_child(n)
	stretch(n)
	return n

func toggle(parent:Control,caption:String,default_on:bool,fn:Callable):
	var b:=button(parent,caption,func():pass)
	b.toggle_mode=true
	b.button_pressed=default_on
	b.toggled.connect(fn)

func empty(c:Node):
	for child in c.get_children():
		c.remove_child(child)
		child.queue_free()

func _ready():
	doc.reset(Doc.SIZES[1],"河港演习",true)
	for panel in [%Tools.get_parent().get_parent(),%Info.get_parent().get_parent(),%Assets.get_parent().get_parent()]:
		panel.add_theme_stylebox_override("panel",style("0e1f2f","26455a",8))
	%Fields.get_parent().add_theme_stylebox_override("panel",style("102536","48829b",18))
	board.setup(doc)
	board.changed.connect(sync)
	make_header()
	make_tools()
	make_inspector()
	sync(true)
	get_tree().auto_accept_quit=false

func make_header():
	var h=%Header
	label(h,"地图编辑",ACCENT,21)
	h.add_child(VSeparator.new())
	title_label=label(h,"",FG,17)
	title_label.clip_text=true
	stretch(title_label)
	button(h,"建筑制作器",building_dialog)
	button(h,"新建",func():guard(new_dialog))
	button(h,"打开",func():guard(open_dialog))
	button(h,"保存",save)
	button(h,"另存为",save_dialog)
	h.add_child(VSeparator.new())
	undo_button=button(h,"↶ 撤销",history.bind(false))
	redo_button=button(h,"↷ 重做",history.bind(true))
	button(h,"▶  本地试战   F2",launch,true)
	position_label=label(%View,"",MUTED,14)
	stretch(position_label)
	position_label.clip_text=true
	board.cursor_info.connect(func(t):position_label.text=t)
	toggle(%View,"网格",false,func(v):board.grid=v;board.queue_redraw())
	toggle(%View,"吸附",true,func(v):board.snap=v)
	toggle(%View,"碰撞",false,func(v):board.collision=v;board.queue_redraw())
	toggle(%View,"废墟",false,func(v):board.ruins=v;board.refresh())
	button(%View,"－",func():board.zoom_at(board.size/2,0.8))
	button(%View,"＋",func():board.zoom_at(board.size/2,1.25))
	button(%View,"适配",board.fit)

func make_tools():
	for k in NAMES:
		var sections:={"paving":"地表","road":"交通","west":"作战"}
		if sections.has(k):label(%Tools,sections[k],MUTED,13)
		var b:=button(%Tools,NAMES[k],choose.bind(k))
		b.toggle_mode=true
		b.custom_minimum_size.y=24
		b.add_theme_font_size_override("font_size",14)
		for state in ["normal","hover","pressed","hover_pressed"]:
			var skin:=b.get_theme_stylebox(state)
			skin.content_margin_top=2
			skin.content_margin_bottom=2
		tools[k]=b

func make_inspector():
	label(%Info,"当前工具",ACCENT,16)
	detail=VBoxContainer.new()
	%Info.add_child(detail)
	line(%Info)
	label(%Info,"图层预览",ACCENT,16)
	var grid:=GridContainer.new()
	grid.columns=2
	%Info.add_child(grid)
	var captions:={"water":"水面","shore":"岸线","roads":"道路","bridges":"桥梁"}
	for k in captions:
		var b:=button(grid,captions[k],func():pass)
		b.toggle_mode=true
		b.button_pressed=true
		b.tooltip_text="仅影响编辑视图，试战将显示全部图层"
		b.toggled.connect(set_layer.bind(k))
		stretch(b)
		layer_buttons[k]=b
	line(%Info)
	label(%Info,"战场环境",ACCENT,16)
	var sky:=row(%Info)
	weather=option(sky,Doc.WEATHER.values(),0,func(i):setting("weather",Doc.WEATHER.keys()[i]))
	hour=option(sky,Doc.TIME.values(),0,func(i):setting("time",Doc.TIME.keys()[i]))
	season_button=button(%Info,"节日设置",show_holidays)
	decor_toggle=button(%Info,"显示街景与灯光",func():pass)
	decor_toggle.toggle_mode=true
	decor_toggle.button_pressed=true
	decor_toggle.toggled.connect(func(v):
		board.show_decor=v
		if not v and (board.tool=="decor" or board.selected.get("kind")=="decor"):
			board.selected={}
			choose("select")
		board.queue_redraw())
	angle=number(%Info,"投影角度",doc.data.angle,-180,180,1,func(v):setting("angle",v))
	var team:=row(%Info)
	label(team,"试战规模",MUTED,14)
	option(team,["3 v 3","5 v 5","9 v 9","18 v 18"],1,func(i):players=[3,5,9,18][i])
	line(%Info)
	counts=label(%Info,"",MUTED,14)
	hint(%Info,"滚轮缩放 · 右键平移\nEsc 选择 · Delete 删除")

func choose_hk(which:String):
	if not Doc.HK.read(doc,which):
		problem("新都市资源缺失")
		return
	board.asset="custom_hk1"
	after_load()

func show_holidays():
	dialog("地图节日设置")
	var allowed:Array=doc.data.get("holidays",[]).duplicate()
	var active:String=doc.data.get("holiday","")
	hint(%Fields,"只有地图和物件都支持的节日才会出现。试战使用当前选择。")
	for k in ["christmas","newyear"]:
		toggle(%Fields,"允许"+Doc.HK.Art.PERIODS[k],k in allowed,func(on):
			if on:allowed.append(k)
			else:allowed.erase(k))
	var menu:=option(%Fields,Doc.HK.Art.PERIODS.values(),Doc.HK.Art.PERIODS.keys().find(active),func(_i):pass)
	actions("应用",func():
		var next:String=Doc.HK.Art.PERIODS.keys()[menu.selected]
		if next!="" and not next in allowed:
			problem("请先允许所选节日，或选择常规。")
			return
		var old:=doc.data.duplicate(true)
		doc.data.holiday=next
		doc.data.holidays=allowed
		doc.checkpoint(old)
		%Shade.hide()
		board.refresh()
		sync())

func decoration_panel(o:Dictionary):
	var choices:=Doc.HK.Art.TYPES.duplicate()
	if Doc.HK.Art.holiday(doc.data)!="christmas":choices.erase("fir")
	if not board.prop in choices:board.prop="street"
	if board.tool=="decor":
		option(detail,choices.values(),choices.keys().find(board.prop),func(i):
			board.prop=choices.keys()[i]
			board.selected={}
			sync())
	if o.get("kind")!="decor":return
	label(detail,Doc.HK.Art.TYPES[o.asset],FG)
	var sign:bool=o.asset in Doc.HK.Art.Signs.RECTS
	if sign or o.asset in ["street","twin","light"]:
		var picker:=ColorPickerButton.new()
		picker.edit_alpha=false
		picker.color=Color(o.get("color",Doc.HK.Art.Signs.COLORS.get(o.asset,"ffdc99")))
		picker.custom_minimum_size.y=30
		detail.add_child(picker)
		picker.popup_closed.connect(func():
			if board.selected==o:update_field(o,"color",picker.color.to_html(false)))
		number(detail,"照射半径",o.get("radius",68 if sign else 145),1,500,1,func(v):update_field(o,"radius",v))
		number(detail,"亮度 %",o.get("power",1)*100,0,300,5,func(v):update_field(o,"power",v/100.0))
		if o.asset=="light":
			var modes:=Doc.HK.Art.MODES
			option(detail,modes.values(),modes.keys().find(o.mode),func(i):update_field(o,"mode",modes.keys()[i]))
		elif not sign:
			toggle(detail,"节日挂饰",o.get("festive",true),func(v):update_field(o,"festive",v))
	if o.asset!="fir":
		var events:=Doc.HK.Art.PERIODS
		label(detail,"物件显示条件",MUTED,14)
		option(detail,["始终显示","仅圣诞节","仅新年"],events.keys().find(o.get("season","")),func(i):update_field(o,"season",events.keys()[i]))

func building_dialog():
	board.cancel()
	if is_instance_valid(maker):return
	var selected:Dictionary=board.selected if board.selected.get("kind")=="building" else {}
	var source:String=selected.get("asset",board.asset)
	maker=Maker.instantiate()
	$Interface.add_child(maker)
	maker.setup(self,source,selected)

func building_done(created:String,selected:Dictionary):
	board.asset=created
	if selected.is_empty():
		board.tool="building"
		board.selected={}
	else:
		board.tool="select"
		board.selected=selected
	board.refresh()
	sync(true)
	%Assets.get_parent().set_deferred("scroll_horizontal",0)
	%Status.text="已应用「"+doc.building_name(created)+"」。保存地图后可从其他草稿导入。"

func copy_building():
	dialog("从其他地图导入建筑")
	var options:=[]
	var models:=[]
	if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(Doc.FOLDER)):
		for f in DirAccess.get_files_at(Doc.FOLDER):
			if not f.ends_with(".json"):continue
			var source=JSON.parse_string(FileAccess.get_file_as_string(Doc.FOLDER.path_join(f)))
			if not source is Dictionary or not source.get("templates") is Dictionary:continue
			for t in source.templates.values():
				if Doc.Library.valid(t):
					options.append(f.get_basename().left(16)+"   /   "+t.title.left(15))
					models.append(t)
	if models.is_empty():
		hint(%Fields,"先在建筑制作器里新建建筑并保存地图，再到这里导入。")
		button(%Fields,"返回",%Shade.hide)
		return
	var menu:=option(%Fields,options,0,func(_i):pass)
	menu.clip_text=true
	actions("导入并放置",func():
		var created:=doc.put_template(models[menu.selected],"",{},false)
		if created.is_empty():
			problem("找不到该建筑的本地贴图")
			return
		%Shade.hide()
		building_done(created,{}))

func make_shelf():
	empty(%Assets)
	card_buttons.clear()
	if board.asset not in Doc.BUILDINGS and board.asset not in doc.data.templates:board.asset="office_pair"
	var keys:Array=doc.data.templates.keys()
	keys.reverse()
	keys.append_array(Doc.BUILDINGS.keys())
	for key in keys:
		var caption:=doc.building_name(key)
		var b:=button(%Assets,caption.left(9),place_asset.bind(key))
		b.tooltip_text=caption
		if key in doc.data.templates:b.add_theme_color_override("font_color",ACCENT)
		b.toggle_mode=true
		b.custom_minimum_size=Vector2(88,80)
		b.icon=board.tex(doc.picture({"kind":"building","asset":key}))
		b.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment=VERTICAL_ALIGNMENT_TOP
		b.expand_icon=true
		b.add_theme_constant_override("icon_max_width",50)
		b.texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
		b.add_theme_font_size_override("font_size",13)
		card_buttons[key]=b

func place_asset(key:String):
	board.asset=key
	choose("building")

func set_layer(visible_now:bool,k:String):
	board.cancel()
	board.ground.layers[k]=visible_now
	if k=="water":layer_buttons.shore.disabled=not visible_now
	var kind:String=board.selected.get("kind","")
	if not visible_now and PATH_LAYER.get(board.tool,"")==k:
		board.tool="select"
		board.selected={}
		sync()
	elif kind in Doc.PATHS and not board.ground.path_visible(kind):
		board.selected={}
		sync()
	board.refresh(true)
	%Status.text="图层显隐仅影响编辑视图。试战保留全部地形与物件。"

func choose(key:String):
	board.cancel()
	if key!="select":board.selected={}
	board.tool=key
	if key=="decor":decor_toggle.button_pressed=true
	var layer:String=PATH_LAYER.get(key,"")
	if layer!="":layer_buttons[layer].button_pressed=true
	board.queue_redraw()
	sync()

func setting(key:String,value):
	var old := doc.data.duplicate(true)
	doc.data[key]=value
	doc.checkpoint(old)
	if key=="time":
		for k in doc.data.templates:card_buttons[k].icon=board.tex(doc.picture({"kind":"building","asset":k}))
	board.refresh(key=="angle")
	stats()

func update_field(item:Dictionary,key:String,value):
	var old := doc.data.duplicate(true)
	item[key]=value
	doc.checkpoint(old)
	board.refresh(key in ["width","banks"])
	stats()

func stats():
	title_label.text=doc.data.title+("  *" if doc.dirty() else "")
	undo_button.disabled=doc.past.is_empty()
	redo_button.disabled=doc.future.is_empty()
	var n:={"west":0,"east":0,"point":0,"building":0}
	for item in doc.data.items:
		if n.has(item.kind):n[item.kind]+=1
	counts.text="%d × %d 格    %d 栋建筑\n基地 %d / %d    据点 %d"%[doc.data.cols,doc.data.rows,n.building,n.west,n.east,n.point]

func sync(all:=false):
	stats()
	board.update_street()
	tools.tile.visible=doc.data.has("hktiles")
	season_button.text="节日设置   ·   "+Doc.HK.Art.PERIODS[Doc.HK.Art.holiday(doc.data)]
	if all:
		make_shelf()
		weather.select(Doc.WEATHER.keys().find(doc.data.weather))
		hour.select(Doc.TIME.keys().find(doc.data.time))
		angle.set_value_no_signal(doc.data.angle)
	for k in tools:tools[k].set_pressed_no_signal(k==board.tool)
	for k in card_buttons:card_buttons[k].set_pressed_no_signal(board.tool=="building" and board.asset==k)
	empty(detail)
	var key:=board.tool
	var o:=board.selected
	var caption:String=NAMES[key]
	if key=="building":caption=doc.building_name(board.asset)
	if key=="select" and not o.is_empty():
		caption=doc.building_name(o.asset) if o.kind=="building" else NAMES[o.kind]
	var active:=label(detail,caption,GOLD,18)
	active.clip_text=true
	active.tooltip_text=caption
	if key=="building" or o.get("kind")=="building":
		button(detail,"编辑建筑与贴图",building_dialog,true)
		button(detail,"从草稿导入建筑",copy_building)
	if key=="decor" or o.get("kind")=="decor":decoration_panel(o)
	if key=="tile":
		var tiles:=Doc.HK.TILES
		option(detail,tiles.keys(),tiles.values().find(board.tile_id),func(i):board.tile_id=tiles.values()[i])
	if key in Board.PAINT:
		number(detail,"笔刷半径",board.radius,1,10,1,func(v):board.radius=int(v);board.queue_redraw())
		toggle(detail,"连片填充",board.bucket,func(v):board.bucket=v;board.queue_redraw())
	if key=="water":toggle(detail,"擦除水面",board.erase_water,func(v):board.erase_water=v)
	if key=="river":
		number(detail,"下笔河宽",board.river_width,64,640,16,func(v):board.river_width=int(v))
		toggle(detail,"自动生成两岸道路",board.banks,func(v):board.banks=v)
	elif key in Doc.PATHS:
		number(detail,"下笔宽度",board.width,32,160,16,func(v):board.width=int(v))
	hint(detail,HINTS.get(key,"按住左键涂画，松开算一笔。地面会自动补边。"))
	if not o.is_empty():
		if o.kind=="river":
			number(detail,"选段河宽",o.width,64,640,16,func(v):update_field(o,"width",int(v)))
			toggle(detail,"选段两岸道路",o.banks,func(v):update_field(o,"banks",v))
		elif o.kind in Doc.PATHS:
			number(detail,"选段宽度",o.width,32,160,16,func(v):update_field(o,"width",int(v)))
		if o.kind=="building":
			number(detail,"耐久",o.hp,1000,200000,1000,func(v):update_field(o,"hp",int(v)))
		button(detail,"删除所选",board.remove_selected)
	%Status.text="左键操作  ·  右键拖动画布  ·  滚轮缩放    /    点选下方建筑即可放置，横向滚动查看更多"

func history(redo:bool):
	board.cancel()
	board.selected={}
	doc.history(redo)
	board.refresh(true)
	sync(true)

func dialog(caption:String):
	board.cancel()
	empty(%Fields)
	label(%Fields,caption,ACCENT,21)
	%Shade.show()
	popup_error=label(%Fields,"",GOLD,14)
	popup_error.hide()

func problem(message:String):
	popup_error.show()
	popup_error.text=message

func actions(title:String,fn:Callable):
	var r:=row(%Fields)
	stretch(button(r,"取消",%Shade.hide))
	stretch(button(r,title,fn,true))
	%Fields.move_child(popup_error,%Fields.get_child_count()-2)

func guard(fn:Callable):
	if not doc.dirty():
		fn.call()
		return
	dialog("当前地图尚未保存")
	label(%Fields,"是否放弃修改？",FG)
	actions("放弃修改",func():%Shade.hide();fn.call())

func map_name(value:String) -> LineEdit:
	var field:=LineEdit.new()
	field.text=value
	field.placeholder_text="地图名称"
	field.max_length=40
	%Fields.add_child(field)
	field.select_all()
	field.grab_focus.call_deferred()
	return field

func after_load():
	%Shade.hide()
	board.selected={}
	board.tool="select"
	board.refresh(true)
	board.fit()
	sync(true)

func new_dialog():
	dialog("新建地图")
	var input:=map_name("新地图")
	var sizes:=option(%Fields,["64 × 40","96 × 60","128 × 80","160 × 100"],1,func(_i):pass)
	hint(%Fields,"空白地图已放置双方基地和中央据点，可直接试战。")
	var hk:=row(%Fields)
	stretch(button(hk,"[M]新都市",choose_hk.bind("NEWCITY_01")))
	stretch(button(hk,"[M]新都市[圣诞夜]",choose_hk.bind("HK_XMAS"),true))
	stretch(button(hk,"[M]新都市[新年]",choose_hk.bind("HK_NEWYEAR")))
	button(%Fields,"重新打开河港示例",func():doc.reset(Doc.SIZES[1],"河港演习",true);after_load())
	actions("创建",func():
		var title:=input.text.strip_edges()
		if not title.is_valid_filename() or title.is_empty() or title.begins_with("."):
			problem("请输入有效的地图名")
			return
		doc.reset(Doc.SIZES[sizes.selected],title)
		after_load())

func open_dialog():
	dialog("打开本地草稿")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Doc.FOLDER))
	var files:=DirAccess.get_files_at(Doc.FOLDER)
	var list:=[]
	for f in files:
		if f.ends_with(".json"):list.append(f.get_basename())
	if list.is_empty():
		label(%Fields,"还没有草稿。先保存一张地图。")
		button(%Fields,"返回",%Shade.hide)
		return
	var menu:=option(%Fields,list,0,func(_i):pass)
	menu.clip_text=true
	actions("打开",func():
		if not doc.open_draft(list[menu.selected]):
			problem("草稿损坏或格式不兼容，已保留当前地图")
			return
		after_load())

func save_dialog():
	dialog("保存本地草稿")
	var input:=map_name(doc.data.title)
	hint(%Fields,"保存后可在「打开」中继续编辑。试战不写入玩家进度。")
	actions("保存",func():
		var title:=input.text.strip_edges()
		if title.is_valid_filename() and FileAccess.file_exists(Doc.FOLDER.path_join(title+".json")):
			dialog("覆盖同名草稿？")
			label(%Fields,title)
			actions("确定覆盖",store_map.bind(title))
		else:store_map(title))

func store_map(title:String):
	var problem_text:=doc.save_as(title)
	if not problem_text.is_empty():
		if %Shade.visible:problem(problem_text)
		else:%Status.text=problem_text
		return
	%Shade.hide()
	stats()
	%Status.text="已保存    "+ProjectSettings.globalize_path(Doc.FOLDER.path_join(doc.stored+".json"))

func save():
	if doc.stored.is_empty():save_dialog()
	else:store_map(doc.stored)

func launch():
	if busy or is_instance_valid(play) or is_instance_valid(maker):return
	board.cancel()
	var error:=Bake.validate(doc)
	if not error.is_empty():
		%Status.text="无法试战    "+error
		return
	busy=true
	%Shade.show()
	empty(%Fields)
	label(%Fields,"正在准备本地试战…",ACCENT,19)
	board.refresh(true,true)
	await RenderingServer.frame_post_draw
	var image:=board.surface.get_texture().get_image()
	board.refresh(true)
	if not image or image.is_empty():
		%Status.text="无法读取地图，请检查渲染设备"
		%Shade.hide()
		busy=false
		return
	bake=Bake.new()
	var map:=bake.build(doc,image)
	%Shade.hide()
	$Interface.hide()
	play=Trial.new()
	add_child(play)
	play.finished.connect(end_trial)
	play.begin(map,players)
	busy=false

func end_trial():
	play=null
	bake=null
	$Interface.show()
	board.refresh(true)
	%Status.text="已返回编辑，保留试战前的修改。"

func _unhandled_key_input(event):
	if busy or is_instance_valid(play) or not event.pressed or event.echo:return
	if is_instance_valid(maker):
		if event.keycode==KEY_ESCAPE and not maker.chooser.visible:maker.close()
		return
	if %Shade.visible:
		if event.keycode==KEY_ESCAPE:%Shade.hide()
		return
	var focus:=get_viewport().gui_get_focus_owner()
	if focus is LineEdit and event.keycode not in [KEY_ESCAPE,KEY_F2]:return
	var ctrl:bool=event.ctrl_pressed or event.meta_pressed
	match event.keycode:
		KEY_F2:launch()
		KEY_DELETE:board.remove_selected()
		KEY_ESCAPE:
			if focus:focus.release_focus()
			choose("select")
		KEY_Z:
			if ctrl:history(event.shift_pressed)
		KEY_Y:
			if ctrl:history(true)
		KEY_S:
			if ctrl:save()
		KEY_O:
			if ctrl:guard(open_dialog)
		KEY_N:
			if ctrl:guard(new_dialog)
		KEY_HOME:board.fit()
		_:return
	get_viewport().set_input_as_handled()

func _notification(what):
	if what==NOTIFICATION_WM_CLOSE_REQUEST and is_inside_tree():
		if is_instance_valid(maker):maker.close()
		elif is_instance_valid(play):play.close()
		elif not busy:guard(get_tree().quit)
	if what==NOTIFICATION_APPLICATION_FOCUS_OUT and is_node_ready() and board:
		board.cancel()

func _exit_tree():
	get_tree().auto_accept_quit=true

