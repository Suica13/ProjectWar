extends SceneTree
var failures := 0
func _initialize(): call_deferred("run")
func check(ok: bool, title: String):
 print("PASS: " if ok else "FAIL: ", title)
 if not ok: failures += 1
func run():
 var session = root.get_node("Session")
 session.reset_formation(); session.create_room(); session.room.team_size = 3; session.room.enemies = 1; session.select_map("NEWCITY_01")
 var screen = load("res://scenes/battle/battle_screen.tscn").instantiate(); root.add_child(screen)
 screen.set_process(false); screen.set_physics_process(false)
 var w = screen.world; w.set_physics_process(false); w.ai_enabled = false
 screen.selection_remaining = 0; screen._deploy(); screen.intro_remaining = 0; w.suspended = false
 var a = w.player
 for side in [0,1]:
  var times: Array = []
  for destination in w.control_points:
   var owner = destination.owner
   destination.owner = side
   var route:Dictionary=w.reinforcement_route(side,destination)
   times.append(route.duration)
   var valid_landing:=true
   for serial in 7:
    var pos:Vector2=w.reinforcement_landing(serial,route)
    var depth:float=(pos-route.target).dot(route.target.direction_to(route.origin))
    if depth < 2*(route.radius+96)-w.city.grid.cell_size.length()*0.5 or w.city.grid.is_point_solid(w.city.cell_for(pos)):
     valid_landing=false
   check(valid_landing,"clear HQ-side landings for side %d at %s"%[side,destination.id])
   destination.owner = owner
  check(times == [5.0,5.0,5.0,5.0,5.0],"all owned points take five seconds on side %d"%side)
 var point = w.control_points[0]; point.owner = a.team
 var source: String = w.reinforcement_route(a.team,point).source
 var hq: Dictionary = w.city.buildings["hq-"+source]
 var saved_hp = hq.hp
 hq.hp = 0
 check(w.reinforcement_route(a.team,point).source != source,"a destroyed HQ cannot dispatch a transport")
 hq.hp = saved_hp
 screen._open_deployment(false); screen._refresh_spawns()
 var point_index: int = screen.spawn_choices.find(point)
 check(point_index >= 0, "owned point becomes selectable during deployment")
 screen.selected_base = point_index; screen.selected_formation = 1; screen.selection_remaining = 0
 var expected: Vector2 = w.deployment_position(a.team, a.spawn_index, point)
 var control=screen.deployment.find_child("Map",true,false)
 screen._update_deployment()
 var confirm:Button=screen.deployment.find_child("Confirm",true,false)
 var workspace=screen.deployment.get_node("Column/Workspace")
 check(workspace.has_node("Left/ChatPanel") and workspace.has_node("Right/Faction"),"chat left and faction units right")
 check("5.0" in confirm.text and not confirm.disabled,"sortie button previews five-second trip")
 control.zoom=2;control.pan=Vector2(50,-120)
 screen._deploy()
 check(screen.deploying and w.reinforcements.has(a.actor_id),"captured point starts a transport")
 var flight:Dictionary=w.reinforcements[a.actor_id]
 check(confirm.disabled and "运输中" in confirm.text,"transport locks sortie button and displays ETA")
 check(control.zoom==1 and control.pan==Vector2.ZERO,"transport restores full route visibility")
 check(control.selection_locked and control.transport_route.has("start"),"deployment map locks in flight")
 w.elapsed=flight.start+flight.duration*0.5
 screen._update_deployment()
 screen._select_deployment(0);screen._deploy()
 check("2.5" in confirm.text and screen.deployment.find_child("Legend",true,false) == null,"button counts down without a map legend")
 check(is_equal_approx(control.transport_progress,0.5) and screen.selected_base==point_index and w.reinforcements.size()==1,"halfway flight cannot be redirected or restarted")
 point.owner=1-a.team
 w.elapsed=flight.start+flight.duration-0.01;w._step_reinforcements()
 check(screen.deploying,"no early deployment")
 w.elapsed+=0.02;w._step_reinforcements()
 check(not screen.deploying and a.position == expected and a.entry_remaining>0,"point loss in flight preserves landing and drop")
 check((a.position-flight.target).dot(flight.target.direction_to(flight.origin))>=2*(point.radius+96)-w.city.grid.cell_size.length()*0.5,"double the original centre distance on the HQ side")
 point.owner=a.team
 var bot = w.actors[1]
 check(w.ai_respawn_position(bot) == w.deployment_position(bot.team, bot.spawn_index, point), "AI prefers owned point")
 w.base_threat_until[bot.team] = w.elapsed + 15
 var bases: Array = session.city.bases.filter(func(base):return int(base.owner)==bot.team)
 var base_positions: Array = []
 for i in range(bases.size()): base_positions.append(w.spawn_position(bot.team,bot.spawn_index,i))
 check(w.ai_respawn_position(bot) in base_positions, "AI returns to main base while threatened")
 w.base_threat_until.clear(); point.owner = -1
 check(w.ai_respawn_position(bot) in base_positions, "AI without owned point uses a main base")
 screen._open_deployment(false); screen._refresh_spawns()
 point.owner = a.team; screen._update_deployment()
 check(point in screen.spawn_choices, "point captured after death appears without reopening deployment")
 point.owner = 1-a.team; screen._update_deployment()
 check(point not in screen.spawn_choices, "lost point immediately removed from deployment choices")
 a.entry_remaining = 0; a.invulnerable = 0; a.die(null)
 screen._process(screen.death_black_time()+0.001)
 check(screen.spectating and is_instance_valid(w.camera_target), "spectator camera selected while screen fully black")
 check(screen.death_elapsed < screen.death_transition_duration() and not screen.deployment.visible, "camera selected before fade-out and redeploy gate")
 a.configure(session.default_config("RGM_79")); screen.deploying=false; a.invulnerable=0
 var vulcan: int = a.model.weapons.find_custom(func(weapon):return weapon.get("parameters",{}).get("kind","")=="head_vulcan")
 check(vulcan >= 0,"head vulcan exists")
 a.ammo[vulcan]=1; a.arsenal.reserves[vulcan]=10
 a.arsenal._emit(vulcan,a.weapon_data(vulcan).duplicate(true))
 check(a.ammo[vulcan]==0 and a.arsenal.reloads[vulcan]==1.0,"last vulcan shot starts one-second reload without held trigger")
 a.arsenal.step_timers_script(1.0)
 check(a.ammo[vulcan]==10 and a.arsenal.reserves[vulcan]==0,"reload transfers reserve ammunition")
 a.configure(session.default_config("RX_75R"))
 var mortar: int = a.model.weapons.find_custom(func(weapon):return weapon.has("mortar"))
 screen._open_artillery(mortar)
 var right := InputEventMouseButton.new(); right.button_index=MOUSE_BUTTON_RIGHT; right.pressed=true
 screen._input(right)
 check(not screen.tactical.visible and screen.artillery_slot==-1,"right-click cancels targeting from anywhere")
 screen._open_artillery(mortar)
 a.feedback.emit(a,"daze",{})
 check(not screen.tactical.visible,"stagger closes mortar targeting")
 a.position=Vector2(4000,3000); a.stun_remaining=0; a.entry_remaining=0; a.order_guard=false; a.guarding=false
 a.facing=0
 check(a.arsenal.request_artillery(mortar,Vector2(5200,3000)),"mortar starts")
 a.feedback.emit(a,"stagger",{})
 check(a.arsenal.artillery_slot==-1 and a.arsenal.channel_remaining==0 and a.arsenal.jobs.is_empty(),"stagger immediately cancels entire mortar sequence")
 screen._open_artillery(mortar); a.die(null)
 check(not screen.tactical.visible and screen.artillery_slot==-1,"death clears targeting panel")
 a.configure(session.default_config("EMS_10_1"))
 var sniper: int = a.model.weapons.find_custom(func(weapon):return screen.scope_capable(weapon))
 a.slot=sniper; screen.lock_target=bot; screen.deploying=false; screen.intro_remaining=0; w.suspended=false
 screen._physics_process(0.016)
 check(screen.lock_target==null,"scope-capable weapon clears target lock")
 a.configure(session.default_config("RGM_79")); a.abilities.by_id["emergency_evasion"]={}; a.abilities.runtime_mechanics=true
 a.is_player=false; a.owner_peer=0; a.abilities.last_boost_tap=a.sim_time-0.1; a.order_boost=true; a.abilities.boost_held=false
 a.abilities.step(0.016)
 check(a.abilities.evasion==0,"AI boost input cannot be misread as player double-tap dodge")
 a.is_player=true
 session.city.environment="space"; a.restore(); a.UnitEnvironment.step(a,0.016)
 check(a.collision_mask==1,"space collision includes facilities and excludes units")
 var grenade={"id":"test_grenade","type":"ranged","parameters":{"kind":"grenade"},"tuning":{"range":500,"speed":200,"lifetime":3},"projectile":{"groundTarget":true}}
 w.projectile_system.active.clear(); a.order_target=a.position+Vector2(200,0)
 w.projectile_system.fire(a,a.position,Vector2.RIGHT,grenade)
 var p=w.projectile_system.active.back(); var start:Vector2=p.position
 w.projectile_system.step(0.1)
 check(is_equal_approx(p.position.x-start.x,10),"space grenade drifts forward at doubled space speed")
 p.age=p.flight*0.5
 check(is_equal_approx(p.position.y-w.projectile_system.visual_position(p).y-p.elevation,100.0),"space grenade uses the same arc as its preview")
 w.projectile_system.step(float(p.flight)+0.01)
 check(p.position.is_equal_approx(start+Vector2.RIGHT*200) and p.life>0,"space grenade stays at the selected endpoint until fuse expiry")
 check(root.get_node("LobbyClient").servers[0].address=="101.43.110.226:13450","main server endpoint configured")
 session.city.erase("environment")
 screen.queue_free(); await process_frame; await process_frame
 print("RELEASE 017 failures=",failures); quit(failures)
