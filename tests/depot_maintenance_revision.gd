extends SceneTree

var failures := 0
var checks := 0
const ID := "900000123"

func _initialize():
	call_deferred("run")

func check(ok:bool,label:String):
	checks+=1
	print("PASS " if ok else "FAIL ",label)
	if not ok: failures+=1

func run():
	var session = root.get_node("Session")
	preload("res://scripts/training/training_session.gd").prepare()
	var screen = load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	screen.set_process(false)
	screen.set_physics_process(false)
	var world = screen.world
	world.set_physics_process(false)
	world.ai_enabled = false
	world.suspended = false
	screen.deploying = false
	screen.deployment.hide()
	screen.intro_remaining = 0
	screen.touch_mode = false
	screen.training_panel.hide()
	var a = world.player
	a.configure(session.default_config("RGM_79"))
	a.set_deployment_pending(false)
	a.position = Vector2(2100,1500)
	a.entry_remaining = 0
	a.invulnerable = 0
	a.velocity = Vector2.ZERO
	var eng = world.engineering
	var spec: Array = eng.Plans.STRUCTURES.depot
	var texture: Texture2D = spec[2]
	check(texture.get_size()==spec[3] and eng.Plans.DEPOT_LIGHT.get_size()==texture.get_size(),"native depot scale and aligned LED layer")
	var base = session.city.bases.filter(func(b):return b.owner == a.team)[0]
	var fixed_id := "depot-"+str(base.id)
	var fixed: Dictionary = eng.all_sites[fixed_id]
	check(fixed.online and fixed.hp==200000 and fixed.max_hp==200000,"base station starts commissioned")
	a.position = fixed.body.position + Vector2.UP * 165
	check(world.depot_interaction(a)==fixed_id,"base station offers maintenance")
	world.city.apply_building_health(fixed_id,0)
	check(world.depot_interaction(a).is_empty() and world.city.base_alive(base),"depot loss independent of HQ")
	eng.reset()
	check(fixed.hp==200000 and world.depot_interaction(a)==fixed_id,"training reset restores base depot")
	a.position = Vector2(2100,1500)
	var station:Vector2 = a.position + Vector2.RIGHT * 180
	eng.spawn_site(ID,"depot",a.team,station)
	var depot:Dictionary = eng.sites[ID]
	check(depot.wall.size==Vector2(150,134) and fixed.wall.size==depot.wall.size,"both stations use the service platform as hitbox")
	check(world.depot_interaction(a).is_empty(),"unfinished station excluded")
	depot.hp = depot.max_hp
	eng.commission(depot)
	depot.owner = 1 - a.team
	check(world.depot_interaction(a).is_empty(),"enemy station excluded")
	depot.owner = a.team
	a.broken_parts = {"head":true,"rightArm":true,"backpack":true,"leftLeg":true}
	a.parts.refresh(a)
	a.shield_hp = 0
	a.hp = a.attributes.hp - 6500
	screen._update_interaction()
	check(screen.interaction_prompt.visible and screen.focused_depot == ID and screen.interaction_key.text=="G" and screen.interaction_label.text=="更换备用零件","station prompt")
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_A
	pad.pressed = true
	screen._input(pad)
	check(not screen.interact_requested,"pad waits for release before interacting")
	pad.pressed = false
	screen._input(pad)
	screen._physics_process(0.016)
	var command: Dictionary = world.commands[a.actor_id]
	check(command.get("interact",false) and not command.has("pilot"),"controller tap requests maintenance")
	root.get_node("Gamepad").reset()
	screen.touch_mode = true
	screen._layout()
	screen._update_interaction()
	var touch := InputEventScreenTouch.new()
	touch.index = 2
	touch.position = screen.interact_button.get_global_rect().get_center()
	touch.pressed = true
	screen._input(touch)
	screen._physics_process(0.016)
	command = world.commands[a.actor_id]
	check(command.get("interact",false) and not command.has("pilot") and screen.interact_button.held,"touch button submits G independently")
	touch.pressed = false
	screen._input(touch)
	screen._physics_process(0.016)
	check(not screen.interact_button.held and not world.commands[a.actor_id].has("interact"),"touch release does not repeat")
	touch.position = screen.interaction_prompt.get_global_rect().get_center()
	touch.pressed = true
	screen._input(touch)
	check(screen.interact_requested,"touch prompt requests maintenance")
	screen.interact_requested = false
	screen.touch_mode = false
	var key := InputEventKey.new()
	key.keycode = KEY_G
	key.physical_keycode = KEY_G
	key.pressed = true
	screen._input(key)
	screen._physics_process(0.016)
	check(world.commands.get(a.actor_id,{}).get("interact",false),"keyboard G transmitted")
	world._apply_command(a,world.commands.get(a.actor_id,{}))
	world.commands.clear()
	check(a.repairing_at_depot() and a.emergency_return_remaining==10,"10-second maintenance starts")
	a.visual.update_pose(0.6)
	check(a.visual.attack_clip == "蹲下" and a.visual.current_pose == a.visual.pose_for("QuitPilot",a.visual.attack_time,false),"held crouch uses imported animation")
	var hp_before:float = a.hp
	for i in 40:
		a.tick(0.1)
		world._step_objectives(0.1)
	screen._process(0.01)
	check(a.supplying and a.hp > hp_before and not a.broken_parts.is_empty(),"repair preserves base-like supply")
	check(screen.repair_progress.visible and screen.repair_progress.value>3 and "维修中" in screen.hud.get_node("WarningCutin").text,"progress bar and caption")
	a.take_damage(100,a.position+Vector2.LEFT*100,null)
	check(not a.repairing_at_depot() and not a.broken_parts.is_empty(),"source-less hit interrupts")
	world.interact(a)
	check(a.repairing_at_depot(),"can restart after hit")
	world.city.apply_building_health(ID,0)
	a.tick(0.01)
	check(not a.repairing_at_depot() and not a.broken_parts.is_empty(),"station loss interrupts")
	eng.remove_site(ID)
	eng.spawn_site(ID,"depot",a.team,station)
	eng.commission(eng.sites[ID])
	world.interact(a)
	var before:Vector2 = a.position
	for i in 99: a.tick(0.1)
	check(not a.broken_parts.is_empty() and a.repairing_at_depot(),"no early completion")
	a.tick(0.11)
	check(a.broken_parts.is_empty() and a.shield_hp==a.attributes.shield and not a.parts.boost_pose,"all parts and shield repaired")
	check(a.position.is_equal_approx(before) and not a.awaiting_deployment and a.entry_remaining==0 and a.emergency_return_remaining<0,"no teleport or deployment")
	screen.queue_free()
	await process_frame
	await online()
	print("DEPOT MAINTENANCE ",checks," checks, ",failures," failures")
	quit(failures)

func online():
	var c = root.get_node("LobbyClient")
	var session = root.get_node("Session")
	var cfg = session.default_config("RX_79_BD_1")
	var formation = [cfg,cfg,cfg,cfg]
	c.battle={"id":67,"authority":1,"members":[{"id":1,"team":0,"name":"Host","formation":formation},{"id":2,"team":1,"name":"Owner","formation":formation}],"room":{"map":"DENSE_FOREST","duration":180},"capacity":2,"seed":1}
	c.peer_id=1
	var net=load("res://scripts/network/online_battle.gd")
	net.configure_session()
	var host=load("res://scripts/battle_world.gd").new()
	root.add_child(host)
	host.set_physics_process(false)
	host.network.set_physics_process(false)
	host.network.phase="playing"
	host.suspended=false
	host.ai_enabled=false
	var target=host.actors[1]
	target.set_deployment_pending(false)
	target.entry_remaining=0
	target.invulnerable=0
	target.position=Vector2(4000,3000)
	target.abilities.cooldown=-1.0
	target.broken_parts={"leftArm":true,"rightLeg":true}
	target.shield_hp=0
	target.parts.refresh(target)
	host.engineering.spawn_site(ID,"depot",target.team,target.position+Vector2.RIGHT*180)
	host.engineering.serial = int(ID)+1
	host.engineering.commission(host.engineering.sites[ID])
	var base_id := "depot-"+str(session.city.bases[0].id)
	host.city.apply_building_health(base_id,125000)
	c.peer_id=2
	net.configure_session()
	var guest=load("res://scripts/battle_world.gd").new()
	root.add_child(guest)
	guest.set_physics_process(false)
	guest.set_process(false)
	guest.network.set_physics_process(false)
	var snap=host.network.make_snapshot()
	snap.seq=100
	guest.network.apply_snapshot(host.network.Codec.unpack(host.network.Codec.pack(snap)))
	var a=guest.player
	check(a.abilities.cooldown<0,"owner receives used EXAM status")
	check(guest.engineering.all_sites[base_id].hp==125000 and guest.engineering.sites[ID].max_hp==100000,"guest distinguishes base and field depot HP")
	check(not a.broken_parts.is_empty() and guest.engineering.sites.has(ID),"guest receives broken parts and site")
	var owner=guest.network.owners.capture(a)
	c.peer_id=1
	host.network.receive({"type":"battle_input","peer":2,"data":host.network.Codec.pack({"seq":101,"command":{"interact":true},"owner":owner})})
	host._physics_process(0.016)
	check(target.repairing_at_depot(),"remote interaction accepted by authority")
	c.peer_id=2
	snap=host.network.make_snapshot()
	snap.seq=101
	guest.network.apply_snapshot(host.network.Codec.unpack(host.network.Codec.pack(snap)))
	check(a.repairing_at_depot() and a.visual.attack_clip=="蹲下","owner receives station timer and crouch")
	c.peer_id=1
	target.emergency_return_remaining=0.03
	host._physics_process(0.05)
	host.city.apply_building_health(base_id,0)
	c.peer_id=2
	snap=host.network.make_snapshot()
	snap.seq=102
	guest.network.apply_snapshot(host.network.Codec.unpack(host.network.Codec.pack(snap)))
	check(a.broken_parts.is_empty() and a.shield_hp==a.attributes.shield and not a.repairing_at_depot(),"owner receives restored parts and shield")
	check(a.abilities.cooldown==0.0 and target.abilities.cooldown==0.0,"depot rearms EXAM for host and guest")
	check(guest.engineering.all_sites[base_id].hp==0,"base depot destruction replicated")
	host.queue_free()
	guest.queue_free()
	c.battle={}
	c.state="disconnected"
	await process_frame

