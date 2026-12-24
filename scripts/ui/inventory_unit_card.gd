extends Button
const W = preload("res://scripts/ui/menu_widgets.gd")
const CARD_WIDTH := 183
var inventory_index := 0
var configuration: Dictionary = {}
var show_pilot := true
var content: Control

static func summary(config: Dictionary) -> Dictionary:
	var effective := Session.effective_loadout(config)
	var entry: Dictionary = Catalog.index.get(str(effective.unit), {})
	var kit_id: String = effective.get("kit", entry.get("defaultKit", ""))
	if not effective.has("authored_form") and not effective.get("transformed", false):
		for kit in entry.get("kits", []):
			if kit.id == kit_id and kit.has("card"):
				return {"unit":kit.card, "cost":kit.cost}
	return Session.model(config)

var display_stamp := 0
var lazy := false

func refresh_data() -> void:
	var config: Dictionary = configuration if not configuration.is_empty() else Session.hangar_units[inventory_index]
	var assigned := false
	for placed in Session.formation:
		if placed.get("enabled", false) and Session.hangar_number(placed) == inventory_index + 1:
			assigned = true
			break
	var stamp := hash([config, Session.mastery_level(str(config.unit)), Session.mastery_experience(str(config.unit)), Session.pilot_avatar, assigned])
	if content != null and display_stamp == stamp: return
	display_stamp = stamp
	if content != null:
		remove_child(content)
		content.queue_free()
	_build(config,assigned)

func _ready() -> void:
	custom_minimum_size = Vector2(CARD_WIDTH, 100)
	clip_contents = true
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not lazy: refresh_data()
	W.select_card(self,false)

# The grid contains dozens of these. Keep text, portrait, mastery and slot
# controls but paint fixed-size badges without nested layout containers.
const STAT_WIDTH := 37
const STAT_GAP := 2
const STATUS_X := 2 * (STAT_WIDTH + STAT_GAP)
const COST_ICON = preload("res://assets/ui/resources/unit_cost.svg")
const TIME_ICON = preload("res://assets/ui/resources/respawn_time.svg")
var amount := 0
var terrain: Dictionary
var tags: Array
var pilot: Texture2D
var title: Label

func _place(parent: Control, node: Control, key: String, rect: Rect2) -> void:
	node.name = key
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.position = rect.position
	node.size = rect.size
	parent.add_child(node)

func _caption(parent: Control, key: String, text_value: String, pixels: int, rect: Rect2) -> Label:
	var caption := Label.new()
	caption.text = text_value
	caption.add_theme_font_size_override("font_size",pixels)
	caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_place(parent,caption,key,rect)
	return caption

func _build(config: Dictionary, assigned: bool) -> void:
	var data := summary(config)
	amount = int(data.cost)
	terrain = data.unit.stats.get("adaptability",{})
	tags = data.unit.get("tags",[])
	content = Control.new()
	content.name = "Content"
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var role := preload("res://scripts/ui/role_badge.gd").new()
	role.custom_minimum_size = Vector2(18,18)
	role.role = data.unit.get("combatRole","normal")
	_place(content,role,"Role",Rect2(0,0,18,18))
	title = _caption(content,"UnitName",str(data.unit.name),12,Rect2(21,0,80,18))
	tooltip_text = title.text
	var portrait = W.icon(str(Catalog.index.get(str(config.unit),{}).get("icon","")),Vector2(62,62))
	_place(content,portrait,"UnitPortrait",Rect2(1,23,62,62))
	if show_pilot:
		pilot = preload("res://scripts/ui/avatar_picker.gd").portrait()
		portrait.draw.connect(_pilot_draw.bind(portrait))
		var details := Control.new()
		_place(content,details,"Details",Rect2(66,22,109,18))
		var status := _caption(details,"FormationStatus","编组中" if assigned else "未编组",9,Rect2(STATUS_X,0,109-STATUS_X,18))
		status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tooltip_text += " · " + tr(status.text)
		var badges := Control.new()
		_place(content,badges,"Terrain",Rect2(66,43,108,18))
		var progress := Session.mastery_progress(str(config.unit))
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.value = float(progress.fraction)*100
		_place(badges,bar,"MasteryProgress",Rect2(68,0,36,18))
		bar.tooltip_text = "机体练度 Lv.%d  " % progress.level + ("MAX" if progress.level >= 5 else "%d / %d EXP" % [progress.current,progress.required])
		var level := _caption(bar,"MasteryLevel","Lv.%d" % progress.level,10,Rect2(0,0,36,18))
		level.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		W.mastery_style(bar,level)
	var parts := Control.new()
	_place(content,parts,"Parts",Rect2(66,64,105,24))
	for i in 4:
		var unlocked := Session.part_slot_unlocked(str(config.unit), i)
		var part := _caption(parts,"Part%d"%i,"+" if unlocked else "锁",14,Rect2(i*27,0,24,24))
		part.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		part.tooltip_text = "零件槽 %d · 预留" % (i + 1) if unlocked else "机体练度 Lv.%d 解锁" % (i + 1)
		part.modulate.a = 1.0 if unlocked else 0.5
	add_child(content)
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT,Control.PRESET_MODE_MINSIZE,4)
	queue_redraw()

func _pilot_draw(portrait: TextureRect) -> void:
	var box := Rect2(-1,43,20,20)
	portrait.draw_rect(box,Color("173542"))
	portrait.draw_texture_rect(pilot,box,false)
	portrait.draw_rect(box,Color("608b9b"),false,1)

func _badge(rect: Rect2, fill: Color, edge: Color, value: String, ink: Color, icon: Texture2D = null) -> void:
	draw_rect(rect,fill)
	draw_rect(rect,edge,false,1)
	if icon != null:
		draw_texture_rect(icon,Rect2(rect.position+Vector2(1,4),Vector2(10,10)),false)
		rect.position.x += 11
		rect.size.x -= 11
	draw_string(get_theme_default_font(),rect.position+Vector2(0,12),value,HORIZONTAL_ALIGNMENT_CENTER,rect.size.x,9,ink)

func _draw() -> void:
	if content == null: return
	var right := size.x - 4
	for i in range(tags.size()-1,-1,-1):
		var key := str(tags[i])
		var tint := Color("355c72")
		var factions = preload("res://scripts/core/faction_rules.gd")
		if factions.matches([key],"order"): tint = Color("225d91")
		elif factions.matches([key],"rebellion"): tint = Color("923f4c")
		elif not key.begins_with("00") and not key.begins_with("UC"): continue
		var width := ceilf(get_theme_default_font().get_string_size(key,HORIZONTAL_ALIGNMENT_LEFT,-1,9).x)+7
		right -= width
		_badge(Rect2(right,4,width,17),tint,tint,key,Color.WHITE)
		right -= 3
	title.size.x = maxf(1,right-25)
	var box := Rect2(4,26,64,64)
	draw_rect(box,Color("173542"))
	draw_rect(box,Color("608b9b"),false,1)
	_badge(Rect2(70,26,STAT_WIDTH,18),Color("51452c"),Color("897341"),str(amount),Color("ffda88"),COST_ICON)
	_badge(Rect2(70+STAT_WIDTH+STAT_GAP,26,STAT_WIDTH,18),Color("214b60"),Color("467b94"),"%ds" % (amount/5) if amount >= 500 else "%d秒" % (amount/5),Color("b9e7fa"),TIME_ICON)
	for i in 2:
		var active: bool = float(terrain.get("ground" if i==0 else "space",0)) >= 90 or (i==0 and float(terrain.get("air",0)) >= 90)
		var a := 1.0 if active else 0.35
		_badge(Rect2(70+i*34,47,32,18),Color(Color("8e6340" if i==0 else "74516f"),a),Color(Color("426778"),a),tr("地面" if i==0 else "宇宙"),Color(Color.WHITE,a))
	for i in 4:
		var part := Rect2(70+i*27,68,24,24)
		draw_rect(part,Color("102e39"))
		draw_rect(part,Color("426778"),false,1)
