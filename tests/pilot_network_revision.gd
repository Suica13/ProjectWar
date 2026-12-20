extends SceneTree
var checks:=0
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,title:String):
 checks+=1;print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func run():
 create_timer(20).timeout.connect(func():quit(1))
 var client=root.get_node("LobbyClient");var session=root.get_node("Session")
 var config=session.default_config("MS_06F")
 var roster=[{"id":1,"team":0,"name":"Host","formation":[config,config,config,config]},{"id":-1,"team":0,"name":"AI A","bot":true},{"id":2,"team":1,"name":"Guest","formation":[config,config,config,config]},{"id":-2,"team":1,"name":"AI B","bot":true}]
 client.battle={"id":42,"authority":1,"members":roster,"room":{"map":"DENSE_FOREST","duration":180},"capacity":4,"seed":123}
 client.peer_id=1
 load("res://scripts/network/online_battle.gd").configure_session()
 var host=load("res://scripts/battle_world.gd").new();root.add_child(host);host.set_physics_process(false);host.network.set_physics_process(false)
 client.peer_id=2
 load("res://scripts/network/online_battle.gd").configure_session()
 var guest=load("res://scripts/battle_world.gd").new();root.add_child(guest);guest.network.set_physics_process(false)
 host.network.phase="playing";host.suspended=false
 check(host.is_authority and not guest.is_authority,"only designated simulation is authoritative")
 var driver=host.actors[2]
 for a in host.actors:
  a.position=a.initial_position
  a.set_deployment_pending(false)
  a.invulnerable=0
  a.entry_remaining=0
 var codec=load("res://scripts/network/battle_codec.gd")
 guest.network.apply_snapshot(codec.unpack(codec.pack(host.network.make_snapshot())))
 var paints=load("res://scripts/network/unit_paints.gd")
 var painted=GradientTexture1D.new()
 var key=paints.part_key(guest.player.visual.last_texture_paths.Head,"Head")
 paints.local_loaded["MS_06F|default"]=true
 paints.local_textures["MS_06F|default"]={key:{"texture":painted}}
 var hp=driver.hp
 var home=driver.position
 var late_motion={}
 for i in range(2):
  var request="exit" if i==0 else "board"
  host.elapsed+=1.0
  host.network.receive({"type":"battle_input","peer":2,"data":codec.pack({"seq":i+1,"command":{"pilot":request}})})
  host.ai_enabled=false
  host._physics_process(0.016)
  check(driver.on_foot()==(i==0),"guest command accepted "+request)
  var snapshot=host.network.make_snapshot()
  guest.network.apply_snapshot(codec.unpack(codec.pack(snapshot)))
  check(guest.player.config==driver.config and guest.player.hp==driver.hp,"player replicated "+request)
  check(guest.actors.size()==5 and guest.actors[4].parked_by==2,"parked vehicle allocated once")
  if guest.actors.size()==5:
   check(guest.actors[4].awaiting_deployment==(i==1),"parked vehicle lifecycle "+request)
   if i==0:
    var parked=guest.actors[4]
    parked.visual.update_pose(0.045,true)
    var flash=parked.visual.sensor_flash
    check(flash!=null and flash.visible and flash.tint.r>flash.tint.g and flash.tint.b>flash.tint.g,"guest sees pink shutdown glint on mono-eye")
    parked.visual.update_pose(0.2,true)
    check(parked.visual.attack_clip=="QuitPilot" and not parked.visual.sprites.Eye.visible and not parked.visual.has_node("PilotExhaust"),"guest sees parked Zaku eye off without exhaust")
    check(parked.visual.sprites.Head_Close.texture==painted,"duplicate head art retains named-layer paint")
    var remote=GradientTexture1D.new()
    client.paint_assets[2]={"MS_06F":{key:{"texture":remote}}}
    client.paint_changed.emit(2,"MS_06F")
    check(host.actors[4].visual.sprites.Head_Close.texture==remote,"host refreshes parked paint from the guest owner")
    check(guest.player.position.distance_to(home)<5 and guest.player.exit_remaining>0,"guest starts near hatch")
    for j in 30:
     host._physics_process(1.0/60.0)
     guest.player.tick(1.0/60.0)
    check(guest.player.position.distance_to(driver.position)<0.1 and driver.position.distance_to(home)>60,"synchronized pilot walk")
    guest.player.position+=Vector2.RIGHT*20
    guest.player.velocity=Vector2.RIGHT*75
    late_motion=guest.network.owners.capture(guest.player)
    host.network.owners.accept(driver,late_motion)
    check(driver.position==guest.player.position,"on-foot position sync")
    host.actors[4].take_damage(900,host.player.position,host.player)
    hp=host.actors[4].hp
  check(guest.player.ammo==driver.ammo,"ammo replicated")
 check(guest.player.hp==hp,"returned damaged mech")
 check(driver.visual.sprites.Head.texture==client.paint_assets[2]["MS_06F"][key].texture,"host retains guest paint after boarding")
 host.network.owners.accept(driver,late_motion)
 guest.network.present(0.05)
 check(driver.position==home and guest.player.position==home,"delayed pilot packet and interpolation cannot move boarded machine")
 check(guest.player.visual.attack_clip=="EnterPilot" and not guest.player.visual.pilot_exhaust.visible,"guest waits for startup before exhaust")
 guest.player.tick(0.13)
 guest.player.visual.update_pose(0,true)
 var eye_glint=guest.player.visual.sensor_flash
 check(eye_glint!=null and eye_glint.visible and eye_glint.tint.r>eye_glint.tint.g and eye_glint.tint.b>eye_glint.tint.g,"guest sees pink mono-eye startup")
 check(not guest.player.visual.pilot_exhaust.visible,"guest sees mono-eye before exhaust")
 guest.player.tick(0.85)
 guest.player.visual.update_pose(0,true)
 check(guest.player.visual.pilot_exhaust.visible and guest.player.visual.sensor_flash==null,"guest sees exhaust after glint")
 guest.player.tick(0.85)
 guest.player.visual.update_pose(0,true)
 check(guest.player.visual.sprites.Eye.visible,"Zaku eye returns on startup")
 var eye_path=guest.player.visual.last_texture_paths.Eye
 var green={}
 for original in paints.colors_for(eye_path):green[original]="30ef65"
 guest.player.visual.sprites.Eye.texture=paints.battle_texture(eye_path,paints.render(eye_path,green))
 guest.player.visual.play_attack("EnterPilot")
 guest.player.visual.start_sensor_flash(true)
 guest.player.visual.update_pose(0.13,true)
 var recolored=guest.player.visual.sensor_flash
 check(recolored!=null and recolored.visible and recolored.tint.g>recolored.tint.r and recolored.tint.g>recolored.tint.b,"green painted mono-eye flashes green")
 print("PILOT NET ",checks," failures=",failures)
 quit(failures)
