extends Control
## Controller wheels open on press. A quick tap without direction retains the cycle shortcut.
const HOLD := 0.30
const FADE_SECONDS := 0.08
const Bindings = preload("res://scripts/core/battle_bindings.gd")
const Pad = preload("res://scripts/core/gamepad_bindings.gd")
var screen
var source := ""
var held_code := 0
var elapsed := 0.0
var selected := -1
var slots := []
var icons := []
var axis := Vector2.ZERO
var wait_release := false
var navigation_keys := {}
var original := -1
var secondary := false
var opening_finger := -1
var selecting_finger := -1
const SWIPE_THRESHOLD := 18.0
var touch_origin := Vector2.INF
var swiping := false

const Dial = preload("res://scripts/ui/combat_dial.gd")
const Card = preload("res://scripts/ui/weapon_card.gd")
var dial := Dial.new()
var refresh_in := 0.0

func _ready():
	add_child(dial)
	resized.connect(queue_redraw)
	texture_filter = TEXTURE_FILTER_NEAREST
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	z_index = 20
	hide()

func allowed() -> bool:
	var a = screen.world.player
	return a != null and a.hp>0 and a.cargo==null and not a.awaiting_deployment and a.entry_remaining<=0 and not (screen.overview or screen.deploying or screen.spectating or screen.world.suspended or screen.world.ended or screen.intro_remaining>0 or screen.battle_chat.editing or screen.scoreboard.visible or screen.message_panel.visible or screen.emergency_page.visible or screen.tactical.visible or screen.builder.modal() or is_instance_valid(screen.settings_overlay) or (is_instance_valid(screen.training_panel) and screen.training_panel.visible) or get_viewport().gui_get_focus_owner() is LineEdit)

func cancel():
	if visible and not source.is_empty(): wait_release = true
	hide()
	opening_finger = -1
	selecting_finger = -1
	touch_origin = Vector2.INF
	swiping = false
	source = ""
	selected = -1
	icons.clear()
	axis = Vector2.ZERO

func finish():
	if visible:
		if selected >= 0:
			screen.choose_weapon_slot(int(slots[selected]),secondary)
		elif source=="pad" and elapsed<HOLD:
			if not secondary: screen._cycle_main_card()
			elif slots.size()!=1 or not screen.world.player.arsenal.cycle_mode(original):
				screen.requested_cycle_secondary = true
	elif secondary:
		screen.requested_cycle_secondary = true
	cancel()

func _begin(is_secondary:bool, device:String, code:int) -> bool:
	var a = screen.world.player
	secondary = is_secondary
	slots = (a.model.secondary_slots if secondary else a.model.main_slots).duplicate()
	if slots.is_empty(): return false
	original = a.secondary_slot if secondary else a.slot
	source = device
	held_code = code
	elapsed = 0
	return true

func open_touch(is_secondary:bool, finger:=-1, origin:=Vector2.INF):
	if not allowed(): return
	cancel()
	if not _begin(is_secondary,"touch",0): return
	opening_finger = finger
	touch_origin = origin
	_show_choices()

func _radius() -> float:
	return minf(160,size.y*0.25)

func _touch(event:InputEvent) -> bool:
	# Keep the movement stick and any previous fire/aim finger releasable.
	if screen.touches.has(event.index) or event.index==screen.mobile_zoom_touch: return false
	var offset:Vector2 = event.position-global_position-size/2
	var r := _radius()
	var inside := offset.length() <= r+16
	if event is InputEventScreenTouch and event.canceled:
		if event.index==opening_finger or event.index==selecting_finger: cancel()
		return true
	# Swipe at the button itself, or drag all the way onto a visible sector.
	# A tap without a swipe keeps the dial available for direct selection.
	if event.index == opening_finger and touch_origin.is_finite() and selecting_finger < 0:
		var swipe: Vector2 = event.position - touch_origin
		var released: bool = event is InputEventScreenTouch and not event.pressed
		if swipe.length_squared() >= SWIPE_THRESHOLD * SWIPE_THRESHOLD: swiping = true
		if swiping:
			if inside and touch_origin.distance_to(global_position+size/2) > r+16:
				point(offset,r*0.35)
			else:
				point(swipe,SWIPE_THRESHOLD)
			if released: finish()
		elif released:
			opening_finger = -1
		return true
	if swiping: return true
	if selecting_finger<0:
		if event is InputEventScreenTouch and event.pressed:
			if not inside:
				cancel()
				return true
			selecting_finger = event.index
	if event.index!=selecting_finger: return true
	point(offset,r*0.35)
	if event is InputEventScreenTouch and not event.pressed:
		if inside: finish()
		else: cancel()
	return true

func _number(event:InputEventKey) -> int:
	var key := event.keycode if event.keycode else event.physical_keycode
	if key>=KEY_1 and key<=KEY_9: return key-KEY_1
	if key>=KEY_KP_1 and key<=KEY_KP_9: return key-KEY_KP_1
	var binding:String = screen.key_actions.get(Bindings.event_code(event),"")
	return int(binding.trim_prefix("slot"))-1 if binding.begins_with("slot") else -1

func pad_held(code:int) -> bool:
	return not navigation_keys.has(code) and Pad.held(code)

func handle(event:InputEvent) -> bool:
	if event is InputEventJoypadButton:
		var button_code := Pad.event_code(event)
		if not event.pressed and navigation_keys.has(button_code):
			Gamepad.capture(event)
			navigation_keys.erase(button_code)
			return true
		if source=="pad" and visible and button_code!=held_code and event.button_index in [JOY_BUTTON_DPAD_UP,JOY_BUTTON_DPAD_RIGHT,JOY_BUTTON_DPAD_DOWN,JOY_BUTTON_DPAD_LEFT]:
			Gamepad.capture(event)
			if event.pressed and not navigation_keys.has(button_code):
				navigation_keys[button_code] = true
				var step := 1 if event.button_index in [JOY_BUTTON_DPAD_RIGHT,JOY_BUTTON_DPAD_DOWN] else -1
				selected = posmod((slots.find(original) if selected<0 else selected)+step,slots.size())
				queue_redraw()
			return true
	if source.is_empty() and not (event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion or event is InputEventMouseButton): return false
	var pad := event is InputEventJoypadButton or event is InputEventJoypadMotion
	var code := Pad.event_code(event) if pad else Bindings.event_code(event)
	if not source.is_empty():
		# _input consumes wheel events before the autoload can see held-button releases.
		if pad: Gamepad.capture(event)
		if not allowed() or not same_loadout():
			cancel()
			return false
		if visible and event is InputEventKey and event.pressed and not event.echo and (source!="key" or code!=held_code):
			var number := _number(event)
			if number>=0:
				if number<slots.size():
					selected = number
					finish()
				return true
		if visible and (event is InputEventScreenTouch or event is InputEventScreenDrag):
			return _touch(event)
		if source=="touch" and (event is InputEventMouseMotion or event is InputEventMouseButton) and event.device==InputEvent.DEVICE_ID_EMULATION:
			return true
		if source!="touch" and (source=="pad")==pad and held_code==code:
			if (event.axis_value<=0.25 if event is InputEventJoypadMotion else not event.is_pressed()): finish()
			return true
		if visible:
			if event.is_action_pressed("ui_cancel") or (event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_RIGHT and event.pressed) or (event is InputEventJoypadButton and event.button_index==JOY_BUTTON_B and event.pressed):
				cancel()
			elif event is InputEventMouseMotion and source!="pad": point(event.position-global_position-size/2,_radius()*0.35)
			elif event is InputEventJoypadMotion and event.axis in [JOY_AXIS_RIGHT_X,JOY_AXIS_RIGHT_Y]:
				if event.axis == JOY_AXIS_RIGHT_X: axis.x = event.axis_value
				if event.axis == JOY_AXIS_RIGHT_Y: axis.y = event.axis_value
				if axis.length()>0.35:
					point(axis,0.35)
			return true
		return false
	if event is InputEventKey and event.echo: return false
	if code==0 or not (event.axis_value>0.25 if event is InputEventJoypadMotion else event.is_pressed()): return false
	var action:String = screen.pad_actions.get(code,"") if pad else screen.key_actions.get(code,"")
	if action!="cycle" and action!=("next" if pad else "primary_wheel"): return false
	if not allowed(): return false
	if event is InputEventMouseButton:
		if screen.touch_mode or get_viewport().gui_get_hovered_control() is BaseButton: return false
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN,MOUSE_BUTTON_WHEEL_LEFT,MOUSE_BUTTON_WHEEL_RIGHT]: return false
	if pad: Gamepad.capture(event)
	if not _begin(action=="cycle","pad" if pad else "key",code): return false
	if pad or not secondary: _show_choices()
	return true

func same_loadout() -> bool:
	var a = screen.world.player
	if secondary: return original==a.secondary_slot and slots==a.model.secondary_slots
	return original==a.slot and slots==a.model.main_slots

func advance(delta:float):
	if source.is_empty(): return
	if not allowed() or not same_loadout():
		cancel()
		return
	if visible:
		if source=="pad": elapsed += delta
		# A held wheel can outlast a reload, supply tick or overheat.
		refresh_in -= delta
		if refresh_in <= 0:
			refresh_in = 1.0/15.0
			queue_redraw()
		if modulate.a<1.0:
			elapsed = minf(elapsed+delta,FADE_SECONDS)
			modulate.a = 1.0-0.8*pow(1.0-elapsed/FADE_SECONDS,2.0)
		return
	elapsed += delta
	if elapsed < HOLD: return
	_show_choices()

func _show_choices():
	elapsed = 0.0
	modulate.a = 0.2 if source=="key" and not secondary else 1.0
	var a = screen.world.player
	for slot in slots:
		var path:String = a.weapon_data(int(slot)).get("icon","")
		icons.append(load(path) if not path.is_empty() and ResourceLoader.exists(path) else null)
	show()
	queue_redraw()

func point(direction:Vector2, deadzone:float):
	var previous := selected
	if direction.length()<deadzone: selected = -1
	else: selected = posmod(roundi((direction.angle()+PI/2)*slots.size()/TAU),slots.size())
	if selected!=previous: queue_redraw()

func filter_command(command:Dictionary):
	if visible or wait_release:
		wait_release = command.fire or command.secondary
		command.fire = false
		command.secondary = false

func _draw():
	if slots.is_empty() or icons.size()!=slots.size(): return
	var center := size/2
	var r := _radius()
	var step := TAU/slots.size()
	var font := get_theme_default_font()
	var a = screen.world.player
	var bearing := Vector2.ZERO
	var accent := Dial.ACCENT
	if selected>=0:
		bearing=Vector2.from_angle(selected*step-PI/2)
		var focused := int(slots[selected])
		if a.arsenal.damage_blocked(focused) or a.arsenal.locked[focused]: accent=Dial.ALERT
	dial.layout(center,r,step,bearing,accent)
	for i in slots.size():
		var angle := step*i-PI/2
		var active := selected==i
		var slot := int(slots[i])
		var direction := Vector2.from_angle(angle)
		var at := center+direction*r*0.676
		var current := original==slot
		var blocked:bool = a.arsenal.damage_blocked(slot)
		var hot:bool = a.arsenal.locked[slot]
		var tint := Dial.ALERT if blocked or hot else (accent if active else Color("c7e3eb"))
		if current:
			draw_arc(center,r*0.39,angle-0.15,angle+0.15,18,Color("ffc66b"),3,true)
		if active: Dial.pointer(self,center,r,angle,step,tint)
		var tex:Texture2D = icons[i]
		if tex:
			var extent := tex.get_size()
			extent *= minf(r*0.46/extent.x,r*0.19/extent.y)*(1.1 if active else 1.0)
			var bounds := Rect2((at-extent/2-Vector2(0,7)).round(),extent.round())
			draw_texture_rect(tex,Rect2(bounds.position+Vector2(1,2),bounds.size),false,Color("0000009a"))
			draw_texture_rect(tex,bounds,false,tint if blocked or hot else Color.WHITE)
			var mode := preload("res://scripts/core/cannon_modes.gd").current(a.weapon_data(slot))
			preload("res://scripts/ui/weapon_mode_badge.gd").draw_badge(self,Rect2(at-Vector2(r*0.24+21,28),Vector2(22,36)),mode)
		_draw_readout(a,slot,i,at,r,tint,active)
	var title_text:=tr("切换副武器" if secondary else "切换主武器")
	if selected>=0: title_text=tr(str(a.weapon_data(int(slots[selected])).name))
	var pivot:=(center+Vector2(0,r+36)).round()
	Dial.title(self,pivot,title_text,accent)
	if source in ["pad","touch"]:
		var hint := tr("方向键选择 · 松开 %s 确认") % Pad.caption(held_code) if source == "pad" else tr("滑动选择 · 松手确认")
		var label_at:=pivot+Vector2(-234,44)
		draw_string_outline(font,label_at,hint,HORIZONTAL_ALIGNMENT_CENTER,468,16,5,Color("061621"))
		draw_string(font,label_at,hint,HORIZONTAL_ALIGNMENT_CENTER,468,16,Color("d4faff"))

func _draw_readout(actor,slot:int,index:int,at:Vector2,r:float,tint:Color,active:bool):
	var arsenal = actor.arsenal
	var counts := Card.ammo_counts(actor,slot)
	var text := Card.ammo_text(actor,slot,counts)
	var px := clampi(roundi(r*0.1),12,16)
	var width := minf(r*0.48,get_theme_default_font().get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x+6)
	var pos := (at+Vector2(0,r*0.15)).round()
	var badge := pos-Vector2((width+4)*0.5,0)
	draw_circle(badge,px*0.65,tint if active else Dial.INK,true,-1,true)
	draw_string(get_theme_default_font(),badge+Vector2(-12,px*0.34),str(index+1),HORIZONTAL_ALIGNMENT_CENTER,24,px-1,Dial.INK if active else tint)
	var empty := counts.x==0 and text!="∞"
	Dial.label(self,pos+Vector2(px*0.8,0),text,width,px,Dial.ALERT if empty else Color.WHITE)
	if not arsenal.plans[slot].has_heat: return
	var heat := clampf(float(arsenal.heats[slot])/100.0,0,1)
	var hot:bool = arsenal.locked[slot]
	var bar := Rect2((at+Vector2(-r*0.19,9)).round(),Vector2(roundf(r*0.38),4))
	draw_rect(bar.grow(1),Dial.INK)
	draw_rect(bar,Color("66343b") if hot else Color("385566"))
	var fuel := Dial.ALERT if hot else (Color("ffc66b") if heat>=0.75 else Dial.ACCENT)
	draw_rect(Rect2(bar.position,Vector2(bar.size.x*heat,bar.size.y)),fuel)
	if hot:
		Dial.label(self,at-Vector2(0,r*0.213),tr("过热"),r*0.59,px-2,Dial.ALERT)
