extends SceneTree
var checks=0
var failures=0
func check(value,label):
	checks+=1
	if not value:failures+=1;push_error(label)
func _initialize():call_deferred("run")
func run():
	create_timer(120).timeout.connect(func():quit(99))
	var session=root.get_node("Session")
	preload("res://scripts/training/training_session.gd").prepare()
	var screen=load("res://scenes/battle/battle_screen.tscn").instantiate();root.add_child(screen)
	var world=screen.world;var panel=screen.training_panel
	screen.set_physics_process(false);world.set_physics_process(false)
	check(session.city.width==6000 and session.city.height==3750,"expanded training range")
	check(session.city.bases.size()==2 and world.city.buildings.values().filter(func(b):return b.headquarters).size()==2,"one HQ per team")
	check(world.actors.size()==4 and not world.ai_enabled,"three stationary targets")
	check(not screen.deploying and not world.suspended,"direct training deployment")
	var positions=world.actors.map(func(a):return a.position)
	for i in range(60):world._physics_process(1.0/60)
	check(world.actors.all(func(a):return a.is_player or a.position.is_equal_approx(positions[a.actor_id])),"targets remain stationary")
	var key=InputEventKey.new();key.keycode=KEY_O;key.pressed=true;screen._input(key)
	check(panel.visible and world.suspended,"O opens and pauses input")
	screen._input(key);check(not panel.visible and not world.suspended,"O closes and resumes")
	panel.set_enemies_active(true);check(world.ai_enabled,"AI enabled")
	var enemy=world.actors[1];enemy.order_move=Vector2.ONE;enemy.order_fire=true;enemy.order_secondary=true;enemy.velocity=Vector2.ONE*200
	panel.set_enemies_active(false)
	check(not world.ai_enabled and enemy.order_move.is_zero_approx() and not enemy.order_fire and enemy.velocity.is_zero_approx(),"disable clears pending enemy actions")
	var config=session.default_config("RGM_79")
	panel.switch_player(config)
	check(world.player.config.unit=="RGM_79","switch player unit")
	var actor=world.player
	actor.ammo.fill(0);actor.arsenal.reserves.fill(0);actor.arsenal.heats.fill(100);actor.hp=1
	panel.refill_ammo()
	check(actor.arsenal.reserves[actor.slot]==actor.arsenal.reserve_capacity(actor.slot) and actor.arsenal.heats.all(func(v):return v==0),"refill reserves and heat")
	check(actor.hp==1,"ammo refill does not restore health")
	actor.shield_hp=0;actor.visual.shield_visible=false;panel.heal_player()
	check(actor.hp==actor.attributes.hp and actor.shield_hp==actor.attributes.shield and actor.visual.shield_visible==(actor.attributes.shield>0),"heal restores health and shield visuals")
	actor.stun_remaining=9;actor.burn_remaining=8;actor.boost_heat=90;actor.broken_parts["rightArm"]=true
	panel.reset_units()
	check(actor.hp==actor.attributes.hp and actor.stun_remaining==0 and actor.burn_remaining==0 and actor.boost_heat==0 and actor.broken_parts.is_empty(),"reset health and combat states")
	for location in range(3):
		var spawned=panel.spawn_enemy(config,location)
		var expected=Vector2(3000,1500) if location==0 else Vector2(3800,1500) if location==1 else Vector2(1000,1500)
		check(spawned.team==1 and spawned.position.distance_to(expected*session.city.battleScale)<500,"spawn location "+str(location))
	var ally=panel.spawn_ally(config,8,50)
	check(ally.team==actor.team and ally.hp==roundf(ally.attributes.hp*0.5),"spawn friendly at half durability")
	panel.current_hp.value=1200
	panel.apply_health()
	check(ally.hp==1200,"adjust selected friendly durability")
	var dead=world.actors[2]
	dead.hp=0
	var count=world.actors.size()
	panel.reset_units()
	check(world.actors.size()==count-1 and dead not in world.actors and dead.is_queued_for_deletion(),"destroyed target removed on reset")
	check(world.actors[ally.actor_id]==ally and ally.hp==ally.attributes.hp and dead not in world.spatial.living,"survivors restored with dense spatial IDs")
	var more=panel.spawn_enemy(config,8,75)
	check(more!=null and more.position.distance_to(ally.position)>=92,"repeated front spawns do not stack")
	for i in 3:world._physics_process(1.0/60)
	check(world.radar.scan(world).size()==world.actors.size(),"radar and physics survive reset and spawn")
	panel.force_tackle=true;actor.restore();enemy.restore();actor.invulnerable=0;enemy.invulnerable=0
	actor.position=Vector2(2000,1500);enemy.position=Vector2(2040,1500);actor.facing=0
	world.spatial.rebuild(world.actors)
	check(world.melee_system.try_tackle(actor),"debug tackle starts")
	world.melee_system.step_tackles(actor)
	check(not actor.arsenal.special_stage.is_empty() and enemy.stun_remaining>0,"tackle forces suppression on idle target")
	panel.reset_units();panel.set_open(true);panel.play_entry()
	check(actor.entry_remaining>0 and not panel.visible and not world.suspended,"one-shot entry begins and resumes")
	actor.tick(actor.Entry.DROP+0.1)
	check(actor.entry_remaining==0,"entry finishes once")
	world.finish_match();check(not world.ended,"training does not end on victory")
	panel.set_open(true);panel.open_editor()
	var editor=panel.editor
	while not editor.session.ready_catalog:await process_frame
	editor.session.load_unit("RGM_79")
	for uid in ["RX_78NT_1","MS_06FZ","RGM_79"]:
		editor.session.load_unit(uid)
		for i in editor.session.documents[uid].variants.size():
			editor.session.kit_index=i
			var raw=editor.session.variant().unit
			var base=raw.defenses.duplicate(true)
			var attack=raw.attackBonuses.duplicate(true)
			var standard=session.model({"unit":uid,"kit":editor.session.variant().id}).unit
			var preview=editor.session.preview_model().unit
			check(preview.defenses==standard.defenses and preview.attackBonuses==standard.attackBonuses,uid+" training preview matches deployed kit "+str(i))
			check(preview.attackBonuses==attack and preview.defenses==base and raw.defenses==base and raw.attackBonuses==attack,"unit attributes pass through unchanged")
	editor.session.load_unit("RGM_79")
	var raw_gm=editor.session.variant().unit
	check(raw_gm.defenses.beam.percent==12.5 and raw_gm.defenses.dp.percent==15 and raw_gm.attackBonuses.shell==10,"editor fields contain fixed bonuses including DP")
	raw_gm.defenses.beam.percent=3.5
	raw_gm.attackBonuses.shell=0
	var edited=editor.session.preview_model().unit
	check(edited.defenses.beam.percent==3.5 and edited.attackBonuses.shell==0,"edited stats including zero go directly to battle")
	raw_gm.defenses.beam.percent=12.5
	raw_gm.attackBonuses.shell=10
	var disk_hp=editor.session.variant().unit.stats.hp
	editor.session.variant().unit.stats.hp=45670;editor.session.touch_unit()
	var weapon_id=str(editor.session.preview_model().weapons[editor.session.preview_model().main_slots[1]].id)
	editor.session.change_weapon(weapon_id,["damage"],12345)
	editor.test_training()
	check(world.player.model.weapons.any(func(w):return w.id==weapon_id and w.get("damage",0)==12345),"unsaved weapon stats applied")
	check(world.player.model.unit.defenses.shell.percent==15.0 and world.player.model.unit.defenses.beam.percent==12.5 and world.player.model.unit.attackBonuses.beam==10 and world.player.model.unit.attackBonuses.shell==10,"training spawn gets live balance")
	check(world.player.attributes.hp==45670 and world.player.hp==45670,"unsaved editor stats applied to battle")
	check(not editor.visible and screen.visible and not world.suspended,"editor returns to live training")
	panel.open_editor()
	check(editor.session.variant().unit.stats.hp==45670 and editor.session.pending(),"return to editor retains draft")
	editor.session.variant().unit.stats.hp=disk_hp
	editor.test_training()
	panel.switch_player(session.default_config("MS_06F"));panel.open_editor()
	check(editor.session.current_unit=="MS_06F" and editor.session.documents.has("RGM_79"),"editing follows switched unit and preserves previous draft")
	editor.test_training()
	screen.queue_free();await process_frame
	# Start from the independent developer scene and restore its previous session.
	session.create_room();var old_map=session.city.id
	var standalone=load("res://scenes/developer/developer.tscn").instantiate();root.add_child(standalone)
	while not standalone.session.ready_catalog:await process_frame
	standalone.test_training()
	check(is_instance_valid(standalone.training_screen) and not standalone.visible,"developer launches training")
	standalone.training_screen._return_to_room();await process_frame
	check(standalone.visible and session.city.id==old_map and not session.room.get("training",false),"training exit restores editor session")
	standalone.queue_free();await process_frame
	print("TRAINING checks=",checks," failures=",failures)
	quit(1 if failures else 0)
