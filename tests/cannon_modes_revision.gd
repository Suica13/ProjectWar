extends SceneTree
const Modes = preload("res://scripts/core/cannon_modes.gd")
var failures := 0
func _initialize(): call_deferred("run")
func check(ok:bool,label:String):
	if not ok:
		failures+=1
		print("FAIL ",label)

func run():
	var binding = preload("res://scripts/core/battle_bindings.gd")
	var legacy = binding.DEFAULTS.duplicate()
	for i in range(6,11): legacy.erase("slot"+str(i))
	legacy.guard=KEY_6
	var migrated:Dictionary = binding.load_keys(legacy)
	check(migrated.guard==KEY_6 and migrated.slot6==KEY_7,"keep custom sixth key")
	check(migrated.slot7==KEY_8 and migrated.slot8==KEY_9 and migrated.slot9==KEY_0 and migrated.slot10 not in [KEY_6,KEY_7,KEY_8,KEY_9,KEY_0],"new slots avoid existing keys")
	legacy.guard=KEY_X
	legacy.erase("secondary_mode")
	migrated=binding.load_keys(legacy)
	check(migrated.guard==KEY_X and migrated.secondary_mode!=KEY_X,"old custom X retained")
	var session = root.get_node("Session")
	preload("res://scripts/training/training_session.gd").prepare()
	var screen = load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	screen.set_physics_process(false)
	screen.set_process(false)
	var w = screen.world
	w.set_physics_process(false)
	w.suspended = false
	w.ai_enabled = false
	screen.deploying = false
	screen.deployment.hide()
	screen.intro_remaining = 0
	screen.touch_mode = false
	screen.training_panel.hide()
	screen.training_panel.switch_player(session.default_config("RGM_79"))
	var full = w.player
	full.set_deployment_pending(false)
	full.entry_remaining=0
	full.model=full.model.duplicate()
	full.model.main_slots=[0,1,2,3,4]
	full.model.secondary_slots=[5,6,7,8,9]
	full.secondary_slot=5
	full.arsenal.reset()
	var shortcut=InputEventKey.new()
	shortcut.pressed=true
	shortcut.keycode=KEY_0
	screen._input(shortcut)
	check(screen.requested_secondary_slot==9,"0 selects fifth secondary with five main weapons")
	screen.requested_secondary_slot=-1
	for source in ["touch","pad"]:
		var wheel=screen.weapon_wheel
		wheel._begin(true,source,0)
		wheel._show_choices()
		wheel.point(Vector2.UP.rotated(TAU*4.0/5.0),0.35)
		wheel.finish()
		check(screen.requested_secondary_slot==9,source+" wheel fifth secondary")
		screen.requested_secondary_slot=-1
	for i in 5:
		full.arsenal.cycle_secondary()
		check(full.secondary_slot==5+((i+1)%5),"cycle secondary "+str(i))
	screen.training_panel.switch_player(session.default_config("RX_78_3","kit_2"))
	var pilot = w.player
	pilot.set_deployment_pending(false)
	pilot.entry_remaining = 0
	var saber = pilot.model.main_slots[2]
	var input = InputEventKey.new()
	input.pressed = true
	input.keycode = KEY_3
	screen._input(input)
	check(screen.requested_slot==saber and Modes.current(pilot.weapon_data(saber))==-1,"3 selects standalone saber without mode badge")
	pilot.arsenal.switch_to(saber)
	screen.requested_slot = -1
	var switches := []
	pilot.feedback.connect(func(_actor,event,_details):
		if event in ["switchMelee","switchRanged"]: switches.append(event))
	screen._input(input)
	check(switches.is_empty() and pilot.arsenal.plans[saber].charge==2,"repress 3 keeps charge without a switch sound")
	screen.requested_slot = -1
	pilot.arsenal.weapon_ready[saber] = 0
	pilot.arsenal.switch_remaining = 0
	pilot.order_fire = true
	pilot.arsenal.step(0.016)
	check(pilot.arsenal.charge_slot==saber and not pilot.arsenal.melee_active(),"attack starts charging")
	pilot.order_fire = false
	pilot.arsenal.step(0.016)
	check(pilot.arsenal.current_stage().get("clip")=="Common_Dash_Saber_Spin","tap releases the spin")
	pilot.arsenal.reset()
	pilot.slot = pilot.model.main_slots[1]
	pilot.secondary_slot = saber
	input.keycode = KEY_X
	screen._input(input)
	pilot.order_secondary = true
	pilot.arsenal.step(0.016)
	check(switches.is_empty() and pilot.arsenal.secondary_charge_slot==saber and pilot.visual.weapon_slot==saber,"X cannot disarm standalone charge")
	pilot.order_secondary = false
	screen.training_panel.switch_player(session.default_config("RX_77_2","kit_2"))
	var a = w.player
	var other = w.actors[1]
	var system = w.projectile_system
	var eng = w.engineering
	a.set_deployment_pending(false)
	a.entry_remaining=0
	a.position=Vector2(2100,1500)
	a.facing=0
	a.visual.rotation=0
	a.order_target=a.position+Vector2(320,0)
	w.camera.position=a.position
	var slot:int=a.weapon_ids.find("Common_DoubleCannon")
	var mortar:int=a.weapon_ids.find("Common_MortarDouble")
	var keys:Array=a.model.main_slots+a.model.secondary_slots
	a.secondary_slot=slot
	a.arsenal.switch_remaining=0
	a.arsenal.weapon_ready[slot]=0
	var card=load("res://scenes/battle/components/weapon_card.tscn").instantiate()
	screen.add_child(card)
	card.hide()
	card.update_weapon(a,slot,0)
	check(card.badge.mode==Modes.ARC,"shoulder defaults to indirect")
	var old:int=a.ammo[slot]
	switches.clear()
	var cue = w.weapon_event_sound(a,"switchRanged",{})
	check(cue != null and ResourceLoader.exists(cue.file),"ranged switch audio is available")
	var key=InputEventKey.new()
	key.pressed=true
	key.keycode=KEY_X
	screen._input(key)
	check(Modes.current(a.weapon_data(slot))==Modes.DIRECT and a.secondary_slot==slot and not screen.requested_cycle_secondary,"X toggles secondary only")
	key.echo=true
	screen._input(key)
	check(Modes.current(a.weapon_data(slot))==Modes.DIRECT,"X repeat ignored")
	check(switches==["switchRanged"],"one switch sound per secondary mode change")
	key.echo=false
	screen._input(key)
	check(Modes.current(a.weapon_data(slot))==Modes.ARC and a.ammo[slot]==old,"X returns to original mode")
	screen._process(0.05)
	screen._update_instruments(0.05)
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://Tester/EditorCheck"))
		root.get_texture().get_image().save_png("res://Tester/EditorCheck/secondary_arc.png")
	key.keycode=KEY_C
	screen._input(key)
	key.pressed=false
	screen._input(key)
	check(screen.requested_cycle_secondary and Modes.current(a.weapon_data(slot))==Modes.ARC,"C cycles weapons without toggling")
	screen.requested_cycle_secondary=false
	key.pressed=true
	key.keycode=KEY_1+keys.find(slot)
	screen._input(key)
	card.update_weapon(a,slot,0)
	check(a.ammo[slot]==old and card.badge.mode==Modes.DIRECT,"same slot key switches without spending ammo")
	key.echo=true
	screen._input(key)
	check(Modes.current(a.weapon_data(slot))==Modes.DIRECT,"held hotkey does not cycle")
	check(switches==["switchRanged","switchRanged","switchRanged"],"slot and X emit exactly one sound per change")
	key.echo=false
	check(a.arsenal.trigger(slot),"direct shot")
	var cd:float=a.arsenal.weapon_ready[slot]
	screen._input(key)
	check(cd==a.arsenal.weapon_ready[slot] and Modes.current(a.weapon_data(slot))==Modes.ARC,"toggle preserves cooldown")
	a.arsenal.step(0.36)
	check(system.active.size()==2 and system.active.all(func(p):return not p.ground and p.remaining>350),"both queued barrels remain direct")
	check(a.ammo[slot]==old-2,"one round per scheduled shot")
	system.active.clear()
	a.arsenal.weapon_ready[slot]=0
	a.arsenal.channel_remaining=0
	check(a.arsenal.trigger(slot),"indirect shot")
	a.arsenal.step(0.36)
	check(system.active.size()==2 and system.active.all(func(p):return p.ground and p.destination.distance_to(a.order_target)<70),"both indirect shots land near cursor")
	system.active.clear()
	var changed:=0
	for id in DirAccess.get_directories_at("res://data/library/weapons"):
		var file:="res://data/library/weapons/%s/weapon.json"%id
		if not FileAccess.file_exists(file):continue
		var original:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(file))
		if Modes.supports(original):
			var copy=original.duplicate(true)
			var second=Modes.switch(original,original)
			check(Modes.current(second)!=Modes.current(original) and Modes.switch(second,original)==copy and original==copy,"mode isolation "+id)
			changed+=1
	check(changed>20 and not Modes.supports(a.weapon_data(mortar)),"cannon family only")
	var point:Vector2=a.position+Vector2(450,0)
	var tower_id:=str(eng.FIRST_ID+1)
	eng.spawn_site(tower_id,"aa_a",1-a.team,point)
	var b:Dictionary=eng.sites[tower_id]
	var defense=w.ground_defense
	var tower:Dictionary=defense.interceptors.back()
	var shell:Dictionary=a.weapon_data(mortar).duplicate(true)
	shell.runtime_ground_target=point
	shell.mortar.radius=0
	var origin:Vector2=point-Vector2(1000,0)
	w.elapsed=2
	await physics_frame
	check(eng.hostile_coverage().is_empty(),"unfinished hidden")
	b.hp=b.max_hp
	eng.commission(b)
	w.elapsed+=2
	check(eng.hostile_coverage().size()==1,"spotted by line of sight")
	w.strategic.field=point
	w.strategic.remaining=1
	check(eng.hostile_coverage().is_empty(),"jamming hides coverage")
	w.strategic.remaining=0
	var state=eng.snapshot()
	check(state.sites[0].size()==7 and state.sites[0][6]==0,"replicated spotting")
	for unit in w.actors:
		if unit.team==a.team: unit.position=point+Vector2(4500,0)
	w.elapsed+=1.2
	check(eng.hostile_coverage().size()==1,"remember after losing sight")
	w.elapsed+=3.2
	check(eng.hostile_coverage().is_empty(),"contact expires")
	a.position=origin
	w.spatial.rebuild(w.actors)
	other.team=b.owner
	system.fire(other,origin,Vector2.RIGHT,shell)
	system.step(system.active[0].flight*0.45)
	check(system.active.size()==1 and tower.wait==0,"friendly mortar passes")
	system.active.clear()
	system.fire(a,origin,Vector2.RIGHT,shell)
	var duration:float=system.active[0].flight
	system.step(duration*0.1)
	check(system.active.size()==1,"out of range")
	system.step(duration*0.25)
	check(system.active.is_empty() and tower.wait>0 and b.hp==b.max_hp,"intercept prevents landing")
	check(not defense.intercept_streaks.is_empty(),"interceptor feedback")
	w.suspended=false
	eng.reset()
	check(defense.interceptors.is_empty(),"interceptor removed")
	print("CANNON MODES ",changed," weapons, failures=",failures)
	quit(1 if failures else 0)
