extends SceneTree
var failures := 0
func _initialize(): call_deferred("run")
func check(ok: bool, title: String):
 print("PASS: " if ok else "FAIL: ", title)
 if not ok: failures += 1
func run():
 var session = root.get_node("Session")
 session.reset_formation(); session.create_room(); session.room.team_size = 3; session.room.enemies = 1
 var screen = load("res://scenes/battle/battle_screen.tscn").instantiate(); root.add_child(screen)
 screen.set_process(false); screen.set_physics_process(false)
 var w = screen.world; w.set_physics_process(false); w.ai_enabled = false
 screen.selection_remaining = 0; screen._deploy(); screen.intro_remaining = 0; w.suspended = false
 var a = w.player
 var point = w.control_points[0]; point.owner = a.team
 screen._open_deployment(false); screen._refresh_spawns()
 var point_index: int = screen.spawn_choices.find(point)
 check(point_index >= 0, "owned point becomes selectable during deployment")
 screen.selected_base = point_index; screen.selected_formation = 1; screen.selection_remaining = 0
 var expected: Vector2 = w.deployment_position(a.team, a.spawn_index, point)
 screen._deploy()
 check(not screen.deploying and a.position == expected, "player actually deploys at selected captured point")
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
 check(a.arsenal.request_artillery(mortar,Vector2(4200,3000)),"mortar starts")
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
 var p: Dictionary=w.projectile_system.active.back(); var start:Vector2=p.position
 w.projectile_system.step(0.1)
 check(is_equal_approx(p.position.x-start.x,10),"space grenade drifts forward at doubled space speed")
 var offset:Vector2=w.projectile_system.visual_position(p)-p.position
 p.age=2
 check(w.projectile_system.visual_position(p)-p.position==offset,"space grenade has no arc or bounce")
 check(root.get_node("LobbyClient").servers[0].address=="211.161.227.165:13450","main server endpoint configured")
 session.city.erase("environment")
 screen.queue_free(); await process_frame; await process_frame
 print("RELEASE 017 failures=",failures); quit(failures)
