extends SceneTree
var failed := 0
func _initialize():call_deferred("run")
func check(ok:bool,title:String):
	print("PASS: " if ok else "FAIL: ",title)
	if not ok:failed+=1
func event_button(button:int,pressed:bool):
	var event:=InputEventJoypadButton.new();event.device=7;event.button_index=button;event.pressed=pressed;root.push_input(event,true)
func run():
	create_timer(25).timeout.connect(func():quit(1))
	var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1
	var menu=load("res://scenes/main_menu/menu.tscn").instantiate();root.add_child(menu);menu._launch_battle()
	var screen=menu.battle_screen
	screen.deploying=false;screen.deployment.hide();screen.intro_remaining=0;screen.world.suspended=false;screen.message_panel.hide()
	screen.world.ai_enabled=false
	await process_frame
	var before:float=screen.world.elapsed
	screen._open_settings()
	check(not screen.world.suspended,"opening settings does not suspend simulation")
	for i in range(6):await physics_frame
	check(screen.world.elapsed>before,"simulation advances while settings is open")
	screen.settings_overlay.close();await process_frame
	check(not screen.world.suspended and not is_instance_valid(screen.settings_overlay),"closing settings leaves combat running")
	var tackle_key:=InputEventKey.new();tackle_key.keycode=KEY_E;tackle_key.pressed=true
	screen._input(tackle_key)
	check(screen.requested_tackle,"E keycode requests tackle even without physical code")
	screen._physics_process(1.0/60.0)
	check(screen.world.commands.get(screen.world.player.actor_id,{}).get("tackle",false),"E tackle reaches local battle authority")
	screen._update_cursor()
	for button in [JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_RIGHT_SHOULDER,JOY_BUTTON_DPAD_UP,JOY_BUTTON_DPAD_DOWN,JOY_BUTTON_DPAD_LEFT,JOY_BUTTON_DPAD_RIGHT]:
		event_button(button,true)
		check(root.get_node("Gamepad").held(button),"real viewport input records button %d" % button)
		event_button(button,false)
		check(not root.get_node("Gamepad").held(button),"release clears button %d" % button)
	check(screen.scoreboard.visible,"D-pad left opens scoreboard through viewport")
	event_button(JOY_BUTTON_B,true);event_button(JOY_BUTTON_B,false)
	check(not screen.scoreboard.visible,"B closes scoreboard")
	var tab:=InputEventKey.new();tab.physical_keycode=KEY_I;tab.pressed=true;root.push_input(tab,true)
	check(screen.scoreboard.visible and not screen.requested_cycle_secondary,"I opens scoreboard through viewport")
	tab.pressed=false;root.push_input(tab,true)
	check(not screen.scoreboard.visible,"I release closes scoreboard through viewport")
	screen.world.player.set_deployment_pending(false)
	screen.world.player.entry_remaining=0
	event_button(JOY_BUTTON_Y,true)
	event_button(JOY_BUTTON_DPAD_LEFT,true);event_button(JOY_BUTTON_DPAD_LEFT,false)
	check(not screen.scoreboard.visible and screen.weapon_wheel.visible,"wheel consumes scoreboard direction")
	event_button(JOY_BUTTON_Y,false);check(screen.requested_slot>=0,"viewport Y confirms main weapon")
	event_button(JOY_BUTTON_START,true);check(is_instance_valid(screen.settings_overlay),"viewport Start opens settings");event_button(JOY_BUTTON_START,false)
	event_button(JOY_BUTTON_B,true);check(not is_instance_valid(screen.settings_overlay),"viewport B closes settings");event_button(JOY_BUTTON_B,false)
	screen.world.player.set_deployment_pending(false) # Radar tracks deployed units only.
	var cache=root.get_node("MapCache");cache.set_process(false);cache.refresh()
	var radar=screen.hud.get_node("Radar");radar.show();radar._process(0)
	var revision:int=cache.revision
	screen.world.player.position+=Vector2(300,0);radar._process(0)
	check(radar.player_marker.position.is_equal_approx(radar.size/2),"live player marker stays at radar center between snapshots")
	check(cache.revision==revision,"player marker does not force shared snapshot refresh")
	for i in range(4):await process_frame
	screen._layout()
	var hp:Rect2=screen.hud.get_node("Vitals/HP").get_global_rect()
	var frame:Rect2=screen.hud.get_node("Vitals").get_global_rect()
	var guns:Rect2=screen.weapon_bar.get_global_rect()
	var left:Rect2=screen.secondary_card.get_global_rect()
	var right:Rect2=screen.primary_card.get_global_rect()
	check(left.end.x+6==frame.position.x and right.position.x==frame.end.x+6,"secondary left and primary right of durability")
	check(guns.get_center()==frame.get_center() and frame.encloses(hp) and guns.end.y<screen.size.y,"weapons centered on framed durability")
	var fuel:Rect2=screen.hud.get_node("Vitals/Thruster").get_global_rect()
	check(frame.get_center().x==guns.get_center().x and frame.size.x==330 and hp.size.x==318,"durability is 50 percent wider, weapon cards stay compact")
	check(frame.encloses(fuel) and fuel.position.y>hp.end.y and hp.size.x==fuel.size.x,"fuel bar sits below HP and spans the same width")
	check(left.get_center().y==right.get_center().y and left.size.x==107 and screen.primary_card.size==screen.secondary_card.size,"fixed equal main and subweapon cards")
	check(screen.weapon_bar.get_children().filter(func(child):return child is BaseButton).size()==2,"only two weapon controls")
	screen.touch_mode=false
	screen.requested_slot=-1
	screen.requested_cycle_secondary=false
	screen.primary_card.pressed.emit()
	screen.secondary_card.button_down.emit()
	check(screen.requested_slot==-1 and not screen.secondary_input,"desktop weapon cards do not switch or fire")
	screen.secondary_card.button_up.emit()
	screen.secondary_card.pressed.emit()
	check(not screen.requested_cycle_secondary,"desktop secondary card does not cycle")
	root.get_node("Gamepad").reset()
	var finger:=InputEventScreenTouch.new();finger.index=3;finger.position=screen.size*Vector2(0.36,0.58);finger.pressed=true
	screen._input(finger);screen._layout()
	check(screen.touch_zones.move==finger.position,"floating stick center survives HUD refresh")
	var drag:=InputEventScreenDrag.new();drag.index=3;drag.position=finger.position+Vector2(60,0);screen._input(drag)
	check(screen.move_input.x>0.7,"floating move stick responds to drag")
	check(not screen.touch_zones.has("boost"),"boost only uses the movement stick")
	drag.position=finger.position+Vector2(90,0);screen._input(drag)
	check(screen.boost_input and screen.move_input.x>0.7,"mobile boost and movement work together")
	finger.pressed=false;screen._input(finger)
	check(not screen.boost_input and screen.move_input==Vector2.ZERO,"mobile release clears held controls")
	await process_frame
	var action:=InputEventScreenTouch.new();action.index=4
	action.position=screen.primary_card.get_global_rect().get_center()
	action.pressed=true;screen._input(action)
	var wheel=screen.weapon_wheel
	check(wheel.visible and not wheel.secondary and screen.requested_slot<0,"mobile main weapon card opens immediately")
	action.pressed=false;screen._input(action)
	check(wheel.visible,"lifting the opening finger leaves a tappable wheel")
	action.position=wheel.global_position+wheel.size/2+Vector2.UP*95
	action.pressed=true;screen._input(action)
	action.pressed=false;screen._input(action)
	check(not wheel.visible and screen.requested_slot==screen.world.player.model.main_slots[0],"mobile tap selects primary")
	screen.requested_slot=-1
	screen.world.player.configure(session.default_config("RX_78NT_1"))
	screen.world.player.set_deployment_pending(false)
	screen.world.player.entry_remaining=0
	screen._update_instruments(0.05)
	for key in ["main_wheel","sub_wheel"]:
		action.position=screen.touch_zones[key]
		action.pressed=true;screen._input(action)
		action.pressed=false;screen._input(action)
		check(wheel.visible and wheel.secondary==(key=="sub_wheel"),"dedicated button opens "+key)
		wheel.cancel()
	action.position=screen.secondary_card.get_global_rect().get_center()
	action.pressed=true;screen._input(action)
	check(wheel.visible and wheel.secondary,"secondary card opens immediately")
	drag.index=action.index
	drag.position=wheel.global_position+wheel.size/2+Vector2.DOWN*95
	screen._input(drag)
	action.position=drag.position
	action.pressed=false;screen._input(action)
	check(not wheel.visible and screen.requested_secondary_slot==screen.world.player.model.secondary_slots[1],"mobile slide selects secondary")
	screen.requested_secondary_slot=-1
	check(not screen.hud.has_node("UnitIdentity"),"bottom HUD omits unit metadata")
	var player=screen.world.player
	player.configure(session.default_config("RX_75R"))
	var mortar:int=player.model.weapons.find_custom(func(w):return w.has("mortar"))
	player.arsenal.artillery_slot=mortar;player.visual.update_pose(0)
	var sprites:Dictionary=player.visual.sprites
	check(sprites.Mortar_Body_Cannon.visible and not sprites.Body_Cannon.visible,"RX75R artillery uses deployed barrel only")
	check(sprites.Mortar_Body_Cannon.z_index>sprites.Mortar_Body.z_index and sprites.Mortar_Body_Cannon.z_index<sprites.Mortar_Body_2.z_index,"RX75R barrel above body and below cover %s / %s / %s" % [sprites.Mortar_Body_Cannon.z_index,sprites.Mortar_Body.z_index,sprites.Mortar_Body_2.z_index])
	player.arsenal.artillery_slot=-1;player.visual.update_pose(0)
	check(sprites.Body_Cannon.visible and not sprites.Mortar_Body_Cannon.visible,"RX75R restores normal barrel after artillery")
	screen._update_instruments(0.01)
	check(screen.primary_card.tooltip_text==player.weapon_data(player.slot).name,"weapon name remains accessible on hover")
	check(screen.primary_card.ammo_label.position.y>screen.primary_card.picture.position.y,"ammo is below the icon")
	screen._open_settings();screen.settings_overlay.main_menu_requested.emit();await process_frame
	check(menu.battle_screen==null and menu.current_page=="lobby","settings returns directly to main menu")
	menu.queue_free();await process_frame
	print("BATTLE CONTROLS failures: ",failed);quit(failed)
