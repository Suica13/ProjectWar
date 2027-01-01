extends "res://scripts/battle_screen.gd"

var skirmish
var map_marks: Array[Control] = []

# One read-only aim target. No mirror actors in the action simulation.
class Focus extends RefCounted:
	var actor_id: int
	var position: Vector2
	var velocity: Vector2
	var hp: float
	var carrier = null
	var life: int
	func set_viewer_lock(_enabled: bool) -> void: pass
	func refresh(sim) -> void:
		position = sim.position_of(actor_id)
		velocity = sim.velocity_of(actor_id)
		hp = sim.hp_of(actor_id) if life == sim.generation(actor_id) else 0.0

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if Engine.get_physics_frames()%6 == 0:
		for marks in map_marks:
			if marks.is_visible_in_tree(): marks.queue_redraw()

func _acquire_lock(cursor: Vector2, handoff := false) -> void:
	var sim = skirmish.director
	var radius := INF if handoff else LOCK_RADIUS / maxf(0.1, displayed_zoom * altitude_zoom)
	var id: int = sim.nearest(cursor,1,radius,LOCK_RANGE)
	if id < 0: return
	var focus := Focus.new()
	focus.actor_id = id
	focus.life = sim.generation(id)
	focus.refresh(sim)
	if (Gamepad.active or touch_mode) and not _lock_visible(focus.position): return
	if not world.line_clear(world.player.position,focus.position): return
	lock_target = focus
	GameAudio.play_at(Catalog.audio.get("lock"),world.player.position,world.player.position,"Sfx",1.0,true)

func _update_target_lock(delta: float, cursor: Vector2) -> void:
	if lock_target is Focus: lock_target.refresh(skirmish.director)
	super._update_target_lock(delta,cursor)

func start_session() -> void:
	skirmish.pilot_restored.connect(_resume_control)
	for panel in [hud.get_node("Radar"),tactical_map.find_child("Map",true,false)]:
		var marks := Control.new()
		marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(marks)
		marks.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		marks.draw.connect(func():
			if skirmish.active:
				skirmish.director.draw_contacts(marks,panel.map_rect(),Vector2(Session.city.width,Session.city.height)))
		map_marks.append(marks)
	_resume_control()

func _resume_control() -> void:
	deploying = false
	spectating = false
	deployment.hide()
	world.camera_target = null
	lock_target = null
	_clear_inputs(true)
	_update_hud_visibility()
	_update_cursor()

func _sync_match_header() -> void:
	if not skirmish.active: return
	var sim = skirmish.director
	hud.get_node("MatchFrame").sync(sim.living(0),sim.living(1),skirmish.SIDE,"RTS 200", -1)

func _input(event: InputEvent) -> void:
	if event is InputEventKey and not battle_chat.editing and not is_instance_valid(settings_overlay):
		if event.keycode == KEY_O: return
		if event.keycode == KEY_F7:
			if event.pressed and not event.echo and skirmish.active and not deploying and not tactical.visible:
				var sim = skirmish.director
				var id: int = sim.nearest(_aim_world_position(),0,INF,INF)
				if skirmish.take_control(id):
					var info := "%d / %d" % [sim.ammo(id),sim.stock(id)]
					if sim.kit(id)==2:
						var data: PackedFloat64Array = sim.inspect_seat(id).main
						info = "%d   HEAT %d%%" % [sim.stock(id),roundi(data[4])]
					_show_warning("GM #%03d   %s" % [id+1,info])
				else: _show_warning("当前动作结束后可接管友军")
			return
	super._input(event)

# These actions would change the composition of the fixed 100 vs 100 roster.
func _pilot_pressed(_from_pad := false) -> void:
	_show_warning("试验场固定驾驶吉姆")

func _open_emergency_page() -> void:
	_show_warning("试验场被击破后自动再出击")
