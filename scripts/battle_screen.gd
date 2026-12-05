extends Control

signal returned
const Aim = preload("res://scripts/ui/battle_aim.gd")
const World = preload("res://scripts/battle_world.gd")
var world
var view_shrink := 1
var zoom_level := 0.5
var altitude_zoom := 1.0
var displayed_zoom := 0.5
var water_material: ShaderMaterial
var map_pad_cursor := Vector2(0.5,0.5)
var map_pad_marker: ColorRect
var weapon_picker := false
var score_age := 0.0
var score_total := 0.0
var hud: Control
var status: Label
var weapons: Array[Button] = []
var message_panel: PanelContainer
var message_text: Label
var resume_button: Button
var touch_mode := OS.has_feature("android")
var touches: Dictionary = {}
var battle_chat: PanelContainer
var touch_zones: Dictionary = {}
var move_input := Vector2.ZERO
var aim_input := Vector2.ZERO
var fire_input := false
var settings_overlay: Control
var return_to_main := false
var boost_display := -1.0
var boost_input := false
var guard_input := false
var requested_slot := -1
var requested_cycle_secondary:=false
var closing_online:=false
var requested_reload := false
var lock_target = null
var scoped := false
var scope_pan := Vector2.ZERO
var minimap_rect := Rect2()
var pause_button: Button
var weapon_bar: HBoxContainer
var ui_clock := 0.0
var deployment: Control
var selected_formation := 0
var selected_base := 0
var selection_remaining := 0.0
var deploying := false
var secondary_input := false
var system_input := false
var boost_system_input := false
var flight_input := false
var transform_input := false
var artillery_slot := -1
var pending_artillery: Dictionary = {}
var tactical: Control
var spawn_choices: Array = []
var feed: Array = []
var impact := 0.0
var notice_age := 0.0
var intro_remaining := 0.0
var warning_age := 0.0
var first_deployment := true
var entry_landed := false
var deployed_slot := 0
var deployment_models: Dictionary = {}
var death_elapsed := 0.0
var spectating := false
var ready_at := [0.0, 0.0, 0.0, 0.0]

func _ready() -> void:
	preload("res://scripts/ui/ui_layout.gd").configure(get_window())
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	world = $WorldView/WorldViewport/World
	GameAudio.attach_world(world)
	water_material = ShaderMaterial.new(); water_material.shader = preload("res://shaders/underwater.gdshader"); $WorldView.material = water_material
	world.match_finished.connect(_show_result)
	world.combat_event.connect(_combat_event)
	for actor in world.actors: actor.destroyed.connect(_kill_feed)
	hud = $Layer/HUD
	battle_chat = preload("res://scripts/ui/battle_chat.gd").new(); hud.add_child(battle_chat)
	hud.theme = theme
	hud.get_node("SystemStatus").actor = world.player; hud.get_node("SystemStatus").screen = self
	hud.get_node("ScreenEffects").world = world; hud.get_node("ScreenEffects").screen = self
	hud.draw.connect(_draw_overlay)
	status = hud.find_child("Status", true, false)
	message_panel = hud.find_child("MessagePanel", true, false)
	message_text = hud.find_child("MessageText", true, false)
	resume_button = hud.find_child("ResumeButton", true, false)
	pause_button = hud.find_child("PauseButton", true, false)
	weapon_bar = hud.find_child("WeaponBar", true, false)
	pause_button.pressed.connect(toggle_pause)
	resume_button.pressed.connect(toggle_pause)
	hud.find_child("LeaveButton", true, false).pressed.connect(_return_to_room)
	for index in range(5):
		var button = hud.find_child("Weapon%d" % index, true, false)
		button.pressed.connect(func():
			if index < world.player.model.main_slots.size():
				var slot: int = world.player.model.main_slots[index]
				if slot == world.player.slot: requested_slot = int(world.player.model.main_slots[(index + 1) % world.player.model.main_slots.size()])
				else: requested_slot = slot; weapon_picker = false)
		weapons.append(button)
	hud.get_node("WeaponBar/Secondary").button_down.connect(func(): secondary_input = true)
	hud.get_node("WeaponBar/Secondary").button_up.connect(func(): secondary_input = false)
	hud.get_node("MapButton").pressed.connect(_toggle_map)
	for pair in [["System", "system"], ["BoostSystem", "boost_system"], ["Flight", "flight"], ["Transform", "transform"]]:
		var button: Button = hud.get_node("Abilities/" + str(pair[0]))
		button.button_down.connect(func(): set(str(pair[1]) + "_input", true))
		button.button_up.connect(func(): set(str(pair[1]) + "_input", false))
	hud.get_node("Abilities/Lock").pressed.connect(_toggle_lock)
	hud.get_node("Abilities/CycleSecondary").pressed.connect(func(): requested_cycle_secondary=true)
	hud.get_node("Clash/Column/Tap").button_down.connect(func(): fire_input = true)
	hud.get_node("Clash/Column/Tap").button_up.connect(func(): fire_input = false)
	Session.settings_changed.connect(_apply_settings)
	_apply_settings()
	hud.find_child("SettingsButton", true, false).pressed.connect(_open_settings)
	tactical = $Layer/HUD/TacticalMap
	tactical.find_child("Map", true, false).world = world
	tactical.find_child("Map", true, false).target_selected.connect(_artillery_target)
	tactical.find_child("Map", true, false).target_cancelled.connect(_toggle_map)
	tactical.find_child("Close", true, false).pressed.connect(_toggle_map)
	tactical.hide()
	message_panel.hide()
	deployment = $Layer/HUD/Deployment
	var widgets = preload("res://scripts/ui/menu_widgets.gd")
	var portrait_frame = widgets.style("173b49", "64bdcf");portrait_frame.set_content_margin_all(2)
	hud.get_node("UnitIdentity/PortraitFrame").add_theme_stylebox_override("panel",portrait_frame)
	hud.get_node("SupplyStatus").add_theme_stylebox_override("normal",widgets.style("b59125","ffe07a"))
	hud.get_node("SupplyStatus").add_theme_color_override("font_color",Color("1b1b10"))
	hud.get_node("Clash/Column/Progress").add_theme_stylebox_override("background",widgets.style("a34c58","a34c58"))
	hud.get_node("Clash/Column/Progress").add_theme_stylebox_override("fill",widgets.style("45b3c4","45b3c4"))
	for key in ["HP","EN","Shield","DP"]:
		var bar: ProgressBar = hud.get_node("Vitals/"+key)
		bar.add_theme_stylebox_override("background",widgets.style("13252d","315563"))
		bar.add_theme_stylebox_override("fill",widgets.style({"HP":"45b3c4","EN":"dfc264","Shield":"5c9cac","DP":"a66bd8"}[key],"426879"))
		bar.custom_minimum_size.y = 36 if key == "HP" else 18 if key == "EN" else 12
		bar.get_child(0).add_theme_font_size_override("font_size",14 if key == "HP" else 10)
	for key in ["HP", "DP"]:
		var vital = hud.get_node("Vitals/"+key); vital.set_script(preload("res://scripts/ui/vital_bar.gd")); vital._ready()
	for pair in [["TeamA","277e9a"],["TeamB","a34c58"],["Thruster","39b5b1"]]:
		var bar: ProgressBar = hud.get_node(pair[0]); bar.self_modulate = Color.WHITE
		bar.add_theme_stylebox_override("background",widgets.style("142730","315563"));bar.add_theme_stylebox_override("fill",widgets.style(pair[1],pair[1]))
	for i in range(4):
		var card = deployment.find_child("Slot%d" % i, true, false)
		card.add_theme_stylebox_override("normal", widgets.style("102d39", "416472"))
		card.add_theme_stylebox_override("pressed", widgets.style("174855", "63dadd"))
		card.add_theme_stylebox_override("disabled", widgets.style("12232c", "35414a"))
	for label in ["Title", "Caption"]:
		for node in deployment.find_children(label, "Label", true, false): node.add_theme_stylebox_override("normal", widgets.style("173d4b", "386575"))
	for index in range(4):
		deployment.find_child("Slot%d" % index, true, false).pressed.connect(func():
			selected_formation = index
			_update_deployment())
	var spawn = deployment.find_child("Spawn", true, false)
	deployment.find_child("Map", true, false).world = world
	_refresh_spawns()
	spawn.item_selected.connect(func(index):
		selected_base = index
		deployment.find_child("Map", true, false).selected_base = index
		deployment.find_child("Map", true, false).queue_redraw())
	deployment.find_child("Map", true, false).base_selected.connect(func(index):
		selected_base = index
		spawn.select(index))
	deployment.find_child("Confirm", true, false).pressed.connect(_deploy)
	deployment.find_child("Back", true, false).pressed.connect(_return_to_room)
	deployment.find_child("Back", true, false).visible = world.network == null
	world.player.destroyed.connect(func(_actor, _attacker): _open_deployment(false))
	_open_deployment(true)
	if world.network!=null:
		LobbyClient.battle_closed.connect(_online_closed)
		LobbyClient.changed.connect(func():
			if LobbyClient.state=="disconnected":_online_closed("与服务器连接中断"))
	resized.connect(_layout)
	_layout()

func _layout() -> void:
	var width := get_viewport_rect().size.x
	var height := get_viewport_rect().size.y
	var safe := preload("res://scripts/ui/ui_layout.gd").safe_insets(get_viewport_rect().size)
	var left := safe.x
	var top := safe.y
	var right := safe.z
	var bottom := safe.w
	for key in ["EN", "Shield"]: hud.get_node("Vitals/"+key).hide()
	hud.get_node("Feed").set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	hud.get_node("Feed").position = Vector2(left+24,top+208)
	hud.get_node("Feed").size = Vector2(340,110)
	hud.get_node("Feed").horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	status.position = Vector2(width - right - 235, top + 100)
	status.size = Vector2(220,80)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pause_button.position = Vector2(width-right-100, top+16)
	hud.get_node("MapButton").position = Vector2(width-right-100,top+60)
	# Equal 440-unit wings with the thruster centered between them.
	var strip_width := 1140.0
	var origin := Vector2((width-left-right-strip_width)/2+left, height-bottom-53.25)
	var identity: Control = hud.get_node("UnitIdentity")
	identity.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	identity.position = origin; identity.size = Vector2(209,41.25)
	identity.get_node("PortraitFrame").custom_minimum_size = Vector2(32,32)
	identity.get_node("Info/Stats/RoleCenter/Role").custom_minimum_size = Vector2(18,18)
	identity.get_node("Info/UnitName").font_size = 11
	identity.get_node("Info/UnitName").size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var vitals: Control = hud.get_node("Vitals")
	vitals.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	vitals.position = origin + Vector2(217.8,0); vitals.size = Vector2(222.2,41.25)
	vitals.add_theme_constant_override("separation",2)
	for key in ["HP","DP"]:
		var bar: ProgressBar = hud.get_node("Vitals/"+key)
		bar.show(); bar.custom_minimum_size.y=19.625; bar.size_flags_vertical=Control.SIZE_EXPAND_FILL
		var text: Label = bar.get_child(0)
		text.add_theme_font_size_override("font_size",11); text.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	var thruster: Control = hud.get_node("Thruster")
	thruster.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	thruster.custom_minimum_size.y=16.5
	thruster.position=origin+Vector2(460,12.375);thruster.size=Vector2(220,16.5)
	weapon_bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	weapon_bar.position=origin+Vector2(700,0);weapon_bar.size=Vector2(440,41.25)
	for button in weapon_bar.get_children():
		button.custom_minimum_size=Vector2(157,41.25);button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size",11)
		button.add_theme_constant_override("icon_max_width",28)
		_weapon_card(button)
		if not button.has_meta("compact_style"):
			_compact_weapon_style(button, false)
	var supply: Control = hud.get_node("SupplyStatus")
	supply.position=origin+Vector2(285,-22);supply.size=Vector2(65,20)
	hud.get_node("Abilities").position = Vector2(left+24,top+340)
	height -= bottom
	width -= right
	touch_zones = {"move": Vector2(left+135,height-175), "aim": Vector2(width-235,height-175),
		"fire": Vector2(width-75,height-165), "boost": Vector2(left+255,height-265),
		"guard": Vector2(left+105,height-305), "reload": Vector2(width-210,height-310),
		"secondary": Vector2(width-85,height-285), "weapon": Vector2(width-340,height-285),
		"lock": Vector2(width-355,height-165)}
	# A held stick keeps its original touch center even when HUD layout refreshes.
	for touch in touches.values():
		if touch.zone in ["move","aim"]: touch_zones[touch.zone]=touch.origin
	if touch_mode: hud.get_node("Abilities").position=Vector2(left+24,top+215)
	minimap_rect = Rect2(left+24,top+16,184,184)
	hud.get_node("Radar").position = minimap_rect.position; hud.get_node("Radar").size = minimap_rect.size
	hud.get_node("Radar").visible = not deploying or spectating
	hud.get_node("Thruster").visible = not deploying or spectating

func _physics_process(_delta: float) -> void:
	if is_instance_valid(settings_overlay) or battle_chat.visible or get_viewport().gui_get_focus_owner() is LineEdit:
		_clear_inputs(); world.submit_command(world.player.actor_id, {}); return
	if world == null or world.ended or world.suspended or deploying or intro_remaining > 0 or tactical.visible or message_panel.visible:
		return
	var movement := move_input
	if not touch_mode:
		movement = Vector2(float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
			float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
	if Gamepad.active: movement = Gamepad.stick(JOY_AXIS_LEFT_X,JOY_AXIS_LEFT_Y)
	var aim := aim_input
	if not touch_mode or Gamepad.active:
		aim = _aim_world_position() - world.player.position
	if is_instance_valid(lock_target):
		if lock_target.hp <= 0 or world.player.position.distance_to(lock_target.position) > 1800:
			lock_target = null
		else:
			aim = Aim.lead(world.player, lock_target) - world.player.position
	var over_button := get_viewport().gui_get_hovered_control() is BaseButton
	var command := {"move": movement, "aim": aim, "target": Aim.lead(world.player, lock_target) if is_instance_valid(lock_target) else (_aim_world_position() if not touch_mode or Gamepad.active else world.player.position + aim * 1200), "aim_zoom": zoom_level, "scoped": scoped,
		"fire": Gamepad.trigger(JOY_AXIS_TRIGGER_RIGHT) or fire_input or (not touch_mode and not over_button and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)),
		"boost": Gamepad.held(JOY_BUTTON_LEFT_SHOULDER) or boost_input or Input.is_physical_key_pressed(KEY_SHIFT),
		"guard": Gamepad.trigger(JOY_AXIS_TRIGGER_LEFT) or guard_input or Input.is_physical_key_pressed(KEY_SPACE),
		"secondary": Gamepad.held(JOY_BUTTON_RIGHT_SHOULDER) or secondary_input or Input.is_physical_key_pressed(KEY_Q),
		"system": Gamepad.held(JOY_BUTTON_DPAD_UP) or system_input or Input.is_physical_key_pressed(KEY_F), "boost_system": Gamepad.held(JOY_BUTTON_DPAD_DOWN) or boost_system_input or Input.is_physical_key_pressed(KEY_H), "flight": Gamepad.held(JOY_BUTTON_DPAD_LEFT) or flight_input or Input.is_physical_key_pressed(KEY_G), "transform": Gamepad.held(JOY_BUTTON_DPAD_RIGHT) or transform_input or Input.is_physical_key_pressed(KEY_T)}
	if requested_cycle_secondary:command.cycle_secondary=true;requested_cycle_secondary=false
	if not pending_artillery.is_empty(): command.merge(pending_artillery, true); pending_artillery = {}
	var mortar_slot: int = world.player.slot if command.fire else (world.player.secondary_slot if command.secondary else -1)
	if not command.has("artillery_slot") and mortar_slot >= 0 and world.player.weapon_data(mortar_slot).has("mortar"):
		command.fire = false; command.secondary = false
		if world.player.arsenal.weapon_ready[mortar_slot] <= 0 and world.player.arsenal.channel_remaining <= 0:
			_open_artillery(mortar_slot); return
	if requested_slot >= 0:
		command.slot = requested_slot
		requested_slot = -1
	if requested_reload:
		command.reload = true
		command.reload_secondary = command.guard
		command.secondary = false
		requested_reload = false
	world.submit_command(world.player.actor_id, command)

func _process(delta: float) -> void:
	_update_cursor()
	_update_gamepad_map(delta)
	_update_boost(delta)
	if world.network != null and LobbyClient.state == "reconnecting":
		hud.get_node("Notice").text = "连接中断，正在自动重连…"; hud.get_node("Notice").modulate.a = 1.0
		return
	battle_chat.toggle.visible = (not deploying or spectating) and not world.ended
	if deploying and battle_chat.visible: battle_chat.close()
	if world.network!=null:
		var net=world.network
		if deploying and first_deployment:
			selection_remaining=net.countdown if net.phase=="countdown" else 10.0
			if net.phase in ["deployment","playing"]:
				deploying=false;first_deployment=false;deployment.hide()
			elif net.phase=="countdown":net.deploy(selected_formation,selected_base) if Engine.get_process_frames()%30==0 else null
		elif deploying and world.player.hp>0 and net.phase=="playing":
			deploying=false;deployment.hide();world.camera_target=null;spectating=false
		if net.slot_ready.has(LobbyClient.peer_id):ready_at.assign(net.slot_ready[LobbyClient.peer_id])
		if net.active_slots.has(LobbyClient.peer_id):deployed_slot=int(net.active_slots[LobbyClient.peer_id])
	if world.ended:
		hud.get_node("ScreenEffects").queue_redraw()
		return
	water_material.set_shader_parameter("wet",1.0 if world.player.submerged else 0.0)
	GameAudio.set_underwater(world.player.submerged)
	var target_zoom := 1.0/clampf(1+(world.player.elevation-1)*0.008,0.85,1.65)
	altitude_zoom = lerpf(altitude_zoom,target_zoom,1-exp(-minf(delta,0.1)/0.25))
	displayed_zoom = lerpf(displayed_zoom, zoom_level, 1-exp(-delta/0.1))
	world.camera.zoom = Vector2.ONE*displayed_zoom*altitude_zoom/view_shrink
	world.player.visual.scale = Vector2.ONE*2.6/altitude_zoom

	impact = maxf(0, impact - delta * 1.7)
	var weapon: Dictionary = world.player.weapon_data()
	if weapon.get("category", "") != "sniper" and not str(weapon.get("template", "")).begins_with("sniper_"): scoped = false
	var aim_offset: Vector2 = (aim_screen_position() - get_viewport_rect().size / 2) / (world.camera.zoom * view_shrink)
	scope_pan = scope_pan.lerp(aim_offset * 0.8 if scoped else Vector2.ZERO, minf(1, delta * 7))
	if impact > 0 and not world.suspended:
		world.camera.offset = Vector2(randf_range(-5, 5), randf_range(-5, 5)) * impact
	else: world.camera.offset = Vector2.ZERO
	world.camera.offset += scope_pan
	notice_age = maxf(0, notice_age - delta)
	if intro_remaining > 0:
		intro_remaining = maxf(0, intro_remaining - delta)
		hud.get_node("Notice").text = "作战开始"
		world.propulsion_fx.step(delta); world.environment_fx.step(delta)
		var age: float = world.player.Entry.INTRO - intro_remaining
		hud.get_node("Notice").modulate.a = world.player.Entry.cutin_alpha(age)
		var visible_rect := Rect2(world.camera.position - world.get_viewport_rect().size / world.camera.zoom / 2, world.get_viewport_rect().size / world.camera.zoom).grow(400)
		for actor in world.actors:
			actor.presentation_active = visible_rect.has_point(actor.position)
			actor.visible = actor.presentation_active
			actor.Entry.present(actor, age, 90, delta)
		if not entry_landed and age >= world.player.Entry.DROP:
			entry_landed = true
			for actor in world.actors: actor.feedback.emit(actor, "landing", {"height":89.0})
		if intro_remaining == 0:
			world.suspended = false
			world.player.invulnerable = 0.0
			hud.get_node("Notice").text = ""; hud.get_node("Notice").modulate.a = 1.0
			for actor in world.actors: actor.Entry.reset(actor)
	elif world.network != null and world.network.phase == "deployment":
		hud.get_node("Notice").text = "作战开始"
		hud.get_node("Notice").modulate.a = world.player.Entry.cutin_alpha(world.network.intro_age)
	elif notice_age == 0:
		hud.get_node("Notice").text = ""; hud.get_node("Notice").modulate.a = 1.0
	hud.get_node("ScreenEffects").queue_redraw()
	if deploying:
		if first_deployment:
			var deployment_map = deployment.find_child("Map", true, false)
			var counts: Dictionary = world.deployment_counts(selected_base)
			if deployment_map.planned_counts != counts: deployment_map.planned_counts = counts; deployment_map.queue_redraw()
		if not first_deployment:
			death_elapsed += delta
			var transition := death_transition_duration()
			if death_elapsed >= transition and not spectating:
				spectating = true
				_cycle_spectator(0)
			if spectating and (not is_instance_valid(world.camera_target) or world.camera_target.hp <= 0): _cycle_spectator(0)
			selection_remaining = maxf(0, transition + 5.0 - death_elapsed)
			if spectating and selection_remaining > 0:
				hud.get_node("Notice").text = "\u89c2\u6218  %.0f \u79d2  \u00b7 \u5de6\u952e\u4e0b\u4e00\u4f4d / \u53f3\u952e\u4e0a\u4e00\u4f4d" % ceili(selection_remaining)
		else:
			selection_remaining = maxf(0, selection_remaining - delta) if world.network==null else selection_remaining
		deployment.visible = first_deployment or selection_remaining <= 0
		_update_deployment()
		if world.network==null and first_deployment and selection_remaining <= 0: _deploy()
	warning_age = maxf(0, warning_age-delta)
	var warning: Control = hud.get_node("WarningCutin")
	warning.visible = warning_age > 0 and (not deploying or death_elapsed < death_transition_duration())
	warning.set_anchors_preset(Control.PRESET_TOP_LEFT)
	var aim_position: Vector2 = aim_screen_position()
	if is_instance_valid(lock_target) and lock_target.hp > 0:
		aim_position = world.get_global_transform_with_canvas() * Aim.lead(world.player, lock_target) * view_shrink
	warning.position = Vector2(clampf(aim_position.x - warning.size.x / 2, 0, maxf(0, size.x - warning.size.x)), clampf(aim_position.y + 75, 0, maxf(0, size.y - warning.size.y)))
	score_age = maxf(0, score_age-delta)
	hud.get_node("ScorePopup").visible = score_age > 0 and not deploying
	hud.get_node("ScorePopup").modulate.a = minf(1,score_age*3)
	hud.get_node("ScorePopup").scale = Vector2.ONE * (1+0.12*maxf(0,(score_age-2.2)/0.3))
	hud.queue_redraw()
	ui_clock += delta
	if ui_clock < 0.1: return
	ui_clock = 0
	for node in [status, weapon_bar, hud.get_node("UnitIdentity"), hud.get_node("Vitals"), hud.get_node("Gauge"), hud.get_node("TeamA"), hud.get_node("TeamB")]:
		node.visible = not deploying or spectating
	var player = _hud_actor()
	hud.get_node("UnitIdentity/PortraitFrame/Portrait").texture = load(Catalog.index[player.model.unit.id].icon)
	hud.get_node("UnitIdentity/Info/Stats/RoleCenter/Role").role = player.role_badge.role
	hud.get_node("UnitIdentity/Info/UnitName").text = str(player.model.unit.name)
	var unit_cost := Session.loadout_cost(player.config)
	hud.get_node("UnitIdentity/Info/Stats/Cost").text = "COST %d" % unit_cost
	hud.get_node("UnitIdentity/Info/Stats/Cooldown").text = "CD %ds" % int(unit_cost * 0.2)
	hud.get_node("SupplyStatus").visible = player.supplying and not deploying
	for pair in [["System",false,"F"],["BoostSystem",true,"H"]]:
		var button: Button = hud.get_node("Abilities/"+str(pair[0]))
		var spec: Dictionary = player.abilities.system_spec(pair[1])
		button.visible = not spec.is_empty()
		if spec.is_empty(): continue
		button.text = str(pair[2])+" "+str(spec.name)
		if player.abilities.active.is_empty() and player.abilities.cooldown > 0: button.text += " %ds" % ceili(player.abilities.cooldown)
		button.tooltip_text = "长按 1 秒启动\n"+str(spec.get("description",""))
	hud.get_node("Abilities/Flight").visible = not player.abilities.find_type(["flight"]).is_empty()
	hud.get_node("Abilities/Transform").visible = not player.abilities.find_type(["transform"]).is_empty()
	hud.get_node("Abilities/CycleSecondary").visible = player.model.secondary_slots.size() > 1
	hud.get_node("Abilities").visible = not deploying or spectating
	hud.get_node("Abilities/Lock").hide() # Mobile lock is in the right-hand action cluster.
	status.text = ""
	if not player.abilities.active.is_empty(): status.text += "  %s %.1fs" % [player.abilities.active.name, player.abilities.remaining]
	if player.abilities.charge > 0: status.text += "  系统启动 %d%%" % int(player.abilities.charge * 100)
	if Session.settings.performanceStats: status.text += "  %d FPS  CPU %.1fms  弹丸 %d" % [Engine.get_frames_per_second(), world.physics_usec / 1000.0, world.projectiles.size()]
	var clash_panel: Control = hud.get_node("Clash")
	clash_panel.visible = not player.clash.is_empty() and not deploying
	if clash_panel.visible:
		var record: Dictionary = player.clash.record
		var opponent = record.b if record.a == player else record.a
		clash_panel.get_node("OwnPortrait").texture = load(Catalog.index[player.model.unit.id].icon)
		clash_panel.get_node("EnemyPortrait").texture = load(Catalog.index[opponent.model.unit.id].icon)
		clash_panel.get_node("Column/Title").text = "格斗压制 · %.1fs" % maxf(0, 3 - float(record.elapsed))
		clash_panel.get_node("Column/Progress").value = 50 + 50 * float(record.progress) * int(player.clash.side)
	var mains: Array = player.model.main_slots
	for index in range(weapons.size()):
		weapons[index].visible = index < mains.size() and (weapon_picker or int(mains[index]) == player.slot)
		if index >= mains.size(): continue
		var slot := int(mains[index])
		_update_weapon_button(weapons[index], slot, str(index + 1))
		weapons[index].set_pressed_no_signal(player.slot == slot)
	var secondary: Button = hud.get_node("WeaponBar/Secondary")
	secondary.visible = true
	secondary.disabled = player.secondary_slot < 0
	if player.secondary_slot >= 0: _update_weapon_button(secondary, player.secondary_slot, "Q")
	else:
		secondary.text = ""; secondary.icon = null; secondary.self_modulate = Color.WHITE
		_weapon_card(secondary)
		secondary.get_node("HeatFill").hide()
		secondary.get_node("Card/Top/ID").text = "[Q] 未装备副武器"
		secondary.get_node("Card/Ammo").text = "—"
		secondary.get_node("Card/Top/Icon").texture = null
		secondary.set_meta("empty_card", false)
		for state in ["normal", "pressed", "hover", "hover_pressed"]: secondary.remove_theme_stylebox_override(state)
	for pair in [["HP", player.hp, player.attributes.hp], ["EN", player.energy, player.attributes.en], ["Shield", player.shield_hp, player.attributes.shield], ["DP", maxf(0, float(player.model.unit.get("duel", {}).get("dpMax", 1000)) - player.dp), player.model.unit.get("duel", {}).get("dpMax", 1000)]]:
		var bar: ProgressBar = hud.get_node("Thruster" if pair[0] == "Boost" else "Vitals/" + str(pair[0]))
		bar.max_value = maxf(1, float(pair[2])); bar.value = float(pair[2])-float(pair[1]) if pair[0] == "Boost" else float(pair[1])
		bar.get_child(0).text = ("推进器过热" if player.boost_exhausted else "推进器  %d / %d" % [bar.value,pair[2]]) if pair[0] == "Boost" else "%s  %d / %d" % [pair[0], pair[1], pair[2]]
		bar.self_modulate = Color("ff795c") if pair[0] == "Boost" and player.boost_exhausted else Color.WHITE
	hud.get_node("Gauge").text = "%02d:%02d" % [int(world.remaining) / 60, int(world.remaining) % 60]
	for index in range(2):
		var bar: ProgressBar = hud.get_node("TeamA" if index == 0 else "TeamB")
		bar.max_value = 2000 * maxi(int(Session.room.team_size), int(Session.room.enemies)); bar.value = world.gauge[index]
		bar.get_child(0).text = "%s  %d / %d" % ["队伍 A" if index == 0 else "队伍 B", world.gauge[index], bar.max_value]

	hud.queue_redraw()
	_layout()

func _update_weapon_button(button: Button, slot: int, key: String) -> void:
	var player = _hud_actor()
	var data: Dictionary = player.weapon_data(slot)
	var resource := "近接格斗" if data.get("type", "") == "melee" else ""
	if player.capacity(slot) > 0: resource = "%d / %d" % [player.ammo[slot], player.arsenal.reserves[slot]]

	var heat_weapon: bool = data.get("heat") is Dictionary
	if heat_weapon: resource = "%d%% (%d)" % [roundi(player.arsenal.heats[slot]), player.ammo[slot] + player.arsenal.reserves[slot]]
	if player.arsenal.reloads[slot] > 0: resource = "装填 %.1fs" % player.arsenal.reloads[slot]
	if player.arsenal.charge_slot == slot: resource = "蓄力 %d%%" % mini(100, int(player.arsenal.charge / maxf(0.1, float(data.get("chargeSeconds", 1))) * 100))
	if player.arsenal.secondary_charge_slot == slot: resource = "蓄力 %d%%" % mini(100, int(player.arsenal.secondary_charge / maxf(0.1, float(data.get("chargeSeconds", 1))) * 100))
	_weapon_card(button)
	var fill: ColorRect = button.get_node("HeatFill")
	fill.visible = heat_weapon
	fill.anchor_right = clampf(float(player.arsenal.heats[slot])/100.0,0,1) if heat_weapon else 0.0
	fill.color = Color(1,0.12,0.1,0.65) if player.arsenal.locked[slot] else Color(1,0.76,0.12,0.45)
	button.text = ""; button.icon = null
	button.tooltip_text = "%s\n%s\n%s" % [data.name, data.id, resource]
	button.get_node("Card/Top/ID").text = "[%s] %s" % [key, data.name]
	button.get_node("Card/Ammo").text = resource
	var icon_path := str(data.get("icon", ""))
	button.get_node("Card/Top/Icon").texture = load(icon_path) if not icon_path.is_empty() else null
	var empty: bool = player.capacity(slot) > 0 and player.ammo[slot] == 0 and (not heat_weapon or player.arsenal.reserves[slot] == 0)
	button.self_modulate = Color("ff6868") if empty else Color.WHITE
	if button.get_meta("empty_card", false) != empty:
		_compact_weapon_style(button,empty)
	button.clip_text = true
	button.expand_icon = true; button.add_theme_constant_override("icon_max_width", 28)

func _weapon_card(button: Button) -> void:
	if button.has_node("Card"): return
	var fill := ColorRect.new(); fill.name="HeatFill"; fill.mouse_filter=Control.MOUSE_FILTER_IGNORE; button.add_child(fill); fill.anchor_bottom=1; fill.visible=false
	var card := VBoxContainer.new();card.name="Card";button.add_child(card)
	card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	card.offset_left=5;card.offset_right=-5;card.offset_top=2;card.offset_bottom=-2
	card.add_theme_constant_override("separation",1);card.mouse_filter=Control.MOUSE_FILTER_IGNORE
	var top := HBoxContainer.new();top.name="Top";top.mouse_filter=Control.MOUSE_FILTER_IGNORE;card.add_child(top)
	var icon := TextureRect.new();icon.name="Icon";icon.custom_minimum_size=Vector2(32,17);icon.expand_mode=TextureRect.EXPAND_IGNORE_SIZE;icon.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED;icon.mouse_filter=Control.MOUSE_FILTER_IGNORE;top.add_child(icon)
	var id = preload("res://scripts/ui/scrolling_label.gd").new();id.name="ID";id.font_size=10;id.size_flags_horizontal=Control.SIZE_EXPAND_FILL;top.add_child(id);id.mouse_filter=Control.MOUSE_FILTER_IGNORE
	var ammo := Label.new();ammo.name="Ammo";ammo.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER;ammo.add_theme_font_size_override("font_size",11);ammo.mouse_filter=Control.MOUSE_FILTER_IGNORE;card.add_child(ammo)

func _compact_weapon_style(button: Button, empty: bool) -> void:
	button.set_meta("compact_style",true);button.set_meta("empty_card",empty)
	for state in ["normal","hover","pressed","hover_pressed","disabled"]:
		var style = preload("res://scripts/ui/menu_widgets.gd").style("54252b" if empty else "102e3a", "f46c70" if empty else "4b8b9c")
		style.content_margin_top=0;style.content_margin_bottom=0
		button.add_theme_stylebox_override(state,style)

func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton or event is InputEventJoypadMotion: Gamepad.capture(event)
	if _gamepad_event(event): return
	if event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE):
		if is_instance_valid(settings_overlay): settings_overlay.close()
		else: _open_settings()
		get_viewport().set_input_as_handled(); return
	if is_instance_valid(settings_overlay): return
	if world != null and world.ended: return
	if get_viewport().gui_get_focus_owner() is LineEdit:
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			battle_chat.close(); get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ENTER and not deploying:
		battle_chat.open(); _clear_inputs(); get_viewport().set_input_as_handled(); return
	if deploying and not first_deployment:
		if spectating and not deployment.visible and event is InputEventMouseButton and event.pressed:
			if event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
				_cycle_spectator(1 if event.button_index == MOUSE_BUTTON_LEFT else -1)
				get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_ESCAPE:
				toggle_pause()
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5:
				var index: int = event.physical_keycode - KEY_1
				if index < world.player.model.main_slots.size(): requested_slot = int(world.player.model.main_slots[index])
			KEY_M:
				_toggle_map()
			KEY_TAB:
				requested_cycle_secondary=true
			KEY_R:
				requested_reload = true
			KEY_F9:
				touch_mode = not touch_mode
				_clear_inputs()
		get_viewport().set_input_as_handled()
	if world.ended or world.suspended or deploying or tactical.visible:
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_toggle_lock()
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_level = clampf(zoom_level * 1.1, 0.4, 1.5)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_level = clampf(zoom_level / 1.1, 0.4, 1.5)
	if event is InputEventScreenTouch:
		touch_mode = true
		if event.pressed and not event.canceled:
			for key in touch_zones:
				if key in ["move", "aim"]: continue
				var radius := _touch_radius(key)
				if event.position.distance_to(touch_zones[key]) <= radius:
					touches[event.index] = {"zone": key, "position": event.position}
					if key == "reload": requested_reload = true
					elif key == "lock": _toggle_lock()
					elif key == "weapon":
						var slots: Array = world.player.model.main_slots
						requested_slot=int(slots[(slots.find(world.player.slot)+1)%slots.size()])
					get_viewport().set_input_as_handled()
					break
			if not touches.has(event.index) and not _touch_over_button(hud,event.position):
				var zone := "move" if event.position.x < get_viewport_rect().size.x * 0.5 else "aim"
				if not touches.values().any(func(t): return t.zone == zone):
					touch_zones[zone] = event.position
					touches[event.index] = {"zone":zone,"position":event.position,"origin":event.position}
					get_viewport().set_input_as_handled()
		else:
			touches.erase(event.index)
		_update_touch()
	elif event is InputEventScreenDrag and touches.has(event.index):
		touches[event.index].position = event.position
		_update_touch()
		get_viewport().set_input_as_handled()

func _touch_radius(key: String) -> float:
	return 62.0 if key in ["move","aim"] else (44.0 if key=="fire" else 34.0)

func _touch_over_button(node: Node, point: Vector2) -> bool:
	for child in node.get_children():
		if child is Control and not child.is_visible_in_tree(): continue
		if child is BaseButton and child.get_global_rect().has_point(point): return true
		if _touch_over_button(child,point): return true
	return false

func _update_touch() -> void:
	move_input = Vector2.ZERO
	fire_input = false
	boost_input = false
	guard_input = false
	secondary_input = false
	for touch in touches.values():
		var vector: Vector2 = (touch.position - touch.get("origin", touch_zones[touch.zone])) / 60.0
		match touch.zone:
			"move":
				move_input = vector.limit_length() if vector.length() > 0.12 else Vector2.ZERO
			"aim":
				if vector.length() > 0.15:
					aim_input = vector.normalized()
			"fire":
				fire_input = true
			"boost":
				boost_input = true
			"guard":
				guard_input = true
			"secondary":
				secondary_input = true

func _clear_inputs() -> void:
	system_input = false; boost_system_input = false; flight_input = false; transform_input = false
	secondary_input = false
	touches.clear()
	move_input = Vector2.ZERO
	aim_input = Vector2.RIGHT
	fire_input = false
	boost_input = false
	guard_input = false
	requested_reload = false
	requested_slot = -1
	if world != null:
		world.submit_command(world.player.actor_id, {"move": Vector2.ZERO, "fire": false, "boost": false, "guard": false, "secondary": false})

func _toggle_lock() -> void:
	var weapon: Dictionary = world.player.weapon_data()
	if weapon.get("category", "") == "sniper" or str(weapon.get("template", "")).begins_with("sniper_"):
		scoped = not scoped; return
	if lock_target != null:
		lock_target = null
		return
	var directional := touch_mode or Gamepad.active
	var direction := Gamepad.aim if Gamepad.active else aim_input
	if direction.length_squared() < 0.01: direction = Vector2.from_angle(world.player.facing)
	var best := INF if directional else pow(90.0 / maxf(0.1, displayed_zoom),2)
	for candidate in world.spatial.nearby(world.player.position, 1800):
		if candidate.hp <= 0 or candidate.team == world.player.team or not world.line_clear(world.player.position, candidate.position):
			continue
		var offset: Vector2 = candidate.position - world.player.position
		if directional and direction.normalized().dot(offset.normalized()) < 0.5: continue
		var distance: float = (1-direction.normalized().dot(offset.normalized()))*1800 + offset.length()*0.1 if directional else _aim_world_position().distance_squared_to(candidate.position)
		if distance < best:
			best = distance
			lock_target = candidate
	if lock_target != null: GameAudio.play_at(Catalog.audio.get("lock"), world.player.position, world.player.position)

func toggle_pause() -> void:
	if is_instance_valid(settings_overlay): settings_overlay.close()
	else: _open_settings()

func _show_result(result: Dictionary) -> void:
	_clear_inputs()
	deploying = false
	spectating = false
	intro_remaining = 0
	warning_age = 0
	impact = 0
	hud.get_node("Notice").text = ""
	hud.get_node("WarningCutin").hide()
	tactical.hide()
	hud.get_node("ScreenEffects").queue_redraw()
	deployment.hide()
	message_panel.hide(); resume_button.hide()
	battle_chat.close()
	$WorldView/WorldViewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	var result_ui = preload("res://scripts/ui/battle_result.gd").new()
	result_ui.name = "BattleResult"; result_ui.result = result; result_ui.player_team = world.player.team; result_ui.player_id = world.player.actor_id
	hud.add_child(result_ui); result_ui.returned.connect(_return_to_room)

func _online_closed(reason:String) -> void:
	if closing_online:return
	closing_online=true
	_return_to_room()
	if not reason.is_empty():LobbyClient.report(reason)

func _return_to_room() -> void:
	if world.network!=null and not closing_online:
		LobbyClient.battle_send("battle_return")
		return
	_clear_inputs()
	world.suspended = true
	Session.room.ready = false
	set_process(false); set_physics_process(false); set_process_input(false)
	returned.emit()
	queue_free()

func _notification(what: int) -> void:
	if world == null:
		return
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and not world.suspended and not world.ended:
		_clear_inputs()
	elif what == NOTIFICATION_WM_GO_BACK_REQUEST:
		toggle_pause()

func _draw_overlay() -> void:
	if world == null or deploying:
		return
	var font := get_theme_default_font()
	var vitals: Control = hud.get_node("Vitals")
	var left_panel := vitals.get_global_rect().merge(hud.get_node("UnitIdentity").get_global_rect())
	for bounds in [left_panel, weapon_bar.get_global_rect()]:
		var panel: Rect2 = bounds.grow(3)
		hud.draw_colored_polygon(PackedVector2Array([panel.position,Vector2(panel.end.x-8,panel.position.y),Vector2(panel.end.x,panel.position.y+8),Vector2(panel.end.x,panel.end.y-8),Vector2(panel.end.x-8,panel.end.y),Vector2(panel.position.x,panel.end.y)]),Color(0.04,0.12,0.16,0.88))
		hud.draw_line(panel.position,Vector2(panel.position.x,panel.end.y),Color("6ed1d9"),1)
	hud.draw_rect(Rect2(size.x/2-195,16,390,58),Color(0.04,0.12,0.16,0.9))

	if scoped:
		var center_scope := aim_screen_position()
		var radius := get_viewport_rect().size.y * 0.213
		for segment in range(64):
			var first := TAU * segment / 64; var second := TAU * (segment + 1) / 64
			var a := Vector2.from_angle(first); var b := Vector2.from_angle(second)
			hud.draw_colored_polygon(PackedVector2Array([center_scope + a * radius, center_scope + a * 4000, center_scope + b * 4000, center_scope + b * radius]), Color(0, 0, 0, 0.81))
		hud.draw_arc(center_scope, radius, 0, TAU, 64, Color("b5caca"), 2)
	if score_age > 0:
		var bounds: Rect2 = hud.get_node("ScorePopup").get_global_rect()
		hud.draw_rect(bounds,Color(0.04,0.12,0.16,minf(0.8,score_age*2)))
		hud.draw_line(bounds.position,Vector2(bounds.end.x,bounds.position.y),Color("eac765"),2)
	Aim.draw(self)
	if not touch_mode:
		return
	var labels := {"move":"移动", "aim":"瞄准", "fire":"开火", "boost":"推进", "guard":"防御", "reload":"装填", "secondary":"副武器", "weapon":"切武器", "lock":"锁定"}
	for key in touch_zones:
		var point: Vector2 = touch_zones[key]
		var radius := _touch_radius(key)
		var pressed: bool = touches.values().any(func(t):return t.zone==key)
		var tint := Color("80e4ed") if pressed else Color("83aebd")
		hud.draw_circle(point,radius,Color(0.04,0.13,0.18,0.52 if pressed else 0.25))
		hud.draw_arc(point,radius,0,TAU,48,tint,2 if pressed else 1,true)
		var caption: String=labels[key]
		var extent := font.get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,14)
		hud.draw_string(font,point+Vector2(-extent.x/2,5),caption,HORIZONTAL_ALIGNMENT_LEFT,-1,14,tint)
		if key in ["move","aim"] and pressed:
			var direction: Vector2=move_input if key=="move" else aim_input
			hud.draw_circle(point+direction*42,15,Color(0.5,0.85,1,0.65))

func _open_deployment(first: bool) -> void:
	if world.ended: return
	death_elapsed = 0
	scoped = false
	lock_target = null
	spectating = false
	world.camera_target = null
	deploying = true
	selection_remaining = 10.0 if first else death_transition_duration() + 5.0
	first_deployment = first
	_refresh_spawns()
	if not first:
		ready_at[deployed_slot] = world.elapsed + Session.loadout_cost(world.player.config) * 0.2
	if first and world.network==null:
		world.suspended = true
	_clear_inputs()
	deployment.visible = first
	if Gamepad.active and first:Gamepad.focus_first(deployment)
	for index in range(4):
		if Session.formation[index].enabled:
			selected_formation = index
			break
	_update_deployment()

func _update_deployment() -> void:
	deployment.find_child("Countdown", true, false).text = "选择准备 %.1f 秒" % selection_remaining if selection_remaining > 0 else "选择机体及己方基地，确认后出击"
	for index in range(4):
		var button = deployment.find_child("Slot%d" % index, true, false)
		var config: Dictionary = Session.formation[index]
		button.disabled = not config.enabled or float(ready_at[index]) > world.elapsed
		button.set_pressed_no_signal(index == selected_formation)
		var key := hash(config)
		if not deployment_models.has(index) or deployment_models[index].key != key:
			deployment_models[index] = {"key":key,"data":Session.model(config)}
		var data: Dictionary = deployment_models[index].data
		button.text = ""
		var info = button.get_node("Margin/Row/Info")
		info.get_node("Name").text = data.unit.name if config.enabled else "未编入"
		info.get_node("Cost").text = "⬡ %d  ◷ %d秒" % [int(data.cost), int(data.cost) / 5]
		var equipment: Array = []
		for slot in data.main_slots: equipment.append(str(data.weapons[int(slot)].name))
		info.get_node("Equipment").text = " / ".join(equipment)
		info.get_node("Status").text = "未配属" if not config.enabled else "再出击 %.0f秒" % (float(ready_at[index]) - world.elapsed) if float(ready_at[index]) > world.elapsed else "状态良好"
		button.get_node("Margin/Row/Icon").texture = load(str(data.unit.materials.icon))
		button.get_node("Margin").modulate.a = 0.45 if button.disabled else 1.0
	deployment.find_child("Confirm", true, false).text = "开始前 %d 秒" % ceili(selection_remaining) if selection_remaining > 0 else "确认出击"
	deployment.find_child("Confirm", true, false).disabled = selection_remaining > 0 or not Session.formation[selected_formation].enabled or float(ready_at[selected_formation]) > world.elapsed

func _deploy() -> void:
	if world.network!=null:
		if deploying and selection_remaining<=0:world.network.deploy(selected_formation,selected_base)
		return
	if not deploying or selection_remaining > 0 or not Session.formation[selected_formation].enabled or float(ready_at[selected_formation]) > world.elapsed:
		return
	var base: Dictionary = spawn_choices[clampi(selected_base, 0, spawn_choices.size() - 1)]
	deployed_slot = selected_formation
	world.camera_target = null
	spectating = false
	if world.player.config == Session.formation[selected_formation]:
		world.player.restore()
	else:
		world.player.configure(Session.formation[selected_formation])
	world.player.position = world.spawn_position(world.player.team, world.player.spawn_index, selected_base) if selected_base < Session.city.bases.filter(func(b): return int(b.owner) == world.player.team).size() else world.city.grid.get_point_position(world.city.open_cell(Vector2(base.x, base.y)))
	world.player.reset_physics_interpolation()
	world.city.allow_roof_exit(world.player)
	world.player.path = PackedVector2Array()
	world.player.order_fire = false
	world.player.order_move = Vector2.ZERO
	world.camera.position = world.player.position
	var entry_view := Rect2(world.camera.position - world.get_viewport_rect().size / world.camera.zoom / 2, world.get_viewport_rect().size / world.camera.zoom).grow(400)
	for actor in world.actors:
		actor.presentation_active = entry_view.has_point(actor.position)
		actor.visible = actor.presentation_active
	world.suspended = first_deployment
	intro_remaining = world.player.Entry.INTRO if first_deployment else 0.0
	if first_deployment:
		for actor in world.actors: actor.invulnerable = 0
	entry_landed = false
	if not first_deployment: world.player.entry_remaining = world.player.Entry.DROP + world.player.Entry.SETTLE
	deploying = false
	deployment.hide()
	_clear_inputs()

func _refresh_spawns() -> void:
	spawn_choices = Session.city.bases.filter(func(base): return int(base.owner) == world.player.team).duplicate()
	for point in world.control_points:
		if int(point.owner) == world.player.team: spawn_choices.append(point)
	var select: OptionButton = deployment.find_child("Spawn", true, false)
	select.clear()
	for point in spawn_choices: select.add_item("出击地点 " + str(point.get("name", point.get("id", "据点"))))
	selected_base = clampi(selected_base, 0, spawn_choices.size() - 1); select.select(selected_base)
	deployment.find_child("Map", true, false).spawn_choices = spawn_choices

func _toggle_map() -> void:
	if deploying or world.ended: return
	tactical.visible = not tactical.visible
	artillery_slot = -1; tactical.find_child("Map", true, false).artillery_spec = {}
	tactical.find_child("Title", true, false).text = "战术地图 · " + str(Session.city.name)
	_clear_inputs()

func _combat_event(actor, event: String, details: Dictionary) -> void:
	if actor != world.player: return
	if event in ["killScore", "baseScore"]:
		score_total = score_total + float(details.score) if score_age > 0 else float(details.score)
		score_age = 2.5
		hud.get_node("ScorePopup").text = ("敌机击破" if event == "killScore" else "主基地攻击") + "  +%d" % int(score_total)
	if event in ["stagger", "daze", "stun", "shieldBreak"]:
		impact = 1.0 if event == "stagger" else 0.6
	if event == "clashWin": hud.get_node("Notice").text = "格斗压制成功"; notice_age = 1.2
	if event in ["stagger", "daze", "stun", "shieldBreak", "empty"]:
		_show_warning({"stagger":"失去平衡", "daze":"受阻", "stun":"受阻", "shieldBreak":"盾牌损毁", "empty":"弹药不足"}[event], event == "stagger")

func _show_warning(message: String, danger: bool = false) -> void:
	var label: Label = hud.get_node("WarningCutin")
	label.text = message
	var box: StyleBoxFlat = preload("res://scripts/ui/menu_widgets.gd").style("452123" if danger else "40391c", "ff5757" if danger else "ffdb55")
	box.content_margin_left = 24; box.content_margin_right = 24
	box.content_margin_top = 2; box.content_margin_bottom = 2
	label.add_theme_stylebox_override("normal", box)
	label.size = Vector2(128, 28)
	label.add_theme_color_override("font_color", Color("ff5757") if danger else Color("ffdb55"))
	warning_age = 2.0

func _kill_feed(actor, attacker) -> void:
	if actor == world.player: _show_warning("机体损毁", true)
	var killer: String = attacker.pilot_label() if is_instance_valid(attacker) else "战场"
	feed.push_front("%s  →  %s" % [killer, actor.pilot_label()])
	if feed.size() > 5: feed.pop_back()
	hud.get_node("Feed").text = "\n".join(feed)

func _apply_settings() -> void:
	view_shrink = 2 if Session.settings.limitWorldPixels else 1
	$WorldView.stretch_shrink = view_shrink
	world.camera.zoom = Vector2.ONE * displayed_zoom * altitude_zoom / view_shrink
	touch_mode = Session.settings.touch == "on" or Session.settings.touch == "auto" and OS.has_feature("android")
	_layout()

func _aim_world_position() -> Vector2:
	if Gamepad.active: return world.player.position + Gamepad.aim * minf(650.0,float(world.player.weapon_data().get("tuning",{}).get("range",650)))
	if touch_mode: return world.player.position + aim_input * 650
	return world.get_global_transform_with_canvas().affine_inverse() * (get_viewport().get_mouse_position() / view_shrink)


func _open_artillery(slot: int) -> void:
	artillery_slot = slot; tactical.show(); _clear_inputs()
	tactical.find_child("Map", true, false).artillery_spec = world.player.weapon_data(slot).mortar
	tactical.find_child("Title", true, false).text = "选择炮击地点 · 左键确认 / 右键取消"
	tactical.find_child("Map", true, false).queue_redraw()
func _artillery_target(point: Vector2) -> void:
	if artillery_slot < 0: return
	var spec: Dictionary = world.player.weapon_data(artillery_slot).mortar
	if point.x < 0 or point.y < 0 or point.x > Session.city.width or point.y > Session.city.height or world.player.position.distance_to(point) > float(spec.range): return
	pending_artillery = {"target": point, "artillery_slot": artillery_slot, "move": Vector2.ZERO, "fire": false, "secondary": false}
	tactical.hide(); artillery_slot = -1; tactical.find_child("Map", true, false).artillery_spec = {}

func death_transition_duration() -> float:
	var config: Dictionary = world.player.model.presentation.get("deathTransition", {})
	if config.is_empty(): return float(world.player.model.presentation.get("deathDelay", 2))
	return float(world.player.model.presentation.get("deathDelay", 2)) + float(config.get("duration", 0)) / 1.25 + float(config.get("hold", 0)) + float(config.get("fade", 0))

func _cycle_spectator(direction: int) -> void:
	var teammates: Array = world.actors.filter(func(a): return a != world.player and a.team == world.player.team and a.hp > 0)
	if teammates.is_empty():
		world.camera_target = null
		return
	teammates.sort_custom(func(a, b): return a.position.distance_squared_to(world.player.position) < b.position.distance_squared_to(world.player.position))
	var index := teammates.find(world.camera_target)
	world.camera_target = teammates[posmod(index + direction, teammates.size())] if index >= 0 and direction != 0 else teammates[0]
	world.camera.position = world.camera_target.position

func _open_settings() -> void:
	if is_instance_valid(settings_overlay): return
	_clear_inputs()
	message_panel.hide()
	if world.network == null and not deploying and intro_remaining <= 0 and not world.ended: world.suspended = false
	settings_overlay = load("res://scenes/shared/settings.tscn").instantiate()
	settings_overlay.in_battle = true
	settings_overlay.theme = theme
	settings_overlay.main_menu_requested.connect(_leave_to_main)
	hud.add_child(settings_overlay)
	settings_overlay.closed.connect(func():
		settings_overlay = null
		get_viewport().gui_release_focus()
		_update_cursor())
	_update_cursor()

func _leave_to_main() -> void:
	return_to_main = true
	closing_online = true
	if world.network != null: LobbyClient.call_deferred("disconnect_server")
	_return_to_room()

func _update_cursor() -> void:
	var ui_open: bool = is_instance_valid(settings_overlay) or deployment.visible or tactical.visible or message_panel.visible or battle_chat.visible or world.ended
	Gamepad.ui_enabled = ui_open
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if ui_open else Input.MOUSE_MODE_HIDDEN

func _update_boost(delta: float) -> void:
	var bar: ProgressBar = hud.get_node("Thruster")
	var observed = _hud_actor()
	var maximum := maxf(1, float(observed.model.unit.get("boostCapacity", 100)))
	var target := clampf(maximum - observed.boost_heat, 0, maximum)
	if boost_display < 0: boost_display = target
	# Consumption must never display fuel that the simulation has already spent.
	boost_display = target if target < boost_display else lerpf(boost_display, target, 1.0 - exp(-delta / 0.07))
	bar.step = 0.0; bar.max_value = maximum; bar.value = boost_display
	bar.get_child(0).text = "OVERHEAT" if observed.boost_exhausted else ""
	bar.self_modulate = Color("ff3333") if observed.boost_exhausted else Color.WHITE
	bar.get_child(0).add_theme_color_override("font_color", Color("ff3333") if observed.boost_exhausted else Color.WHITE)
	bar.modulate.a = move_toward(bar.modulate.a, 0.0 if target >= maximum and not observed.boost_exhausted else 1.0, delta*3.0)

func _exit_tree() -> void:
	Gamepad.ui_enabled = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func aim_screen_position() -> Vector2:
	if Gamepad.active:return world.get_global_transform_with_canvas() * _aim_world_position() * view_shrink
	return size / 2 if touch_mode else get_viewport().get_mouse_position()

func _gamepad_event(event: InputEvent) -> bool:
	if not event is InputEventJoypadButton or not event.pressed:return false
	if event.button_index == JOY_BUTTON_START:
		if is_instance_valid(settings_overlay):settings_overlay.close()
		else:_open_settings()
	elif is_instance_valid(settings_overlay):
		if event.button_index!=JOY_BUTTON_B:return false
		settings_overlay.close()
	elif tactical.visible:
		if event.button_index in [JOY_BUTTON_B,JOY_BUTTON_BACK]:_toggle_map()
		elif event.button_index==JOY_BUTTON_A and artillery_slot>=0:
			_artillery_target(map_pad_cursor*Vector2(Session.city.width,Session.city.height))
		else:return false
	elif deploying:
		if spectating and not deployment.visible and event.button_index in [JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_RIGHT_SHOULDER]:
			_cycle_spectator(-1 if event.button_index==JOY_BUTTON_LEFT_SHOULDER else 1)
		elif deployment.visible and event.button_index in [JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_RIGHT_SHOULDER]:
			selected_base=posmod(selected_base+(-1 if event.button_index==JOY_BUTTON_LEFT_SHOULDER else 1),spawn_choices.size());deployment.find_child("Spawn",true,false).select(selected_base)
		else:return false
	elif world.ended or battle_chat.visible:return false
	else:
		match event.button_index:
			JOY_BUTTON_X:requested_reload=true
			JOY_BUTTON_Y:
				var slots:Array=world.player.model.main_slots
				requested_slot=int(slots[(slots.find(world.player.slot)+1)%slots.size()])
			JOY_BUTTON_B:_toggle_lock()
			JOY_BUTTON_LEFT_STICK:requested_cycle_secondary=true
			JOY_BUTTON_BACK:_toggle_map()
			_:return false
	get_viewport().set_input_as_handled();return true

func _update_gamepad_map(delta:float) -> void:
	if not is_instance_valid(map_pad_marker):
		map_pad_marker=ColorRect.new();map_pad_marker.size=Vector2(10,10);map_pad_marker.color=Color("7de4d4");map_pad_marker.mouse_filter=Control.MOUSE_FILTER_IGNORE
		tactical.add_child(map_pad_marker)
	map_pad_marker.visible=Gamepad.active and tactical.visible and artillery_slot>=0
	if not map_pad_marker.visible:return
	map_pad_cursor=(map_pad_cursor+Gamepad.stick(JOY_AXIS_LEFT_X,JOY_AXIS_LEFT_Y)*delta*0.45).clamp(Vector2.ZERO,Vector2.ONE)
	var map_view= tactical.find_child("Map",true,false)
	var rect:Rect2=map_view.map_rect()
	map_pad_marker.global_position=map_view.global_position+rect.position+rect.size*map_pad_cursor-Vector2(5,5)

func _hud_actor():
	return world.camera_target if spectating and is_instance_valid(world.camera_target) else world.player
