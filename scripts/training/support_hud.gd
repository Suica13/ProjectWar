extends Control
## Training shortcuts on the existing support cards, plus the battle CUT-IN.
var screen
var support
var map
var mode := ""
var cursor := Vector2.ZERO
var hint: Label
var buttons := {}
var prompt: Label
var alert: Label
var drop_pressed := false
var wait_release := false

func _ready():
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	support = screen.world.strategic
	map = screen.tactical_map.get_node("Column/Body/MapFrame/Map")
	var deck = screen.tactical_map.get_node("Column/Body/Support")
	hint = deck.get_node("Header/Row/Hint")
	hint.text = tr("训练免费")
	for slot in [0,1,4]:
		var card = deck.get_node("Support"+str(slot))
		var key: String = {0:"bombing",1:"field",4:"device"}[slot]
		var button := Button.new()
		button.name = "CallSupport"
		button.flat = true
		button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
		button.pressed.connect(select.bind(key))
		for item in card.find_children("*","Control",true,false): item.mouse_filter = MOUSE_FILTER_IGNORE
		card.add_child(button)
		button.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		card.get_node("Row/Info/Cost").text = tr("免费 · 选择位置")
		buttons[key] = card
		card.modulate = Color("9beeff")
	map.mouse_filter = MOUSE_FILTER_STOP
	map.gui_input.connect(map_input)
	map.interaction_overlay.draw.connect(preview)
	screen.tactical_map.visibility_changed.connect(cancel)
	prompt = banner(17,Color("0b2537ed"),Color("85eff9"))
	alert = banner(21,Color("401923ed"),Color("ffb169"))
	alert.z_index = 12

func banner(font_size: int,background: Color,border: Color) -> Label:
	var node := Label.new()
	node.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	node.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	node.add_theme_font_size_override("font_size",font_size)
	node.add_theme_color_override("font_color",Color.WHITE)
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(1)
	style.border_width_left = 5
	style.border_width_right = 5
	style.content_margin_left = 18
	style.content_margin_right = 18
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	node.add_theme_stylebox_override("normal",style)
	node.hide()
	add_child(node)
	return node

func cancel():
	mode = ""
	hint.text = tr("训练免费")
	for card in buttons.values(): card.modulate = Color("9beeff")
	map.interaction_overlay.queue_redraw()
	drop_pressed = false

func select(key: String):
	cancel()
	mode = key
	hint.text = tr("点击地图投放")
	buttons[key].modulate = Color("ffcd73")
	var rect: Rect2 = map.map_rect()
	cursor = rect.position+screen.world.player.position*rect.size/Vector2(map.map.width,map.map.height)
	map.interaction_overlay.queue_redraw()

func preview():
	if mode.is_empty(): return
	var overlay = map.interaction_overlay
	var rect: Rect2 = map.map_rect()
	var radius: float = (support.FIELD_RADIUS if mode=="field" else support.BLAST_RADIUS)*rect.size.x/map.map.width
	if mode == "bombing":
		var factor: float = rect.size.x/map.map.width
		var side: int = support.AirRaid.side_for(screen.world.player,screen.world.network==null)
		var dir := Vector2.RIGHT if side==0 else Vector2.LEFT
		var extent: float = support.AirRaid.SPACING*2*factor
		for lane in support.AirRaid.ROWS:
			var center := cursor+Vector2(0,lane*support.AirRaid.LANE*factor)
			overlay.draw_line(center-dir*extent,center+dir*extent,Color("f2b665"),2,true)
			for col in support.AirRaid.OFFSETS:
				overlay.draw_circle(center+dir*col*support.AirRaid.SPACING*factor,4,Color("ffde8b"))
			var nose := center+dir*(extent+16)
			for wing in [-1,1]:overlay.draw_line(nose,nose-dir*10+Vector2(0,wing*6),Color.WHITE,2,true)
	else:
		overlay.draw_arc(cursor,radius,0,TAU,120,Color("ffe7a8"),2,true)
	overlay.draw_circle(cursor,9,Color("ffc060"),false,2,true)
	for axis in [Vector2.RIGHT,Vector2.DOWN]:overlay.draw_line(cursor-axis*16,cursor+axis*16,Color.WHITE,2)

func map_input(event: InputEvent):
	if mode == "": return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		cancel()
		map.accept_event()
		return
	var tap: bool = (event is InputEventScreenTouch and event.pressed) or (event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT)
	if not tap and not event is InputEventMouseMotion: return
	var rect: Rect2 = map.map_rect()
	if not rect.has_point(event.position): return
	cursor = event.position
	map.interaction_overlay.queue_redraw()
	if not tap: return
	var point := (cursor-rect.position)/rect.size*Vector2(map.map.width,map.map.height)
	if not screen.world.is_authority:
		screen.world.network.command({"support_kind":mode,"support_point":point})
	elif not support.deploy(mode,point):
		hint.text = tr("请避开建筑")
		return
	map.accept_event()
	screen._close_tactical()
	screen.artillery_wait_release = true

func _process(_delta):
	if not is_instance_valid(support):return
	if mode == "" and screen.tactical_map.visible:
		hint.text = (tr("干扰")+" %d s"%ceili(support.remaining)) if support.remaining > 0 else tr("训练免费")
	var countdown := INF
	for d in support.devices:
		if d.fuse>=0:countdown=minf(d.fuse,countdown)
	alert.visible = is_finite(countdown) and not screen.tactical.visible and not screen.emergency_page.visible
	if alert.visible:
		alert.text = "⚠  "+tr("侦测到战略兵器启动中")+"    %.1f s"%countdown
		alert.reset_size()
		var frame = screen.hud.get_node("MatchFrame")
		alert.position = Vector2((size.x-alert.size.x)/2,maxf(frame.position.y+frame.size.y+6,62))
		alert.modulate = Color(1,0.9+0.1*cos(countdown*10),0.85)
	var a = screen.world.player
	if a.cargo == null: drop_pressed = false
	var item = a.cargo
	prompt.hide()
	if screen.tactical.visible or screen.deploying or screen.world.suspended or screen.emergency_page.visible or screen.battle_chat.editing or a.hp<=0:return
	var focus = support.nearby(a) if item==null and not support.devices.is_empty() else null
	if item!=null:
		if item.action=="pickup":prompt.text=tr("拾取中")
		elif item.action=="place":prompt.text=tr("放下并启动") if item.planting else tr("放下中")
		elif item.hold>0:prompt.text=tr("启动准备")+"    %.1f / 3.0 s"%item.hold
		else:prompt.text=tr("长按主射 3 秒启动 · 右键或副射放下")
	elif focus!=null:
		var key = preload("res://scripts/core/battle_bindings.gd").caption(screen.keys.interact)
		if Gamepad.active:key=preload("res://scripts/core/gamepad_bindings.gd").caption(screen.pad_keys.pilot)
		prompt.text = (tr("点击拾取") if screen.touch_mode else "["+key+"] "+tr("拾取"))+" · "+tr("战略兵器")
	else:return
	prompt.show()
	prompt.reset_size()
	prompt.position = Vector2((size.x-prompt.size.x)/2,size.y*0.67)
