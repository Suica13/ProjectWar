extends PanelContainer
var screen
var world
var force_tackle:=false
var editor
var owns_editor:=false
var unit_picker:OptionButton
var kit_picker:OptionButton
var spawn_picker:OptionButton
var status:Label
var entries:Array=[]
var enemy_serial:=3
# Stable starting points for comparing ledge visibility and boost distances.
const STATIONS := [Vector2(1200,1500),Vector2(920,940),Vector2(1930,940),Vector2(3090,940),Vector2(1160,2440),Vector2(2400,2440)]
func _ready():
	world=screen.world;world.training=self;world.ai_enabled=false;screen.return_to_main=true
	name="TrainingDebug";z_index=200
	set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	offset_left=-480;offset_right=-16;offset_top=55;offset_bottom=650
	var scroll=ScrollContainer.new();scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED;add_child(scroll)
	var box=VBoxContainer.new();box.size_flags_horizontal=Control.SIZE_EXPAND_FILL;scroll.add_child(box)
	var title=Label.new();title.text="训练场调试 · O 开关";box.add_child(title)
	var search=LineEdit.new();search.placeholder_text="筛选单位名称 / ID";box.add_child(search)
	unit_picker=OptionButton.new();unit_picker.name="Unit";unit_picker.clip_text=true;box.add_child(unit_picker)
	kit_picker=OptionButton.new();kit_picker.name="Kit";box.add_child(kit_picker)
	entries=Catalog.entries.duplicate();entries.sort_custom(func(a,b):return str(a.id)<str(b.id))
	search.text_changed.connect(fill_units)
	unit_picker.item_selected.connect(func(_i):fill_kits())
	fill_units("")
	add_button(box,"切换玩家单位",func():switch_player(selection()))
	var force=CheckBox.new();force.name="ForceTackle";force.text="冲撞命中必定触发格斗压制";box.add_child(force)
	force.toggled.connect(func(value):force_tackle=value)
	add_button(box,"补满耐久（含盾牌）",heal_player)
	add_button(box,"补满弹药 / 消除武器过热",refill_ammo)
	add_button(box,"重置全部单位状态",reset_units)
	var stations := HBoxContainer.new()
	box.add_child(stations)
	for i in STATIONS.size():
		var button = add_button(stations,["平地","高地 I","高地 II","高地 III","浅水","深水"][i],jump_to.bind(i))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spawn_picker=OptionButton.new();spawn_picker.name="Spawn";box.add_child(spawn_picker)
	for text in ["X 据点","敌军主基地","我军主基地","高地 I","高地 II","高地 III","浅水","深水"]:spawn_picker.add_item(text)
	add_button(box,"在选定位置生成敌人",func():spawn_enemy(selection(),spawn_picker.selected))
	var row=HBoxContainer.new();box.add_child(row)
	add_button(row,"敌人活动",func():set_enemies_active(true))
	add_button(row,"敌人禁止",func():set_enemies_active(false))
	var entry=OptionButton.new();entry.add_item("滑行入场");box.add_child(entry)
	add_button(box,"播放入场动画一次",play_entry)
	if OS.has_feature("editor"):add_button(box,"编辑当前单位（草稿测试）",open_editor)
	status=Label.new();status.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;box.add_child(status)
	add_button(box,"关闭 · O",func():set_open(false))
	initialize_range()
	hide()
func add_button(parent:Node,text:String,action:Callable):
	var button=Button.new();button.text=text;button.custom_minimum_size.y=34;parent.add_child(button);button.pressed.connect(action);return button
func fill_units(query:String):
	unit_picker.clear()
	for item in entries:
		if not query.is_empty() and not (str(item.id)+str(item.name)).to_lower().contains(query.to_lower()):continue
		unit_picker.add_item(str(item.name)+" · "+str(item.id));unit_picker.set_item_metadata(unit_picker.item_count-1,str(item.id))
	fill_kits()
func fill_kits():
	kit_picker.clear()
	if unit_picker.selected<0:return
	var id=str(unit_picker.get_item_metadata(unit_picker.selected))
	for kit in Catalog.index[id].kits:
		kit_picker.add_item(str(kit.name));kit_picker.set_item_metadata(kit_picker.item_count-1,str(kit.id))
		if str(kit.id)==str(world.player.config.get("kit","")):kit_picker.select(kit_picker.item_count-1)
func selection()->Dictionary:
	if unit_picker.selected<0 or kit_picker.selected<0:return {}
	return {"unit":str(unit_picker.get_item_metadata(unit_picker.selected)),"kit":str(kit_picker.get_item_metadata(kit_picker.selected)),"enabled":true}
func initialize_range():
	screen.deploying=false;screen.first_deployment=false;screen.intro_remaining=0;screen.deployment.hide()
	world.suspended=false
	for actor in world.actors:
		actor.position=Vector2(3000,1100+actor.spawn_index*400) if actor.team==1 else Vector2(1200,1500)
		actor.initial_position=actor.position
		actor.set_deployment_pending(false);actor.restore();actor.invulnerable=0
		actor.facing=PI if actor.team==1 else 0
	world.camera.position=world.player.position
	world.spatial.rebuild(world.actors)
	set_enemies_active(false)
func set_open(value:bool):
	visible=value
	screen._clear_inputs();world.commands.clear()
	world.suspended=value or screen.deploying
	screen._update_cursor()
func set_enemies_active(value:bool):
	world.ai_enabled=value
	for actor in world.actors:
		if actor.is_player:continue
		world.commands.erase(actor.actor_id);actor.order_move=Vector2.ZERO;actor.velocity=Vector2.ZERO;actor.path=PackedVector2Array()
		actor.order_fire=false;actor.order_secondary=false;actor.order_tackle=false;actor.order_boost=false;actor.order_guard=false
		actor.order_system=false;actor.order_flight=false;actor.order_transform=false;actor.order_boost_system=false
		actor.arsenal.jobs.clear();actor.arsenal.combo=-1;actor.arsenal.charge=0;actor.arsenal.secondary_charge=0
		actor.arsenal.special_stage.clear();actor.tackle_remaining=0
		actor.visual.attack_clip="";actor.visual.state_clip="";actor.visual.moving=false;actor.visual.boosting=false
	world.ai.memory.clear()
	if status!=null:status.text="敌人活动" if value else "敌人已停止移动和攻击"
func switch_player(config:Dictionary,draft:Dictionary={}):
	if config.is_empty():return
	var position=world.player.position
	world.melee_system.clashes.clear()
	for actor in world.actors:actor.clash.clear()
	world.player.configure(config,draft);world.player.position=position
	_place_on_floor(world.player)
	world.player.set_deployment_pending(false);world.player.invulnerable=0
	screen.deploying=false;screen.deployment.hide();screen.spectating=false;world.camera_target=null
	screen.hud.get_node("SystemStatus").actor=world.player
	world.spatial.rebuild(world.actors)
	status.text="已切换："+str(world.player.model.unit.name)
func _place_on_floor(actor) -> void:
	actor.vertical_speed=0
	actor.cliff_fall=false
	if actor.relief!=null and actor.motor.vehicle_type not in ["aircraft","ship"]:
		actor.elevation=1.0+minf(0.0,actor.relief.ground(actor.position))
	actor.landing_peak=actor.elevation
	actor.UnitEnvironment.update_terrain(actor)
	actor.over_water=actor.terrain_water
	actor.submerged=actor.UnitEnvironment.is_submerged(actor)
	actor.UnitEnvironment.step(actor,0.0)
	actor.reset_physics_interpolation()

func jump_to(index:int) -> void:
	var actor=world.player
	if actor.hp <= 0: heal_player()
	actor.position=STATIONS[index]
	actor.velocity=Vector2.ZERO
	actor.knockback=Vector2.ZERO
	_place_on_floor(actor)
	world.camera.position=actor.position
	world.camera.reset_smoothing()
	world.spatial.rebuild(world.actors)
	set_open(false)

func heal_player():
	var actor=world.player
	if actor.hp<=0:
		actor.restore();actor.set_deployment_pending(false)
		screen.deploying=false;screen.deployment.hide();screen.spectating=false;world.camera_target=null
	actor.hp=actor.attributes.hp;actor.shield_hp=actor.attributes.shield
	actor.parts.reset(actor)
	actor.visual.shield_visible=actor.shield_hp>0;actor.visual.pose_valid=false
	status.text="耐久和盾牌已补满"
func refill_ammo():
	var actor=world.player
	actor.arsenal.reset();actor.reload_remaining=0;actor.reload_slot=-1;actor.cooldown=0
	actor.visual.attack_clip="";actor.visual.state_clip="";actor.visual.pose_valid=false
	status.text="弹匣、备弹已补满，武器过热已清除"
func reset_units():
	world.melee_system.clashes.clear();world.commands.clear()
	world.part_debris.pieces.clear();world.part_debris.queue_redraw()
	for actor in world.actors:
		actor.restore();actor.set_deployment_pending(false);actor.invulnerable=0
		_place_on_floor(actor)
	for array in [world.projectile_system.active,world.projectile_system.trails,world.projectile_system.flames,world.projectile_system.tethers]:array.clear()
	screen.deploying=false;screen.deployment.hide();screen.spectating=false;world.camera_target=null
	world.ai.memory.clear();world.spatial.rebuild(world.actors)
	status.text="已重置所有单位状态"
func spawn_enemy(config:Dictionary,location:int):
	if config.is_empty():return null
	var point=Vector2(3000,1500) if location==0 else Vector2(3800,1500) if location==1 else Vector2(1000,1500)
	if location>=3:point=STATIONS[location-2]
	var actor=world.Actor.new();actor.team=1;actor.actor_id=world.actors.size();actor.spawn_index=enemy_serial;enemy_serial+=1
	var offset := enemy_serial%5-2
	if location==6:
		point+=Vector2(0,offset*100)
	else:
		point+=Vector2(offset*120,0) if location>=3 else Vector2(0,offset*140)
	actor.config=config;actor.position=world.city.grid.get_point_position(world.city.open_cell(point));actor.facing=PI
	world.add_child(actor);world.actors.append(actor)
	_place_on_floor(actor)
	actor.fired.connect(world._fire);actor.destroyed.connect(world._destroyed);actor.feedback.connect(world._feedback)
	actor.destroyed.connect(screen._kill_feed);actor.set_deployment_pending(false);actor.invulnerable=0
	world.spatial.rebuild(world.actors)
	status.text="已生成敌人："+str(actor.model.unit.name)
	return actor
func play_entry():
	if world.player.hp<=0:world.player.restore();world.player.set_deployment_pending(false)
	world.player.entry_remaining=world.player.Entry.DROP+world.player.Entry.SETTLE
	set_open(false)
func open_editor():
	if not OS.has_feature("editor"):return
	world.suspended=true;screen._clear_inputs()
	screen.hide();screen.get_node("Layer").hide();screen.set_process(false);screen.set_physics_process(false);screen.set_process_input(false)
	if not is_instance_valid(editor):
		editor=load("res://scenes/developer/developer.tscn").instantiate();owns_editor=true;editor.training_screen=screen
		get_tree().root.add_child(editor)
		editor.session.loaded.connect(sync_editor_selection)
	elif editor.session.ready_catalog:sync_editor_selection()
	editor.show();editor.process_mode=Node.PROCESS_MODE_INHERIT
func sync_editor_selection():
	var id=str(world.player.config.unit)
	if editor.session.current_unit!=id:editor.session.load_unit(id)
	for i in range(editor.session.documents[id].variants.size()):
		if str(editor.session.documents[id].variants[i].id)==str(world.player.config.get("kit","")):
			editor.session.kit_index=i;break
	editor.render()
func apply_editor(source):
	var config={"unit":source.session.current_unit,"kit":str(source.session.variant().id),"enabled":true}
	switch_player(config,source.session.preview_model())
	source.hide();source.process_mode=Node.PROCESS_MODE_DISABLED
	screen.show();screen.get_node("Layer").show();screen.set_process(true);screen.set_physics_process(true);screen.set_process_input(true)
	set_open(false)
func _exit_tree():
	if owns_editor and is_instance_valid(editor):editor.queue_free()
