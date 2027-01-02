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
var spawn_serial:=3
var spawn_hp:SpinBox
var target_picker:OptionButton
var current_hp:SpinBox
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
	add_button(box,"在前方放置货柜",place_crate)
	add_button(box,"投掷练习 · 手雷 / 弹药包 / 地雷",equip_throws)
	add_button(box,"在前方放置弹药包",place_field.bind("ammo_pack"))
	add_button(box,"在前方放置敌方地雷",place_field.bind("mine"))
	add_button(box,"重置全部单位状态",reset_units)
	var stations := HBoxContainer.new()
	box.add_child(stations)
	for i in STATIONS.size():
		var button = add_button(stations,["平地","高地 I","高地 II","高地 III","浅水","深水"][i],jump_to.bind(i))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spawn_picker=OptionButton.new();spawn_picker.name="Spawn";box.add_child(spawn_picker)
	for text in ["X 据点","敌军主基地","我军主基地","高地 I","高地 II","高地 III","浅水","深水","玩家前方"]:spawn_picker.add_item(text)
	var spawn_row := HBoxContainer.new()
	box.add_child(spawn_row)
	spawn_hp = SpinBox.new()
	spawn_hp.min_value = 1
	spawn_hp.max_value = 100
	spawn_hp.value = 100
	spawn_hp.prefix = tr("初始耐久")
	spawn_hp.suffix = "%"
	spawn_hp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spawn_row.add_child(spawn_hp)
	add_button(spawn_row,"生成友军",func():spawn_ally(selection(),spawn_picker.selected,spawn_hp.value))
	add_button(spawn_row,"生成敌军",func():spawn_enemy(selection(),spawn_picker.selected,spawn_hp.value))
	target_picker = OptionButton.new()
	target_picker.clip_text = true
	target_picker.item_selected.connect(_show_health)
	box.add_child(target_picker)
	var health_row := HBoxContainer.new()
	box.add_child(health_row)
	current_hp = SpinBox.new()
	current_hp.min_value = 1
	current_hp.prefix = tr("当前耐久")
	current_hp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	health_row.add_child(current_hp)
	add_button(health_row,"调整耐久",apply_health)
	var row=HBoxContainer.new();box.add_child(row)
	add_button(row,"敌人活动",func():set_enemies_active(true))
	add_button(row,"敌人禁止",func():set_enemies_active(false))
	var entry=OptionButton.new();entry.add_item("滑行入场");box.add_child(entry)
	add_button(box,"播放入场动画一次",play_entry)
	if OS.has_feature("editor"):add_button(box,"编辑当前单位（草稿测试）",open_editor)
	status=Label.new();status.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;box.add_child(status)
	add_button(box,"关闭 · O",func():set_open(false))
	initialize_range()
	refresh_targets(world.player)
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
		actor.position=(Vector2(3000,1100+actor.spawn_index*400) if actor.team==1 else STATIONS[0])*float(Session.city.get("battleScale",1.0))
		actor.initial_position=actor.position
		actor.set_deployment_pending(false);actor.restore();actor.invulnerable=0
		actor.facing=PI if actor.team==1 else 0
	world.camera.position=world.player.position
	world.spatial.rebuild(world.actors)
	set_enemies_active(false)
func set_open(value:bool):
	visible=value
	if value: refresh_targets()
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
		actor.arsenal.clear_pending();actor.arsenal.combo=-1;actor.arsenal.charge=0;actor.arsenal.secondary_charge=0
		actor.arsenal.special_stage.clear();actor.tackle_remaining=0
		actor.visual.attack_clip="";actor.visual.state_clip="";actor.visual.moving=false;actor.visual.boosting=false
	world.ai.memory.clear()
	if status!=null:status.text="敌人活动" if value else "敌人已停止移动和攻击"
func switch_player(config:Dictionary,draft:Dictionary={}):
	if config.is_empty():return
	var position=world.player.position
	world.melee_system.clashes.clear()
	for actor in world.actors:actor.clash.clear()
	if world.player.cargo != null: world.player.cargo.detach()
	world.player.configure(config,draft);world.player.position=position
	_place_on_floor(world.player)
	world.player.set_deployment_pending(false);world.player.invulnerable=0
	screen.deploying=false;screen.deployment.hide();screen.spectating=false;world.camera_target=null
	screen.hud.get_node("SystemStatus").actor=world.player
	world.spatial.rebuild(world.actors)
	refresh_targets(world.player)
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
	actor.position=STATIONS[index]*float(Session.city.get("battleScale",1.0))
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
	actor.state_kernel.complete_system_repair()
	actor.visual.shield_visible=actor.shield_hp>0;actor.visual.pose_valid=false
	refresh_targets(actor)
	status.text="耐久和盾牌已补满"
func refill_ammo():
	var actor=world.player
	actor.arsenal.reset();actor.reload_remaining=0;actor.reload_slot=-1;actor.cooldown=0
	actor.visual.attack_clip="";actor.visual.state_clip="";actor.visual.pose_valid=false
	status.text="弹匣、备弹已补满，武器过热已清除"
func _picked_unit():
	if target_picker.selected < 0: return null
	return target_picker.get_item_metadata(target_picker.selected)

func refresh_targets(preferred=null):
	if preferred == null: preferred = _picked_unit()
	target_picker.clear()
	for actor in world.actors:
		if actor.hp <= 0 or actor.awaiting_deployment: continue
		var side := tr("玩家") if actor==world.player else (tr("友军") if actor.team==world.player.team else tr("敌军"))
		target_picker.add_item("%s #%02d  %s" % [side,actor.actor_id,tr(str(actor.model.unit.name))])
		var index := target_picker.item_count-1
		target_picker.set_item_metadata(index,actor)
		if actor==preferred: target_picker.select(index)
	_show_health(target_picker.selected)

func _show_health(_index:int):
	var actor = _picked_unit()
	current_hp.editable = is_instance_valid(actor)
	if not current_hp.editable: return
	current_hp.max_value = actor.attributes.hp
	current_hp.value = ceilf(actor.hp)
	current_hp.suffix = "/ %d" % actor.attributes.hp

func apply_health():
	var actor = _picked_unit()
	if not is_instance_valid(actor) or actor.hp<=0 or actor.awaiting_deployment: return
	actor.hp = clampf(current_hp.value,1,actor.attributes.hp)
	actor.invulnerable = 0
	_show_health(target_picker.selected)

func _remove_destroyed_targets():
	# The spatial grid indexes actors by roster index. Compact only on a full
	# practice reset, after projectiles, commands and active contacts are cleared.
	var previous_count:int = world.actors.size()
	var remap := {}
	var stats := {}
	var survivors: Array[WarCombatActor] = []
	for actor in world.actors:
		if actor!=world.player and actor.parked_by<0 and actor.hp<=0:
			actor.queue_free()
			continue
		remap[actor.actor_id] = survivors.size()
		survivors.append(actor)
	if survivors.size()==previous_count: return
	world.actors.assign(survivors)
	for actor in world.actors:
		var id:int = actor.actor_id
		actor.actor_id = remap[id]
		if world.match_stats.has(id):
			stats[actor.actor_id] = world.match_stats[id]
			stats[actor.actor_id].id = actor.actor_id
	world.match_stats = stats
	# In practice only the player dismounts. Parked hulls are separate actor
	# entries and their IDs may shift when an earlier target was removed.
	for table in [world.pilots.abandoned,world.pilots.outstanding]:
		var previous:Dictionary = table.duplicate()
		table.clear()
		for old in previous:
			if remap.has(old): table[remap[old]] = previous[old]
	for driver in world.pilots.captured:
		world.pilots.captured[driver] = remap[world.pilots.captured[driver]]
	world.radar.contacts.clear()
	world.radar.teams.clear()
	world.radar.last_scan = -INF
	world.supply_idle.clear()
	world.last_confirm.clear()
	world.damage_contributors.clear()
	world.hq_contributions.clear()

func place_crate() -> void:
	if WarBattleWorld.physics_locked():
		await get_tree().physics_frame
		if not is_inside_tree() or not visible: return
	if world.player.cargo != null:
		status.text=tr("请先放下手中的物品")
	elif world.strategic.spawn_crate():
		set_open(false)
	else:
		status.text=tr("请避开建筑")

func equip_throws() -> void:
	if not world.strategic.training: return
	var actor: WarCombatActor = world.player
	var model := actor.model.duplicate(true)
	var armory = preload("res://scripts/core/shared_armory.gd")
	var grenade = preload("res://scripts/core/unit_resources.gd").resolve({"$resource":"res://data/library/weapons/Common_Grenade_A/weapon.json"})
	model.main_slots = []
	for source in [grenade,armory.weapons.Common_AmmoPack,armory.weapons.Common_LandMine]:
		var index: int = model.weapons.find_custom(func(w):return w.id==source.id)
		if index < 0:
			index = model.weapons.size()
			model.weapons.append(armory.weapon(source))
		model.main_slots.append(index)
	# This is an in-memory range loadout, never a change to the hangar or catalog.
	if actor.cargo != null: actor.cargo.detach()
	actor.model = model
	actor.weapon_ids = model.weapons.map(func(w):return w.id)
	actor.slot = model.main_slots[0]
	actor.arsenal.reset()
	actor.visual.model = model
	actor.visual.weapon_slot = actor.slot
	actor.visual.build_model()
	set_open(false)

func place_field(kind: String) -> void:
	if WarBattleWorld.physics_locked():
		await get_tree().physics_frame
		if not is_inside_tree() or not visible: return
	if not world.is_authority or not world.strategic.training or world.player.hp <= 0: return
	var point: Vector2 = world.strategic.freight_position(world.player)
	if not point.is_finite():
		status.text=tr("请避开建筑")
		return
	var fields = world.projectile_system.modules.fields
	if kind == "mine":
		var source = null
		for other in world.actors:
			if other.team != world.player.team:
				source = other
				break
		if source == null:
			status.text=tr("请先生成敌军")
			return
		var mine = preload("res://scripts/core/unit_resources.gd").resolve({"$resource":"res://data/library/weapons/Common_MineLauncher_Continuous_Front_Space_YMS_15/weapon.json"})
		fields.spawn(source,mine,point,mine.delivery,true)
	elif kind == "ammo_pack":
		var spec := {"kind":"ammo_pack"}
		spec.merge(preload("res://scripts/core/weapon_modules.gd").DEFAULTS.ammo_pack)
		fields.spawn(world.player,{"id":"training_ammo_pack"},point,spec,true)
	set_open(false)

func reset_units():
	world.engineering.reset()
	if world.strategic != null: world.strategic.reset()
	world.melee_system.clashes.clear();world.commands.clear()
	world.part_debris.clear()
	for array in [world.projectile_system.active,world.projectile_system.trails,world.projectile_system.flames,world.projectile_system.tethers]:array.clear()
	world.projectile_system.modules.restore([])
	if world.ground_defense != null:
		world.ground_defense.rounds.clear()
		world.ground_defense.intercept_streaks.clear()
	screen.lock_target = null
	_remove_destroyed_targets()
	for actor in world.actors:
		if actor.parked_by>=0 and actor.hp<=0: continue
		actor.restore();actor.set_deployment_pending(false);actor.invulnerable=0
		_place_on_floor(actor)
	screen.deploying=false;screen.deployment.hide();screen.spectating=false;world.camera_target=null
	world.ai.memory.clear();world.spatial.rebuild(world.actors)
	refresh_targets()
	status.text="已重置所有单位状态"
func spawn_enemy(config:Dictionary,location:int,percent:=100.0):
	return spawn_unit(config,location,1-world.player.team,percent)

func spawn_ally(config:Dictionary,location:int,percent:=100.0):
	return spawn_unit(config,location,world.player.team,percent)

func spawn_unit(config:Dictionary,location:int,team:int,percent:float):
	if config.is_empty():return null
	var point=Vector2(3000,1500) if location==0 else Vector2(3800,1500) if location==1 else Vector2(1000,1500)
	if location>=3 and location<8:point=STATIONS[location-2]
	point *= float(Session.city.get("battleScale",1.0))
	var offset := (spawn_serial+1)%5-2
	if location==8:
		point = Vector2.INF
		# Prefer a repairable distance, then fan out to avoid stacking targets.
		for step in [0,1,-1,2,-2,3,-3,4]:
			var heading:float = world.player.facing + step*PI/4
			var desired:Vector2 = world.player.position+Vector2.from_angle(heading)*145.0
			var cell:Vector2 = world.city.grid.get_point_position(world.city.open_cell(desired))
			if world.actors.any(func(other):return other.hp>0 and other.position.distance_squared_to(cell)<92*92): continue
			point = cell
			break
		if not point.is_finite():
			status.text=tr("附近没有可用空间")
			return null
	elif location==6:
		point+=Vector2(0,offset*100)
	else:
		point+=Vector2(offset*120,0) if location>=3 else Vector2(0,offset*140)
	var actor=world.Actor.new();actor.team=team;actor.actor_id=world.actors.size();actor.spawn_index=spawn_serial;spawn_serial+=1
	actor.config=config;actor.position=world.city.grid.get_point_position(world.city.open_cell(point));actor.facing=PI if team==1 else 0.0
	world.add_child(actor);world.actors.append(actor)
	_place_on_floor(actor)
	actor.fired.connect(world._fire);actor.destroyed.connect(world._destroyed);actor.feedback.connect(world._feedback)
	actor.destroyed.connect(screen._kill_feed);actor.set_deployment_pending(false);actor.invulnerable=0
	world.spatial.rebuild(world.actors)
	actor.hp = clampf(roundf(actor.attributes.hp*percent/100.0),1,actor.attributes.hp)
	refresh_targets(actor)
	status.text=tr("生成友军" if team==world.player.team else "生成敌军")+" · "+tr(str(actor.model.unit.name))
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
