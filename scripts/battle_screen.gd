extends Control

signal returned
const Aim = preload("res://scripts/ui/battle_aim.gd")
var reticle: Aim.Reticle
var overlay_dynamic := false
var effects_requested := true
var last_effects_time := -INF
var last_aim_tick := -1
var last_aim_slot := -1
var last_aim_secondary := -1
var last_aim_dynamic := true
const World = preload("res://scripts/battle_world.gd")
var world
var training_panel
var view_shrink := 1
var zoom_level := 0.5
var altitude_zoom := 1.0
var displayed_zoom := 0.5
var water_material: ShaderMaterial
var water_filter_active := false
var boost_tint := Color.TRANSPARENT
var scope_mask: ArrayMesh
var scope_mask_radius := 0.0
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
var mobile_controls: Control
var mobile_home: Dictionary = {}
var requested_evade := false
var requested_tackle := false
const STICK_OUTER_ENTER := 0.72
const STICK_OUTER_EXIT := 0.64
var move_input := Vector2.ZERO
var aim_input := Vector2.ZERO
const STICK_AIM_NEAR := 180.0
const STICK_AIM_FAR := 2400.0
const STICK_AIM_SPEED := 900.0
const STICK_AIM_RETURN_SECONDS := 0.8
var stick_aim_offset := Vector2.RIGHT * STICK_AIM_NEAR
var touch_return_from := Vector2.ZERO
var touch_return_age := STICK_AIM_RETURN_SECONDS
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
var emergency_page: Control
var emergency_choices: Array = []
var emergency_selected := 0
var requested_emergency_return := false
var requested_return_destination := ""
var return_cutin_active := false
var mobile_zoom_touch := -1
var return_destination_sent_msec := 0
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
var deployment_eligibility: Dictionary = {}
var deployment_rules_key := ""
var participation: Array[String] = []
var result_shown := false
var death_elapsed := 0.0
var entry_zoom_active := false
var spectating := false
var interact_requested := false
var mission_action:Button
var ready_at := [0.0, 0.0, 0.0, 0.0]

func _ready() -> void:
	preload("res://scripts/ui/ui_layout.gd").configure(get_window())
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	world = $WorldView/WorldViewport/World
	GameAudio.attach_world(world)
	water_material = ShaderMaterial.new()
	water_material.shader = preload("res://shaders/underwater.gdshader")
	water_material.set_shader_parameter("wet", 1.0)
	if world.player.is_player:
		var slots: Array = Session.formation
		for member in LobbyClient.battle.get("members", []):
			if not member.get("bot", false) and int(member.id) == LobbyClient.peer_id:
				slots = member.formation
				break
		participation = Session.participation_units(slots, Session.room, world.player.team)
	world.match_finished.connect(_show_result)
	world.combat_event.connect(_combat_event)
	for actor in world.actors: actor.destroyed.connect(_kill_feed)
	hud = $Layer/HUD
	if world.operation!=null:
		mission_action=Button.new()
		hud.add_child(mission_action)
		mission_action.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		mission_action.offset_top=48;mission_action.offset_bottom=88
		mission_action.offset_left=-230;mission_action.offset_right=230
		mission_action.pressed.connect(func():interact_requested=true)
	mobile_controls = hud.get_node("MobileControls")
	mobile_controls.get_node("evade").icon = preload("res://assets/ui/abilities/EmergencyEvasionController.png")
	for pad in mobile_controls.get_children():
		if pad is Control and pad.name != "Skills": mobile_home[str(pad.name)] = Vector4(pad.offset_left,pad.offset_top,pad.offset_right,pad.offset_bottom)
	battle_chat = hud.get_node("BattleChat")
	hud.theme = theme
	hud.get_node("SystemStatus").actor = world.player; hud.get_node("SystemStatus").screen = self
	hud.get_node("ScreenEffects").world = world; hud.get_node("ScreenEffects").screen = self
	hud.get_node("ScreenEffects").z_index = 100
	var intro_style := StyleBoxFlat.new()
	intro_style.bg_color = Color("123441cc"); intro_style.border_color = Color("e8d6a0")
	intro_style.set_border_width_all(2); intro_style.content_margin_top=12; intro_style.content_margin_bottom=12
	hud.get_node("Notice").add_theme_stylebox_override("normal",intro_style)
	hud.get_node("Notice").add_theme_color_override("font_color",Color("f2d27a"))
	hud.get_node("Notice").add_theme_color_override("font_outline_color",Color.WHITE)
	hud.get_node("Notice").add_theme_constant_override("outline_size",2)
	reticle = Aim.Reticle.new()
	hud.add_child(reticle)
	hud.move_child(reticle, 0)
	hud.draw.connect(_draw_overlay)
	status = hud.find_child("Status", true, false)
	message_panel = hud.find_child("MessagePanel", true, false)
	message_text = hud.find_child("MessageText", true, false)
	resume_button = hud.find_child("ResumeButton", true, false)
	pause_button = hud.find_child("PauseButton", true, false)
	weapon_bar = hud.find_child("WeaponBar", true, false)
	for panel in [hud.get_node("Vitals"), hud.get_node("UnitIdentity"), weapon_bar]:
		panel.item_rect_changed.connect(hud.queue_redraw)
	resized.connect(hud.queue_redraw)
	pause_button.pressed.connect(toggle_pause)
	resume_button.pressed.connect(toggle_pause)
	hud.find_child("LeaveButton", true, false).pressed.connect(_return_to_room)
	for index in range(5):
		var button = hud.find_child("Weapon%d" % index, true, false)
		button.pressed.connect(func(): _select_main_card(index))
		weapons.append(button)
	hud.get_node("WeaponBar/Secondary").button_down.connect(func(): if not touch_mode: secondary_input = true)
	hud.get_node("WeaponBar/Secondary").button_up.connect(func(): if not touch_mode: secondary_input = false)
	hud.get_node("WeaponBar/Secondary").pressed.connect(func(): if touch_mode: requested_cycle_secondary = true)
	hud.get_node("MapButton").pressed.connect(_toggle_map)
	hud.get_node("MobileMapTools/Column/Zoom").value_changed.connect(func(value): zoom_level = clampf(value, 0.4, 1.5))
	hud.get_node("MobileMapTools/Column/Return").pressed.connect(func(): if not deploying and not tactical.visible and not emergency_page.visible: requested_emergency_return = true)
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
	tactical.find_child("Map", true, false).target_cancelled.connect(_close_tactical)
	tactical.find_child("Close", true, false).pressed.connect(_toggle_map)
	tactical.hide()
	emergency_page = $Layer/HUD/EmergencyReturn
	emergency_page.find_child("Map", true, false).world = world
	emergency_page.find_child("Map", true, false).base_selected.connect(func(index):
		emergency_selected = index
		emergency_page.find_child("Confirm", true, false).disabled = false)
	emergency_page.find_child("Confirm", true, false).pressed.connect(_confirm_emergency_return)
	emergency_page.hide()
	message_panel.hide()
	deployment = $Layer/HUD/Deployment
	var widgets = preload("res://scripts/ui/menu_widgets.gd")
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
		deployment.find_child("Map", true, false).if_markers_redraw()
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
	if Session.room.get("training",false) and world.network==null:
		training_panel=load("res://scripts/training/training_panel.gd").new();training_panel.screen=self;hud.add_child(training_panel)

func _layout() -> void:
	var safe := preload("res://scripts/ui/ui_layout.gd").safe_insets(get_viewport_rect().size)
	var left := safe.x
	var top := safe.y
	var right := safe.z
	var bottom := safe.w
	# Static geometry and styles live in battle_hud.tscn. Only device insets
	# and touch hit regions are computed here.
	hud.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	hud.offset_left = left; hud.offset_top = top
	hud.offset_right = -right; hud.offset_bottom = -bottom
	hud.position = Vector2(left, top)
	hud.size = get_viewport_rect().size - Vector2(left + right, top + bottom)
	for page in [deployment, tactical, emergency_page]:
		if not is_instance_valid(page): continue
		var margin := 16.0
		var available := hud.size - Vector2.ONE * margin * 2
		var factor := minf(1.0, minf(available.x / 1248.0, available.y / 688.0))
		page.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		page.scale = Vector2.ONE * maxf(0.1, factor)
		page.position = Vector2.ONE * margin
		page.size = available / maxf(0.1, factor)
	for key in mobile_home:
		var pad: Control = mobile_controls.get_node(key)
		var saved: Vector4 = mobile_home[key]
		pad.offset_left=saved.x; pad.offset_top=saved.y; pad.offset_right=saved.z; pad.offset_bottom=saved.w
		touch_zones[key] = pad.get_global_rect().get_center()
	for touch in touches.values():
		if touch.zone in ["move","aim"]:
			touch_zones[touch.zone]=touch.origin
			mobile_controls.get_node(touch.zone).global_position=touch.origin-mobile_controls.get_node(touch.zone).size/2
	minimap_rect = hud.get_node("Radar").get_global_rect()
	_update_hud_visibility()

func _update_hud_visibility() -> void:
	hud.get_node("MobileMapTools").visible = touch_mode and not deploying and not world.ended and not emergency_page.visible and not is_instance_valid(settings_overlay)
	hud.get_node("Radar").visible = not deploying or spectating
	hud.get_node("Thruster").visible = not deploying or spectating

static func scope_capable(weapon: Dictionary) -> bool:
	return weapon.get("category", "") == "sniper" or str(weapon.get("template", "")).begins_with("sniper_")

func _physics_process(_delta: float) -> void:
	if is_instance_valid(settings_overlay) or battle_chat.visible or get_viewport().gui_get_focus_owner() is LineEdit:
		_clear_inputs(); world.submit_command(world.player.actor_id, {}); return
	if world == null or world.ended or world.suspended or deploying or intro_remaining > 0 or tactical.visible or emergency_page.visible or message_panel.visible:
		return
	if world.operation!=null and world.player.awaiting_deployment and requested_return_destination.is_empty():return
	var movement := move_input
	if not touch_mode:
		movement = Vector2(float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
			float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
	if Gamepad.active: movement = Gamepad.stick(JOY_AXIS_LEFT_X,JOY_AXIS_LEFT_Y)
	var aim: Vector2 = _aim_world_position() - world.player.position
	# Avoid steering the unit toward its own recentering animation.
	if touch_mode and not Gamepad.active and touch_return_age > 0:
		aim = Vector2.from_angle(world.player.facing) * STICK_AIM_NEAR
	if scope_capable(world.player.weapon_data(requested_slot if requested_slot >= 0 else world.player.slot)): lock_target = null
	if is_instance_valid(lock_target):
		if lock_target.hp <= 0 or world.player.position.distance_to(lock_target.position) > 1800:
			lock_target = null
		else:
			aim = Aim.lead(world.player, lock_target) - world.player.position
	var over_button := get_viewport().gui_get_hovered_control() is BaseButton
	var command := {"move": movement, "aim": aim, "target": Aim.lead(world.player, lock_target) if is_instance_valid(lock_target) else _aim_world_position(), "aim_zoom": zoom_level, "scoped": scoped,
		"fire": Gamepad.trigger(JOY_AXIS_TRIGGER_RIGHT) or fire_input or (not touch_mode and not over_button and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)),
		"boost": Gamepad.held(JOY_BUTTON_LEFT_SHOULDER) or boost_input or Input.is_physical_key_pressed(KEY_SHIFT),
		"guard": Gamepad.trigger(JOY_AXIS_TRIGGER_LEFT) or guard_input or Input.is_physical_key_pressed(KEY_SPACE),
		"secondary": Gamepad.held(JOY_BUTTON_RIGHT_SHOULDER) or secondary_input or Input.is_physical_key_pressed(KEY_Q),
		"system": Gamepad.held(JOY_BUTTON_DPAD_UP) or system_input or Input.is_physical_key_pressed(KEY_V), "boost_system": Gamepad.held(JOY_BUTTON_DPAD_DOWN) or boost_system_input or Input.is_physical_key_pressed(KEY_H), "flight": Gamepad.held(JOY_BUTTON_DPAD_LEFT) or flight_input or Input.is_physical_key_pressed(KEY_G), "transform": Gamepad.held(JOY_BUTTON_DPAD_RIGHT) or transform_input or Input.is_physical_key_pressed(KEY_T)}
	if interact_requested:command.interact=true;interact_requested=false
	if requested_cycle_secondary:command.cycle_secondary=true;requested_cycle_secondary=false
	if requested_evade: command.evade=true; requested_evade=false
	if requested_tackle: command.tackle=true; requested_tackle=false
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
	if requested_emergency_return or not requested_return_destination.is_empty():
		command.move = Vector2.ZERO; command.fire = false; command.secondary = false; command.boost = false; command.tackle = false
		command.emergency_return = requested_emergency_return
		if not requested_return_destination.is_empty(): command.return_destination = requested_return_destination
	requested_emergency_return = false; requested_return_destination = ""
	world.submit_command(world.player.actor_id, command)

var selection_send_clock := 0.0
func _process(delta: float) -> void:
	_update_mobile_controls()
	_update_stick_aim(delta)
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
				_clear_inputs()
				deploying=false;first_deployment=false;deployment.hide()
				deployment.find_child("Map", true, false).planned_counts = {}
				deployment.find_child("Map", true, false).queue_redraw()
			elif net.phase=="countdown":
				# Network selection traffic must not scale with the client's render FPS.
				selection_send_clock += delta
				if selection_send_clock >= 0.25 and not spawn_choices.is_empty() and Session.formation_eligibility(Session.formation, Session.room, int(Session.room.get("player_team", 0))).entries[selected_formation].allowed:
					selection_send_clock = 0.0
					net.deploy(selected_formation,selected_base,str(spawn_choices[clampi(selected_base,0,spawn_choices.size()-1)].id))
		elif deploying and world.player.hp>0 and net.phase=="playing":
			_clear_inputs()
			deploying=false;deployment.hide();world.camera_target=null;spectating=false
		if net.slot_ready.has(LobbyClient.peer_id):ready_at.assign(net.slot_ready[LobbyClient.peer_id])
		if net.active_slots.has(LobbyClient.peer_id):deployed_slot=int(net.active_slots[LobbyClient.peer_id])
	if not world.player.emergency_return_ready: return_destination_sent_msec = 0
	if world.player.emergency_return_ready and not emergency_page.visible and (return_destination_sent_msec == 0 or Time.get_ticks_msec() - return_destination_sent_msec > 1500): _open_emergency_page()
	if emergency_page.visible and not world.player.emergency_return_ready: emergency_page.hide()
	if world.ended:
		emergency_page.hide()
		hud.get_node("ScreenEffects").queue_redraw()
		return
	# Dry scenes can use the viewport's default blit. No full-screen distortion math.
	if water_filter_active != world.player.submerged:
		water_filter_active = world.player.submerged
		$WorldView.material = water_material if water_filter_active else null
	GameAudio.set_underwater(world.player.submerged)
	_update_entry_camera()
	var target_zoom := 1.0/clampf(1+(world.player.elevation-1)*0.008,0.85,1.65)
	altitude_zoom = lerpf(altitude_zoom,target_zoom,1-exp(-minf(delta,0.1)/0.25))
	displayed_zoom = lerpf(displayed_zoom, zoom_level, 1-exp(-delta/0.1))
	var next_zoom := Vector2.ONE*displayed_zoom*altitude_zoom/view_shrink
	if world.camera.zoom != next_zoom: world.camera.zoom = next_zoom
	var radar = hud.get_node("Radar")
	var far_span: float = get_viewport_rect().size.x * view_shrink / maxf(0.01, 0.4)
	if absf(radar.radar_world_span - far_span) > 1.0:
		radar.radar_world_span = far_span
		radar.queue_redraw()
	var zoom_slider: Range = hud.get_node("MobileMapTools/Column/Zoom")
	if zoom_slider.value != zoom_level: zoom_slider.set_value_no_signal(zoom_level)
	var player_scale := Vector2.ONE*2.6/altitude_zoom
	if world.player.visual.scale != player_scale: world.player.visual.scale = player_scale

	impact = maxf(0, impact - delta * 1.7)
	var desired_pan := Vector2.ZERO
	if scoped:
		var weapon: Dictionary = world.player.weapon_data()
		if weapon.get("category", "") != "sniper" and not str(weapon.get("template", "")).begins_with("sniper_"): scoped = false
		else:
			var offset: Vector2 = (aim_screen_position() - get_viewport_rect().size / 2) / (world.camera.zoom * view_shrink)
			desired_pan = offset * maxf(0,float(weapon.get("scopeViewMultiplier",0.8)))
	if scope_pan != desired_pan:
		scope_pan = scope_pan.lerp(desired_pan, minf(1, delta * 7))
	var camera_offset := scope_pan
	if impact > 0 and not world.suspended:
		camera_offset += Vector2(randf_range(-5, 5), randf_range(-5, 5)) * impact
	if world.camera.offset != camera_offset: world.camera.offset = camera_offset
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
	elif notice_age == 0 and not hud.get_node("Notice").text.is_empty():
		hud.get_node("Notice").text = ""; hud.get_node("Notice").modulate.a = 1.0
	# Boost, bubbles and hit overlays use simulation time. Death and intro
	# fades use wall time, and clearing an old overlay needs one last draw.
	var needs_fade: bool = world.network != null or intro_remaining > 0 or deploying or world.player.hp <= 0
	if needs_fade or effects_requested or last_effects_time != world.elapsed:
		hud.get_node("ScreenEffects").queue_redraw()
		last_effects_time = world.elapsed
		effects_requested = needs_fade
	if deploying:
		if first_deployment:
			var deployment_map = deployment.find_child("Map", true, false)
			var counts: Dictionary = world.deployment_counts(selected_base)
			if deployment_map.planned_counts != counts: deployment_map.planned_counts = counts; deployment_map.queue_redraw(); deployment_map.if_markers_redraw()
		if not first_deployment:
			death_elapsed += delta
			var transition := death_transition_duration()
			if death_elapsed >= death_black_time() and not spectating:
				spectating = true
				_cycle_spectator(0)
			if spectating and (not is_instance_valid(world.camera_target) or world.camera_target.hp <= 0): _cycle_spectator(0)
			selection_remaining = maxf(0, transition + 11.0 - death_elapsed)
			if spectating and selection_remaining > 0:
				hud.get_node("Notice").text = "\u89c2\u6218  %.0f \u79d2  \u00b7 \u5de6\u952e\u4e0b\u4e00\u4f4d / \u53f3\u952e\u4e0a\u4e00\u4f4d" % ceili(maxf(0,transition+10.0-death_elapsed))
		else:
			selection_remaining = maxf(0, selection_remaining - delta) if world.network==null else selection_remaining
		deployment.visible = first_deployment or selection_remaining <= 0
		_update_deployment()
		if world.operation!=null and first_deployment:deployment.hide()
		if world.operation!=null and world.network==null and world.player.actor_id in world.operation.state.rally and not first_deployment:
			selected_formation=world.operation.available(world.player)
			if selected_formation>=0:
				selection_remaining=0;_deploy();world.operation.state.rally.clear()
		if world.network==null and first_deployment and selection_remaining <= 0: _deploy()
	hud.get_node("Notice").visible = not hud.get_node("Notice").text.is_empty()
	warning_age = maxf(0, warning_age-delta)
	if world.player.emergency_return_remaining >= 0 and not world.player.emergency_return_ready:
		var return_label: Label = hud.get_node("WarningCutin")
		if not return_cutin_active:
			var return_style: StyleBoxFlat = preload("res://scripts/ui/menu_widgets.gd").style("163a4c", "5ad5ff")
			return_style.content_margin_left = 24; return_style.content_margin_right = 24
			return_style.content_margin_top = 2; return_style.content_margin_bottom = 2
			return_label.add_theme_stylebox_override("normal", return_style)
			return_label.add_theme_color_override("font_color", Color("8be4ff"))
			return_label.size = Vector2(158, 28)
			return_cutin_active = true
		return_label.text = "紧急归投:%.0f秒" % ceili(world.player.emergency_return_remaining)
		warning_age = 0.2
	elif return_cutin_active:
		return_cutin_active = false
		warning_age = 0
	var warning: Control = hud.get_node("WarningCutin")
	warning.visible = warning_age > 0 and (not deploying or death_elapsed < death_transition_duration())
	if warning.visible:
		warning.set_anchors_preset(Control.PRESET_TOP_LEFT)
		var aim_position: Vector2 = aim_screen_position()
		if is_instance_valid(lock_target) and lock_target.hp > 0:
			aim_position = world.get_global_transform_with_canvas() * Aim.lead(world.player, lock_target) * view_shrink
		warning.position = Vector2(clampf(aim_position.x - warning.size.x / 2, 0, maxf(0, size.x - warning.size.x)), clampf(aim_position.y + 75, 0, maxf(0, size.y - warning.size.y)))
	score_age = maxf(0, score_age-delta)
	var popup: Control = hud.get_node("ScorePopup")
	popup.visible = score_age > 0 and not deploying
	if popup.visible:
		popup.modulate.a = minf(1,score_age*3)
		popup.scale = Vector2.ONE * (1+0.12*maxf(0,(score_age-2.2)/0.3))
	# Retain the panel geometry between layout changes. Only the lock line,
	# scope and transient score popup require per-frame background drawing.
	# Cursor motion remains render-rate. Weapon charge, heat, ammo, cooldown
	# and readiness only change on simulation ticks in local battles.
	var aim_tick := Engine.get_physics_frames()
	var dynamic_aim: bool = spectating or is_instance_valid(lock_target) or world.network != null or deploying
	if dynamic_aim or last_aim_dynamic or aim_tick != last_aim_tick or world.player.slot != last_aim_slot or world.player.secondary_slot != last_aim_secondary:
		Aim.refresh(self)
		last_aim_tick = aim_tick
		last_aim_slot = world.player.slot
		last_aim_secondary = world.player.secondary_slot
		last_aim_dynamic = dynamic_aim
	else:
		reticle.position = aim_screen_position()
	var dynamic := scoped or score_age > 0 or is_instance_valid(lock_target)
	if dynamic or overlay_dynamic: hud.queue_redraw()
	overlay_dynamic = dynamic
	ui_clock += delta
	if ui_clock < 0.1: return
	ui_clock = 0
	for node in [status, weapon_bar, hud.get_node("UnitIdentity"), hud.get_node("Vitals"), hud.get_node("Gauge"), hud.get_node("TeamA"), hud.get_node("TeamB")]:
		node.visible = not deploying or spectating or not first_deployment
	var player = _hud_actor()
	hud.get_node("UnitIdentity/Info/Stats/RoleCenter/Role").role = player.role_badge.role
	hud.get_node("UnitIdentity/Info/UnitName").text = str(player.model.unit.name)
	var unit_cost := Session.loadout_cost(player.config)
	hud.get_node("UnitIdentity/Info/Stats/Cost").text = "COST %d" % unit_cost
	hud.get_node("UnitIdentity/Info/Stats/Cooldown").text = "CD %ds" % int(unit_cost * 0.2)
	hud.get_node("SupplyStatus").visible = player.supplying and not deploying
	for pair in [["System",false,"V"],["BoostSystem",true,"H"]]:
		var button: Button = hud.get_node("Abilities/"+str(pair[0]))
		var spec: Dictionary = player.abilities.system_spec(pair[1])
		button.visible = touch_mode and not spec.is_empty()
		if spec.is_empty(): continue
		button.text = str(pair[2])+" "+str(spec.name)
		if player.abilities.active.is_empty() and player.abilities.cooldown > 0: button.text += " %ds" % ceili(player.abilities.cooldown)
		button.tooltip_text = "长按 1 秒启动\n"+str(spec.get("description",""))
	hud.get_node("Abilities/Flight").visible = not player.abilities.find_type(["flight"]).is_empty()
	hud.get_node("Abilities/Transform").visible = not player.abilities.find_type(["transform"]).is_empty()
	hud.get_node("Abilities/CycleSecondary").visible = touch_mode and player.model.secondary_slots.size() > 1
	hud.get_node("Abilities").visible = not touch_mode and (not deploying or spectating)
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
		preload("res://scripts/ui/unit_portrait_frame.gd").apply(clash_panel.get_node("OwnPortrait"))
		preload("res://scripts/ui/unit_portrait_frame.gd").apply(clash_panel.get_node("EnemyPortrait"))
		clash_panel.get_node("OwnPortrait").texture = load(Catalog.index[player.model.unit.id].icon)
		clash_panel.get_node("EnemyPortrait").texture = load(Catalog.index[opponent.model.unit.id].icon)
		clash_panel.get_node("Column/Title").text = "格斗压制 · %.1fs" % maxf(0, 3 - float(record.elapsed))
		clash_panel.get_node("Column/Progress").value = 50 + 50 * float(record.progress) * int(player.clash.side)
	var mains: Array = player.model.main_slots
	for index in range(weapons.size()):
		weapons[index].visible = index < mains.size() and (weapon_picker or int(mains[index]) == player.slot)
		if not weapons[index].visible: continue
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
		secondary.get_node("Card/Top/Key").text = "[Q]"
		secondary.get_node("Card/Top/ID").text = " 未装备副武器"
		secondary.get_node("Card/Ammo").text = "—"
		secondary.get_node("Card/Top/Icon").texture = null
		secondary.get_node("Card/Top/Icon").set_meta("weapon_icon_path", "")
		secondary.set_meta("empty_card", false)
		for state in ["normal", "pressed", "hover", "hover_pressed"]: secondary.remove_theme_stylebox_override(state)
	for pair in [["HP", player.hp, player.attributes.hp], ["Shield", player.shield_hp, player.attributes.shield], ["DP", maxf(0, float(player.model.unit.get("duel", {}).get("dpMax", 1000)) - player.dp), player.model.unit.get("duel", {}).get("dpMax", 1000)]]:
		var bar: ProgressBar = hud.get_node("Thruster" if pair[0] == "Boost" else "Vitals/" + str(pair[0]))
		bar.max_value = maxf(1, float(pair[2])); bar.value = float(pair[2])-float(pair[1]) if pair[0] == "Boost" else float(pair[1])
		bar.get_child(0).text = ("推进器过热" if player.boost_exhausted else "推进器  %d / %d" % [bar.value,pair[2]]) if pair[0] == "Boost" else "%s  %d / %d" % [pair[0], pair[1], pair[2]]
		bar.self_modulate = Color("ff795c") if pair[0] == "Boost" and player.boost_exhausted else Color.WHITE
	hud.get_node("Gauge").text = "训练场" if Session.room.get("training",false) else "%02d:%02d" % [int(world.remaining) / 60, int(world.remaining) % 60]
	for index in range(2):
		var bar: ProgressBar = hud.get_node("TeamA" if index == 0 else "TeamB")
		bar.max_value = 5000 * maxi(int(Session.room.team_size), int(Session.room.enemies)); bar.value = world.gauge[index]
		bar.get_child(0).text = "%s  %d / %d" % ["队伍 A" if index == 0 else "队伍 B", world.gauge[index], bar.max_value]

	if world.operation!=null:
		hud.get_node("Gauge").hide();hud.get_node("TeamB").hide()
		var progress:ProgressBar=hud.get_node("TeamA")
		progress.max_value=4;progress.value=world.operation.state.done.size()
		progress.get_child(0).text="行动目标  %d / 4"%int(progress.value)
		mission_action.visible=not deploying and not tactical.visible and not emergency_page.visible and not world.ended
		mission_action.text=world.operation.hint(world.player)
		if touch_mode:mission_action.text=mission_action.text.replace("按 F","点此")
		if world.player.actor_id in world.operation.state.evacuated:
			spectating=true
			if not is_instance_valid(world.camera_target) or not world.operation.live(world.camera_target):_cycle_spectator(0)
	_update_hud_visibility()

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
	button.get_node("Card/Top/Key").text = "[%s]" % key
	button.get_node("Card/Top/ID").text = str(data.name)
	button.get_node("Card/Ammo").text = resource
	var icon_path := str(data.get("icon", ""))
	var icon: TextureRect = button.get_node("Card/Top/Icon")
	if not icon.has_meta("weapon_icon_path") or icon.get_meta("weapon_icon_path") != icon_path:
		icon.texture = load(icon_path) if not icon_path.is_empty() else null
		icon.set_meta("weapon_icon_path", icon_path)
	var empty: bool = player.capacity(slot) > 0 and player.ammo[slot] == 0 and (not heat_weapon or player.arsenal.reserves[slot] == 0)
	button.self_modulate = Color("ff6868") if empty else Color.WHITE
	if button.get_meta("empty_card", false) != empty:
		_compact_weapon_style(button,empty)
	if not button.has_theme_constant_override("icon_max_width"):
		button.clip_text = true
		button.expand_icon = true
		button.add_theme_constant_override("icon_max_width", 28)

func _weapon_card(button: Button) -> void:
	assert(button.has_node("Card/Top/ID"), "Weapon card must be authored in battle_hud.tscn")

func _compact_weapon_style(button: Button, empty: bool) -> void:
	button.set_meta("compact_style",true);button.set_meta("empty_card",empty)
	for state in ["normal","hover","pressed","hover_pressed","disabled"]:
		var style = preload("res://scripts/ui/menu_widgets.gd").style("54252b" if empty else "102e3a", "f46c70" if empty else "4b8b9c")
		style.content_margin_top=0;style.content_margin_bottom=0
		button.add_theme_stylebox_override(state,style)

func _input(event: InputEvent) -> void:
	if battle_chat != null and battle_chat.visible:
		if event is InputEventKey and event.pressed and not event.echo:
			if event.keycode == KEY_ESCAPE:
				battle_chat.close();get_viewport().set_input_as_handled()
			elif event.keycode in [KEY_ENTER, KEY_KP_ENTER] and not get_viewport().gui_get_focus_owner() is LineEdit:
				battle_chat.chat.send();get_viewport().set_input_as_handled()
		return
	if is_instance_valid(training_panel):
		if event is InputEventKey and event.pressed and not event.echo and event.keycode==KEY_O and not (training_panel.visible and get_viewport().gui_get_focus_owner() is LineEdit):
			training_panel.set_open(not training_panel.visible);get_viewport().set_input_as_handled();return
		if training_panel.visible:return
	if event is InputEventJoypadButton or event is InputEventJoypadMotion: Gamepad.capture(event)
	if _gamepad_event(event): return
	if event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE):
		if is_instance_valid(settings_overlay): settings_overlay.close()
		else: _open_settings()
		get_viewport().set_input_as_handled(); return
	if is_instance_valid(settings_overlay): return
	if emergency_page != null and emergency_page.visible: return
	if world != null and world.ended: return
	if get_viewport().gui_get_focus_owner() is LineEdit:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_ENTER,KEY_KP_ENTER] and not deploying:
		battle_chat.open(); _clear_inputs(); get_viewport().set_input_as_handled(); return
	if tactical.visible and artillery_slot >= 0 and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		_close_tactical(); get_viewport().set_input_as_handled(); return
	if deploying and not first_deployment:
		if spectating and not deployment.visible and event is InputEventMouseButton and event.pressed:
			if event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
				_cycle_spectator(1 if event.button_index == MOUSE_BUTTON_LEFT else -1)
				get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode if event.physical_keycode != 0 else event.keycode:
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
			KEY_E:
				if not deploying and not tactical.visible and not world.ended: requested_tackle = true
			KEY_Z:
				if not deploying and not tactical.visible and not world.ended: requested_emergency_return = true
			KEY_F:
				if world.operation!=null and not deploying and not tactical.visible and not world.suspended and not message_panel.visible:interact_requested=true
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
	if event is InputEventMouseButton and event.device == InputEvent.DEVICE_ID_EMULATION and touch_mode:
		if weapon_bar.get_global_rect().has_point(event.position) or mobile_controls.get_node("Skills").get_global_rect().has_point(event.position):
			get_viewport().set_input_as_handled(); return
	if event is InputEventScreenTouch:
		touch_mode = true
		var zoom_slider: HSlider = hud.get_node("MobileMapTools/Column/Zoom")
		if event.index == mobile_zoom_touch and not event.pressed:
			mobile_zoom_touch = -1
			get_viewport().set_input_as_handled(); return
		if event.pressed and hud.get_node("MobileMapTools").is_visible_in_tree():
			if zoom_slider.get_global_rect().has_point(event.position):
				mobile_zoom_touch = event.index
				_set_mobile_zoom(event.position)
				get_viewport().set_input_as_handled(); return
			if hud.get_node("MobileMapTools/Column/Return").get_global_rect().has_point(event.position):
				requested_emergency_return = true
				get_viewport().set_input_as_handled(); return
		if event.pressed and not event.canceled:
			# Cards and skill buttons accept independent fingers while either stick is held.
			if _mobile_card_touch(event.position): get_viewport().set_input_as_handled(); return
			var captured := false
			for pair in [["System","system"],["BoostSystem","boost_system"],["Flight","flight"],["Transform","transform"]]:
				var button: Button = mobile_controls.get_node("Skills/"+pair[0])
				if button.is_visible_in_tree() and not button.disabled and button.get_global_rect().has_point(event.position):
					touches[event.index]={"zone":"skill:"+pair[1],"position":event.position}; captured=true; break
			if not captured and _touch_over_button(hud,event.position): return
			if not captured:
				for key in touch_zones:
					if key in ["move","aim"] or not mobile_controls.get_node(key).visible: continue
					if event.position.distance_to(touch_zones[key]) <= _touch_radius(key):
						touches[event.index] = {"zone":key,"position":event.position}
						if key=="reload": requested_reload=true
						elif key=="lock": _toggle_lock()
						elif key=="evade": requested_evade=true
						elif key=="tackle": requested_tackle=true
						break
			if not touches.has(event.index):
				var zone := "move" if event.position.x < get_viewport_rect().size.x*0.5 else "aim"
				if not touches.values().any(func(t):return t.zone==zone):
					touch_zones[zone]=event.position
					touches[event.index]={"zone":zone,"position":event.position,"origin":event.position,"outer":false}
			get_viewport().set_input_as_handled()
		else: touches.erase(event.index)
		_update_touch(); _layout(); _update_mobile_controls()
	elif event is InputEventScreenDrag and event.index == mobile_zoom_touch:
		_set_mobile_zoom(event.position)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and touches.has(event.index):
		touches[event.index].position=event.position
		_update_touch(); _update_mobile_controls(); get_viewport().set_input_as_handled()

func _set_mobile_zoom(point: Vector2) -> void:
	var slider: HSlider = hud.get_node("MobileMapTools/Column/Zoom")
	var bounds := slider.get_global_rect()
	zoom_level = lerpf(float(slider.min_value), float(slider.max_value), clampf((point.x - bounds.position.x) / maxf(1.0, bounds.size.x), 0.0, 1.0))
	slider.set_value_no_signal(zoom_level)

func _touch_radius(key: String) -> float:
	var pad: Control = mobile_controls.get_node(key)
	return minf(pad.size.x,pad.size.y)/2

func _select_main_card(index: int) -> void:
	var slots: Array = world.player.model.main_slots
	if index >= slots.size(): return
	var slot := int(slots[index])
	requested_slot = int(slots[(index+1)%slots.size()]) if slot == world.player.slot else slot
	weapon_picker = false

func _mobile_card_touch(point: Vector2) -> bool:
	for index in range(weapons.size()):
		if weapons[index].is_visible_in_tree() and not weapons[index].disabled and weapons[index].get_global_rect().has_point(point):
			_select_main_card(index); return true
	var secondary: Button = weapon_bar.get_node("Secondary")
	if secondary.is_visible_in_tree() and not secondary.disabled and secondary.get_global_rect().has_point(point):
		requested_cycle_secondary=true; return true
	return false

func _update_mobile_controls() -> void:
	if mobile_controls == null: return
	mobile_controls.visible=touch_mode and not deploying and not world.ended and not tactical.visible and not is_instance_valid(settings_overlay) and not battle_chat.visible
	if not touch_mode: return
	var player=world.player
	mobile_controls.get_node("evade").visible=player.abilities.has_passive("emergency_evasion")
	mobile_controls.get_node("tackle").visible=world.melee_system.tackle_grade(player) > 0
	mobile_controls.get_node("boost").visible=player.motor.boost_allowed
	for pair in [["System","system",false],["BoostSystem","boost_system",true]]:
		var button: Button = mobile_controls.get_node("Skills/"+pair[0])
		button.visible=player.abilities.can_start(player.abilities.system_spec(pair[2]))
		if not button.visible: set(pair[1]+"_input",false)
	mobile_controls.get_node("Skills/Flight").visible=not player.abilities.flight_spec.is_empty() and player.stun_remaining<=0 and (player.abilities.flying or not player.boost_exhausted) and player.abilities.form_cooldown<=0
	mobile_controls.get_node("Skills/Transform").visible=not player.abilities.transform_spec.is_empty() and player.stun_remaining<=0 and player.abilities.form_cooldown<=0
	for key in mobile_home:
		var pad=mobile_controls.get_node(key)
		var pressed := false
		var outer := false
		var knob := Vector2.ZERO
		for id in touches:
			var touch: Dictionary = touches[id]
			if touch.zone != key: continue
			pressed = true
			if key in ["move", "aim"]:
				knob = (touch.position-touch.origin)/_touch_radius(key)
				outer = touch.get("outer", false)
		if pad.pressed == pressed and pad.stage_two == outer and pad.knob == knob: continue
		pad.pressed = pressed
		pad.stage_two = outer
		pad.knob = knob
		pad.queue_redraw()

func _touch_over_button(node: Node, point: Vector2) -> bool:
	for child in node.get_children():
		if child is Control and not child.is_visible_in_tree(): continue
		if child is BaseButton and child.get_global_rect().has_point(point): return true
		if _touch_over_button(child,point): return true
	return false

func _update_touch() -> void:
	move_input=Vector2.ZERO; fire_input=false; boost_input=false; guard_input=false; secondary_input=false
	system_input=false; boost_system_input=false; flight_input=false; transform_input=false
	for touch in touches.values():
		if str(touch.zone).begins_with("skill:"):
			set(str(touch.zone).trim_prefix("skill:")+"_input",true); continue
		var vector: Vector2=(touch.position-touch.get("origin",touch_zones[touch.zone]))/_touch_radius(touch.zone)
		if touch.zone in ["move","aim"]:
			touch.outer=vector.length() >= (STICK_OUTER_EXIT if touch.get("outer",false) else STICK_OUTER_ENTER)
		match touch.zone:
			"move":
				move_input=(vector/STICK_OUTER_ENTER).limit_length() if vector.length()>0.12 else Vector2.ZERO
				boost_input=boost_input or touch.outer
			"aim":
				if vector.length()>0.15: aim_input=vector.normalized()
				fire_input=fire_input or touch.outer
			"fire": fire_input=true
			"boost": boost_input=true
			"guard": guard_input=true
			"secondary": secondary_input=true

func _clear_inputs() -> void:
	interact_requested=false; requested_evade=false; requested_tackle=false; requested_cycle_secondary=false
	system_input = false; boost_system_input = false; flight_input = false; transform_input = false
	secondary_input = false
	touches.clear()
	move_input = Vector2.ZERO
	aim_input = Vector2.RIGHT
	touch_return_age = STICK_AIM_RETURN_SECONDS
	stick_aim_offset=Vector2.from_angle(world.player.facing)*STICK_AIM_NEAR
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
	if lock_target != null: GameAudio.play_at(Catalog.audio.get("lock"), world.player.position, world.player.position, "Sfx", 1.0, true)

func toggle_pause() -> void:
	if is_instance_valid(settings_overlay): settings_overlay.close()
	else: _open_settings()

func _show_result(result: Dictionary) -> void:
	if result_shown: return
	result_shown = true
	var awards := Session.award_participation(participation, world.player.team, int(result.winner))
	world.gauge.assign(result.gauge)
	for index in range(2):
		var bar:ProgressBar=hud.get_node("TeamA" if index==0 else "TeamB")
		bar.value=world.gauge[index]
		bar.get_child(0).text="%s  %d / %d" % ["队伍 A" if index==0 else "队伍 B",world.gauge[index],bar.max_value]
	_clear_inputs()
	deploying = false
	spectating = false
	intro_remaining = 0
	warning_age = 0
	impact = 0
	hud.get_node("Notice").text = "";hud.get_node("Notice").hide()
	hud.get_node("WarningCutin").hide()
	tactical.hide()
	hud.get_node("ScreenEffects").queue_redraw()
	deployment.hide()
	message_panel.hide(); resume_button.hide()
	battle_chat.close()
	$WorldView/WorldViewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	var result_ui = preload("res://scenes/battle/pages/result.tscn").instantiate()
	result_ui.name = "BattleResult"; result_ui.result = result; result_ui.player_team = world.player.team; result_ui.player_id = world.player.actor_id
	hud.add_child(result_ui); result_ui.returned.connect(_return_to_room)
	var caption: Label = result_ui.get_node("Panel/Column/Caption")
	if not awards.is_empty():
		caption.text += "  ·  机体练度 +%d × %d" % [1000 if result.winner == world.player.team else 500, participation.size()]
	elif not participation.is_empty() and int(result.winner) >= 0:
		caption.text += "  ·  " + Session.save_error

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

# Reuse one indexed ring as the reticle moves. The inner and outer edges
# match the 64 original trapezoids, including the fill outside the viewport.
func _scope_mask(radius: float) -> ArrayMesh:
	if scope_mask != null and scope_mask_radius == radius: return scope_mask
	scope_mask_radius = radius
	scope_mask = ArrayMesh.new()
	const SEGMENTS := 64
	var vertices := PackedVector2Array()
	var indices := PackedInt32Array()
	for i in range(SEGMENTS):
		var axis := Vector2.from_angle(TAU * i / SEGMENTS)
		vertices.append(axis * radius)
		vertices.append(axis * 4000)
		var a := i * 2
		var b := ((i + 1) % SEGMENTS) * 2
		indices.append_array(PackedInt32Array([a, a+1, b+1, a, b+1, b]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	scope_mask.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return scope_mask

func _draw_overlay() -> void:
	if world == null:
		return
	var vitals: Control = hud.get_node("Vitals")
	var left_panel := vitals.get_global_rect().merge(hud.get_node("UnitIdentity").get_global_rect())
	for bounds in [left_panel, weapon_bar.get_global_rect()]:
		var panel: Rect2 = (hud.get_global_transform().affine_inverse()*bounds).grow(3)
		hud.draw_colored_polygon(PackedVector2Array([panel.position,Vector2(panel.end.x-8,panel.position.y),Vector2(panel.end.x,panel.position.y+8),Vector2(panel.end.x,panel.end.y-8),Vector2(panel.end.x-8,panel.end.y),Vector2(panel.position.x,panel.end.y)]),Color(0.04,0.12,0.16,0.88))
		hud.draw_line(panel.position,Vector2(panel.position.x,panel.end.y),Color("6ed1d9"),1)
	hud.draw_rect(Rect2(size.x/2-195,16,390,58),Color(0.04,0.12,0.16,0.9))

	if scoped and not deploying:
		var center_scope := aim_screen_position()
		var radius := get_viewport_rect().size.y * 0.213
		hud.draw_mesh(_scope_mask(radius), null, Transform2D(0, center_scope), Color(0, 0, 0, 0.81))
		hud.draw_arc(center_scope, radius, 0, TAU, 64, Color("b5caca"), 2)
	if score_age > 0:
		var bounds: Rect2 = hud.get_node("ScorePopup").get_global_rect()
		hud.draw_rect(bounds,Color(0.04,0.12,0.16,minf(0.8,score_age*2)))
		hud.draw_line(bounds.position,Vector2(bounds.end.x,bounds.position.y),Color("eac765"),2)
	Aim.draw_tracking(self)

func _open_emergency_page() -> void:
	emergency_choices = world.deployment_choices(world.player.team)
	if emergency_choices.is_empty(): return
	emergency_selected = -1
	emergency_page.find_child("Confirm", true, false).disabled = true
	var map = emergency_page.find_child("Map", true, false)
	map.spawn_choices = emergency_choices; map.selected_base = -1; map.queue_redraw(); map.if_markers_redraw()
	emergency_page.show()
	_clear_inputs()

func _confirm_emergency_return() -> void:
	if not world.player.emergency_return_ready or emergency_selected < 0 or emergency_selected >= emergency_choices.size(): return
	return_destination_sent_msec = Time.get_ticks_msec()
	requested_return_destination = str(emergency_choices[emergency_selected].id)
	emergency_page.hide()

func _open_deployment(first: bool) -> void:
	_close_tactical()
	if world.ended: return
	death_elapsed = 0
	scoped = false
	lock_target = null
	spectating = false
	world.camera_target = null
	deploying = true
	selection_remaining = (0.0 if world.operation!=null else 10.0) if first else death_transition_duration() + 11.0
	first_deployment = first
	if not first:
		deployment.find_child("Map", true, false).planned_counts = {}
		deployment.find_child("Map", true, false).queue_redraw()
	_refresh_spawns()
	if not first:
		ready_at[deployed_slot] = 1e12 if world.operation!=null else world.elapsed + Session.loadout_cost(world.player.config) * 0.2
	if first and world.network==null:
		world.suspended = true
	_clear_inputs()
	deployment.visible = first
	if Gamepad.active and first:Gamepad.focus_first(deployment)
	_update_deployment_rules()
	for index in range(4):
		if deployment_eligibility.entries[index].allowed and float(ready_at[index]) <= world.elapsed:
			selected_formation = index
			break
	_update_deployment()

func _update_deployment_rules() -> void:
	var key := str(hash(Session.formation)) + ":" + str(Session.room.get("unit_cost_limit", 0)) + ":" + str(Session.room.get("formation_cost_limit", 0)) + ":" + str(Session.room.get("faction", false)) + ":" + str(Session.room.get("submode", "order")) + ":" + str(Session.room.get("player_team", 0))
	if key == deployment_rules_key and not deployment_eligibility.is_empty(): return
	deployment_rules_key = key
	deployment_eligibility = Session.formation_eligibility(Session.formation, Session.room, int(Session.room.get("player_team", 0)))

func _update_deployment() -> void:
	_refresh_spawns()
	_update_deployment_rules()
	deployment.find_child("Countdown", true, false).text = "选择准备 %.1f 秒" % selection_remaining if selection_remaining > 0 else "选择机体及己方基地，确认后出击"
	if world.operation!=null:deployment.find_child("Countdown",true,false).text="选择队友或已完成的事件重新部署"
	for index in range(4):
		var button = deployment.find_child("Slot%d" % index, true, false)
		var config: Dictionary = Session.formation[index]
		var eligibility: Dictionary = deployment_eligibility.entries[index]
		button.disabled = not eligibility.allowed or float(ready_at[index]) > world.elapsed
		button.set_pressed_no_signal(index == selected_formation)
		var key := hash(config)
		if not deployment_models.has(index) or deployment_models[index].key != key:
			deployment_models[index] = {"key":key,"data":Session.model(config)}
			var portrait: TextureRect = button.get_node("Margin/Row/Icon")
			portrait.texture = load(str(deployment_models[index].data.unit.materials.icon))
			preload("res://scripts/ui/unit_portrait_frame.gd").apply(portrait)
		var data: Dictionary = deployment_models[index].data
		button.text = ""
		var info = button.get_node("Margin/Row/Info")
		info.get_node("Name").text = data.unit.name if config.enabled else "未编入"
		info.get_node("Cost").text = "⬡ %d  ◷ %d秒" % [int(data.cost), int(data.cost) / 5]
		info.get_node("Equipment").text = str(data.get("kit_name", data.kit))
		var blocked_reasons: Array[String] = []
		if not eligibility.allowed:
			for reason in eligibility.reasons:
				if reason != "formation" or eligibility.budget_disabled: blocked_reasons.append(Session.formation_reason_text(reason, eligibility))
		info.get_node("Status").text = "已损毁" if world.operation!=null and ready_at[index]>=1e11 else  "未配属" if not config.enabled else " / ".join(blocked_reasons) if not eligibility.allowed else "再出击 %.0f秒" % (float(ready_at[index]) - world.elapsed) if float(ready_at[index]) > world.elapsed else "状态良好"
		button.tooltip_text = " / ".join(blocked_reasons) if not eligibility.allowed else ""
		button.get_node("Margin").modulate.a = 0.45 if button.disabled else 1.0
	deployment.find_child("Confirm", true, false).text = "开始前 %d 秒" % ceili(selection_remaining) if selection_remaining > 0 else "确认出击"
	deployment.find_child("Confirm", true, false).disabled = selection_remaining > 0 or not deployment_eligibility.entries[selected_formation].allowed or float(ready_at[selected_formation]) > world.elapsed

func _deploy() -> void:
	_refresh_spawns()
	if spawn_choices.is_empty(): return
	_update_deployment_rules()
	if not deployment_eligibility.entries[selected_formation].allowed: return
	if world.network!=null:
		if deploying and selection_remaining<=0:world.network.deploy(selected_formation,selected_base,str(spawn_choices[selected_base].id))
		return
	if not deploying or selection_remaining > 0 or not Session.formation[selected_formation].enabled or float(ready_at[selected_formation]) > world.elapsed:
		return
	var base: Dictionary = spawn_choices[clampi(selected_base, 0, spawn_choices.size() - 1)]
	deployed_slot = selected_formation
	if world.operation!=null:world.operation.state.active[world.player.actor_id]=deployed_slot
	world.camera_target = null
	spectating = false
	if world.player.config == Session.formation[selected_formation]:
		world.player.restore()
	else:
		world.player.configure(Session.formation[selected_formation])
	if first_deployment:
		for actor in world.actors:
			actor.position = actor.initial_position; actor.set_deployment_pending(false)
		if world.operation!=null:
			for actor in world.actors:
				if actor.team==1 and actor.spawn_index>=10:actor.set_deployment_pending(true)
	world.player.position = world.deployment_position(world.player.team, world.player.spawn_index, base)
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
	first_deployment = false
	deployment.find_child("Map", true, false).planned_counts = {}
	deployment.find_child("Map", true, false).queue_redraw()
	deployment.hide()
	_clear_inputs()

func _refresh_spawns() -> void:
	var previous_id := str(spawn_choices[selected_base].id) if selected_base >= 0 and selected_base < spawn_choices.size() else ""
	var choices: Array = world.deployment_choices(world.player.team)
	var unchanged := choices.size() == spawn_choices.size()
	if unchanged:
		for i in range(choices.size()):
			if str(choices[i].id) != str(spawn_choices[i].id):
				unchanged = false
				break
	if unchanged:
		if world.operation!=null:
			spawn_choices=choices
			deployment.find_child("Map",true,false).spawn_choices=choices
		return
	spawn_choices = choices
	var select: OptionButton = deployment.find_child("Spawn", true, false)
	select.clear()
	for point in spawn_choices: select.add_item("\u51fa\u51fb\u5730\u70b9 " + str(point.get("name", point.id)))
	selected_base = maxi(0, choices.find_custom(func(point): return str(point.id) == previous_id))
	select.select(selected_base)
	var map = deployment.find_child("Map", true, false)
	map.spawn_choices = spawn_choices; map.selected_base = selected_base; map.queue_redraw();map.if_markers_redraw()

func _close_tactical() -> void:
	tactical.hide(); artillery_slot = -1; pending_artillery.clear()
	tactical.find_child("Map", true, false).artillery_spec = {}
	_clear_inputs()

func _toggle_map() -> void:
	if tactical.visible: _close_tactical(); return
	if deploying or world.ended: return
	tactical.visible = not tactical.visible
	artillery_slot = -1; tactical.find_child("Map", true, false).artillery_spec = {}
	tactical.find_child("Title", true, false).text = "战术地图 · " + str(Session.city.name)
	if world.operation!=null:tactical.find_child("Title",true,false).text="1 精英　2 防守　3 物资 → 3B 提交　4 基地　+ 补给　撤 撤离"
	_clear_inputs()

func _combat_event(actor, event: String, details: Dictionary) -> void:
	if actor != world.player: return
	if event in ["killScore", "baseScore", "baseDamageScore", "assistScore", "captureScore"]:
		score_total = score_total + float(details.score) if score_age > 0 else float(details.score)
		score_age = 2.5
		var score_labels := {"baseDamageScore":"主基地损伤","killScore":"敌机击破", "baseScore":"主基地摧毁", "assistScore":"助攻", "captureScore":"据点占领"}
		hud.get_node("ScorePopup").text = str(score_labels[event]) + "  +%d" % int(score_total)
	if event in ["stagger", "daze", "stun"]: _close_tactical()
	if event in ["stagger", "daze", "stun", "shieldBreak"]:
		impact = 1.0 if event == "stagger" else 0.6
	if event == "tackleHit": impact = maxf(impact, 0.55)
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
	var row = preload("res://scenes/battle/components/kill_feed_row.tscn").instantiate()
	row.get_node("Attacker").text=killer; row.get_node("Victim").text=actor.pilot_label()
	row.get_node("Attacker").add_theme_color_override("font_color",team_color(attacker.team) if is_instance_valid(attacker) else Color("aab8bd"))
	row.get_node("Victim").add_theme_color_override("font_color",team_color(actor.team))
	var weapon: Dictionary=actor.defeat_weapon
	var icon := str(weapon.get("icon",""))
	if icon.begins_with("res://assets/") and icon.get_extension().to_lower() in ["png","webp","svg"] and (world.textures.has(icon) or ResourceLoader.exists(icon)):
		row.get_node("Weapon").texture=world.texture(icon)
	row.tooltip_text=str(weapon.get("name",""))+" · "+str(weapon.get("id",""))
	var list: VBoxContainer=hud.get_node("Feed")
	list.add_child(row); list.move_child(row,0)
	while list.get_child_count()>5:
		var old=list.get_child(list.get_child_count()-1); list.remove_child(old); old.queue_free()

static func team_color(team: int) -> Color:
	return Color("69d9fa") if team==0 else Color("ff858d")

func _apply_settings() -> void:
	view_shrink = 2 if Session.settings.limitWorldPixels else 1
	$WorldView.stretch_shrink = view_shrink
	world.camera.zoom = Vector2.ONE * displayed_zoom * altitude_zoom / view_shrink
	touch_mode = Session.settings.touch == "on" or Session.settings.touch == "auto" and OS.has_feature("android")
	_layout()

func _update_stick_aim(delta: float) -> void:
	if not (Gamepad.active or touch_mode) or deploying or world.suspended or tactical.visible:return
	var stick := Gamepad.stick(JOY_AXIS_RIGHT_X,JOY_AXIS_RIGHT_Y) if Gamepad.active else Vector2.ZERO
	var held := false
	if touch_mode and not Gamepad.active:
		for touch in touches.values():
			if touch.zone == "aim":
				held = true
				stick=((touch.position-touch.origin)/_touch_radius("aim")).limit_length()
				if stick.length()<0.15:stick=Vector2.ZERO
	if held or not stick.is_zero_approx():
		touch_return_age = 0.0
		stick_aim_offset = (stick_aim_offset + stick * STICK_AIM_SPEED * delta).limit_length(STICK_AIM_FAR)
	elif touch_mode and not Gamepad.active:
		if touch_return_age == 0.0: touch_return_from = stick_aim_offset
		touch_return_age = minf(STICK_AIM_RETURN_SECONDS, touch_return_age + delta)
		var forward := Vector2.from_angle(world.player.facing) * STICK_AIM_NEAR
		stick_aim_offset = touch_return_from.lerp(forward, smoothstep(0.0, STICK_AIM_RETURN_SECONDS, touch_return_age))
	else:
		var direction:=stick_aim_offset.normalized() if not stick_aim_offset.is_zero_approx() else Vector2.from_angle(world.player.facing)
		stick_aim_offset=stick_aim_offset.lerp(direction*STICK_AIM_NEAR,1-exp(-delta/STICK_AIM_RETURN_SECONDS))
	if stick_aim_offset.length()>1:aim_input=stick_aim_offset.normalized()

func _aim_world_position() -> Vector2:
	if Gamepad.active or touch_mode:return world.player.position+stick_aim_offset
	return world.get_global_transform_with_canvas().affine_inverse() * (get_viewport().get_mouse_position() / view_shrink)


func _open_artillery(slot: int) -> void:
	artillery_slot = slot; tactical.show(); _clear_inputs()
	tactical.find_child("Map", true, false).artillery_spec = world.player.weapon_data(slot).mortar
	tactical.find_child("Title", true, false).text = "选择炮击地点 · 左键确认 / 右键取消"
	tactical.find_child("Map", true, false).queue_redraw()
func _artillery_target(point: Vector2) -> void:
	if world.player.hp <= 0 or world.player.stun_remaining > 0: _close_tactical(); return
	if artillery_slot < 0: return
	var spec: Dictionary = world.player.weapon_data(artillery_slot).mortar
	if point.x < 0 or point.y < 0 or point.x > Session.city.width or point.y > Session.city.height or world.player.position.distance_to(point) > float(spec.range): return
	pending_artillery = {"target": point, "artillery_slot": artillery_slot, "move": Vector2.ZERO, "fire": false, "secondary": false}
	tactical.hide(); artillery_slot = -1; tactical.find_child("Map", true, false).artillery_spec = {}

func death_black_time() -> float:
	var config: Dictionary = world.player.model.presentation.get("deathTransition", {})
	return float(world.player.model.presentation.get("deathDelay", 2)) + float(config.get("duration", 0)) / 1.25

func death_transition_duration() -> float:
	var config: Dictionary = world.player.model.presentation.get("deathTransition", {})
	if config.is_empty(): return float(world.player.model.presentation.get("deathDelay", 2))
	return float(world.player.model.presentation.get("deathDelay", 2)) + float(config.get("duration", 0)) / 1.25 + float(config.get("hold", 0)) + float(config.get("fade", 0)) / 1.25

func _cycle_spectator(direction: int) -> void:
	var teammates: Array = world.actors.filter(func(a): return a != world.player and a.team == world.player.team and a.hp > 0 and not a.awaiting_deployment)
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
	var ui_open: bool = (is_instance_valid(training_panel) and training_panel.visible) or is_instance_valid(settings_overlay) or deployment.visible or tactical.visible or message_panel.visible or battle_chat.visible or world.ended
	Gamepad.ui_enabled = ui_open
	var mode := Input.MOUSE_MODE_VISIBLE if ui_open else Input.MOUSE_MODE_HIDDEN
	if Input.mouse_mode != mode: Input.mouse_mode = mode

func _update_boost(delta: float) -> void:
	var bar: ProgressBar = hud.get_node("Thruster")
	var observed = _hud_actor()
	var maximum := maxf(1, float(observed.model.unit.get("boostCapacity", 100)))
	var target := clampf(maximum - observed.boost_heat, 0, maximum)
	if boost_display < 0: boost_display = target
	# Consumption must never display fuel that the simulation has already spent.
	boost_display = target if target < boost_display else lerpf(boost_display, target, 1.0 - exp(-delta / 0.07))
	if bar.step != 0: bar.step = 0.0
	if bar.max_value != maximum: bar.max_value = maximum
	if bar.value != boost_display: bar.value = boost_display
	var tint := Color("ff3333") if observed.boost_exhausted else Color.WHITE
	if tint != boost_tint:
		boost_tint = tint
		bar.get_child(0).text = "OVERHEAT" if observed.boost_exhausted else ""
		bar.self_modulate = tint
		bar.get_child(0).add_theme_color_override("font_color", tint)
	var alpha := 0.0 if target >= maximum and not observed.boost_exhausted else 1.0
	if bar.modulate.a != alpha: bar.modulate.a = move_toward(bar.modulate.a, alpha, delta*3.0)

func _exit_tree() -> void:
	Gamepad.ui_enabled = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func aim_screen_position() -> Vector2:
	if Gamepad.active or touch_mode:return world.get_global_transform_with_canvas() * _aim_world_position() * view_shrink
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
			JOY_BUTTON_A:
				if world.operation!=null:interact_requested=true
				else:return false
			JOY_BUTTON_X:requested_reload=true
			JOY_BUTTON_Y:
				var slots:Array=world.player.model.main_slots
				requested_slot=int(slots[(slots.find(world.player.slot)+1)%slots.size()])
			JOY_BUTTON_B:_toggle_lock()
			JOY_BUTTON_LEFT_STICK:requested_cycle_secondary=true
			JOY_BUTTON_RIGHT_STICK:requested_tackle=true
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

func _update_entry_camera() -> void:
	var initial:bool=intro_remaining>0 or world.network!=null and world.network.phase=="deployment"
	var entering:bool=initial or world.player.entry_remaining>0
	if entering:
		if not entry_zoom_active:
			entry_zoom_active=true;world.camera_target=null
			world.camera.position=world.player.position;world.camera.reset_smoothing()
		var duration:float=world.player.Entry.INTRO if initial else world.player.Entry.DROP+world.player.Entry.SETTLE
		var age:float=(world.network.intro_age if world.network!=null else duration-intro_remaining) if initial else duration-world.player.entry_remaining
		zoom_level=lerpf(1.5,0.4,clampf(age/duration,0,1));displayed_zoom=zoom_level
		world.camera.position=world.player.position
	elif entry_zoom_active:
		entry_zoom_active=false;zoom_level=0.4;displayed_zoom=0.4

func redeploy_black_alpha() -> float:
	if not deploying or first_deployment:return 0.0
	var age:float=death_elapsed-death_transition_duration()-10.0
	return clampf(age,0,1) if age<=1 else clampf(2-age,0,1)
