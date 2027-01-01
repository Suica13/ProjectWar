extends Control
## Modal selection consumes fire until release so a placement cannot also swing.
const Engineering = preload("res://scripts/components/field_engineering.gd")
const Plans = preload("res://scripts/maps/field_structures.gd")
var axes := [Vector2.ZERO,Vector2.ZERO]
var screen
var field
const Dial = preload("res://scripts/ui/combat_dial.gd")
var dial := Dial.new()
var wheel := false:
	set(value):
		wheel = value
		dial.visible = value
var choice := -1
var blueprint := ""
var pending := {}
var _confirm_point := Vector2.INF
var wait_release := false
var outline
var focus := {}
var touch_point := Vector2.INF
var marker := Vector2.ZERO
var can_place := false
var capture := -1

func _ready():
	field = screen.world.engineering
	dial.hide()
	add_child(dial)
	texture_filter = TEXTURE_FILTER_NEAREST
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	z_index = 16
	hide()

func enabled() -> bool:
	return Engineering.equipped(screen.world.player) and not (screen.weapon_wheel.visible or screen.message_panel.visible or screen.deploying or screen.spectating or screen.world.suspended or screen.world.ended or screen.overview or screen.intro_remaining>0 or screen.tactical.visible or screen.emergency_page.visible or screen.scoreboard.visible or screen.battle_chat.editing or is_instance_valid(screen.settings_overlay) or (is_instance_valid(screen.training_panel) and screen.training_panel.visible))

func modal() -> bool:
	return wheel or not blueprint.is_empty()

func button_rect() -> Rect2:
	var right := size.x-36.0
	if screen.touch_mode and screen.touch_layout.bounds.has("reload"):
		var reload_bounds: Rect2 = screen.touch_layout.bounds.reload
		if reload_bounds.position.x > size.x*0.5: right = reload_bounds.position.x-12.0
	return Rect2(right-172,screen.size.y*0.21,172,52)

func cancel_rect() -> Rect2:
	return Rect2(size.x*0.5-(76 if wheel else 164),size.y*0.80,152,54)

func open():
	_confirm_point = Vector2.INF
	screen._clear_inputs()
	screen.lock_target = null
	screen.held_aim_position = Vector2.INF
	axes.fill(Vector2.ZERO)
	choice = -1
	blueprint = ""
	wheel = true
	touch_point = Vector2.INF
	queue_redraw()

func cancel():
	_confirm_point = Vector2.INF
	can_place = false
	if modal(): wait_release = true
	wheel = false
	blueprint = ""
	capture = -1
	queue_redraw()

func _blueprints() -> Array:
	return Plans.SPACE_BLUEPRINTS if screen.world.player.in_space else Plans.BLUEPRINTS

func select_at(direction:Vector2):
	var count:int = _blueprints().size()
	choice = -1 if direction.length()<0.26 else posmod(roundi((direction.angle()-PI)*count/TAU),count)
	queue_redraw()

func select_item():
	if choice < 0: return
	wheel = false
	blueprint = _blueprints()[choice]
	screen.stick_aim_offset = Vector2.from_angle(screen.world.player.facing)*155
	wait_release = true
	update_marker()
	queue_redraw()

func update_marker(confirm := false):
	# Latch the click and wall orientation together until the next space query.
	if not _confirm_point.is_finite():
		marker = screen._aim_world_position()
		if touch_point.is_finite():
			marker = screen.world.get_global_transform_with_canvas().affine_inverse() * ((touch_point + global_position)/screen.view_shrink)
		if blueprint.begins_with("wall"):
			var delta: Vector2 = marker - screen.world.player.position
			blueprint = "wall1v" if absf(delta.x)>absf(delta.y) else "wall1h"
		if confirm: _confirm_point = marker
	else:
		marker = _confirm_point
	if WarBattleWorld.physics_locked(): return
	can_place = field.valid_site(screen.world.player,marker,blueprint)
	if _confirm_point.is_finite():
		_confirm_point = Vector2.INF
		if can_place:
			pending = {"build_kind":blueprint,"build_point":marker}
			cancel()

func place():
	if not blueprint.is_empty(): update_marker(true)

func input(event:InputEvent) -> bool:
	if not enabled() or get_viewport().gui_get_focus_owner() is LineEdit: return false
	var key:bool = event is InputEventKey and event.pressed and not event.echo
	var pad:bool = event is InputEventJoypadButton and event.pressed
	if (key and (event.keycode==KEY_B or event.physical_keycode==KEY_B) and not screen.key_actions.has(KEY_B)) or (pad and screen.PadBindings.event_code(event)==screen.pad_keys.form):
		if pad: Gamepad.capture(event)
		if modal(): cancel()
		else: open()
		return true
	if (event is InputEventScreenTouch or (event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and not screen.touch_mode)) and event.pressed and not modal() and button_rect().has_point(event.position-global_position):
		open()
		return true
	if not modal(): return false
	if (key and event.keycode==KEY_ESCAPE) or (pad and event.button_index==JOY_BUTTON_B) or (event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_RIGHT and event.pressed):
		cancel()
		return true
	if event is InputEventJoypadMotion or event is InputEventJoypadButton:
		Gamepad.capture(event)
		if wheel and event is InputEventJoypadMotion and event.axis in [JOY_AXIS_LEFT_X,JOY_AXIS_LEFT_Y,JOY_AXIS_RIGHT_X,JOY_AXIS_RIGHT_Y]:
			var stick := int(event.axis>=JOY_AXIS_RIGHT_X)
			axes[stick][event.axis%2] = event.axis_value
			if axes[stick].length()>0.35: select_at(axes[stick])
		if pad and event.button_index==JOY_BUTTON_A:
			if wheel: select_item()
			else: place()
		return true
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		var point:Vector2 = event.position-global_position
		if event is InputEventScreenTouch:
			if event.canceled:
				capture = -1
				return true
			if event.pressed:
				if cancel_rect().has_point(point): cancel(); return true
				if not wheel and Rect2(cancel_rect().position+Vector2(176,0),cancel_rect().size).has_point(point):
					place()
					return true
				capture = event.index
		if event.index == capture:
			if wheel:
				select_at((point-size*0.5)/radius())
				if event is InputEventScreenTouch and not event.pressed: select_item()
			else: touch_point = point
			if event is InputEventScreenTouch and not event.pressed: capture = -1
		return true
	if event is InputEventMouseMotion or event is InputEventMouseButton:
		if screen.touch_mode and event.device==InputEvent.DEVICE_ID_EMULATION: return true
		var point:Vector2 = event.position-global_position
		if wheel: select_at((point-size*0.5)/radius())
		if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
			if wheel: select_item()
			else: place()
		return true
	return event is InputEventKey

func filter_command(command:Dictionary):
	if modal() or wait_release:
		wait_release = command.fire or command.secondary
		command.fire = false
		command.secondary = false
	if not pending.is_empty():
		if enabled(): command.merge(pending,true)
		pending.clear()

func refresh():
	if not enabled():
		if modal(): cancel()
		if visible: hide()
		if outline != null and outline.visible: outline.clear()
		pending.clear()
		return
	show()
	if modal() and not Engineering.available(screen.world.player): cancel()
	if not blueprint.is_empty(): update_marker()
	focus = {} if modal() else field.target_at(screen.world.player,screen._aim_world_position())
	if not focus.get("friendly",false) or (focus.object is WarCombatActor and focus.object.fog_hidden): focus = {}
	if not focus.is_empty() and not focus.object is Dictionary:
		if outline == null:
			outline = preload("res://scripts/ui/interaction_outline.gd").new()
			screen.world.add_child(outline)
		outline.highlight(focus.object.visual,focus.object.visual.sprites,Color("57ffe0"))
	elif outline != null and outline.visible: outline.clear()
	queue_redraw()

func radius() -> float:
	return minf(228,size.y*0.27)

func caption(at:Vector2, label:String, width:float, color:=Color.WHITE, font_size:=18):
	var font := get_theme_default_font()
	var start := at+Vector2(-width/2,font_size*0.34)
	draw_string_outline(font,start,label,HORIZONTAL_ALIGNMENT_CENTER,width,font_size,4,Color("081728"))
	draw_string(font,start,label,HORIZONTAL_ALIGNMENT_CENTER,width,font_size,color)

func button(box:Rect2, label:String, tint:Color):
	draw_rect(box,Color("0c2337ed"))
	draw_rect(box,tint,false,2)
	caption(box.get_center(),label,box.size.x-4,tint,16)

func icon(at:Vector2, kind:String, tint:Color, factor:float):
	if Plans.STRUCTURES.has(kind):
		Plans.draw_structure(self,kind,at,tint,factor)
		return
	var model:String = Plans.TOWERS[kind][1]
	var art:Array = Plans.MOUNTS[model]
	var scale_factor := Engineering.DEFENSE.GUN_SCALE*factor
	var pad_scale := scale_factor*Plans.pad_ratio(model)
	var pad_size:Vector2 = art[0].get_size()*pad_scale
	var socket_offset := Plans.pad_offset(model)*pad_scale
	draw_texture_rect(art[0],Rect2(at+socket_offset-pad_size/2,pad_size),false,tint)
	draw_set_transform(at,PI/2 if screen.world.player.team==0 else -PI/2)
	for layer in [1,3]:
		if layer>=art.size(): continue
		var gun_size:Vector2 = art[layer].get_size()*scale_factor
		draw_texture_rect(art[layer],Rect2(-gun_size/2,gun_size),false,tint)
	draw_set_transform(Vector2.ZERO)

func _draw_build_wheel(center:Vector2):
	var actor = screen.world.player
	var budget := int(actor.ammo[actor.slot])
	var r := radius()
	var items:Array = _blueprints()
	var step := TAU/items.size()
	var bearing := Vector2.from_angle(PI+choice*step) if choice>=0 else Vector2.ZERO
	var cost := Plans.cost(items[choice]) if choice>=0 else 0
	var accent := Dial.ALERT if budget<cost else Dial.ACCENT
	dial.layout(center,r,step,bearing,accent)
	# The central counter is independent of where the player points.
	draw_circle(center,r*0.344,Color("061621da"),true,-1,true)
	var px := clampi(roundi(r*0.084),13,18)
	Dial.label(self,center-Vector2(0,r*0.104),tr("资源量"),r*0.58,px-1,Color("a7cdde"))
	Dial.label(self,center+Vector2(0,r*0.034),str(budget),r*0.60,px+8,accent)
	var rail := Rect2((center+Vector2(-r*0.225,r*0.155)).round(),Vector2(roundf(r*0.45),4))
	draw_rect(rail,Color("28465b"))
	var capacity := maxi(1,actor.capacity(actor.slot))
	draw_rect(Rect2(rail.position,Vector2(rail.size.x*budget/capacity,4)),accent)
	for i in items.size():
		var angle := PI+i*step
		var at := center+Vector2.from_angle(angle)*r*0.674
		# Leave room for the cost line along the bottom rim.
		at.y -= maxf(0.0,sin(angle))*r*0.026
		var kind:String = items[i]
		var price := Plans.cost(kind)
		var active := choice==i
		var tint := accent if active else Color("c7e3eb")
		if active: Dial.pointer(self,center,r,angle,step,tint)
		var span:Vector2 = Plans.STRUCTURES[kind][3] if Plans.STRUCTURES.has(kind) else Plans.footprint(kind)
		var scale_factor := r*0.25/maxf(span.x,span.y)
		# The radar's source image has large transparent margins.
		if kind=="radar": scale_factor *= 1.35
		var anchor := at-Vector2(0,r*0.11)
		if kind=="wall1h": anchor -= Plans.STRUCTURES[kind][4]*scale_factor
		icon(anchor,kind,Color.WHITE if active else Color("c4d9e4"),scale_factor)
		Dial.label(self,at+Vector2(0,r*0.065),tr(Plans.label(kind)),r*0.62,px,tint)
		var stats := tr("%d次 · %d资源") % [Plans.BUILD_STROKES[kind],price]
		Dial.label(self,at+Vector2(0,r*0.172),stats,r*0.60,px-1,Dial.ALERT if budget<price else Color("ffd28c"))
	if not screen.touch_mode:
		var prompt := tr("A 确认 · B 取消" if Gamepad.active else "左键确认 · 右键取消")
		Dial.title(self,(center+Vector2(0,r+36)).round(),prompt,accent)

func _draw():
	var cyan := Color("74edff")
	var center := size*0.5
	if not modal():
		var shortcut:String = "" if screen.touch_mode else (screen.PadBindings.caption(screen.pad_keys.form)+"  " if Gamepad.active else ("" if screen.key_actions.has(KEY_B) else "B  "))
		button(button_rect(),shortcut+tr("建造"),cyan)
		if not focus.is_empty():
			var point:Vector2 = screen.world_to_hud(focus.point)-global_position
			if focus.object is Dictionary:
				var wall:Rect2 = focus.object.wall
				var origin:Vector2 = screen.world_to_hud(wall.position)-global_position
				draw_rect(Rect2(origin,screen.world_to_hud(wall.end)-global_position-origin).grow(3),cyan,false,2)
				point = screen.world_to_hud(wall.get_center())-global_position
			var text := "按住修理"
			if focus.object is Dictionary and not focus.object.get("online",true): text = "按住施工"
			if screen.world.player.position.distance_to(focus.point) > Engineering.REACH: text = "距离过远"
			elif focus.object.hp >= (focus.object.max_hp if focus.object is Dictionary else focus.object.attributes.hp): text = "耐久已满"
			var dy := maxf(66,58*screen.world.camera.zoom.x*screen.view_shrink)
			if focus.object is Dictionary and not focus.object.get("online",true) and screen.world.player.ammo[screen.world.player.slot] < Plans.STROKE_COST: text = "资源不足"
			caption(point+Vector2(0,dy),tr(text),210,cyan,16)
		return
	if wheel:
		_draw_build_wheel(center)
	else:
		var at:Vector2 = screen.world_to_hud(marker)-global_position
		var origin:Vector2 = screen.world_to_hud(screen.world.player.position)-global_position
		var zoom:float = screen.world.camera.zoom.x * screen.view_shrink
		var tint := cyan if can_place else Color("ff7764")
		draw_arc(origin,Engineering.BUILD_DISTANCE*zoom,0,TAU,96,Color(cyan,0.45),1.5,true)
		draw_dashed_line(origin,at,Color(tint,0.65),2)
		if blueprint == "depot":
			draw_arc(at,Engineering.DEPOT_RADIUS*zoom,0,TAU,96,Color(tint,0.62),2.0,true)
		icon(at,blueprint,Color(tint,0.82),zoom)
		var half := Plans.footprint(blueprint)*0.5*zoom
		draw_rect(Rect2(at-half,half*2),tint,false,2)
		caption(at-Vector2(0,half.y+22),tr(Plans.label(blueprint)) if can_place else tr("无法放置"),230,tint)
	if screen.touch_mode:
		button(cancel_rect(),tr("取消"),Color.WHITE)
		if not wheel: button(Rect2(cancel_rect().position+Vector2(176,0),cancel_rect().size),tr("放置蓝图"),cyan)
	elif not wheel:
		caption(center+Vector2(0,radius()+36),tr("A 确认 · B 取消" if Gamepad.active else "左键确认 · 右键取消"),450)
