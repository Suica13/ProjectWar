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
var world: WarBattleWorld
var training_panel
var support_ui = null
# Allocate unparented nodes only when this screen enters the tree. A
# preview or profiler may replace the script before _ready takes ownership.
@onready var weapon_wheel = preload("res://scripts/ui/weapon_wheel.gd").new()
@onready var builder = preload("res://scripts/ui/engineering_hud.gd").new()
var view_shrink := 1
const MIN_BATTLE_ZOOM := 0.4
const MAX_BATTLE_ZOOM := 1.5
var zoom_level := 0.5
var altitude_zoom := 1.0
@onready var altimeter := preload("res://scripts/ui/altimeter.gd").new()
var displayed_zoom := 0.5
var water_material: ShaderMaterial
const MapRules = preload("res://scripts/core/map_rules.gd")
var battle_clock: MapRules.BattleClock
var sky_tint := Vector3.ONE
@onready var sunlight := CanvasModulate.new()
var last_clock_sample := -INF
const WeatherSurface = preload("res://scripts/rendering/weather_surface.gd")
const WEATHER := ["clear","rain","snow","fog","dust"]
@onready var weather_surface := WeatherSurface.new()
var weather := 0
var weather_strength := 0.0
var weather_time := 0.0
var weather_size := Vector2.ZERO
var weather_center := Vector2(INF, INF)
var precipitation_state := -1
@onready var low_health_alarm: AudioStreamPlayer = $LowHealthAlarm
var base_health := {}
var next_base_warning := 0.0
var warning_check := 0.0
var water_filter_active := false
var damaged_sensor := false
var ring_material := ShaderMaterial.new()
var scope_mask: ArrayMesh
var scope_mask_radius := 0.0
@onready var player_marker := Line2D.new()
const ScorePopup = preload("res://scripts/ui/score_popup.gd")
var score_popup: ScorePopup
@onready var scoreboard := preload("res://scripts/ui/battle_scoreboard.gd").new()
var hud: Control
var pilot_hold := -1.0
var pilot_request := ""
var pilot_touch := -1
var pilot_button: Button
var interact_button: Button

const PILOT_HOLD_SECONDS := 0.5
var pilot_boarding := false
var pilot_pad_interact := false
var pilot_target_id := -1
var focused_hull: WarCombatActor
var interaction_prompt: PanelContainer
var interaction_style := StyleBoxFlat.new()
var interaction_key:Label
var interaction_label:Label
var interaction_value:Label
var interaction_fill := StyleBoxFlat.new()
var interaction_outline = null
var focused_depot := ""
var focused_sfs := ""
var focused_pack := false
var sfs_progress:ProgressBar
var repair_progress: ProgressBar
const BOARD_TINT := Color("6bf5fa")
const CAPTURE_TINT := Color("ffbb59")

func _interaction_available() -> bool:
	return not (deploying or spectating or world.suspended
		or world.ended or intro_remaining > 0 or tactical.visible or emergency_page.visible
		or scoreboard.visible or message_panel.visible or battle_chat.editing or is_instance_valid(settings_overlay)
		or (is_instance_valid(training_panel) and training_panel.visible))

func _request_interaction() -> void:
	if _interaction_available(): interact_requested = true

func _update_interaction() -> void:
	var driver: WarCombatActor = world.player
	var available := _interaction_available()
	focused_hull = world.pilots.boarding_target(world,driver) if available and driver.on_foot() else null
	if focused_hull != null and focused_hull.fog_hidden: focused_hull = null
	var site:String = world.facility_interaction(driver) if available and not driver.on_foot() else ""
	if world.engineering.focused_site != site:
		world.engineering.focused_site = site
		world.engineering.queue_redraw()
	focused_pack = false
	focused_sfs = site if not site.is_empty() and world.engineering.all_sites[site].kind == "sfs" else ""
	focused_depot = site if focused_sfs.is_empty() else ""
	if focused_hull == null:
		if interaction_outline != null and interaction_outline.visible: interaction_outline.clear()
		if available and driver.sfs_unit.is_empty():
			var pack: Dictionary = world.projectile_system.modules.fields.nearby_pack(driver)
			if not pack.is_empty() and (world.strategic == null or world.strategic.nearby(driver) == null):
				var can_take: bool = driver.arsenal.collect_ammo_pack(true)
				if can_take or site.is_empty() and world.operation == null:
					focused_pack = true
					var binding := PadBindings.caption(pad_keys.pilot) if Gamepad.active else Bindings.caption(keys.interact)
					var mobile := touch_mode and not Gamepad.active
					var action := tr("点击拾取弹药包") if mobile else tr("拾取弹药包")
					# A pack can be right under the driver. Clear the name and HP bar
					# even when approaching it from the north.
					var anchor := Vector2(pack.point.x,minf(pack.point.y,driver.position.y))
					var clearance := maxf(70.0,world.camera.zoom.y*view_shrink*(36.0-driver.bar_top))
					_show_interaction(action if can_take else tr("备弹已满"),Color("ffdc68"),anchor,clearance,binding if can_take and not mobile else "")
					return
		if available and (not focused_sfs.is_empty() or not driver.sfs_unit.is_empty()):
			_show_sfs_interaction(driver)
			return
		if focused_depot.is_empty():
			interaction_prompt.hide()
			return
		var station: Vector2 = world.engineering.all_sites[focused_depot].body.position
		var key := PadBindings.caption(pad_keys.pilot) if Gamepad.active else Bindings.caption(keys.interact)
		var touch := touch_mode and not Gamepad.active
		var message := tr("点击更换备用零件") if touch else tr("更换备用零件")
		var station_clearance: float = world.engineering.Plans.STRUCTURES.depot[3].y * 0.5 + 32.0
		_show_interaction(message,BOARD_TINT,station,maxf(78.0,world.camera.zoom.y * view_shrink * station_clearance),"" if touch else key)
		return
	var capture := focused_hull.team != driver.team
	var color := CAPTURE_TINT if capture else BOARD_TINT
	if interaction_outline == null:
		interaction_outline = preload("res://scripts/ui/interaction_outline.gd").new()
		world.add_child(interaction_outline)
	interaction_outline.highlight(focused_hull.visual,focused_hull.visual.sprites,color)
	var prompt: String
	var binding := ""
	if touch_mode and not Gamepad.active:
		prompt = tr("点击缴获") if capture else tr("点击登机")
	else:
		binding = PadBindings.caption(pad_keys.pilot) if Gamepad.active else Bindings.caption(keys.pilot)
		prompt = tr("缴获") if capture else tr("登机")
	var offset := maxf(78.0,world.camera.zoom.x * view_shrink * (32.0 - focused_hull.bar_top))
	_show_interaction(prompt,color,focused_hull.visual.global_position,offset,binding)

func _show_sfs_interaction(driver:WarCombatActor) -> void:
	var support = world.engineering.sfs
	var key := PadBindings.caption(pad_keys.pilot) if Gamepad.active else Bindings.caption(keys.interact)
	var touch := touch_mode and not Gamepad.active
	var message:String
	var anchor:Vector2
	var progress := -1.0
	var value := ""
	var binding := ""
	var color := BOARD_TINT
	if not driver.sfs_unit.is_empty():
		anchor = driver.visual.global_position
		message = tr("点击脱离 SFS") if touch else tr("脱离 SFS")
		binding = "" if touch else key
		if not support.clear_below(driver):
			message = tr("SFS 下方有障碍物")
			binding = ""
			color = CAPTURE_TINT
		progress = float(support.riders.get(driver.actor_id,0.0)) / float(driver.sfs_unit.stats.hp)
		value = "HP %d%%" % ceili(progress * 100)
	else:
		anchor = world.engineering.sites[focused_sfs].body.position
		var call_state:Array = support.calls.get(focused_sfs,[])
		var remaining := maxf(0.0,float(support.cooldowns.get(focused_sfs,0.0))-world.elapsed)
		if not call_state.is_empty():
			remaining = maxf(0.0,float(call_state[1])-world.elapsed)
			progress = 1.0 - remaining/support.CALL_SECONDS
			message = tr("SFS 呼叫中") if call_state[0] == driver.actor_id else tr("友军呼叫中")
			value = tr("%.1f 秒") % remaining
		elif remaining > 0:
			progress = 1.0 - remaining/support.COOLDOWN
			color = CAPTURE_TINT
			message = tr("SFS 冷却中")
			value = tr("%.1f 秒") % remaining
		else:
			message = tr("点击呼叫 SFS") if touch else tr("呼叫 SFS")
			binding = "" if touch else key
	_show_interaction(message,color,anchor,maxf(80.0,world.camera.zoom.x*view_shrink*110.0),binding,value,progress)

func _show_interaction(prompt:String, color:Color, anchor:Vector2, offset:float, binding:String = "", value:String = "", progress:float = -1.0) -> void:
	var resize := (not interaction_prompt.visible or interaction_label.text != prompt
		or interaction_key.text != binding or interaction_value.visible != (value != "")
		or sfs_progress.visible != (progress >= 0))
	if resize:
		interaction_label.text = prompt
		interaction_key.text = binding
		interaction_key.visible = binding != ""
		interaction_value.visible = value != ""
		sfs_progress.visible = progress >= 0
	if interaction_value.text != value: interaction_value.text = value
	if progress >= 0: sfs_progress.value = progress
	if interaction_style.border_color != color:
		interaction_style.border_color = color
		interaction_fill.bg_color = color
		interaction_key.self_modulate = color
		interaction_value.self_modulate = color
	interaction_prompt.show()
	if resize: interaction_prompt.reset_size()
	var point: Vector2 = world_to_hud(anchor) - hud.global_position
	var bounds := hud.size - interaction_prompt.size - Vector2.ONE * 8
	var y := point.y - offset - interaction_prompt.size.y
	if y < 88: y = point.y + offset
	interaction_prompt.position = Vector2(point.x - interaction_prompt.size.x * 0.5,y).clamp(Vector2(8,8),bounds).round()


func _pilot_pressed(from_pad := false) -> void:
	if pilot_hold >= 0.0: return
	pilot_boarding = world.player.on_foot()
	pilot_target_id = focused_hull.actor_id if pilot_boarding and is_instance_valid(focused_hull) else -1
	# The pad shares one button. Defer the tap until release so holding never picks up cargo.
	pilot_pad_interact = from_pad and pilot_target_id < 0
	pilot_hold = 0.0

func _pilot_released(canceled := false) -> void:
	var tapped := not canceled and pilot_hold >= 0.0 and pilot_hold < PILOT_HOLD_SECONDS
	pilot_hold = -1.0
	pilot_touch = -1
	if not tapped: return
	if pilot_pad_interact:
		_request_interaction()
		return
	if pilot_boarding and world.player.on_foot():
		pilot_request = "board"

var status: Label
var primary_card: Button
var secondary_card: Button
var message_panel: PanelContainer
var message_text: Label
var resume_button: Button
var touch_mode := OS.has_feature("android")
var touches: Dictionary = {}
var battle_chat: PanelContainer
var touch_zones: Dictionary = {}
const Bindings = preload("res://scripts/core/battle_bindings.gd")
var keys := Bindings.DEFAULTS.duplicate()
var key_actions := {}
const PadBindings = preload("res://scripts/core/gamepad_bindings.gd")
var pad_keys := PadBindings.DEFAULTS.duplicate()
var pad_actions := {}
var trigger_down := {}
var mobile_controls: Control
const TouchLayout = preload("res://scripts/ui/touch_layout.gd")
var touch_layout: TouchLayout
var requested_evade := false
var requested_tackle := false
const STICK_OUTER_ENTER := 0.72
const STICK_OUTER_EXIT := 0.64
var move_input := Vector2.ZERO
const LauncherRules = preload("res://scripts/core/launcher_rules.gd")
const LOCK_RANGE := 2000.0
const GUIDED_LOCK_RANGE := 1800.0 * LauncherRules.GUIDED_LOCK_SCALE
const LOCK_RADIUS := 105.0
# Keep a world coordinate across despawn, spectator parking and actor reuse.
var last_lock_position := Vector2.INF
var held_aim_position := Vector2.INF
var lock_candidates: Array[WarCombatActor] = []
const ENCOUNTER_SCAN_SECONDS := 0.15
var human_lock := false
var _encounter_wait_for_clear := false
var _encounter_scan_in := 0.0
const STICK_AIM_NEAR := 180.0
const STICK_AIM_SPEED := 900.0
const GAMEPAD_AIM_RETURN_SECONDS := 0.8
var stick_aim_offset := Vector2.RIGHT * STICK_AIM_NEAR
# Keep a short fire tap until the next physics command, even at low frame rates.
var mobile_fire_pending := false
var fire_input := false
var settings_overlay: Control
var return_to_main := false
var ring_remaining := Vector2.ONE
var ring_overheated := false
var boost_input := false
var guard_input := false
var requested_slot := -1
var requested_secondary_slot := -1
var requested_cycle_secondary:=false
var closing_online:=false
var requested_reload := false
var lock_target = null:
	set(value):
		if lock_target == value: return
		if is_instance_valid(lock_target): lock_target.set_viewer_lock(false)
		lock_target = value
		human_lock = false
		last_lock_position = Vector2.INF
		if is_instance_valid(value):
			last_lock_position = value.position
			held_aim_position = Vector2.INF
			value.set_viewer_lock(true)
			GameAudio.cue("lock")
var scope_return_travel := 0.0
var scope_stop := Vector2.INF
var scoped := false:
	set(value):
		if scoped == value: return
		scoped = value
		scope_stop = Vector2.INF
		# Measure the trip back to the normal follow position on the next camera tick.
		scope_return_travel = 0.0 if value else -1.0
# Fractions of center-to-edge distance. Only the outer half of each axis pans.
const EDGE_PAN := Vector2(0.25, 0.30)
const PAN_SPEED := 0.65 # Screen heights per second.
var scope_pan := Vector2.ZERO
var minimap_rect := Rect2()
var pause_button: Button
var weapon_bar: Control
var ui_clock := 0.0
var _instruments_tick := -1
var _instruments_delta := 0.0
# Screen-space input may move between a click and the next simulation
# frame. Freeze the world point, never the visibility or target list.
var _lock_request := Vector2.INF
var deployment: Control
var deployment_info: Control
var base_button: Button
var selected_formation := 0
var selected_base := 0
var selection_remaining := 0.0
var deploying := false
var secondary_input := false
var system_input := false
var form_input := false
var artillery_slot := -1
var pending_artillery: Dictionary = {}
var artillery_wait_release := false
@onready var artillery_map = $Layer/HUD/ArtilleryMap
@onready var tactical_map: Control = $Layer/HUD/TacticalMap
var tactical: Control:
	get: return artillery_map if artillery_slot >= 0 else tactical_map
var tactical_info: Control
var emergency_page: Control
var emergency_choices: Array = []
var emergency_selected := 0
var return_cutin_active := false
const Hull = preload("res://scripts/components/unit_health.gd")
var last_damage_cue_frame := -1
var last_impact_kind := -1
var next_impact_ms := 0
var last_overload_frame := -1
var mobile_zoom_touch := -1
var return_request_until := 0
var spawn_choices: Array = []
var deploy_request_until := 0
var feed: Array = []
var impact := 0.0
var notice_age := 0.0
const PegasusLaunch = preload("res://scripts/ui/pegasus_launch.gd")
var launch: PegasusLaunch
var intro_remaining := 0.0
var warning_age := 0.0
var first_deployment := true
var entry_landed := false
var deployed_slot := 0
var deployment_cards: Array = []
var deployment_eligibility: Dictionary = {}
var deployment_rules_key := ""
var participation: Array[String] = []
var result_shown := false
var death_elapsed := 0.0
var entry_zoom_active := false
var spectating := false
var spectator_bar: PanelContainer
var interact_requested := false
var mission_action:Button
var ready_at := [0.0, 0.0, 0.0, 0.0]

func _ready() -> void:
	preload("res://scripts/ui/ui_layout.gd").configure(get_window())
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	world = $WorldView/WorldViewport/World
	GameAudio.attach_world(world)
	# Keep the marker independent of the world render resolution.
	player_marker.name = "LocalPlayerMarker"
	player_marker.z_index = -1
	player_marker.hide()
	# Build the ring once. Changing DP or fuel only updates shader uniforms.
	player_marker.closed = true
	player_marker.width = 14.0
	for i in 128:
		player_marker.add_point(Vector2.from_angle(TAU * i / 128.0) * 169.0)
	ring_material.shader = preload("res://shaders/player_status_ring.gdshader")
	player_marker.material = ring_material
	$Layer.add_child(player_marker)
	# Wait for the subviewport camera to finish its follow and zoom updates.
	RenderingServer.frame_pre_draw.connect(_update_player_marker)
	water_material = ShaderMaterial.new()
	water_material.shader = preload("res://shaders/underwater.gdshader")
	water_material.set_shader_parameter("weather_noise",preload("res://shaders/weather_noise.tres"))
	world.add_child(sunlight)
	world.add_child(weather_surface)
	weather_surface.hide()
	battle_clock = MapRules.BattleClock.new(Session.city,LobbyClient.battle)
	_update_clock()
	var sky := MapRules.battle_weather(Session.city,LobbyClient.battle)
	set_weather(sky,float(Session.city.get("weatherIntensity",1)))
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
	hud.add_child(scoreboard)
	spectator_bar = hud.get_node("Spectator")
	spectator_bar.get_node("Bar/Previous").pressed.connect(_cycle_spectator.bind(-1))
	spectator_bar.get_node("Bar/Next").pressed.connect(_cycle_spectator.bind(1))
	hud.get_node("ScoreButton").pressed.connect(_open_scoreboard.bind("touch"))
	if world.operation!=null:
		mission_action=Button.new()
		hud.add_child(mission_action)
		mission_action.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		mission_action.offset_top=48;mission_action.offset_bottom=88
		mission_action.offset_left=-230;mission_action.offset_right=230
		mission_action.pressed.connect(_request_interaction)
	interaction_prompt = hud.get_node("InteractionPrompt")
	repair_progress = ProgressBar.new()
	repair_progress.name = "RepairProgress"
	repair_progress.show_percentage = false
	repair_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	repair_progress.max_value = 10
	for style_key in ["background","fill"]:
		var bar_style := StyleBoxFlat.new()
		bar_style.bg_color = Color("071721") if style_key == "background" else Color("5ad5ff")
		repair_progress.add_theme_stylebox_override(style_key,bar_style)
	hud.get_node("WarningCutin").add_child(repair_progress)
	repair_progress.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	repair_progress.offset_top = 1
	repair_progress.offset_bottom = 6
	repair_progress.hide()
	interaction_label = interaction_prompt.get_node("Content/Row/Action")
	interaction_key = interaction_prompt.get_node("Content/Row/Key")
	interaction_value = interaction_prompt.get_node("Content/Row/Value")
	sfs_progress = interaction_prompt.get_node("Content/Progress")
	var track := StyleBoxFlat.new()
	track.bg_color = Color("375063")
	track.set_corner_radius_all(2)
	interaction_fill.set_corner_radius_all(2)
	sfs_progress.add_theme_stylebox_override("background",track)
	sfs_progress.add_theme_stylebox_override("fill",interaction_fill)
	var keycap := StyleBoxFlat.new()
	keycap.bg_color = Color("ffffff1c")
	keycap.set_border_width_all(1)
	keycap.border_color = Color("ffffffaa")
	keycap.set_corner_radius_all(4)
	keycap.content_margin_left = 6
	keycap.content_margin_right = 6
	interaction_key.add_theme_stylebox_override("normal",keycap)
	interaction_style.bg_color = Color("081521eb")
	interaction_style.border_width_left = 3
	interaction_style.set_corner_radius_all(5)
	interaction_style.shadow_size = 3
	interaction_style.shadow_color = Color("00000070")
	interaction_style.content_margin_left = 13
	interaction_style.content_margin_right = 12
	interaction_style.content_margin_top = 8
	interaction_style.content_margin_bottom = 8
	interaction_prompt.add_theme_stylebox_override("panel",interaction_style)
	pilot_button = hud.get_node("MobileMapTools/Column/Pilot")
	pilot_button.button_down.connect(_pilot_pressed)
	pilot_button.button_up.connect(_pilot_released)
	interact_button = hud.get_node("MobileMapTools/Column/Interact")
	interact_button.button_down.connect(_request_interaction)
	mobile_controls = hud.get_node("MobileControls")
	touch_layout = TouchLayout.new(hud)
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
	score_popup = hud.get_node("ScorePopup")
	weapon_bar = hud.find_child("WeaponBar", true, false)
	altimeter.name = "Altimeter"
	altimeter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	altimeter.position = Vector2(-112,4)
	altimeter.size = Vector2(104,44)
	weapon_bar.add_child(altimeter)
	resized.connect(hud.queue_redraw)
	pause_button.pressed.connect(toggle_pause)
	resume_button.pressed.connect(toggle_pause)
	hud.find_child("LeaveButton", true, false).pressed.connect(_return_to_room)
	primary_card = weapon_bar.get_node("Primary")
	secondary_card = weapon_bar.get_node("Secondary")
	# Touch taps are handled once in _mobile_card_touch. On desktop these
	# cards only show status and tooltips, and block clicks through to the map.
	primary_card.focus_mode = Control.FOCUS_NONE
	secondary_card.focus_mode = Control.FOCUS_NONE
	hud.get_node("MapButton").pressed.connect(_toggle_map)
	var mobile_zoom: HSlider = hud.get_node("MobileMapTools/Column/Zoom")
	mobile_zoom.value_changed.connect(func(value): zoom_level = clampf(value, MIN_BATTLE_ZOOM, MAX_BATTLE_ZOOM))
	hud.get_node("MobileMapTools/Column/Minus").pressed.connect(func(): mobile_zoom.value -= 0.1)
	hud.get_node("MobileMapTools/Column/Plus").pressed.connect(func(): mobile_zoom.value += 0.1)
	hud.get_node("MobileMapTools/Column/Return").pressed.connect(func(): if not deploying and not tactical.visible and not emergency_page.visible: _open_emergency_page())
	for pair in [["System", "system"], ["Transform", "form"]]:
		var button: Button = hud.get_node("Abilities/" + str(pair[0]))
		button.button_down.connect(func(): set(str(pair[1]) + "_input", true))
		button.button_up.connect(func(): set(str(pair[1]) + "_input", false))
	hud.get_node("Abilities/Lock").pressed.connect(_toggle_lock)
	hud.get_node("Abilities/CycleSecondary").button_down.connect(func(): weapon_wheel.open_touch(true))
	hud.get_node("Clash/Column/Tap").button_down.connect(func(): fire_input = true)
	hud.get_node("Clash/Column/Tap").button_up.connect(func(): fire_input = false)
	Session.settings_changed.connect(_apply_settings)
	hud.find_child("SettingsButton", true, false).pressed.connect(_open_settings)
	tactical_info = tactical.get_node("Column/Body/Readouts")
	tactical.visibility_changed.connect(func():
		if tactical_map.visible: tactical_info.update_status(world))
	tactical.find_child("Map", true, false).world = world
	artillery_map.selected.connect(_artillery_target)
	artillery_map.cancelled.connect(_close_tactical)
	tactical.find_child("Close", true, false).pressed.connect(_toggle_map)
	tactical.hide()
	emergency_page = $Layer/HUD/EmergencyReturn
	var return_map = emergency_page.find_child("Map",true,false)
	var return_confirm: Button = emergency_page.find_child("Confirm",true,false)
	return_map.world = world
	return_map.base_selected.connect(func(index):
		emergency_selected = index
		_update_emergency_page())
	emergency_page.get_node("Column/Actions/Cancel").pressed.connect(_cancel_emergency_page)
	return_confirm.pressed.connect(_confirm_emergency_return)
	base_button = emergency_page.get_node("Column/Actions/Base")
	base_button.pressed.connect(_return_to_base)
	emergency_page.hide()
	message_panel.hide()
	deployment = $Layer/HUD/Deployment
	deployment_info = $Layer/HUD/Deployment/Column/Workspace/Left/MapPanel/Column/MapFrame
	_apply_settings()
	for label in ["Title", "Caption"]:
		for node in deployment.find_children(label, "Label", true, false): node.theme_type_variation = &"SectionTitle"
	var faction_count := Session.FACTION_SLOTS if Session.has_faction_units(Session.room) else 0
	deployment.get_node("Column/Workspace/Right").setup(faction_count, world.player.team)
	var slot_count := Session.PERSONAL_SLOTS + faction_count
	ready_at.resize(slot_count)
	ready_at.fill(0.0)
	for index in slot_count:
		var card = deployment.find_child("Slot%d" % index, true, false)
		deployment_cards.append(card)
		card.pressed.connect(func():
			if selected_formation != index: GameAudio.cue("squad")
			selected_formation = index
			_update_deployment())
	var spawn = deployment.find_child("Spawn", true, false)
	deployment.find_child("Map", true, false).world = world
	_refresh_spawns()
	spawn.item_selected.connect(_select_deployment)
	deployment.find_child("Map", true, false).base_selected.connect(_select_deployment)
	world.reinforcement_arrived.connect(_local_arrival)
	var confirm: Button = deployment.find_child("Confirm",true,false)
	confirm.draw.connect(deployment.find_child("Map",true,false).draw_transport_status.bind(confirm))
	confirm.pressed.connect(_deploy)
	deployment.find_child("Back", true, false).pressed.connect(_return_to_room)
	deployment.find_child("Back", true, false).visible = world.network == null
	world.player.destroyed.connect(func(_actor, _attacker): _open_deployment(false))
	world.withdrawn.connect(func(actor,deadline):
		if actor == world.player: ready_at[deployed_slot] = deadline)
	for panel in [tactical,artillery_map,emergency_page]:
		panel.visibility_changed.connect(func(): GameAudio.cue("open" if panel.visible else "close"))
	_open_deployment(true)
	if world.network!=null:
		LobbyClient.battle_closed.connect(_online_closed)
		LobbyClient.changed.connect(func():
			if LobbyClient.state=="disconnected":_online_closed("与服务器连接中断"))
	resized.connect(_layout)
	_layout()
	if Session.room.get("training",false) and world.network==null:
		training_panel=load("res://scripts/training/training_panel.gd").new();training_panel.screen=self;hud.add_child(training_panel)
	weapon_wheel.screen = self
	hud.add_child(weapon_wheel)
	builder.screen = self
	hud.add_child(builder)
	if world.strategic != null:
		support_ui = preload("res://scripts/training/support_hud.gd").new()
		support_ui.screen = self
		hud.add_child(support_ui)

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
	_update_hud_visibility()
	touch_layout.apply(touch_mode)
	for key in TouchLayout.PADS:
		touch_zones[key] = touch_layout.nodes[key].get_global_rect().get_center()
	for touch in touches.values():
		if touch.zone in ["move","aim"]:
			touch_zones[touch.zone]=touch.origin
			mobile_controls.get_node(touch.zone).global_position=touch.origin-mobile_controls.get_node(touch.zone).size/2
	minimap_rect = hud.get_node("Radar").get_global_rect()
	_layout_kill_feed()

# During the death replay and spectating, deployment is pending but its
# separate map and chat are not on screen yet. Keep combat controls gated.
func _viewing_field() -> bool:
	return not deploying or (not first_deployment and not deployment.visible)

func _update_hud_visibility() -> void:
	var viewing := _viewing_field()
	var playing: bool = viewing and not world.ended and not is_instance_valid(settings_overlay) and not emergency_page.visible and not tactical.visible
	hud.get_node("MobileMapTools").visible = touch_mode and playing and not deploying
	hud.get_node("ScoreButton").visible = touch_mode and (playing or spectating) and not battle_chat.editing
	hud.get_node("MapButton").visible = not touch_mode
	pause_button.use_touch_style(touch_mode)
	battle_chat.set_context(playing, touch_mode)
	hud.get_node("Radar").visible = viewing or spectating

static func scope_capable(weapon: Dictionary) -> bool:
	return weapon.get("category", "") == "sniper" or str(weapon.get("template", "")).begins_with("sniper_")

const BattleOverview = preload("res://scripts/ui/battle_overview.gd")
var overview: BattleOverview

func begin_overview() -> void:
	if overview or not first_deployment: return
	if world.network != null and world.network.phase not in ["loading","overview"]: return
	overview = BattleOverview.new()
	$Layer.add_child(overview)
	overview.setup(world, weather, battle_clock.period(world.elapsed))
	hud.hide()
	deployment.hide()

func _physics_process(_delta: float) -> void:
	var lock_point := _lock_request
	_lock_request = Vector2.INF
	if overview: return
	if scoped and not spectating and not world.ended:
		var origin: Vector2 = world.player.visual.muzzle_position(world.player.slot)
		scope_stop = world.projectile_system.scope_endpoint(world.player,origin,_aim_world_position())
	_update_interaction()
	builder.refresh()
	# A neutral input must not overwrite the request before the authority consumes it.
	if emergency_page.visible: return
	if return_request_until > 0:
		if world.player.emergency_return_remaining < 0 and Time.get_ticks_msec() < return_request_until: return
		return_request_until = 0
	if scoreboard.visible:
		if not deploying and not world.suspended and not world.ended:
			world.submit_command(world.player.actor_id, {"move": Vector2.ZERO, "fire": false, "boost": false, "guard": false, "secondary": false})
		return
	if is_instance_valid(settings_overlay) or battle_chat.editing or get_viewport().gui_get_focus_owner() is LineEdit:
		_clear_inputs(); world.submit_command(world.player.actor_id, {}); return
	if world == null or world.ended or world.suspended or deploying or intro_remaining > 0 or tactical.visible or message_panel.visible:
		return
	if world.operation!=null and world.player.awaiting_deployment:return
	if pilot_hold >= 0.0:
		pilot_hold += _delta
		if pilot_hold >= PILOT_HOLD_SECONDS:
			if not pilot_boarding and not world.player.on_foot(): pilot_request = "exit"
			pilot_hold = -1.0
	var over_button := get_viewport().gui_get_hovered_control() is BaseButton
	var allow_mouse := not touch_mode and not over_button
	var movement := move_input
	if not touch_mode:
		movement = Vector2(float(Bindings.held(keys.right, allow_mouse)) - float(Bindings.held(keys.left, allow_mouse)),
			float(Bindings.held(keys.down, allow_mouse)) - float(Bindings.held(keys.up, allow_mouse)))
	if Gamepad.active: movement = Gamepad.stick(JOY_AXIS_LEFT_X,JOY_AXIS_LEFT_Y)
	var cursor := _aim_world_position()
	if builder.field.equipped(world.player): lock_target = null
	else:
		if lock_point.is_finite() and not spectating and world.player.hp > 0 and not world.player.awaiting_deployment:
			_cycle_lock(lock_point)
		_update_target_lock(_delta, cursor)
		if held_aim_position.is_finite() and (Gamepad.active or touch_mode): cursor = _aim_world_position()
	var target_point: Vector2 = Aim.lead(world.player,lock_target) if is_instance_valid(lock_target) else cursor
	var aim: Vector2 = target_point - world.player.position
	var boost_button := weapon_wheel.pad_held(pad_keys.boost) or Bindings.held(keys.boost, allow_mouse)
	# Route the shared form button to the ability available on this unit.
	var form_key := form_input or weapon_wheel.pad_held(pad_keys.form) or Bindings.held(keys.form, allow_mouse)
	var has_flight: bool = not world.player.abilities.flight_spec.is_empty()
	var command := {"move": movement, "aim": aim, "target": target_point, "aim_zoom": displayed_zoom * altitude_zoom, "scoped": scoped,
		"fire": weapon_wheel.pad_held(pad_keys.fire) or fire_input or mobile_fire_pending or Bindings.held(keys.fire, allow_mouse),
		"boost": boost_button or boost_input,
		"guard": weapon_wheel.pad_held(pad_keys.guard) or guard_input or Bindings.held(keys.guard, allow_mouse),
		"secondary": weapon_wheel.pad_held(pad_keys.secondary) or secondary_input or Bindings.held(keys.secondary, allow_mouse),
		"system": weapon_wheel.pad_held(pad_keys.system) or system_input or Bindings.held(keys.system, allow_mouse),
		"flight": form_key and has_flight,
		"transform": form_key and not has_flight and (not world.player.abilities.transform_spec.is_empty() or not world.player.abilities.ejection_spec.is_empty())}
	if not world.player.motor.vehicle.is_empty():
		command.drive_axes = not touch_mode and not Gamepad.active
		if command.drive_axes and is_zero_approx(movement.y): command.boost = false
	if world.player.relief != null and is_instance_valid(lock_target):
		command.aim_actor = lock_target.actor_id
	if not pilot_request.is_empty():
		if pilot_request == "board":
			var target := world.pilots.boarding_target(world,world.player,pilot_target_id)
			if target == null:
				_show_warning("请靠近自己的机体或遗弃机体", false)
			else:
				command.pilot = "board"
				command.board_target = target.actor_id
		else:
			command.pilot = pilot_request
		pilot_request = ""
	if boost_input and not boost_button: command.stick_boost = true
	mobile_fire_pending = false
	if interact_requested:command.interact=true;interact_requested=false
	if requested_secondary_slot >= 0:
		command.secondary_slot = requested_secondary_slot
		requested_secondary_slot = -1
		requested_cycle_secondary = false
	elif requested_cycle_secondary:
		command.cycle_secondary = true
		requested_cycle_secondary = false
	if requested_evade: command.evade=true; requested_evade=false
	if requested_tackle: command.tackle=true; requested_tackle=false
	# A map confirmation also holds the fire binding for several physics ticks.
	if artillery_wait_release:
		artillery_wait_release = command.fire or command.secondary
		command.fire = false
		command.secondary = false
	if not pending_artillery.is_empty(): command.merge(pending_artillery, true); pending_artillery = {}
	if support_ui != null and world.player.cargo != null:
		if command.fire or command.secondary: support_ui.wait_release = true
		else: support_ui.wait_release = false
		command.drop_device = support_ui.drop_pressed
		support_ui.drop_pressed = false
		requested_slot = -1
		requested_reload = false
		world.submit_command(world.player.actor_id,command)
		return
	if support_ui != null and support_ui.wait_release:
		support_ui.wait_release = command.fire or command.secondary
		command.fire = false
		command.secondary = false
	weapon_wheel.filter_command(command)
	builder.filter_command(command)
	var mortar_slot: int = world.player.slot if command.fire else (world.player.secondary_slot if command.secondary else -1)
	if not command.has("artillery_slot") and mortar_slot >= 0 and world.player.weapon_data(mortar_slot).has("mortar"):
		command.fire = false; command.secondary = false
		if not world.player.arsenal.action_locked() and not world.player.arsenal.damage_blocked(mortar_slot) and world.player.arsenal.weapon_ready[mortar_slot] <= 0:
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

var selection_send_clock := 0.0
func set_weather(kind: String, amount: float) -> void:
	weather = maxi(0,WEATHER.find(kind)) if Session.city.get("environment","") != "space" and amount > 0 else 0
	weather_strength = clampf(amount,0,1)
	if world.environment_fx != null and world.environment_fx.trails != null:
		world.environment_fx.trails.rain = weather_strength if weather == 1 else 0.0
		world.environment_fx.trails.snow = weather_strength if weather == 2 else 0.0
	world.city.set_snow_cover(weather_strength if weather == 2 else 0.0)
	water_material.set_shader_parameter("weather",weather)
	water_material.set_shader_parameter("intensity",weather_strength)
	_sync_view_material()

func _update_clock() -> void:
	var elapsed: float = world.elapsed
	# At most ten samples per second on normal maps. No incremental clock drift.
	var interval := minf(0.1,battle_clock.cycle_seconds/2400.0)
	if absf(elapsed-last_clock_sample) < interval: return
	last_clock_sample = elapsed
	var tint := battle_clock.tint(elapsed)
	if sky_tint == tint: return
	sky_tint = tint
	water_material.set_shader_parameter("sky_tint",sky_tint)
	# Shade the world before adding light. Never infer emission from a finished pixel.
	sunlight.color = Color(tint.x,tint.y,tint.z)
	var darkness := clampf((1.0-tint.y)/(1.0-MapRules.BattleClock.NIGHT.y),0.0,1.0)
	if world.city.street:
		world.city.street.set_darkness(darkness)
		sunlight.color=world.city.street.ambient(sunlight.color,darkness)
	world.sensor_material.set_shader_parameter("gain",lerpf(0.36,0.85,darkness))
	if world.combat_fx.flashes:
		world.combat_fx.flashes.set_darkness(darkness,3 if OS.has_feature("mobile") else 5)
	if world.projectile_system.bolts:
		world.projectile_system.bolts.set_darkness(darkness,2 if OS.has_feature("mobile") else 3)

func _sync_view_material() -> void:
	water_material.set_shader_parameter("wet", float(water_filter_active))
	water_material.set_shader_parameter("damaged_sensor", damaged_sensor)
	$WorldView.material = water_material if water_filter_active or damaged_sensor or weather > 0 else null

func _sync_match_header():
	var clock:=tr("训练场") if Session.room.get("training",false) else "%02d:%02d" % [int(world.remaining)/60,int(world.remaining)%60]
	var maximum:=5000*maxi(int(Session.room.team_size),int(Session.room.enemies))
	if world.breakthrough != null:
		maximum = world.breakthrough.budget()
		world.breakthrough.update_boundary(world)
	if not result_shown: GameAudio.update_battle_music(world, maximum)
	var header = hud.get_node("MatchFrame")
	if world.breakthrough != null:
		var show_orders: bool = not (result_shown or deploying or spectating or tactical.visible or emergency_page.visible
			or scoreboard.visible or is_instance_valid(settings_overlay) or artillery_map.visible)
		header.sync_breakthrough(world, clock, show_orders, touch_mode)
	else:
		header.sync(world.gauge[0], world.gauge[1], maximum, clock, world.operation.state.done.size() if world.operation!=null else -1)

func _update_view_filter(delta := 0.0) -> void:
	if world.city.street:world.city.street.tick(world.elapsed)
	if battle_clock.cycle_seconds > 0: _update_clock()
	var player: WarCombatActor = _hud_actor()
	var wet: bool = player.submerged and (not deploying or spectating) and player.hp > 0
	GameAudio.set_underwater(wet)
	if weather > 0 and not wet:
		weather_time += delta
		var size_px := get_viewport_rect().size
		var center: Vector2 = world.camera.get_screen_center_position()
		var particles := bool(Session.settings.particles)
		if weather_size != size_px:
			weather_size = size_px
			water_material.set_shader_parameter("view_size",size_px)
		if weather_center != center:
			weather_center = center
			water_material.set_shader_parameter("camera_px",center*0.65)
		if precipitation_state != int(particles):
			precipitation_state = int(particles)
			water_material.set_shader_parameter("precipitation",particles)
		if particles or weather >= 3:
			water_material.set_shader_parameter("seconds",weather_time)
		if weather == 1 and particles:
			var span: Vector2 = world.get_viewport_rect().size / world.camera.zoom
			weather_surface.advance(delta,Rect2(center-span/2,span),weather_strength)
	if weather_surface.visible and (wet or weather != 1 or not Session.settings.particles):
		weather_surface.advance(0,Rect2(),0)
	var damaged: bool = player.broken_parts.has("head") and player.hp > 0 and not player.awaiting_deployment and not deploying and not spectating and not world.ended
	if water_filter_active == wet and damaged_sensor == damaged: return
	water_filter_active = wet
	damaged_sensor = damaged
	_sync_view_material()

func _check_alerts(delta: float) -> void:
	var actor = world.player
	var alert: bool = GameAudio.enabled and not (world.ended or deploying or spectating or actor.awaiting_deployment) \
			and actor.hp > 0 and actor.hp <= actor.attributes.hp * 0.25
	if alert != low_health_alarm.playing:
		if alert: low_health_alarm.play()
		else: low_health_alarm.stop()
	warning_check -= delta
	if warning_check > 0: return
	warning_check = 0.25
	for base in Session.city.bases:
		if int(base.owner) != actor.team: continue
		var id := "hq-"+str(base.id)
		var hp := float(world.city.buildings.get(id,{}).get("hp",0))
		if hp < float(base_health.get(id,hp)) and world.elapsed >= next_base_warning:
			next_base_warning = world.elapsed + 8
			GameAudio.cue("warning")
		base_health[id] = hp

func _process(delta: float) -> void:
	if overview:
		var finished := overview.advance(delta, world, hud)
		_update_view_filter(delta)
		if overview.revealed: deployment.show()
		if finished:
			overview.queue_free()
			overview = null
			if world.network != null: selection_remaining = world.network.countdown
			if Gamepad.active: Gamepad.focus_first(deployment)
		return
	_update_view_filter(delta)
	_check_alerts(delta)
	if scoreboard.visible and (world.ended or tactical.visible or emergency_page.visible or message_panel.visible): scoreboard.hide()
	_update_mobile_controls()
	weapon_wheel.advance(delta)
	_update_stick_aim(delta)
	_update_cursor()
	if artillery_map.visible:
		if not world.player.sfs_unit.is_empty(): _close_tactical()
		else: artillery_map.update_cursor(delta)
	var tick := Engine.get_physics_frames()
	_instruments_delta += delta
	if tick != _instruments_tick or world.network != null or deploying or spectating:
		_instruments_tick = tick
		_update_instruments(_instruments_delta)
		_instruments_delta = 0.0
	if world.network != null and LobbyClient.state == "reconnecting":
		hud.get_node("Notice").text = "连接中断，正在自动重连…"; hud.get_node("Notice").modulate.a = 1.0
		return
	if world.network!=null:
		var net=world.network
		if deploying and first_deployment:
			selection_remaining=net.countdown if net.phase=="countdown" else 10.0
			if net.phase in ["deployment","playing"]:
				_clear_inputs(true)
				deploying=false;first_deployment=false;deployment.hide();GameAudio.cue("deploy")
				deployment.find_child("Map", true, false).planned_counts = {}
				deployment.find_child("Map", true, false).queue_redraw()
			elif net.phase=="countdown":
				# Network selection traffic must not scale with the client's render FPS.
				selection_send_clock += delta
				if selection_send_clock >= 0.25 and not spawn_choices.is_empty() and _slot_available(selected_formation):
					selection_send_clock = 0.0
					net.deploy(selected_formation,selected_base,str(spawn_choices[clampi(selected_base,0,spawn_choices.size()-1)].id))
		elif deploying and world.player.hp>0 and not world.player.awaiting_deployment and net.phase=="playing":
			if deployment.find_child("Map",true,false).transport_route.has("start"): _show_warning(tr("部署完成"))
			_clear_inputs(true)
			deploying=false;deployment.hide();world.camera_target=null;spectating=false
		if net.slot_ready.has(LobbyClient.peer_id):ready_at.assign(net.slot_ready[LobbyClient.peer_id])
		if net.active_slots.has(LobbyClient.peer_id):deployed_slot=int(net.active_slots[LobbyClient.peer_id])
	var in_base: bool = world.economy.at_base(world.player.actor_id)
	if in_base and not deploying and not world.ended:
		_open_deployment(false)
	if emergency_page.visible:
		if deploying or world.ended or world.player.awaiting_deployment or world.player.hp <= 0 or world.player.emergency_return_remaining >= 0:
			emergency_page.hide()
		else: _update_emergency_page()
	if world.ended:
		if launch: _clear_launch()
		emergency_page.hide()
		hud.get_node("ScreenEffects").queue_redraw()
		return

	if entry_zoom_active or intro_remaining > 0 or world.player.entry_remaining > 0 or (world.network != null and world.network.phase == "deployment"):
		_update_entry_camera()
	var target_zoom: float = 1.0 if world.city.relief != null else world.player.visual.world_scale / world.player.visual.scale_at_height(world.player.elevation)
	altitude_zoom = lerpf(altitude_zoom,target_zoom,1-exp(-minf(delta,0.1)/0.25))
	displayed_zoom = lerpf(displayed_zoom, zoom_level, 1-exp(-delta/0.1))
	var next_zoom := Vector2.ONE*displayed_zoom*altitude_zoom/view_shrink
	if world.camera.zoom != next_zoom: world.camera.zoom = next_zoom
	var radar = hud.get_node("Radar")
	var far_span: float = get_viewport_rect().size.x * view_shrink / MIN_BATTLE_ZOOM
	if absf(radar.radar_world_span - far_span) > 1.0:
		radar.radar_world_span = far_span
		radar.queue_redraw()
	var zoom_slider: Range = hud.get_node("MobileMapTools/Column/Zoom")
	if zoom_slider.value != zoom_level: zoom_slider.set_value_no_signal(zoom_level)
	var player_scale: Vector2 = Vector2.ONE*world.player.visual.world_scale/altitude_zoom
	if world.city.relief != null and intro_remaining <= 0 and (world.network == null or world.network.phase != "deployment"):
		_scale_by_height(delta)
	elif world.player.visual.scale != player_scale: world.player.visual.scale = player_scale

	impact = maxf(0, impact - delta * 1.7)
	_update_aim_pan(delta)
	var camera_offset := scope_pan
	if impact > 0 and not world.suspended:
		camera_offset += Vector2(randf_range(-5, 5), randf_range(-5, 5)) * impact
	if world.camera.offset != camera_offset: world.camera.offset = camera_offset
	notice_age = maxf(0, notice_age - delta)
	if intro_remaining > 0:
		intro_remaining = maxf(0, intro_remaining - delta)
		hud.get_node("Notice").text = "作战开始"
		world.propulsion_fx.step(delta); world.environment_fx.step(delta)
		var age: float = world.player.Entry.drop_age(world.player.Entry.INTRO - intro_remaining)
		hud.get_node("Notice").modulate.a = world.player.Entry.cutin_alpha(age)
		var visible_rect := Rect2(world.camera.position - world.get_viewport_rect().size / world.camera.zoom / 2, world.get_viewport_rect().size / world.camera.zoom).grow(400)
		for actor in world.actors:
			actor.presentation_active = actor.fog_visibility > 0.0 and visible_rect.has_point(actor.position)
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
		hud.get_node("Notice").modulate.a = world.player.Entry.cutin_alpha(world.player.Entry.drop_age(world.network.intro_age))
	elif notice_age == 0 and not hud.get_node("Notice").text.is_empty():
		hud.get_node("Notice").text = ""; hud.get_node("Notice").modulate.a = 1.0
	if launch or intro_remaining > 0 or (world.network != null and world.network.phase == "deployment"):
		_update_launch()
	# Boost, bubbles and hit overlays use simulation time. Death and intro
	# fades use wall time, and clearing an old overlay needs one last draw.
	var needs_fade: bool = intro_remaining > 0 or deploying or world.player.hp <= 0 or (world.network != null and world.network.phase != "playing")
	var pilot := world.player
	var moving_overlay:bool=pilot.boosting or pilot.submerged or pilot.stun_remaining>0 or pilot.elevation>1.0 or pilot.relief!=null or pilot.abilities.active.get("type","")=="overdrive"
	if needs_fade or (moving_overlay and last_effects_time!=world.elapsed) or (effects_requested and not moving_overlay):
		hud.get_node("ScreenEffects").queue_redraw()
		last_effects_time = world.elapsed
		effects_requested = needs_fade or moving_overlay
	if deploying:
		if first_deployment:
			var deployment_map = deployment.find_child("Map", true, false)
			var counts: Dictionary = world.deployment_counts(selected_base)
			if deployment_map.planned_counts != counts: deployment_map.planned_counts = counts; deployment_map.queue_redraw(); deployment_map.if_markers_redraw()
		if in_base:
			selection_remaining = 0.0
		elif not first_deployment:
			death_elapsed += delta
			var transition := death_transition_duration()
			if death_elapsed >= death_black_time() and not spectating:
				if world.fog_of_war != null: world.fog_of_war.death_view = false
				spectating = true
				_cycle_spectator(0)
			if spectating and (not is_instance_valid(world.camera_target) or world.camera_target.hp <= 0 or world.camera_target.awaiting_deployment or world.camera_target.parked_by >= 0): _cycle_spectator(0)
			selection_remaining = maxf(0, transition + 11.0 - death_elapsed)
		else:
			selection_remaining = maxf(0, selection_remaining - delta) if world.network==null else selection_remaining
		var show_selection := first_deployment or selection_remaining <= 0
		var leaving_spectator := show_selection and not first_deployment and not deployment.visible
		deployment.visible = show_selection
		if leaving_spectator:
			if tactical.visible: _close_tactical()
			if battle_chat.editing: _focus_deployment_chat()
			_update_hud_visibility()
		_update_deployment()
		if world.operation!=null and first_deployment:deployment.hide()
		if world.operation!=null and world.network==null and world.player.actor_id in world.operation.state.rally and not first_deployment:
			selected_formation=world.operation.available(world.player)
			if selected_formation>=0:
				selection_remaining=0;_deploy();world.operation.state.rally.clear()
		if world.network==null and first_deployment and selection_remaining <= 0: _deploy()
	spectator_bar.visible = spectating and not deployment.visible and not tactical.visible and not world.ended and not is_instance_valid(settings_overlay)
	if spectator_bar.visible:
		var observed = world.camera_target
		var has_target := is_instance_valid(observed)
		spectator_bar.get_node("Bar/Observer/Pilot").text = observed.pilot_label() if has_target else tr("暂无观战目标")
		spectator_bar.get_node("Bar/Previous").disabled = not has_target
		spectator_bar.get_node("Bar/Next").disabled = not has_target
		spectator_bar.get_node("Bar/Timer").visible = deploying
		spectator_bar.get_node("Bar/Timer").text = "%02d s" % ceili(maxf(0, selection_remaining - 1.0))
	hud.get_node("Notice").visible = not hud.get_node("Notice").text.is_empty()
	warning_age = maxf(0, warning_age-delta)
	repair_progress.visible = world.player.repairing_at_depot()
	if world.player.emergency_return_remaining >= 0 and not world.player.emergency_return_ready:
		var return_label: Label = hud.get_node("WarningCutin")
		if not return_cutin_active:
			GameAudio.cue("service_start",0.65)
			var return_style: StyleBoxFlat = preload("res://scripts/ui/menu_widgets.gd").style("163a4c", "5ad5ff")
			return_style.content_margin_left = 24; return_style.content_margin_right = 24
			return_style.content_margin_top = 2; return_style.content_margin_bottom = 2
			return_label.add_theme_stylebox_override("normal", return_style)
			return_label.add_theme_color_override("font_color", Color("8be4ff"))
			return_label.size = Vector2(158, 28)
			return_cutin_active = true
		if repair_progress.visible:
			repair_progress.value = 10.0 - world.player.emergency_return_remaining
			return_label.text = tr("维修中:%.0f秒") % maxi(1,ceili(world.player.emergency_return_remaining - 0.00001))
		else:
			return_label.text = tr("撤出战场:%.0f秒" if world.player.emergency_return_destination == world.economy.RETURN_TO_BASE else "紧急归投:%.0f秒") % ceili(world.player.emergency_return_remaining)
		warning_age = 0.2
	elif return_cutin_active:
		return_cutin_active = false
		warning_age = 0
	var warning: Control = hud.get_node("WarningCutin")
	warning.visible = warning_age > 0 and not tactical.visible and (not deploying or death_elapsed < death_transition_duration())
	if warning.visible:
		warning.set_anchors_preset(Control.PRESET_TOP_LEFT)
		var aim_position: Vector2 = aim_screen_position()
		if is_instance_valid(lock_target) and lock_target.hp > 0:
			aim_position = world_to_hud(Aim.lead(world.player,lock_target))
		var bottom := repair_progress.offset_bottom + 6.0 if repair_progress.visible else 0.0
		warning.position = Vector2(clampf(aim_position.x - warning.size.x / 2, 0, maxf(0, size.x - warning.size.x)), clampf(aim_position.y + 75, 0, maxf(0, size.y - warning.size.y - bottom)))
	score_popup.advance(delta, deploying)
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
	if weapon_wheel.visible or builder.modal(): reticle.hide()
	var dynamic := scoped or is_instance_valid(lock_target) or Aim.show_throws(self)
	if dynamic or overlay_dynamic: hud.queue_redraw()
	overlay_dynamic = dynamic
	ui_clock += delta
	if ui_clock < 0.1: return
	ui_clock = 0
	if tactical_map.visible: tactical_info.update_status(world)
	for node in [status, hud.get_node("MatchFrame")]:
		node.visible = not deploying or spectating or not first_deployment
	var player = _hud_actor()
	hud.get_node("SupplyStatus").visible = player.supplying and not deploying
	var system_button: Button = hud.get_node("Abilities/System")
	var spec: Dictionary = player.abilities.system_spec()
	system_button.visible = touch_mode and not spec.is_empty()
	if not spec.is_empty():
		system_button.text = Bindings.caption(keys.system)+" "+str(spec.name)
		if player.abilities.active.is_empty() and player.abilities.cooldown > 0: system_button.text += " %ds" % ceili(player.abilities.cooldown)
		elif player.abilities.cooldown < 0: system_button.text += " "+tr("维修")
		system_button.tooltip_text = tr("长按 1 秒启动")+"\n"+tr(str(spec.get("description","")))
	hud.get_node("Abilities/Transform").hide()
	hud.get_node("Abilities/CycleSecondary").visible = touch_mode and player.model.secondary_slots.size() > 1
	hud.get_node("Abilities").hide()
	hud.get_node("Abilities/Lock").hide() # Mobile lock is in the right-hand action cluster.
	status.text = ""
	if not player.abilities.active.is_empty(): status.text += "  %s %.1fs" % [player.abilities.active.name, player.abilities.remaining]
	if player.abilities.charge > 0: status.text += "  " + tr("系统启动 %d%%") % int(player.abilities.charge * 100)
	if Session.settings.performanceStats: status.text += "  " + tr("%d FPS  CPU %.1fms  弹丸 %d") % [Engine.get_frames_per_second(), world.physics_usec / 1000.0, world.projectiles.size()]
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
	_sync_match_header()
	if world.operation!=null:
		mission_action.visible=not deploying and not tactical.visible and not emergency_page.visible and not world.ended
		mission_action.text=world.operation.hint(world.player)
		var interact_key := Bindings.caption(keys.interact)
		if Gamepad.active: interact_key = PadBindings.caption(pad_keys.pilot)
		var tap_action: bool = touch_mode and not Gamepad.active
		if Gamepad.active and focused_hull != null and mission_action.text.contains("按 G"):
			mission_action.visible = false
		mission_action.text=mission_action.text.replace("按 G","点此" if tap_action else "按 "+interact_key)
		if world.player.actor_id in world.operation.state.evacuated:
			spectating=true
			if not is_instance_valid(world.camera_target) or not world.operation.live(world.camera_target):_cycle_spectator(0)
	_update_hud_visibility()

func world_to_hud(point:Vector2) -> Vector2:
	return world.get_global_transform_with_canvas() * point * view_shrink

func _scale_by_height(delta:float) -> void:
	var weight:=1.0-exp(-delta/0.13)
	var relief = world.city.relief
	for actor in world.actors:
		if not actor.presentation_active or actor.entry_remaining > 0: continue
		var target:float = relief.model_scale(actor)
		var factor:=lerpf(actor.visual.height_factor,target,weight)
		if absf(target-factor)<0.0001: factor=target
		actor.visual.height_factor=factor
		var size_at_height: Vector2 = Vector2.ONE*actor.visual.world_scale*factor
		if actor.visual.scale != size_at_height: actor.visual.scale=size_at_height
		actor.align_plate(factor)

func _update_player_marker() -> void:
	if not is_inside_tree(): return
	var actor = world.player
	player_marker.visible = not weapon_wheel.visible and not builder.wheel and not deploying and not spectating and not world.ended and actor.is_player and actor.hp > 0 and not actor.awaiting_deployment and actor.visual.is_visible_in_tree()
	if not player_marker.visible: return
	var canvas_scale := get_viewport().get_final_transform().get_scale()
	# Project relative to the camera before its random impact offset is applied.
	var relative: Vector2 = actor.visual.global_position - world.camera.global_position - scope_pan
	player_marker.position = get_viewport_rect().get_center() + relative * world.camera.zoom * view_shrink
	# Preserve the far-view radius. On short screens leave room for the weapon cards.
	var space := (weapon_bar.get_global_rect().position.y - get_viewport_rect().get_center().y) * canvas_scale.y
	var near_scale := clampf((space - 6.0) / 172.0, 0.5, 0.5 * MAX_BATTLE_ZOOM / MIN_BATTLE_ZOOM)
	var zoom_fraction := inverse_lerp(MIN_BATTLE_ZOOM, MAX_BATTLE_ZOOM, displayed_zoom)
	player_marker.scale = Vector2.ONE * lerpf(0.5, near_scale, zoom_fraction) / canvas_scale

func _update_instruments(delta: float) -> void:
	var actor: WarCombatActor = _hud_actor()
	altimeter.visible = not deploying and not actor.in_space and actor.hp > 0
	if altimeter.visible: altimeter.refresh(actor)
	if touch_mode:
		var caption := "登机" if world.player.on_foot() else "长按下机"
		if focused_hull != null and focused_hull.team != world.player.team: caption = "缴获"
		if pilot_button.get("caption") != caption:
			pilot_button.set("caption", caption)
			pilot_button.queue_redraw()
		pilot_button.set("held", pilot_hold >= 0.0)
		if not touch_layout.options.has("Pilot"):
			pilot_button.position.x = 0 if world.player.on_foot() else 162
		hud.get_node("MobileMapTools/Column/Return").visible = not world.player.on_foot()
	var skills := hud.get_node("Vitals/Skills")
	skills.visible = not deploying and intro_remaining <= 0 and actor.entry_remaining <= 0
	if skills.visible: skills.get_node("System").refresh(actor, delta)
	primary_card.update_weapon(actor, actor.slot, delta)
	secondary_card.update_weapon(actor, actor.secondary_slot, delta)
	var hp: ProgressBar = hud.get_node("Vitals/HP")
	var amount: Label = hp.get_node("Amount")
	var maximum := maxf(1.0, actor.attributes.hp)
	var current := clampf(actor.hp, 0.0, maximum)
	if hp.max_value != maximum or hp.value != current or amount.text.is_empty():
		hp.max_value = maximum
		hp.value = current
		amount.text = "%d / %d" % [ceili(current), ceili(maximum)]
	_update_ring(actor)

func _open_scoreboard(device: String) -> void:
	if world.ended or tactical.visible or emergency_page.visible or message_panel.visible or battle_chat.editing or is_instance_valid(settings_overlay): return
	if is_instance_valid(training_panel) and training_panel.visible: return
	var cursor := stick_aim_offset
	_clear_inputs()
	stick_aim_offset = cursor
	get_viewport().gui_release_focus()
	scoreboard.open(world, device)
	_update_cursor()

func _scoreboard_input(event: InputEvent) -> void:
	if scoreboard.drag_list(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		Gamepad.capture(event)
		if event is InputEventJoypadButton and event.pressed:
			if PadBindings.event_code(event) == pad_keys.scoreboard: scoreboard.hide()
			else: scoreboard.pad_button(event.button_index)
		elif event is InputEventJoypadMotion and PadBindings.event_code(event) == pad_keys.scoreboard:
			if event.axis_value > 0.25 and not trigger_down.get(pad_keys.scoreboard, false): scoreboard.hide()
			trigger_down[pad_keys.scoreboard] = event.axis_value > 0.25
		get_viewport().set_input_as_handled()
	elif event is InputEventKey or event is InputEventMouseButton:
		if Bindings.event_code(event) == keys.scoreboard and not event.is_pressed():
			scoreboard.hide()
		elif event is InputEventKey:
			if event.keycode == KEY_ESCAPE: scoreboard.hide()
		else:
			return # Pass pointer clicks and wheel events to the two scroll containers.
		get_viewport().set_input_as_handled()

func _focus_deployment_chat() -> void:
	var entry: LineEdit = deployment.get_node("Column/Workspace/Left/ChatPanel/RoomChat/Compose/Input")
	if battle_chat.editing:
		# Preserve an existing deployment draft if both inputs contain text.
		if entry.text.is_empty():
			entry.text = battle_chat.entry.text
			battle_chat.entry.clear()
		battle_chat.close()
	entry.grab_focus()
	entry.edit()
	entry.caret_column = entry.text.length()

func _input(event: InputEvent) -> void:
	if overview:
		get_viewport().set_input_as_handled()
		return
	if scoreboard.visible:
		_scoreboard_input(event)
		return
	if event is InputEventScreenTouch and event.index == pilot_touch and (not event.pressed or event.canceled):
		_pilot_released(event.canceled)
		get_viewport().set_input_as_handled()
		return
	if is_instance_valid(settings_overlay):
		if event is InputEventJoypadButton or event is InputEventJoypadMotion:
			Gamepad.capture(event)
			_gamepad_event(event)
		elif event.is_action_pressed("ui_cancel"):
			settings_overlay.close()
			get_viewport().set_input_as_handled()
		return
	if weapon_wheel.handle(event) or builder.input(event):
		get_viewport().set_input_as_handled()
		return
	var code := Bindings.event_code(event)
	if code < 0 and event.is_pressed() and (touch_mode or get_viewport().gui_get_hovered_control() is BaseButton): code = 0
	var action: String = key_actions.get(code, "")
	if emergency_page != null and emergency_page.visible:
		if not event.is_pressed() or event.is_echo(): return
		var pad_recall: bool = event is InputEventJoypadButton and PadBindings.event_code(event) == pad_keys.recall
		if action == "recall" or pad_recall or event.is_action_pressed("ui_cancel") or (event is InputEventJoypadButton and event.button_index == JOY_BUTTON_B):
			_cancel_emergency_page()
		elif event is InputEventJoypadButton and event.button_index in [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER] and not emergency_choices.is_empty():
			var step := 1 if event.button_index == JOY_BUTTON_RIGHT_SHOULDER else -1
			emergency_selected = posmod(emergency_selected + step, emergency_choices.size()) if emergency_selected >= 0 else 0
			_update_emergency_page()
			emergency_page.get_node("Column/Actions/Confirm").grab_focus()
		else: return
		get_viewport().set_input_as_handled()
		return
	if action == "pilot":
		if not event.pressed: _pilot_released()
		elif not deploying and not tactical.visible and not emergency_page.visible and not world.suspended and not world.ended and not battle_chat.editing and not is_instance_valid(settings_overlay) and not get_viewport().gui_get_focus_owner() is LineEdit:
			_pilot_pressed()
			get_viewport().set_input_as_handled()
			return
	if battle_chat != null and battle_chat.editing:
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
	if action == "scoreboard" and event.is_pressed() and not battle_chat.editing:
		_open_scoreboard("key")
		get_viewport().set_input_as_handled()
		return
	if _gamepad_event(event): return
	if event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE):
		_open_settings()
		get_viewport().set_input_as_handled(); return
	if world != null and world.ended: return
	if get_viewport().gui_get_focus_owner() is LineEdit:
		return
	if (action == "chat" or (code == KEY_KP_ENTER and keys.chat == KEY_ENTER)) and event.is_pressed() and not event.is_echo() and not tactical.visible:
		if _viewing_field():
			battle_chat.open()
		elif deployment.visible:
			_focus_deployment_chat()
		else: return
		_clear_inputs()
		get_viewport().set_input_as_handled()
		return
	if action == "map" and event.is_pressed() and not event.is_echo() and _viewing_field():
		_toggle_map()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenTouch and not tactical.visible and _viewing_field() and not world.suspended:
		if not touch_mode:
			touch_mode = true
			_layout()
			_update_mobile_controls()
		if event.pressed and not event.canceled and minimap_rect.has_point(event.position) and hud.get_node("Radar").is_visible_in_tree():
			_toggle_map()
			get_viewport().set_input_as_handled()
			return
	if tactical.visible and artillery_slot >= 0 and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		_close_tactical(); get_viewport().set_input_as_handled(); return
	if deploying and not first_deployment:
		if spectating and not deployment.visible and not tactical.visible and event is InputEventMouseButton and event.pressed:
			if spectator_bar.get_global_rect().has_point(event.position) or get_viewport().gui_get_hovered_control() is BaseButton: return
			if event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
				_cycle_spectator(1 if event.button_index == MOUSE_BUTTON_LEFT else -1)
				get_viewport().set_input_as_handled()
		return
	if support_ui != null and not tactical.visible and not world.suspended and not deploying:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT and world.player.cargo != null:
			support_ui.drop_pressed = true
			get_viewport().set_input_as_handled()
			return
		if event is InputEventScreenTouch and event.pressed and not event.canceled and support_ui.prompt.visible and support_ui.prompt.get_global_rect().has_point(event.position) and (world.player.cargo == null or world.player.cargo.freight):
			_request_interaction()
			get_viewport().set_input_as_handled()
			return
	if code != 0 and event.is_pressed():
		match action:
			"slot1", "slot2", "slot3", "slot4", "slot5", "slot6", "slot7", "slot8", "slot9", "slot10":
				var index := int(action.trim_prefix("slot")) - 1
				if event.is_echo(): return
				var loadout = world.player.model
				if index < loadout.main_slots.size():
					choose_weapon_slot(int(loadout.main_slots[index]))
				else:
					index -= loadout.main_slots.size()
					if index < loadout.secondary_slots.size():
						choose_weapon_slot(int(loadout.secondary_slots[index]),true)
			"secondary_mode":
				if weapon_wheel.allowed():
					world.player.arsenal.cycle_mode(world.player.secondary_slot)
			"cycle": requested_cycle_secondary = true
			"reload": requested_reload = true
			"tackle":
				if not deploying and not tactical.visible: requested_tackle = true
			"recall":
				if not event.is_echo(): _open_emergency_page()
			"interact":
				if not event.is_echo(): _request_interaction()
			"lock", "zoom_in", "zoom_out":
				if not world.suspended and not deploying and not tactical.visible:
					if action == "lock": _toggle_lock()
					else: zoom_level = clampf(zoom_level * (1.1 if action == "zoom_in" else 1.0 / 1.1), MIN_BATTLE_ZOOM, MAX_BATTLE_ZOOM)
		if code == KEY_F9:
			touch_mode = not touch_mode
			_clear_inputs()
			_layout()
		if code > 0: get_viewport().set_input_as_handled()
	if world.ended or world.suspended or deploying or tactical.visible:
		return
	if event is InputEventMouseButton and event.device == InputEvent.DEVICE_ID_EMULATION and touch_mode:
		if (primary_card.get_global_rect().has_point(event.position)
				or interact_button.get_global_rect().has_point(event.position)
				or secondary_card.get_global_rect().has_point(event.position)
				or mobile_controls.get_node("Skills").get_global_rect().has_point(event.position)):
			get_viewport().set_input_as_handled(); return
	if event is InputEventScreenTouch:
		var zoom_slider: HSlider = hud.get_node("MobileMapTools/Column/Zoom")
		if event.index == mobile_zoom_touch and not event.pressed:
			mobile_zoom_touch = -1
			get_viewport().set_input_as_handled(); return
		if event.pressed and not event.canceled and hud.get_node("MobileMapTools").is_visible_in_tree():
			if zoom_slider.get_global_rect().has_point(event.position):
				mobile_zoom_touch = event.index
				_set_mobile_zoom(event.position)
				get_viewport().set_input_as_handled(); return
			var prompt_hit := interaction_prompt.is_visible_in_tree() and interaction_prompt.get_global_rect().has_point(event.position)
			if interact_button.get_global_rect().has_point(event.position):
				touches[event.index] = {"zone":"interact","position":event.position}
				interact_button.set("held",true)
				_request_interaction()
				get_viewport().set_input_as_handled()
				return
			if prompt_hit and (focused_pack or not focused_depot.is_empty() or not focused_sfs.is_empty() or not world.player.sfs_unit.is_empty()):
				_request_interaction()
				get_viewport().set_input_as_handled()
				return
			if pilot_button.get_global_rect().has_point(event.position) or prompt_hit:
				pilot_touch = event.index
				_pilot_pressed()
				get_viewport().set_input_as_handled()
				return
			if not world.player.on_foot() and hud.get_node("MobileMapTools/Column/Return").get_global_rect().has_point(event.position):
				_open_emergency_page()
				get_viewport().set_input_as_handled(); return
		if event.pressed and not event.canceled:
			# Cards and skill buttons accept independent fingers while either stick is held.
			if _mobile_card_touch(event.position,event.index): get_viewport().set_input_as_handled(); return
			var captured := false
			for key in TouchLayout.SKILLS:
				var button: Button = mobile_controls.get_node("Skills/"+key)
				if button.is_visible_in_tree() and not button.disabled and button.get_global_rect().has_point(event.position):
					var skill_action := "system" if key == "System" else "form"
					touches[event.index]={"zone":"skill:"+skill_action,"position":event.position}
					captured=true
					break
			if not captured and _touch_over_button(hud,event.position): return
			if not captured:
				for key in touch_zones:
					if key in ["move","aim"] or not mobile_controls.get_node(key).visible: continue
					if event.position.distance_to(touch_zones[key]) <= _touch_radius(key):
						if key in ["main_wheel","sub_wheel"]:
							weapon_wheel.open_touch(key=="sub_wheel",event.index,event.position)
							get_viewport().set_input_as_handled()
							return
						touches[event.index] = {"zone":key,"position":event.position}
						if key=="fire": mobile_fire_pending=true
						elif key=="reload": requested_reload=true
						elif key=="lock": _toggle_lock()
						elif key=="evade": requested_evade=true
						elif key=="tackle": requested_tackle=true
						break
			if not touches.has(event.index):
				var zone := touch_layout.stick_at(event.position - hud.global_position)
				if not touches.values().any(func(t):return t.zone==zone):
					var origin: Vector2 = event.position
					touch_zones[zone]=origin
					touches[event.index]={"zone":zone,"position":event.position,"origin":origin,"outer":false}
			get_viewport().set_input_as_handled()
		else:
			if touches.get(event.index,{}).get("zone")=="interact":
				interact_button.set("held",false)
			if event.canceled and touches.get(event.index,{}).get("zone")=="fire":
				mobile_fire_pending=false
			touches.erase(event.index)
		_update_touch(); _layout(); _update_mobile_controls()
	elif event is InputEventScreenDrag and event.index == mobile_zoom_touch:
		_set_mobile_zoom(event.position)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and touches.has(event.index):
		var touch: Dictionary = touches[event.index]
		touch.position = event.position
		if touch.zone in ["aim","move"]:
			# Let the base follow a long swipe, so reversing needs only a short drag.
			var offset: Vector2 = event.position - touch.origin
			var radius := _touch_radius(touch.zone)
			if offset.length_squared() > radius * radius:
				touch.origin = event.position - offset.limit_length(radius)
				touch_zones[touch.zone] = touch.origin
				var pad: Control = mobile_controls.get_node(touch.zone)
				pad.global_position = touch.origin - pad.size / 2
		_update_touch(); _update_mobile_controls(); get_viewport().set_input_as_handled()

func _set_mobile_zoom(point: Vector2) -> void:
	var slider: HSlider = hud.get_node("MobileMapTools/Column/Zoom")
	var bounds := slider.get_global_rect()
	zoom_level = lerpf(float(slider.min_value), float(slider.max_value), clampf((point.x - bounds.position.x) / maxf(1.0, bounds.size.x), 0.0, 1.0))
	slider.set_value_no_signal(zoom_level)

func _touch_radius(key: String) -> float:
	var pad: Control = mobile_controls.get_node(key)
	return minf(pad.size.x,pad.size.y)*pad.scale.x/2

func choose_weapon_slot(index:int,secondary:=false):
	var actor = world.player
	if index==(actor.secondary_slot if secondary else actor.slot) and actor.hp>0 and not actor.awaiting_deployment:
		if actor.arsenal.cycle_mode(index): return
	if secondary: requested_secondary_slot = index
	else: requested_slot = index

func _cycle_main_card() -> void:
	var slots: Array = world.player.model.main_slots
	if slots.is_empty(): return
	var index := slots.find(world.player.slot)
	requested_slot = int(slots[(index + 1) % slots.size()])

func _mobile_card_touch(point: Vector2, finger:int) -> bool:
	var cycle:Button = hud.get_node("Abilities/CycleSecondary")
	if cycle.is_visible_in_tree() and cycle.get_global_rect().has_point(point):
		weapon_wheel.open_touch(true,finger,point)
		return true
	if primary_card.is_visible_in_tree() and not primary_card.disabled and primary_card.get_global_rect().has_point(point):
		weapon_wheel.open_touch(false,finger,point)
		return true
	if secondary_card.is_visible_in_tree() and not secondary_card.disabled and secondary_card.get_global_rect().has_point(point):
		weapon_wheel.open_touch(true,finger,point)
		return true
	return false

func _update_mobile_controls() -> void:
	if mobile_controls == null: return
	mobile_controls.visible=touch_mode and not deploying and not world.ended and not tactical.visible and not is_instance_valid(settings_overlay) and not battle_chat.editing
	if not touch_mode: return
	var player=world.player
	var evade: Control = mobile_controls.get_node("evade")
	evade.visible = player.abilities.has_evasion_control()
	var skills: Control = mobile_controls.get_node("Skills")
	mobile_controls.get_node("tackle").visible=world.melee_system.tackle_grade(player) > 0
	var system_button = skills.get_node("System")
	system_button.visible = player.abilities.can_start(player.abilities.system_spec())
	system_button.held = system_input
	var form = skills.get_node("Transform")
	var flight: bool = not player.abilities.flight_spec.is_empty()
	var available: bool = (player.abilities.flying or not player.boost_exhausted) if flight else not player.abilities.transform_spec.is_empty()
	if flight and player.in_space: available = player.model.get("flight_armament", false)
	form.visible = available and not player.abilities.form_blocked() and player.stun_remaining <= 0 and player.abilities.form_cooldown <= 0
	var ejecting: bool = not player.abilities.ejection_spec.is_empty()
	if ejecting: form.visible = player.abilities.can_start(player.abilities.ejection_spec)
	form.held = form_input
	var symbol := "Flight" if flight else "Transform"
	var caption := "脱出" if ejecting else "飞行" if flight else "变形"
	if form.symbol != symbol or form.caption != caption:
		form.symbol = symbol
		form.caption = caption
		form.queue_redraw()
	for key in TouchLayout.PADS:
		var pad=mobile_controls.get_node(key)
		if key == "lock": pad.icon_override = lock_symbol()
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
		if key == "aim": pad.visible = pressed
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
	system_input=false; form_input=false
	for touch in touches.values():
		match touch.zone:
			"skill:system": system_input = true
			"skill:form": form_input = true
			"move":
				var vector: Vector2 = (touch.position - touch.origin) / _touch_radius("move")
				touch.outer=vector.length() >= (STICK_OUTER_EXIT if touch.get("outer",false) else STICK_OUTER_ENTER)
				move_input=(vector/STICK_OUTER_ENTER).limit_length() if vector.length()>0.08 else Vector2.ZERO
				boost_input=world.player.motor.boost_allowed and touch.outer
			"fire": fire_input=true
			"guard": guard_input=true
			"secondary": secondary_input=true

func _clear_inputs(reset_aim := false) -> void:
	_lock_request = Vector2.INF
	weapon_wheel.cancel()
	weapon_wheel.navigation_keys.clear()
	requested_secondary_slot = -1
	_pilot_released(true)
	interact_button.set("held",false)
	pilot_request = ""
	interact_requested=false; requested_evade=false; requested_tackle=false; requested_cycle_secondary=false
	system_input = false; form_input = false
	secondary_input = false
	touches.clear()
	move_input = Vector2.ZERO
	mobile_fire_pending = false
	mobile_zoom_touch = -1
	trigger_down.clear()
	if reset_aim:
		held_aim_position = Vector2.INF
		_encounter_wait_for_clear = false
		_encounter_scan_in = 0.0
	if reset_aim or not touch_mode or Gamepad.active:
		stick_aim_offset = Vector2.from_angle(world.player.facing) * STICK_AIM_NEAR
	fire_input = false
	boost_input = false
	guard_input = false
	requested_reload = false
	requested_slot = -1
	if world != null:
		world.submit_command(world.player.actor_id, {"move": Vector2.ZERO, "fire": false, "boost": false, "guard": false, "secondary": false})

func lock_symbol() -> String:
	if not is_instance_valid(lock_target): return "lock"
	return "lock_player" if human_lock else "lock_priority"

func _toggle_lock() -> void:
	if _lock_request.is_finite():
		_lock_request = Vector2.INF
		_unlock_manually()
		return
	if scope_capable(world.player.weapon_data()):
		scoped = not scoped
		return
	if human_lock:
		_unlock_manually()
		return
	var point := _aim_world_position()
	if WarBattleWorld.physics_locked():
		_lock_request = point
	else:
		_cycle_lock(point)

func _unlock_manually() -> void:
	lock_target = null
	# A manual release wins over auto-lock until the current encounter ends.
	_encounter_wait_for_clear = Session.settings.autoLockOnEncounter
	_encounter_scan_in = 0.0

func _cycle_lock(cursor: Vector2) -> void:
	_encounter_wait_for_clear = false
	if is_instance_valid(lock_target):
		var player_target = _find_lock(cursor, true, true)
		if player_target == null:
			_unlock_manually()
		else:
			lock_target = player_target
			human_lock = true
	else:
		_acquire_lock(cursor)

func _guided_equipped() -> bool:
	var actor = world.player
	var durations: PackedFloat32Array = actor.arsenal.lock_seconds
	return (actor.slot >= 0 and actor.slot < durations.size() and durations[actor.slot] > 0) or (actor.secondary_slot >= 0 and actor.secondary_slot < durations.size() and durations[actor.secondary_slot] > 0)

func _lock_visible(point: Vector2) -> bool:
	# Evaluate in the camera's play area, independent of shake and render resolution.
	var offset: Vector2 = (point - world.player.position - scope_pan).abs() * displayed_zoom * altitude_zoom
	var half_view := get_viewport_rect().size * 0.5
	return offset.x <= half_view.x and offset.y <= half_view.y

func _update_target_lock(delta: float, cursor: Vector2) -> void:
	var actor = world.player
	if actor.hp <= 0 or actor.awaiting_deployment or spectating or scope_capable(actor.weapon_data(requested_slot if requested_slot >= 0 else actor.slot)):
		lock_target = null
		held_aim_position = Vector2.INF
		_encounter_scan_in = 0.0
		return
	if not last_lock_position.is_finite():
		if not Session.settings.autoLockOnEncounter:
			_encounter_wait_for_clear = false
			return
		_encounter_scan_in -= delta
		if _encounter_scan_in > 0.0 or weapon_wheel.visible or builder.modal() or WarBattleWorld.physics_locked(): return
		_encounter_scan_in = ENCOUNTER_SCAN_SECONDS
		var enemy = _find_lock(cursor, true)
		if enemy == null: _encounter_wait_for_clear = false
		elif not _encounter_wait_for_clear: lock_target = enemy
		return
	var stick: bool = Gamepad.active or touch_mode
	if is_instance_valid(lock_target):
		var reach := GUIDED_LOCK_RANGE if _guided_equipped() else LOCK_RANGE
		var valid: bool = lock_target.hp > 0 and actor.position.distance_squared_to(lock_target.position) <= reach*reach
		if lock_target is WarCombatActor:
			valid = valid and not lock_target.fog_hidden and not lock_target.silhouette and not lock_target.awaiting_deployment and lock_target.team != actor.team and actor.UnitEnvironment.can_shoot(actor,lock_target)
			if human_lock: valid = valid and lock_target.owner_peer > 0 and lock_target.parked_by < 0
		else:
			valid = valid and lock_target.carrier == null
		if valid and _lock_visible(lock_target.position):
			last_lock_position = lock_target.position
			return
	var lost := last_lock_position
	lock_target = null
	if not stick: return
	held_aim_position = lost
	stick_aim_offset = lost - actor.position
	# Run once on loss. No background scan before a press or after a failed handoff.
	var follow: bool = Session.settings.gamepadAutoLock if Gamepad.active else Session.settings.mobileAutoLock
	if follow:
		_acquire_lock(lost,true)

func _acquire_lock(cursor: Vector2, handoff := false) -> void:
	var target = _find_lock(cursor, handoff)
	if target != null: lock_target = target

func _find_lock(cursor: Vector2, full_view: bool, humans_only := false):
	var guided := _guided_equipped()
	var reach := GUIDED_LOCK_RANGE if guided else LOCK_RANGE
	var radius := (LauncherRules.GUIDED_AIM_RADIUS if guided else LOCK_RADIUS) / maxf(0.1, displayed_zoom * altitude_zoom)
	var by_cost: bool = Session.settings.lockPriority == "cost"
	var best_cost := -1
	var best_distance_sq := INF if full_view or by_cost else radius*radius
	var target = null
	# Only an explicit press over a strategic device can select it.
	if not full_view and world.strategic != null:
		for device in world.strategic.devices:
			if device.hp <= 0 or device.carrier != null or world.player.position.distance_to(device.position)>reach: continue
			var distance: float = cursor.distance_squared_to(device.position)
			if distance < minf(best_distance_sq,radius*radius) and world.line_clear(world.player.position,device.position):
				best_distance_sq = distance
				target = device
		if target != null and by_cost: return target
	if full_view or by_cost: world.spatial.query_into(lock_candidates, world.player.position, reach)
	else: world.spatial.query_into(lock_candidates, cursor, radius)
	for candidate in lock_candidates:
		if candidate.hp <= 0 or candidate.fog_hidden or candidate.silhouette or candidate.awaiting_deployment or candidate.team == world.player.team: continue
		if humans_only and (candidate.owner_peer <= 0 or candidate.parked_by >= 0): continue
		if world.player.position.distance_squared_to(candidate.position) > reach * reach: continue
		var distance_sq := cursor.distance_squared_to(candidate.position)
		var cost := int(candidate.model.cost) if by_cost else -1
		if cost < best_cost or (cost == best_cost and distance_sq >= best_distance_sq): continue
		if not _lock_visible(candidate.position): continue
		if world.player.UnitEnvironment.can_shoot(world.player,candidate) and world.line_clear(world.player.position, candidate.position):
			best_cost = cost
			best_distance_sq = distance_sq
			target = candidate
	return target

func toggle_pause() -> void:
	if is_instance_valid(settings_overlay): settings_overlay.close()
	else: _open_settings()

func _show_result(result: Dictionary) -> void:
	if result_shown: return
	result_shown = true
	if GameAudio.category == "battle_final": GameAudio.play_music("menu")
	var receipt: Dictionary = result.get("budgets", {}).get(world.player.actor_id, {}) if world.player.is_player else {}
	var settlement := Session.settle_match(participation, world.player.team, int(result.winner), int(receipt.get("total", 0)))
	var awards: Dictionary = settlement.awards
	world.gauge.assign(result.gauge)
	_sync_match_header()
	_clear_inputs()
	deploying = false
	spectating = false
	spectator_bar.hide()
	intro_remaining = 0
	warning_age = 0
	impact = 0
	hud.get_node("Notice").text = "";hud.get_node("Notice").hide()
	hud.get_node("WarningCutin").hide()
	tactical.hide()
	hud.get_node("ScreenEffects").queue_redraw()
	deployment.hide()
	message_panel.hide(); resume_button.hide()
	battle_chat.set_context(false,touch_mode)
	hud.get_node("MobileMapTools").hide()
	$WorldView/WorldViewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	var result_ui = preload("res://scenes/battle/pages/result.tscn").instantiate()
	result_ui.name = "BattleResult"; result_ui.result = result; result_ui.player_team = world.player.team; result_ui.player_id = world.player.actor_id
	hud.add_child(result_ui); result_ui.returned.connect(_return_to_room)
	var caption: Label = result_ui.get_node("Panel/Column/Caption")
	if not receipt.is_empty() and settlement.saved:
		result_ui.show_receipt(receipt)
	if not awards.is_empty():
		caption.text += "  ·  " + tr("机体练度 +%d × %d") % [1000 if result.winner == world.player.team else 500, participation.size()]
	elif not settlement.saved:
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
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_GO_BACK_REQUEST]:
		var modal:bool = builder.modal() or weapon_wheel.visible
		weapon_wheel.cancel()
		builder.cancel()
		if modal and what == NOTIFICATION_WM_GO_BACK_REQUEST: return
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_GO_BACK_REQUEST] and scoreboard.visible:
		scoreboard.hide()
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

	if scoped and not deploying:
		var center_scope := aim_screen_position()
		var radius := get_viewport_rect().size.y * 0.213
		hud.draw_mesh(_scope_mask(radius), null, Transform2D(0, center_scope), Color(0, 0, 0, 0.81))
		hud.draw_arc(center_scope, radius, 0, TAU, 64, Color("b5caca"), 2)
	Aim.draw_tracking(self)

func _open_emergency_page() -> void:
	if deploying or tactical.visible or emergency_page.visible or message_panel.visible or world.ended or world.suspended: return
	if not world.player.can_emergency_return() or return_request_until > Time.get_ticks_msec(): return
	_clear_inputs()
	emergency_selected = -1
	emergency_choices = []
	emergency_page.show()
	_update_emergency_page()
	if Gamepad.active: emergency_page.get_node("Column/Actions/Cancel").grab_focus()

func _cancel_emergency_page() -> void:
	emergency_page.hide()
	_clear_inputs()

func _update_emergency_page() -> void:
	var map = emergency_page.get_node("Column/Map")
	var previous := str(emergency_choices[emergency_selected].id) if emergency_selected >= 0 and emergency_selected < emergency_choices.size() else ""
	emergency_choices = world.recall_bases(world.player.team)
	emergency_selected = emergency_choices.find_custom(func(point): return str(point.id) == previous)
	if map.spawn_choices != emergency_choices or map.selected_base != emergency_selected:
		map.spawn_choices = emergency_choices
		map.selected_base = emergency_selected
		map.if_markers_redraw()
	var can_recall: bool = world.player.can_emergency_return()
	base_button.disabled = not can_recall or not world.economy.accounts.has(world.player.actor_id)
	emergency_page.get_node("Column/Actions/Confirm").disabled = emergency_selected < 0 or not can_recall

func _request_emergency_return(destination: String) -> void:
	if not emergency_page.visible or world.ended or not world.player.can_emergency_return(): return
	return_request_until = Time.get_ticks_msec() + 1500
	emergency_page.hide()
	world.submit_command(world.player.actor_id, {"return_destination": destination})

func _return_to_base() -> void:
	if not base_button.disabled: _request_emergency_return(world.economy.RETURN_TO_BASE)

func _confirm_emergency_return() -> void:
	if emergency_selected >= 0 and emergency_selected < emergency_choices.size():
		_request_emergency_return(str(emergency_choices[emergency_selected].id))

func _update_transport(map, confirm: Button, route: Dictionary, waiting: bool, idle_text: String) -> void:
	var flying := route.has("start")
	map.selection_locked = flying or waiting
	if map.selection_locked: confirm.disabled = true
	var changed: bool = map.transport_route.get("id") != route.get("id") or map.transport_route.get("source") != route.get("source")
	if flying and not map.transport_route.has("start"):
		map.zoom = 1.0
		map.pan = Vector2.ZERO
		map.queue_redraw()
		map.if_markers_redraw()
	map.transport_route = route
	if changed: map.if_markers_redraw()
	map.transport_progress = 0.0
	if flying != confirm.has_theme_color_override("font_disabled_color"):
		if flying: confirm.add_theme_color_override("font_disabled_color",Color("7ee9f5"))
		else: confirm.remove_theme_color_override("font_disabled_color")
	if flying:
		var now: float = world.elapsed
		if not world.is_authority: now += minf(world.network.target_age,0.15)
		var remaining := clampf(route.start+route.duration-now,0.0,route.duration)
		map.transport_progress = 1.0 - remaining / float(route.duration)
		confirm.text = tr("运输中 剩余 %.1f 秒") % remaining
		confirm.queue_redraw()
	elif waiting: confirm.text = "等待确认"
	elif not route.is_empty():
		confirm.text = tr("确认出击 · 预计抵达 %.1f 秒") % route.duration
	else: confirm.text = idle_text

func _open_deployment(first: bool) -> void:
	_close_tactical()
	if world.ended: return
	death_elapsed = 0
	deploy_request_until = 0
	scoped = false
	lock_target = null
	held_aim_position = Vector2.INF
	spectating = false
	world.camera_target = null
	deploying = true
	selection_remaining = (0.0 if world.operation!=null else 10.0) if first else death_transition_duration() + 11.0
	first_deployment = first
	if not first:
		deployment.find_child("Map", true, false).planned_counts = {}
		deployment.find_child("Map", true, false).queue_redraw()
	_refresh_spawns()
	var in_base: bool = world.economy.at_base(world.player.actor_id)
	if world.fog_of_war != null:
		world.fog_of_war.death_view = not first and not in_base and world.player.hp <= 0
	if in_base:
		selection_remaining = 0.0
	elif not first:
		ready_at[deployed_slot] = world.repair_deadline(world.player)
	if first and world.network==null:
		world.suspended = true
	_clear_inputs()
	deployment.visible = first or in_base
	if Gamepad.active and deployment.visible:Gamepad.focus_first(deployment)
	_update_deployment_rules()
	for index in deployment_cards.size():
		if _slot_available(index):
			selected_formation = index
			break
	_update_deployment()

func _update_deployment_rules() -> void:
	var key := str(hash(Session.formation)) + ":" + str(Session.room.get("unit_cost_limit", 0)) + ":" + str(Session.room.get("formation_cost_limit", 0)) + ":" + str(Session.room.get("faction", false)) + ":" + str(Session.room.get("submode", "order")) + ":" + str(Session.room.get("player_team", 0))
	if world.breakthrough != null: key += ":" + str(world.breakthrough.stage)
	if key == deployment_rules_key and not deployment_eligibility.is_empty(): return
	deployment_rules_key = key
	deployment_eligibility = world.deployment_roster(Session.formation, world.player.team)
	for index in deployment_cards.size():
		var entry: Dictionary = deployment_eligibility.entries[index]
		var fee: int = world.economy.price(index, entry.cost) if world.economy.accounts.has(world.player.actor_id) else 0
		deployment_cards[index].configure(deployment_eligibility.configs[index], entry, index, fee)

func _slot_available(index: int) -> bool:
	return index >= 0 and index < ready_at.size() and index < deployment_eligibility.entries.size() and deployment_eligibility.entries[index].allowed and float(ready_at[index]) <= world.elapsed and _affordable(index)

func _affordable(index: int) -> bool:
	return world.economy.affordable(world.player.actor_id, index, deployment_eligibility.entries[index].cost)

func _select_deployment(index: int) -> void:
	var map = deployment.find_child("Map",true,false)
	if map.selection_locked or index < 0 or index >= spawn_choices.size(): return
	selected_base = index
	deployment.find_child("Spawn",true,false).select(index)
	map.selected_base = index
	map.if_markers_redraw()
	map.queue_redraw()
	_update_deployment()

func _update_deployment() -> void:
	deployment_info.update_status(world)
	var map = deployment_info.get_node("Map")
	var route: Dictionary = world.reinforcements.get(world.player.actor_id,{})
	var flying := not route.is_empty()
	if flying: deploy_request_until = 0
	var waiting := deploy_request_until > Time.get_ticks_msec()
	var locked := flying or waiting
	deployment.find_child("Spawn",true,false).disabled = locked
	if not locked: _refresh_spawns()
	_update_deployment_rules()
	var countdown: Label = deployment.find_child("Countdown", true, false)
	if world.breakthrough != null:
		var heading: Label = deployment.get_node("Column/Title")
		heading.text = tr("战线推进") + "    /    " + world.breakthrough.caption(world)
	countdown.text = "选择准备 %.1f 秒" % selection_remaining if selection_remaining > 0 else "选择机体及己方基地，确认后出击"
	if flying:
		selected_formation = int(route.slot)
	elif not first_deployment and not spawn_choices.is_empty():
		route = world.reinforcement_route(world.player.team,spawn_choices[selected_base])
	if world.operation!=null:deployment.find_child("Countdown",true,false).text="选择队友或已完成的事件重新部署"
	for index in deployment_cards.size():
		var card = deployment_cards[index]
		if index >= ready_at.size():
			card.hide()
			continue
		var lost: bool = world.operation != null and ready_at[index] >= 1e11
		card.refresh(index == selected_formation, locked, float(ready_at[index]) - world.elapsed, lost, not _affordable(index))
	var confirm: Button = deployment.find_child("Confirm",true,false)
	confirm.disabled = spawn_choices.is_empty() or selection_remaining > 0 or not _slot_available(selected_formation)
	var idle_text := "开始前 %d 秒" % ceili(selection_remaining) if selection_remaining > 0 else "确认出击"
	_update_transport(map,confirm,route,waiting,idle_text)
	deployment.find_child("Route",true,false).text = map.transport_label()

func _deploy() -> void:
	if not deploying or world.ended or selection_remaining > 0 or deploy_request_until > Time.get_ticks_msec(): return
	if world.reinforcements.has(world.player.actor_id): return
	var requested := str(spawn_choices[selected_base].id) if selected_base < spawn_choices.size() else ""
	_refresh_spawns()
	if spawn_choices.is_empty() or (not first_deployment and requested != str(spawn_choices[selected_base].id)): return
	_update_deployment_rules()
	if not _slot_available(selected_formation): return
	var base: Dictionary = spawn_choices[selected_base]
	if world.network!=null:
		deploy_request_until = Time.get_ticks_msec() + 2000
		world.network.deploy(selected_formation,selected_base,str(base.id))
		_update_deployment()
		return
	if not first_deployment and world.launch_reinforcement(world.player,base,selected_formation):
		_update_deployment()
		return
	_finish_local_deployment(world.deployment_position(world.player.team,world.player.spawn_index,base))

func _local_arrival(route: Dictionary) -> void:
	if not deploying or world.ended: return
	selected_formation = int(route.slot)
	_show_warning(tr("部署完成"))
	_finish_local_deployment(world.reinforcement_landing(world.player.spawn_index,route))

func _finish_local_deployment(landing: Vector2) -> void:
	var loadout: Dictionary = deployment_eligibility.configs[selected_formation]
	if not world.economy.deploy(world.player.actor_id, selected_formation, deployment_eligibility.entries[selected_formation].cost): return
	world.pilots.clear_sortie(world,world.player)
	deployed_slot = selected_formation
	if world.operation!=null:world.operation.state.active[world.player.actor_id]=deployed_slot
	world.camera_target = null
	spectating = false
	if world.player.config == loadout:
		world.player.restore()
	else:
		world.player.configure(loadout)
	if not first_deployment: world.player.set_deployment_pending(false)
	if first_deployment:
		for actor in world.actors:
			actor.position = actor.initial_position; actor.set_deployment_pending(false)
		if world.operation!=null:
			for actor in world.actors:
				if actor.team==1 and actor.spawn_index>=10:actor.set_deployment_pending(true)
	world.player.position = landing
	if first_deployment:
		var base_id := str(spawn_choices[selected_base].id) if selected_base >= 0 and selected_base < spawn_choices.size() else ""
		world.player.facing = world.player.Entry.initial_facing(Session.city, world.player.team, base_id, landing)
	world.player.reset_physics_interpolation()
	world.city.allow_roof_exit(world.player)
	world.player.path = PackedVector2Array()
	world.player.order_fire = false
	world.player.order_move = Vector2.ZERO
	world.camera.position = world.player.position
	var entry_view := Rect2(world.camera.position - world.get_viewport_rect().size / world.camera.zoom / 2, world.get_viewport_rect().size / world.camera.zoom).grow(400)
	for actor in world.actors:
		actor.presentation_active = actor.fog_visibility > 0.0 and entry_view.has_point(actor.position)
		actor.visible = actor.presentation_active
	world.suspended = first_deployment
	intro_remaining = world.player.Entry.INTRO if first_deployment else 0.0
	if first_deployment:
		for actor in world.actors: actor.invulnerable = 0
	entry_landed = false
	if not first_deployment: world.player.entry_remaining = world.player.Entry.DROP + world.player.Entry.SETTLE
	deploying = false
	if first_deployment:
		GameAudio.cue("deploy")
		_update_launch()
	first_deployment = false
	deployment.find_child("Map", true, false).planned_counts = {}
	deployment.find_child("Map", true, false).queue_redraw()
	deployment.hide()
	_clear_inputs(true)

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
	if not choices.is_empty(): select.select(selected_base)
	var map = deployment.find_child("Map", true, false)
	map.spawn_choices = spawn_choices; map.selected_base = selected_base; map.queue_redraw();map.if_markers_redraw()

func _close_tactical() -> void:
	if artillery_slot >= 0: artillery_wait_release = true
	tactical.hide(); artillery_slot = -1; pending_artillery.clear()
	_clear_inputs()

func _toggle_map() -> void:
	if tactical.visible: _close_tactical(); return
	if not _viewing_field() or world.ended: return
	tactical.show()
	tactical.find_child("Title", true, false).text = tr("战术地图") + " · " + tr(str(Session.city.name))
	if world.operation!=null:tactical.find_child("Title",true,false).text="1 精英　2 防守　3 物资 → 3B 提交　4 基地　+ 补给　撤 撤离"
	_clear_inputs()

func _combat_event(actor, event: String, details: Dictionary) -> void:
	if actor != world.player: return
	if event in ["hit","shieldHit"]:
		# The authority replicates each impact. Count shield overflow, never shield absorption.
		var loss := float(details.get("damage" if event=="hit" else "spill",0))
		var frame := Engine.get_process_frames()
		if loss > float(actor.attributes.hp)*0.01 and last_damage_cue_frame != frame:
			var kind := int(details.get("impact", Hull.Impact.BALLISTIC))
			# Space repeated bursts without swallowing a different weapon or shield breach.
			var now := Time.get_ticks_msec()
			if kind != last_impact_kind or now >= next_impact_ms or event == "shieldHit":
				last_damage_cue_frame = frame
				last_impact_kind = kind
				next_impact_ms = now + 145
				match kind:
					Hull.Impact.BEAM: GameAudio.cue("damage_beam", 0.9375)
					Hull.Impact.EXPLOSION: GameAudio.cue("damage_explosion", 0.975)
					Hull.Impact.CONTACT: GameAudio.cue("damage_contact", 0.9375)
					_: GameAudio.cue("damage_taken", 0.9375)
	if event in ["systemEnd", "partBreak"] and actor.hp > 0 and not actor.awaiting_deployment:
		# Each break is emitted once. Merge simultaneous failures only.
		var frame := Engine.get_process_frames()
		if frame != last_overload_frame:
			last_overload_frame = frame
			GameAudio.cue("overload", 1.0125)
	if event == "killScore": GameAudio.cue("kill")
	if event == "empty": GameAudio.cue("error")
	if event == "hitConfirm" and reticle != null:
		reticle.confirm_hit()
		if not details.get("silent",false):
			GameAudio.play_at({"file":"res://assets/audio/feedback/hit.ogg","volume":0.42},actor.position,actor.position,"Sfx",1.0,true)
		return
	if ScorePopup.TITLES.has(event) and details.has("score"):
		score_popup.add_score(event, details.score)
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
	var arrived := message == tr("部署完成")
	var tint := "61f5d6" if arrived else "ff5757" if danger else "ffdb55"
	var box: StyleBoxFlat = preload("res://scripts/ui/menu_widgets.gd").style("103c3a" if arrived else "452123" if danger else "40391c", tint)
	box.content_margin_left = 24; box.content_margin_right = 24
	box.content_margin_top = 2; box.content_margin_bottom = 2
	label.add_theme_stylebox_override("normal", box)
	label.size = Vector2(128, 28)
	label.add_theme_color_override("font_color", Color(tint))
	warning_age = 1.0 if arrived else 2.0

func _kill_feed(actor, attacker) -> void:
	if actor == world.player: _show_warning("驾驶员阵亡" if actor.on_foot() else "机体损毁", true)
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

	_layout_kill_feed()

func _layout_kill_feed() -> void:
	var list: VBoxContainer = hud.get_node("Feed")
	# Keep the newest complete rows inside the space above the chat history.
	var gap := 2 if touch_mode else 8
	list.add_theme_constant_override("separation", gap)
	var bottom := battle_chat.position.y - 14.0
	var y := list.position.y
	for row: Control in list.get_children():
		y += row.get_combined_minimum_size().y
		row.visible = y <= bottom
		y += gap
	list.offset_bottom = bottom

static func team_color(team: int) -> Color:
	return Color("69d9fa") if team==0 else Color("ff858d")

func _apply_settings() -> void:
	touch_layout.load_options(Session.settings.touchLayout)
	keys = Bindings.load_keys(Session.settings.keyBindings)
	pad_keys = PadBindings.load_keys(Session.settings.gamepadBindings)
	pad_actions.clear()
	for action in pad_keys: pad_actions[pad_keys[action]] = action
	key_actions.clear()
	for action in keys: key_actions[keys[action]] = action
	hud.get_node("MapButton").text = tr("地图") + " [" + Bindings.caption(keys.map) + "]"
	for panel in [tactical_map,artillery_map]:
		panel.get_node("Column/Close").text = tr("返回战斗") + " [" + Bindings.caption(keys.map) + "]"
	hud.get_node("Abilities/CycleSecondary").text = tr("切换副武器") + " [" + Bindings.caption(keys.cycle) + "]"
	view_shrink = 2 if Session.settings.limitWorldPixels else 1
	$WorldView.stretch_shrink = view_shrink
	world.camera.zoom = Vector2.ONE * displayed_zoom * altitude_zoom / view_shrink
	touch_mode = Session.settings.touch == "on" or Session.settings.touch == "auto" and OS.has_feature("android")
	_layout()

static func _edge_pan_axis(offset: float, limit: float, stick: bool) -> float:
	var outer := (absf(offset) - 0.5) * 2.0
	if outer <= 0.0: return 0.0
	if stick:
		# A stick target is relative to the unit, not the screen. Solve
		# outer = u + 2 * limit * u² so camera movement cannot feed back.
		outer = 2.0 * outer / (1.0 + sqrt(1.0 + 8.0 * limit * outer))
	return signf(offset) * limit * minf(1.0, outer * outer)

func _update_aim_pan(delta: float) -> void:
	var actor := world.player
	if deploying or spectating or world.suspended or world.ended or intro_remaining > 0 or actor.awaiting_deployment or actor.hp <= 0 or actor.entry_remaining > 0:
		scope_pan = Vector2.ZERO
		scope_return_travel = 0.0
		return
	# Wheel selection steers the menu, not the view. Follow the actor with
	# the same camera offset until the menu has closed.
	if weapon_wheel.visible or builder.wheel: return
	var mode: String = Session.settings.cameraFollow
	var gain := 0.5
	if scoped:
		var weapon: Dictionary = actor.weapon_data()
		scoped = scope_capable(weapon)
		if scoped: gain = maxf(0,float(weapon.get("scopeViewMultiplier",0.8)))
	var half_view := get_viewport_rect().size * 0.5
	var zoom: Vector2 = world.camera.zoom * view_shrink
	var desired := Vector2.ZERO
	var blocked: bool = (builder.modal() or tactical.visible or artillery_map.visible or emergency_page.visible or message_panel.visible
		or scoreboard.visible or battle_chat.editing or is_instance_valid(settings_overlay)
		or (is_instance_valid(training_panel) and training_panel.visible))
	if not blocked and (scoped or mode != "fixed"):
		# Lock-on can redirect fire, but only the player's input steers the camera.
		var stick: bool = Gamepad.active or touch_mode
		var offset: Vector2 = stick_aim_offset * zoom if stick else aim_screen_position() - half_view
		if scoped or mode == "full":
			var travel := Vector2(gain,gain if scoped else gain*2.0)
			desired = (offset * (travel / (Vector2.ONE+travel) if stick else travel)).clamp(-half_view * travel,half_view * travel)
		else:
			var axes := offset / half_view
			desired = half_view * Vector2(_edge_pan_axis(axes.x,EDGE_PAN.x,stick),_edge_pan_axis(axes.y,EDGE_PAN.y,stick))
	var current := scope_pan * zoom
	# Double both easing and travel cap only for the distance left by the scope.
	# Moving the cursor during the return must not permanently speed up follow.
	if current == desired:
		scope_return_travel = 0.0
		return
	var distance := current.distance_to(desired)
	if scope_return_travel < 0.0: scope_return_travel = distance
	var speed := 2.0 if scope_return_travel > 0.0 else 1.0
	var step := (desired - current) * (1.0 - exp(-delta * speed * (8.0 if scoped or mode == "full" else 6.0)))
	if not scoped and mode != "full":
		step = step.limit_length(half_view.y * 2.0 * PAN_SPEED * minf(delta,0.05) * speed)
	if scope_return_travel > 0.0:
		scope_return_travel = minf(scope_return_travel,distance) - step.length()
		if scope_return_travel < 0.01: scope_return_travel = 0.0
	scope_pan = (current + step) / zoom
	if scope_pan.length_squared() < 0.0001: scope_pan = Vector2.ZERO

func _update_stick_aim(delta: float) -> void:
	if weapon_wheel.visible or builder.wheel or scoreboard.visible or not (Gamepad.active or touch_mode) or deploying or world.suspended or tactical.visible:return
	var stick := Gamepad.stick(JOY_AXIS_RIGHT_X,JOY_AXIS_RIGHT_Y) if Gamepad.active else Vector2.ZERO
	if not Gamepad.active:
		for touch in touches.values():
			if touch.zone == "aim":
				stick = ((touch.position-touch.origin)/_touch_radius("aim")).limit_length()
				if stick.length_squared() < 0.15 * 0.15: stick = Vector2.ZERO
				break
	if held_aim_position.is_finite():
		stick_aim_offset = _bounded_aim_offset(held_aim_position - world.player.position)
		if stick.is_zero_approx(): return
		held_aim_position = Vector2.INF
	if not stick.is_zero_approx():
		var sensitivity: float = Session.settings.gamepadAimSensitivity if Gamepad.active else Session.settings.mobileAimSensitivity
		stick_aim_offset += stick * STICK_AIM_SPEED * sensitivity * delta
	elif Gamepad.active and not builder.field.equipped(world.player):
		var direction:=stick_aim_offset.normalized() if not stick_aim_offset.is_zero_approx() else Vector2.from_angle(world.player.facing)
		stick_aim_offset=stick_aim_offset.lerp(direction*STICK_AIM_NEAR,1-exp(-delta/GAMEPAD_AIM_RETURN_SECONDS))
	stick_aim_offset = _bounded_aim_offset(stick_aim_offset)

# Clip the stored input too, so reversing direction at an edge responds immediately.
# Pan is in world units. Camera shake is visual and must not move the player's aim.
func _bounded_aim_offset(offset: Vector2) -> Vector2:
	var half_view := get_viewport_rect().size * 0.5
	var zoom := displayed_zoom * altitude_zoom
	return offset.clamp(scope_pan - half_view / zoom, scope_pan + (half_view - Vector2.ONE) / zoom)

func clamp_aim_screen(point: Vector2) -> Vector2:
	return point.clamp(Vector2.ZERO, get_viewport_rect().size - Vector2.ONE)

func _aim_world_position() -> Vector2:
	if Gamepad.active or touch_mode:
		var offset: Vector2 = held_aim_position - world.player.position if held_aim_position.is_finite() else stick_aim_offset
		return world.player.position + _bounded_aim_offset(offset)
	return world.get_global_transform_with_canvas().affine_inverse() * (aim_screen_position() / view_shrink)


func _open_artillery(slot: int) -> void:
	if world.player.arsenal.damage_blocked(slot): return
	tactical.hide()
	artillery_slot = slot
	_clear_inputs()
	artillery_map.open(world,world.player.weapon_data(slot).mortar,touch_mode)

func _artillery_target(point: Vector2) -> void:
	if world.player.hp <= 0 or world.player.stun_remaining > 0 or not world.player.sfs_unit.is_empty(): _close_tactical(); return
	if artillery_slot < 0: return
	var spec: Dictionary = world.player.weapon_data(artillery_slot).mortar
	if point.x < 0 or point.y < 0 or point.x > Session.city.width or point.y > Session.city.height or not preload("res://scripts/core/launcher_rules.gd").mortar_in_range(spec, world.player.position.distance_to(point)): return
	var confirmed_slot := artillery_slot
	_close_tactical()
	pending_artillery = {"target": point, "artillery_slot": confirmed_slot, "move": Vector2.ZERO, "fire": false, "secondary": false}

func death_black_time() -> float:
	# Switch cameras on the local replay clock, including immediate explosions.
	return 3.0

# Keep the original redeployment gate in sync with online_battle.gd. The
# spectator now sees the terrain during what used to be a long blackout.
func death_transition_duration() -> float:
	var config: Dictionary = world.player.model.presentation.get("deathTransition", {})
	if config.is_empty(): return float(world.player.model.presentation.get("deathDelay", 2))
	return float(world.player.model.presentation.get("deathDelay", 2)) + float(config.get("duration", 0)) / 1.25 + float(config.get("hold", 0)) + float(config.get("fade", 0)) / 1.25

func _cycle_spectator(direction: int) -> void:
	var teammates: Array = world.actors.filter(func(a): return a != world.player and a.team == world.player.team and a.hp > 0 and not a.awaiting_deployment and a.parked_by < 0 and not a.exploded)
	if teammates.is_empty():
		if world.camera_target != null:
			world.camera_target = null
			if world.fog_of_war != null: world.fog_of_war.refresh(world,0.0)
		return
	teammates.sort_custom(func(a, b): return a.position.distance_squared_to(world.player.position) < b.position.distance_squared_to(world.player.position))
	var index := teammates.find(world.camera_target)
	world.camera_target = teammates[posmod(index + direction, teammates.size())] if index >= 0 and direction != 0 else teammates[0]
	world.camera.position = world.camera_target.position
	if world.fog_of_war != null: world.fog_of_war.refresh(world,0.0)
	if MapCache.world == world: MapCache.refresh()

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
	if world.network != null: LobbyClient.call_deferred("disconnect_server",true,not world.ended)
	_return_to_room()

func _update_cursor() -> void:
	var ui_open: bool = (is_instance_valid(training_panel) and training_panel.visible) or is_instance_valid(settings_overlay) or deployment.visible or tactical.visible or message_panel.visible or battle_chat.editing or world.ended
	Gamepad.ui_enabled = ui_open and not scoreboard.visible
	var mode := Input.MOUSE_MODE_VISIBLE if weapon_wheel.visible or builder.wheel or ui_open or scoreboard.visible or spectating or deploying else Input.MOUSE_MODE_HIDDEN
	if Input.mouse_mode != mode: Input.mouse_mode = mode

func _update_ring(actor) -> void:
	# Both simulation values count upward as the corresponding reserve is spent.
	var dp_capacity := maxf(1.0, actor.model.unit.get("duel", {}).get("dpMax", 1000))
	var fuel_capacity := maxf(1.0, actor.motor.boost_capacity)
	var remaining := Vector2(
		clampf(1.0 - actor.dp / dp_capacity, 0.0, 1.0),
		clampf(1.0 - actor.boost_heat / fuel_capacity, 0.0, 1.0)
	)
	if remaining.y != ring_remaining.y:
		hud.get_node("Vitals/Thruster").value = remaining.y
	if remaining != ring_remaining:
		ring_remaining = remaining
		ring_material.set_shader_parameter("remaining", remaining)
	if actor.boost_exhausted != ring_overheated:
		ring_overheated = actor.boost_exhausted
		ring_material.set_shader_parameter("overheated", ring_overheated)
		# At exhaustion the fill is empty. Keep the track red throughout cooldown.
		var bar: ProgressBar = hud.get_node("Vitals/Thruster")
		var fill: StyleBoxFlat = bar.get_theme_stylebox("fill")
		var track: StyleBoxFlat = bar.get_theme_stylebox("background")
		fill.bg_color = Color(1, 0.19, 0.09, 0.98) if ring_overheated else Color(0.10, 0.61, 1, 0.5)
		track.draw_center = ring_overheated
		track.bg_color = Color(0.56, 0.045, 0.025, 0.87) if ring_overheated else Color(0.025, 0.042, 0.058, 0.48)

func _exit_tree() -> void:
	GameAudio.set_underwater(false)
	Gamepad.ui_enabled = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func aim_screen_position() -> Vector2:
	if Gamepad.active or touch_mode: return clamp_aim_screen(world_to_hud(_aim_world_position()))
	return clamp_aim_screen(get_viewport().get_mouse_position())

func _gamepad_event(event: InputEvent) -> bool:
	var code := PadBindings.event_code(event)
	if code == 0: return false
	var action: String = pad_actions.get(code,"")
	var down := event.is_pressed()
	if code < 0:
		down = event.axis_value > 0.25
		if trigger_down.get(code,false) == down: return false
		trigger_down[code] = down
	if down and action == "scoreboard":
		_open_scoreboard("pad")
		if code < 0: trigger_down[code] = true
		get_viewport().set_input_as_handled()
		return true
	if not down:
		if action == "pilot" and pilot_hold >= 0: _pilot_released()
		return false
	if action == "map" and deploying and _viewing_field() and not is_instance_valid(settings_overlay):
		_toggle_map()
		if code < 0: trigger_down[code] = true
		get_viewport().set_input_as_handled()
		return true
	if code < 0:
		if is_instance_valid(settings_overlay) or deploying: return false
		if tactical.visible:
			if action != "map": return false
			_toggle_map()
		elif not _pad_action(action): return false
		get_viewport().set_input_as_handled()
		return true
	if event.button_index == JOY_BUTTON_START:
		if is_instance_valid(settings_overlay):settings_overlay.close()
		else:_open_settings()
	elif is_instance_valid(settings_overlay):
		if event.button_index!=JOY_BUTTON_B:return false
		settings_overlay.close()
	elif tactical.visible:
		if event.button_index in [JOY_BUTTON_B,JOY_BUTTON_BACK] or (action == "map" and artillery_slot < 0):_toggle_map()
		elif event.button_index==JOY_BUTTON_A and artillery_slot>=0:
			_artillery_target(artillery_map.cursor)
		else:return false
	elif deploying:
		if spectating and not deployment.visible and event.button_index in [JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_RIGHT_SHOULDER]:
			_cycle_spectator(-1 if event.button_index==JOY_BUTTON_LEFT_SHOULDER else 1)
		elif deployment.visible and event.button_index in [JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_RIGHT_SHOULDER]:
			if not spawn_choices.is_empty(): _select_deployment(posmod(selected_base+(-1 if event.button_index==JOY_BUTTON_LEFT_SHOULDER else 1),spawn_choices.size()))
		else:return false
	elif world.ended or battle_chat.editing:return false
	elif not _pad_action(action):
		return false
	get_viewport().set_input_as_handled();return true

func _pad_action(action: String) -> bool:
	if battle_chat.editing or emergency_page.visible or world.ended or world.suspended: return false
	match action:
		"pilot":
			if not get_viewport().gui_get_focus_owner() is LineEdit: _pilot_pressed(true)
		"reload": requested_reload = true
		"recall": _open_emergency_page()
		"next": _cycle_main_card()
		"lock": _toggle_lock()
		"cycle": requested_cycle_secondary = true
		"tackle": requested_tackle = true
		"map": _toggle_map()
		_: return false
	return true

func _hud_actor():
	return world.camera_target if spectating and is_instance_valid(world.camera_target) else world.player

func _clear_launch() -> void:
	launch.finish_flyover()
	launch.hide()
	launch.queue_free()
	launch = null

func _update_launch() -> void:
	var age: float = INF
	if world.network != null and world.network.phase == "deployment":
		age = world.network.intro_age
	elif intro_remaining > 0:
		age = world.player.Entry.INTRO - intro_remaining
	if age >= world.player.Entry.LAUNCH + PegasusLaunch.REVEAL:
		if launch: _clear_launch()
		return
	if not launch:
		launch = PegasusLaunch.new()
		$Layer.add_child(launch)
		launch.setup(world.player)
	launch.present(age)

func _update_entry_camera() -> void:
	var initial:bool=intro_remaining>0 or world.network!=null and world.network.phase=="deployment"
	var entering:bool=initial or world.player.entry_remaining>0
	if entering:
		if not entry_zoom_active:
			entry_zoom_active=true;world.camera_target=null
			world.camera.position=world.player.position;world.camera.reset_smoothing()
		var duration:float=world.player.Entry.INTRO if initial else world.player.Entry.DROP+world.player.Entry.SETTLE
		var age:float=(world.network.intro_age if world.network!=null else duration-intro_remaining) if initial else duration-world.player.entry_remaining
		if initial:
			duration -= world.player.Entry.LAUNCH
			age = world.player.Entry.drop_age(age)
		zoom_level=lerpf(MAX_BATTLE_ZOOM,MIN_BATTLE_ZOOM,clampf(age/duration,0,1));displayed_zoom=zoom_level
		world.camera.position=world.player.position
	elif entry_zoom_active:
		entry_zoom_active=false;zoom_level=MIN_BATTLE_ZOOM;displayed_zoom=MIN_BATTLE_ZOOM

func redeploy_black_alpha() -> float:
	if not deploying or first_deployment:return 0.0
	var age:float=death_elapsed-death_transition_duration()-10.0
	return clampf(age,0,1) if age<=1 else clampf(2-age,0,1)
