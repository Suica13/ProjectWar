extends SceneTree

const ID := "900000009"
var failures := 0
var checks := 0

func check(ok:bool, label:String):
	checks += 1
	if not ok: failures += 1
	print("PASS " if ok else "FAIL ",label)

func _initialize(): call_deferred("run")

func prepare(a, at:Vector2):
	a.set_deployment_pending(false)
	a.entry_remaining = 0
	a.position = at
	a.velocity = Vector2.ZERO
	a.invulnerable = 0
	a.order_move = Vector2.ZERO

func run():
	var session = root.get_node("Session")
	# Neither transport appears in the public unit picker on an exported build.
	var catalog = root.get_node("Catalog")
	catalog.index.erase("FFB_7Bst")
	catalog.index.erase("DodaiYS")
	preload("res://scripts/training/training_session.gd").prepare()
	var screen = load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	screen.set_process(false)
	screen.set_physics_process(false)
	var w = screen.world
	w.set_physics_process(false)
	w.ai_enabled = false
	w.suspended = false
	screen.deploying = false
	screen.deployment.hide()
	screen.intro_remaining = 0
	screen.training_panel.hide()
	screen.touch_mode = false
	var a = w.player
	var ally = w.actors[1]
	var eng = w.engineering
	var s = eng.sfs
	var at := Vector2(2100,1500)
	a.configure(session.default_config("RGM_79T"))
	ally.configure(session.default_config("RGM_79"))
	prepare(a,at)
	prepare(ally,at+Vector2(140,140))
	w.camera.position = at
	var base_speed:float = a.motor.speeds[0]
	check(eng.all_sites.values().all(func(b):return b.kind!="sfs"),"no preset SFS at HQ")
	eng.spawn_site(ID,"sfs",a.team,at+Vector2.RIGHT*140)
	eng.serial=int(ID)+1
	var b = eng.sites[ID]
	check(w.facility_interaction(a)!=ID,"unbuilt beacon disabled")
	b.hp = b.max_hp
	eng.commission(b)
	await physics_frame
	check(w.facility_interaction(ally)!=ID,"enemy denied")
	ally.team=a.team
	screen._update_interaction()
	check(screen.focused_sfs==ID and screen.interaction_prompt.visible and screen.interaction_key.text=="G" and screen.interaction_label.text=="呼叫 SFS","G prompt")
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_A
	pad.pressed = true
	screen._input(pad)
	pad.pressed = false
	screen._input(pad)
	screen._physics_process(0.016)
	check(w.commands[a.actor_id].get("interact",false),"pad interaction tap")
	w.commands.clear()
	root.get_node("Gamepad").reset()
	screen.touch_mode=true
	screen._layout()
	screen._update_interaction()
	var tap := InputEventScreenTouch.new()
	tap.index=2
	tap.position = screen.interaction_prompt.get_global_rect().get_center()
	check(screen.interaction_prompt.is_visible_in_tree(),"touch prompt visible")
	tap.pressed=true
	screen._input(tap)
	check(screen.interact_requested and screen.pilot_touch < 0,"touch call routes to interact")
	screen.interact_requested=false
	screen.touch_mode=false
	screen._layout()
	w._apply_command(a,{"interact":true})
	check(s.calls.has(ID) and not s.request(ally,ID),"one call per beacon")
	w.elapsed+=1.5
	screen._update_interaction()
	check(screen.sfs_progress.visible and is_equal_approx(screen.sfs_progress.value,0.5),"halfway progress")
	await process_frame
	await process_frame
	var text_box:Rect2 = screen.interaction_label.get_global_rect()
	var number_box:Rect2 = screen.interaction_value.get_global_rect()
	var meter:Rect2 = screen.sfs_progress.get_global_rect()
	check(screen.interaction_value.text=="1.5 秒" and not screen.interaction_key.visible and not text_box.intersects(number_box),"separate countdown")
	check(meter.size.y>=5 and meter.position.y>maxf(number_box.end.y,text_box.end.y) and screen.interaction_prompt.get_global_rect().encloses(meter),"meter clears label and stays in panel")
	await physics_frame
	a.position-=Vector2.RIGHT*300
	s.step()
	check(s.calls.is_empty() and s.cooldowns.is_empty(),"leaving range cancels without cooldown")
	a.position=at
	w.interact(a)
	a.take_damage(500,at+Vector2.RIGHT*500,ally)
	check(s.calls.is_empty(),"damage interrupts call")
	w.interact(a)
	w.elapsed+=2.99
	s.step()
	check(a.sfs_unit.is_empty() and s.calls.has(ID),"no early launch")
	w.elapsed+=0.01
	s.step()
	check(a.sfs_unit.get("id")=="FFB_7Bst" and a.get_node_or_null("SfsMount")!=null,"Jet Core Booster attached")
	check(a.get_node("SfsMount").texture.resource_path.ends_with("FFB_7Bst_Body_1.png"),"real Jet Core Booster body")
	screen._update_interaction()
	check(screen.interaction_value.text=="HP 100%" and screen.sfs_progress.value==1.0,"mounted readout identifies SFS durability")
	check(a.UnitEnvironment.airborne(a) and not a.can_emergency_return() and not w.pilots.can_transfer(w,a,false),"flight restrictions")
	check(is_equal_approx(a.motor.speeds[0],420) and a.motor.terrain_mobility()==1,"SFS speed and air aptitude")
	var home:Vector2 = a.position
	a.velocity=Vector2.ZERO
	a.facing=0
	w._apply_command(a,{"move":Vector2.RIGHT,"drive_axes":true})
	for i in 10: a.tick(1.0/60)
	check(a.drive_axes and a.motor.vehicle_type=="aircraft" and a.position.distance_to(home)<0.1 and a.facing>0.1,"steer in place instead of strafing")
	a.facing=0
	for degrees in [-80.0,-6.0,8.0,80.0]:
		var aim := Vector2.from_angle(deg_to_rad(degrees))
		w._apply_command(a,{"move":Vector2.ZERO,"aim":aim,"target":home+aim*700,"drive_axes":true})
		a.tick(1.0/60)
		var yaw:=deg_to_rad(clampf(degrees,-15,15))
		var shot:float=a.arsenal.launch_bearing(a.position,a.weapon_data(),0)
		check(is_zero_approx(a.facing) and is_equal_approx(a.visual.rotation,yaw) and is_equal_approx(shot,yaw),"independent rider and muzzle yaw %s"%degrees)
	var ally_home:Vector2=ally.position
	ally.position=home-Vector2.RIGHT*130
	await physics_frame
	check(a.collision_layer==4 and a.collision_mask==4 and not (ally.collision_mask & a.collision_layer),"SFS has separate collision layer in both directions")
	a.facing=PI
	w._apply_command(a,{"move":Vector2.UP,"drive_axes":true})
	for i in 75: a.tick(1.0/60)
	check(a.elevation>20 and a.collision_mask==4 and a.position.x < ally.position.x-70,"flies through occupied ground position")
	ally.position=ally_home
	a.visual.boosting=true
	a.visual.update_pose(0.016,true)
	check(not a.visual.moving and not a.visual.boosting,"deck rider does not walk or boost")
	a.visual.boosting=false
	check_platform(w,a,3)
	w.training.force_tackle=true
	check(w.melee_system.tackle_grade(a)==0 and not w.melee_system.try_tackle(a),"no MS or trainer tackle on unarmed aircraft")
	w.training.force_tackle=false
	a.abilities.by_id["emergency_evasion"]={}
	check(not a.abilities.has_evasion_control() and not a.abilities.try_evade(),"no lateral MS roll on deck")
	var platform:Dictionary=a.sfs_unit
	a.sfs_unit=platform.merged({"abilities":[{"id":"tackle","level":2}]},true)
	check(w.melee_system.tackle_grade(a)==2,"platform-specific tackle grade")
	a.sfs_unit=platform
	var original:Dictionary=a.arsenal.active_weapons[a.slot]
	check(not a.arsenal.damage_blocked(a.slot),"regular weapon remains available")
	a.arsenal.active_weapons[a.slot]=original.merged({"mortar":{"range":4000}},true)
	screen._open_artillery(a.slot)
	check(a.arsenal.damage_blocked(a.slot) and not screen.artillery_map.visible and not a.arsenal.request_artillery(a.slot,home+Vector2.RIGHT*1200),"mortar blocked at HUD and controller")
	a.arsenal.active_weapons[a.slot]=original
	a.order_move=Vector2.ZERO
	w.elapsed+=9.99
	s.step()
	check(not s.request(ally,ID),"10 seconds from launch")
	w.elapsed+=0.01
	s.step()
	check(s.request(ally,ID),"ready while first rider remains airborne")
	w.elapsed+=3
	s.step()
	check(s.riders.size()==2,"two simultaneous flights")
	var saved_position:Vector2 = a.position
	a.position = b.body.position
	w.interact(a)
	check(not a.sfs_unit.is_empty(),"cannot dismount on a building")
	a.position = saved_position
	eng.remove_site(ID)
	check(s.riders.size()==2 and s.cooldowns.is_empty(),"launched aircraft survive beacon loss")
	w.interact(a)
	check(a.sfs_unit.is_empty() and a.motor.speeds[0]==base_speed and a.collision_mask==3 and a.collision_layer==2 and a.visual.z_index==0 and not a.drive_axes and a.motor.vehicle.is_empty(),"dismount restores original motor and ground layers")
	check(a.abilities.has_evasion_control(),"dismount restores MS evasion")
	s.hit(ally,100000.0)
	check(ally.sfs_unit.is_empty() and s.riders.is_empty(),"destroy platform")
	eng.spawn_site(ID,"sfs",ally.team,at+Vector2.RIGHT*140)
	eng.commission(eng.sites[ID])
	w.interact(ally)
	eng.remove_site(ID)
	check(s.calls.is_empty(),"beacon destruction cancels pending call")
	screen.queue_free()
	await process_frame
	await online()
	print("SFS ",checks," checks, ",failures," failures")
	quit(1 if failures else 0)

func check_platform(w,a,nozzles:int):
	var mount = a.get_node("SfsMount")
	var fx = w.propulsion_fx
	a.presentation_active=true
	a.fog_hidden=false
	a.silhouette=false
	a.visual.visible=true
	mount._process(0)
	check(fx.get_node("SfsJets").z_index>0 and fx.get_node("SfsJets").z_index<mount.z_index and mount.z_index<a.visual.z_index,"ground below aircraft exhaust, deck and rider %s"%a.sfs_unit.id)
	var slot:Vector2 = mount.position + Vector2.from_angle(a.facing)*(-7.5*a.visual.scale.x) + Vector2.UP
	check(mount.visible and slot.is_equal_approx(a.visual.position) and mount.transform.y.normalized().dot(Vector2.from_angle(a.facing)) < -0.999,"MOD SFS01 offset and height %s"%a.sfs_unit.id)
	fx.jet_tick=-1
	fx._process(0)
	check(fx.sfs_jets.visible_instance_count==nozzles and fx.mounts(a).size()==nozzles and fx.exhaust_frame(a).origin.distance_to(mount.global_position)<0.01,"aircraft exhaust at hull frame %s"%a.sfs_unit.id)
	a.fog_hidden=true
	mount._process(0)
	fx.jet_tick=-1
	fx._process(0)
	check(not mount.visible and fx.sfs_jets.visible_instance_count==0,"fog hides transport and jets %s"%a.sfs_unit.id)
	a.fog_hidden=false
	mount._process(0)

func replicate(host, guest, seq:int):
	root.get_node("LobbyClient").peer_id=2
	var snap = host.network.make_snapshot()
	snap.seq=seq
	guest.network.apply_snapshot(host.network.Codec.unpack(host.network.Codec.pack(snap)))

func online():
	var c = root.get_node("LobbyClient")
	var session = root.get_node("Session")
	var cfg = session.default_config("MS_06T")
	var roster = [cfg,cfg,cfg,cfg]
	c.battle={"id":69,"authority":1,"members":[{"id":1,"team":0,"name":"Host","formation":roster},{"id":2,"team":1,"name":"Guest","formation":roster}],"room":{"map":"DENSE_FOREST","duration":180},"capacity":2,"seed":1}
	var net=load("res://scripts/network/online_battle.gd")
	var worlds: Array = []
	for peer in [1,2]:
		c.peer_id=peer
		net.configure_session()
		var w=load("res://scripts/battle_world.gd").new()
		root.add_child(w)
		w.set_physics_process(false)
		w.set_process(false)
		w.network.set_physics_process(false)
		w.network.phase="playing"
		w.suspended=false
		w.ai_enabled=false
		worlds.append(w)
	var host=worlds[0]
	var guest=worlds[1]
	var a=host.actors[1]
	prepare(a,Vector2(4000,3000))
	host.engineering.spawn_site(ID,"sfs",a.team,a.position+Vector2.RIGHT*145)
	host.engineering.serial=int(ID)+1
	host.engineering.commission(host.engineering.sites[ID])
	replicate(host,guest,100)
	var owner=guest.network.owners.capture(guest.player)
	c.peer_id=1
	await process_frame
	host.network._route_packet({"type":"battle_input","peer":2,"data":host.network.Codec.pack({"seq":101,"command":{"interact":true},"owner":owner})})
	await physics_frame
	host._physics_process(0.016)
	replicate(host,guest,101)
	check(guest.engineering.sfs.calls.has(ID),"guest input and timer replicated")
	var before_launch:Dictionary=guest.network.owners.capture(guest.player)
	before_launch.position+=Vector2.DOWN*80
	c.peer_id=1
	host.elapsed+=3.0
	host._physics_process(0.016)
	var after_launch:Vector2=a.position
	host.network.owners.accept(a,before_launch)
	check(a.position.is_equal_approx(after_launch) and host.network.owners.revision(a)!=before_launch.revision,"late ground motion cannot overwrite takeoff")
	replicate(host,guest,102)
	check(a.sfs_unit.get("id")=="DodaiYS" and guest.player.sfs_unit.get("id")=="DodaiYS","Dodai YS on host and guest")
	check(guest.player.get_node("SfsMount").texture.resource_path.ends_with("DodaiYS_Body_1.png"),"real Dodai YS body")
	check(guest.engineering.sfs.cooldowns.has(ID) and is_equal_approx(guest.player.motor.speeds[0],264.0),"guest cooldown and flight speed")
	guest.player.facing=0.0
	guest.player.velocity=Vector2.ZERO
	guest._apply_command(guest.player,{"move":Vector2.DOWN})
	guest.player.tick(0.1)
	check(guest.player.facing>0.0 and guest.player.facing<PI/2 and guest.player.velocity.x>0 and absf(guest.player.velocity.angle()-guest.player.facing)<0.01,"guest stick turns and thrusts along heading")
	check_platform(guest,guest.player,2)
	check(guest.player.elevation>1 and guest.player.collision_mask==4 and guest.player.collision_layer==4,"owner flight prediction")
	host.engineering.remove_site(ID)
	replicate(host,guest,103)
	check(guest.player.collision_layer==4 and guest.player.collision_mask==4 and a.collision_layer==4,"flying contacts survive subsequent snapshots")
	check(not guest.player.sfs_unit.is_empty() and guest.engineering.sites.is_empty(),"guest keeps flight without beacon")
	host.interact(a)
	replicate(host,guest,104)
	check(guest.player.sfs_unit.is_empty() and guest.player.collision_layer==2 and guest.player.collision_mask==3 and guest.player.visual.z_index==0,"dismount replicated")
	host.queue_free()
	guest.queue_free()
	c.battle={}
	c.state="disconnected"
	await process_frame
