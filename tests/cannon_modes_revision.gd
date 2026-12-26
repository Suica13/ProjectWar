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
	legacy.erase("slot6")
	legacy.guard=KEY_6
	var migrated:Dictionary = binding.load_keys(legacy)
	check(migrated.guard==KEY_6 and migrated.slot6==KEY_7,"keep custom sixth key")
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
	var key=InputEventKey.new()
	key.pressed=true
	key.keycode=KEY_X
	screen._input(key)
	check(Modes.current(a.weapon_data(slot))==Modes.DIRECT and a.secondary_slot==slot and not screen.requested_cycle_secondary,"X toggles secondary only")
	key.echo=true
	screen._input(key)
	check(Modes.current(a.weapon_data(slot))==Modes.DIRECT,"X repeat ignored")
	key.echo=false
	screen._input(key)
	check(Modes.current(a.weapon_data(slot))==Modes.ARC and a.ammo[slot]==old,"X returns to original mode")
	screen._process(0.05)
	screen._update_instruments(0.05)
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
