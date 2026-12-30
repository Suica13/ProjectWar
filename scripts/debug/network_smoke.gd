extends Node
var failures:=0
var checks:=0
var received:=0
var max_shots:=0
var max_ai_updates:=0
var max_hurt:=0
var ages:Array=[]
func _ready():
 get_tree().root.set_meta("network_smoke_running",true)
 call_deferred("run")
func arg(key:String,default:String) -> String:
 for value in OS.get_cmdline_user_args():
  if value.begins_with("--"+key+"="):return value.trim_prefix("--"+key+"=")
 return default
func check(ok:bool,title:String):
 checks+=1;print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func until(predicate:Callable,seconds:float=15.0) -> bool:
 var end=Time.get_ticks_msec()+int(seconds*1000)
 while not predicate.call() and Time.get_ticks_msec()<end:await get_tree().process_frame
 return predicate.call()
func run():
 var seconds:=maxi(15,int(arg("battle-seconds","15")))
 get_tree().create_timer(85+seconds).timeout.connect(func():print("FAIL: network timeout");get_tree().quit(1))
 var c=get_tree().root.get_node("LobbyClient");var session=get_tree().root.get_node("Session")
 var capacity=int(arg("capacity","18"))
 var humans=int(arg("humans","2"))
 var role=arg("role","host");var mode="host"
 var map_id: String={18:"DENSE_FOREST",36:"NEWCITY_01",50:"ORBITAL_FRONT_3BASE"}.get(capacity,"NEWCITY_01")
 session.settings.particles=arg("capture","")!="";session.settings.shadows=arg("capture","")!=""
 session.pilot_avatar="res://assets/pilots/Pilot_EFSF_0079_Common_2.png" if role=="host" else "res://assets/pilots/Pilot_ZEON_0079_Common_1.png"
 session.pilot_name="Network-"+role
 # Exercise peers with different mastery and different library indices for key 2.
 session.editor_full_mastery=role!="host"
 var kit=session.default_kit_id("RGM_79") if role=="host" else "bazooka"
 session.formation=[session.default_config("RGM_79",kit),session.default_config("MS_06F"),session.default_config("RGM_79_G"),session.default_config("MS_09")]
 if capacity==50:
  session.formation[2]=session.default_config("RGM_79")
  session.formation[3]=session.default_config("MS_06F")
 c.problem.connect(func(message):print("NETWORK PROBLEM ",message))
 c.battle_closed.connect(func(reason):print("NETWORK CLOSED ",reason))
 c.connect_server(arg("endpoint","127.0.0.1:17778"),session.pilot_name)
 if not await until(func():return c.state=="connected"):check(false,"connection");get_tree().quit(1);return
 var advance:=OS.get_environment("PROJECTWAR_TEST_BREAKTHROUGH")=="1"
 if role=="host":c.create_room("Battle-"+mode,capacity,mode,map_id,"breakthrough" if advance else "base_assault")
 else:
  if not await until(func():return not c.rooms.is_empty()):check(false,"room discovery");get_tree().quit(1);return
  c.join_room(int(c.rooms[0].id))
 if not await until(func():return not c.room.is_empty()):check(false,"joined");get_tree().quit(1);return
 var menu=load("res://scenes/main_menu/menu.tscn").instantiate();get_tree().root.add_child(menu)
 menu.show_page("multiplayer_room")
 var test_fog:=OS.get_environment("PROJECTWAR_TEST_FOG")=="1"
 if role=="host":
  var setup:={"map":map_id,"duration":180,"faction":false}
  if advance:
   setup.erase("map")
   setup["attacker"]=1
  if test_fog:setup["fog_of_war"]=true
  c.send({"type":"configure","settings":setup})
  await get_tree().create_timer(0.2).timeout
  if not await until(func():return c.room.members.filter(func(m):return not m.get("bot",false)).size()==humans,25):check(false,"all humans joined");get_tree().quit(1);return
  c.send({"type":"ai","action":"fill","team":0});c.send({"type":"ai","action":"fill","team":1})
  if not await until(func():return c.room.members.size()==capacity and c.room.members.filter(func(m):return not m.get("bot",false)).size()==humans and c.room.members.filter(func(m):return int(m.id)!=c.peer_id and not m.get("bot",false)).all(func(m):return m.ready),20):check(false,"guest ready and bots filled");get_tree().quit(1);return
  c.start_battle()
 else:
  await get_tree().create_timer(0.6).timeout;c.set_ready(true)
 if not await until(func():return is_instance_valid(menu.battle_screen),30):check(false,"battle UI launch "+c.last_error);get_tree().quit(1);return
 var screen=menu.battle_screen;var world=screen.world
 if test_fog:check(world.fog_of_war!=null,"online deployment inherits fog switch")
 var faction_test:=OS.get_environment("PROJECTWAR_TEST_FACTION")=="1"
 var loan_slot:=4 if role=="host" else 5
 if faction_test:
  screen.deployment_cards[loan_slot].pressed.emit()
  kit="kit_0" if world.player.team==0 else "machine_gun"
 var other_members:Array=c.room.members.filter(func(m):return int(m.id)!=c.peer_id and not m.get("bot",false))
 check(other_members.size()==humans-1 and not str(other_members[0].get("portrait","")).is_empty(),"remote pilot portrait key synced to room")
 if not other_members.is_empty():
  var key:String=str(other_members[0].get("portrait",""));c.room_portrait(key)
  check(await until(func():return c.portraits.has(key)),"remote pilot portrait fetched separately from room state")
 check(world.actors.size()==capacity,"actors share authoritative roster")
 check(world.actors.filter(func(a):return a.owner_peer>0).size()==humans,"human owners excluded from AI")
 if advance:
  check(world.breakthrough!=null and world.breakthrough.attacker==1 and world.gauge[1]<=10000 and world.deployment_choices(1).size()>=2,"breakthrough side, tickets and entry points")
 check(world.is_authority==(role=="host") and c.battle.mode=="host","correct authority selection "+mode+"/"+role)
 check(await until(func():return is_instance_valid(screen.overview) and world.network.phase=="overview" and world.network.intro_age>0.2),"synchronized map overview")
 check(not screen.deployment.is_visible_in_tree() and world.network.countdown==10.0 and world.elapsed==0.0,"overview does not consume deployment or battle time")
 var initial_camera:Vector2=world.camera.position
 await until(func():return world.network.intro_age>=1.3,3.0)
 var during:Vector2=world.camera.position
 check(during.x>initial_camera.x and during.y>0 and during.x>0 and not world.city.coverage.visible,"camera pans across the battlefield "+str(initial_camera)+" -> "+str(during))
 check(await until(func():return not screen.overview and world.network.phase=="countdown"),"overview reveals deployment")
 check(screen.deployment.is_visible_in_tree() and world.network.countdown>9.0,"deployment countdown starts together")
 # The real UI countdown and authority exchange must release deployment automatically.
 if not await until(func():return world.network.phase=="playing" and not screen.deploying,25):check(false,"automatic synchronized deployment");get_tree().quit(1);return
 check(true,"automatic synchronized deployment")
 if faction_test:
  check(world.network.active_slots[c.peer_id]==loan_slot and world.player.config.unit==("RGM_79_E" if world.player.team==0 else "MS_06F"),"selected faction unit deployed on its own slot")
 check(world.player.config.kit==kit and world.player.model.kit==kit and world.player.slot==world.player.model.main_slots[1],"selected kit starts with its second main before input")
 for member in other_members:
  var peer:=int(member.id)
  var remote=world.network.actor_for(peer)
  if remote==null:
   # A faster client can already be exercising its forced disconnect while
   # a delayed observer is still validating deployment. Require ownership
   # to be restored, and continue the other checks even if it never returns.
   print("NETWORK OWNER WAIT peer=",peer," released=",world.network.released_peers," seq=",world.network.received_sequence," elapsed=",world.elapsed)
   if world.network.released_peers.has(peer):
    await until(func():return world.network.actor_for(peer)!=null,4)
    remote=world.network.actor_for(peer)
   if remote==null:
    check(false,"remote pilot missing after deployment peer="+str(peer))
    continue
  var remote_kit=world.network.member_for(peer).formation[0].kit
  if faction_test:
   remote_kit="kit_0" if remote.team==0 else "machine_gun"
   check(world.network.active_slots[int(member.id)]>=4 and remote.config.unit==("RGM_79_E" if remote.team==0 else "MS_06F"),"remote faction unit matches its team")
  check(remote.config.kit==remote_kit and remote.model.kit==remote_kit and remote.slot==remote.model.main_slots[1],"remote pilot starts with the submitted kit weapon")
 if OS.get_environment("PROJECTWAR_TEST_BUDGET")=="1":
  await test_budget(screen,session,c,menu)
  return
 # Submit through the actual battle UI and wait for the server echo on both peers.
 var panel=screen.battle_chat
 panel.toggle.pressed.emit()
 panel.chat.get_node("Compose/Input").text="chat-"+role
 if role=="host":
  var enter:=InputEventKey.new();enter.keycode=KEY_ENTER;enter.pressed=true
  get_viewport().push_input(enter)
  enter.pressed=false;get_viewport().push_input(enter)
 else:panel.chat.get_node("Compose/Send").pressed.emit()
 check(await until(func():return panel.chat.get_node("History").text.contains("chat-host") and (humans==1 or panel.chat.get_node("History").text.contains("chat-guest1")),5),"battle chat delivers Enter and send button messages")
 # Prevent the UI input sampler from overwriting scripted player intentions.
 screen.set_physics_process(false)
 if advance:
  # Trigger a deterministic sector handoff, then exercise a live reconnect
  # during retreat with the normal host snapshot/interest path.
  if world.is_authority:
   for point in world.control_points:
    if int(point.sector)==0:point.owner=world.breakthrough.attacker
   world.breakthrough.tick(world)
  check(await until(func():return world.breakthrough.stage==1 and world.breakthrough.retreat_until>world.elapsed,4),"sector captured and retreat timer received")
 var reconnected:=false
 var captured:=false
 var next_diagnostic:=0
 var initial=world.player.position
 # A spawn can be within 20 px of a building. Pick a clear lane before
 # measuring movement rather than issuing a constant input into that wall.
 var drive:=Vector2.DOWN
 for lane in [Vector2.DOWN,Vector2.RIGHT,Vector2.UP,Vector2.LEFT]:
  if not world.player.test_move(world.player.global_transform,lane*80.0):
   drive=lane
   break
 var frames_before=world.ai_updates
 var ammo_before=world.player.ammo.duplicate()
 var start_ms:=Time.get_ticks_msec()
 var until_time:=start_ms+seconds*1000+(3000 if role=="host" else 0)
 var prev_update:=start_ms
 var gaps:Array[int]=[]
 var prev_seq:int=world.network.snapshot_serial if world.is_authority else world.network.received_sequence
 var skipped:=0
 var initial_udp=c.udp
 var tx_before:int=c.udp.sent_bytes if c.udp!=null else 0
 while Time.get_ticks_msec()<until_time and not world.ended:
  if arg("reconnect","1")=="1" and not reconnected and world.elapsed>(7 if role=="host" else 3):
   reconnected=true
   var original_peer:int=c.peer_id;var original_battle:int=c.battle.id
   c.wire.close()
   check(await until(func():return c.state=="reconnecting",3),"battle connection loss detected")
   check(await until(func():return c.state=="connected",8),"battle connection automatically restored")
   check(is_instance_valid(screen) and menu.battle_screen==screen and c.peer_id==original_peer and c.battle.id==original_battle,"reconnect preserves battle scene and player identity")
  world.submit_command(world.player.actor_id,{"move":drive,"aim":Vector2.RIGHT,"target":world.player.position+Vector2(1000,0),"fire":true})
  if not world.is_authority and c.state=="connected" and c.udp!=null and c.udp.ready():ages.append(world.network.target_age)
  var seq:int=world.network.snapshot_serial if world.is_authority else world.network.received_sequence
  if seq>prev_seq:
   var now:=Time.get_ticks_msec()
   gaps.append(now-prev_update);prev_update=now
   skipped+=maxi(0,seq-prev_seq-1)
  prev_seq=seq
  if Time.get_ticks_msec()>next_diagnostic:
   next_diagnostic=Time.get_ticks_msec()+3000
   print("NET SAMPLE auth=",world.is_authority," ready=",c.udp.ready() if c.udp!=null else false," bytes=",world.network.snapshot_bytes," seq=",world.network.snapshot_serial," rxseq=",world.network.received_sequence," age=",world.network.target_age," tx=",c.udp.sent_bytes if c.udp!=null else 0," rx=",c.udp.received_bytes if c.udp!=null else 0)
  max_shots=maxi(max_shots,world.projectiles.size())
  max_ai_updates=maxi(max_ai_updates,world.ai_updates)
  for a in world.actors:
   if a.hp<a.attributes.hp:max_hurt+=1
  if not captured and arg("capture","")!="" and world.elapsed>12:
   captured=true
   await RenderingServer.frame_post_draw
   get_tree().root.get_texture().get_image().save_png(arg("capture",""))
  await get_tree().physics_frame
 if advance:
  check(world.breakthrough.stage>=1 and world.breakthrough.cost_limit()>=1000 and world.control_points[2].locked,"new sector and COST cap survive reconnect")
  if seconds>=25:check(world.breakthrough.retreat_until<=0 and not world.control_points[4].locked,"next sector opens after retreat")
 var end_ms:=Time.get_ticks_msec()
 var span:=maxi(1,end_ms-start_ms)
 var rate:float=(c.udp.sent_bytes-tx_before)*8.0/span if is_instance_valid(initial_udp) and c.udp==initial_udp else -1.0
 var updates:=gaps.size()
 gaps.append(end_ms-prev_update)
 gaps.sort()
 print("LINK SAMPLE updates_hz=%.2f skipped=%d p95_gap_ms=%d max_gap_ms=%d upload_kbps=%.1f"%[updates*1000.0/span,skipped,gaps[int(gaps.size()*0.95)],gaps[-1],rate])
 check(c.rtc==null and c.udp!=null and c.udp.sent_bytes>0 and c.udp.received_bytes>0,"battle packets travel over central UDP without TURN")
 check(world.player.position.distance_to(initial)>25,"player movement reached authority and replicas")
 check(max_shots>0 or world.player.ammo!=ammo_before,"weapon simulation produces shots/ammo changes")
 var ai_before:int=world.ai_updates
 for frame in range(12):await get_tree().physics_frame
 check(world.ai_updates>ai_before if world.is_authority else world.ai_updates==ai_before,"AI runs only at current authority after migration")
 check(world.network.received_sequence>0 if not world.is_authority else true,"replica receives sequenced snapshots")
 check(world.network.remote_ai_updates>0 if not world.is_authority else world.ai_updates>0,"authoritative AI simulation advances")
 check(world.elapsed>10,"match clock progresses")
 if not ages.is_empty():
  ages.sort();print("SNAPSHOT AGE p95_ms=",int(float(ages[mini(ages.size()-1,int(ages.size()*0.95))])*1000)," max_ms=",int(float(ages[-1])*1000))
 print("NETWORK METRICS ",role," ",mode," snapshot_bytes=",world.network.snapshot_bytes," actors=",world.actors.size()," shots=",max_shots," ai=",world.ai_updates," hurt=",max_hurt," elapsed=",world.elapsed)
 if int(c.room.host)==c.peer_id:
  await get_tree().create_timer(5).timeout
  c.battle_send("battle_return")
  check(await until(func():return not is_instance_valid(menu.battle_screen)),"current host returns both clients to shared room")
 else:check(await until(func():return not is_instance_valid(menu.battle_screen),15),"guest receives authoritative match close")
 var menu_ref:WeakRef=weakref(menu)
 c.disconnect_server();menu.queue_free()
 check(await until(func():return c.departing_wire==null and menu_ref.get_ref()==null,3),"lobby connection and battle menu released")
 # Let the test coroutine release scene references before tearing down Godot.
 call_deferred("finish")

func test_budget(screen,session,c,menu):
 var world=screen.world
 var actor=world.player
 var id:int=actor.actor_id
 var start:int=session.technology.resources.credits
 session.save_path="user://budget_smoke_%d.json"%c.peer_id
 screen.set_physics_process(false)
 var paid:int=actor.model.cost*4
 var refunded:float=5000-paid*0.5
 check(world.economy.balance(id)==5000-paid,"authority charges initial card COST x4")
 if world.is_authority:world.ai_enabled=false
 check(await until(func():return actor.can_emergency_return(),6),"ready to recall after entry")
 screen._open_emergency_page()
 check(screen.emergency_page.visible and actor.emergency_return_remaining<0,"map opens before countdown")
 screen.base_button.pressed.emit()
 check(await until(func():return actor.emergency_return_remaining>0 and actor.emergency_return_destination=="@base",4),"base recall destination replicated")
 check(await until(func():return screen.deploying and screen.deployment.visible,16),"base recall reopens deployment")
 check(world.economy.balance(id)==refunded and actor.awaiting_deployment,"refund arrives from authority")
 screen.deployment_cards[4].pressed.emit()
 screen._deploy()
 check(await until(func():return not screen.deploying and not actor.awaiting_deployment,6),"free deployment after recall")
 check(world.economy.accounts[id].paid==0 and world.economy.accounts[id].spent==paid*0.5 and world.network.active_slots[c.peer_id]==4,"no additional charge for faction machines")
 if world.is_authority:
  check(await until(func():return world.network.active_slots.values().all(func(slot):return slot==4),5),"both pilots redeployed")
  # Place each human and two teammates in the circle for the authoritative completion tick.
  for team in 2:
   var point:Dictionary=world.control_points[team]
   var squad:Array=world.actors.filter(func(unit):return unit.team==team and unit.owner_peer>0)
   if squad.is_empty():continue
   squad.append_array(world.actors.filter(func(unit):return unit.team==team and unit.owner_peer==0).slice(0,2))
   var previous:Array=squad.map(func(unit):return unit.position)
   for i in squad.size():squad[i].position=Vector2(point.x+i*40,point.y)
   point.capturing=team;point.owner=-1;point.progress=0.99
   world._step_objectives(0.1)
   check(squad.all(func(unit):return world.stats_for(unit).points==1000),"full capture score for each teammate")
   for i in squad.size():squad[i].position=previous[i]
 check(await until(func():return world.stats_for(actor).points==1000 and world.economy.balance(id)==refunded+1000 and screen.score_popup.rows.any(func(row):return row.value=="+1000"),5),"capture credits, standings and popup agree")
 if world.is_authority:
  await get_tree().create_timer(0.6).timeout
  world.gauge=[5000,1000]
  world.finish_match()
 check(await until(func():return screen.result_shown,8),"host settlement reaches both clients")
 var expected:=roundi(refunded)+1000+(5000 if actor.team==0 else 2500)
 check(session.technology.resources.credits==start+expected,"only own receipt is credited")
 await get_tree().create_timer(2.5 if world.is_authority else 0.5).timeout
 check(session.technology.resources.credits==start+expected,"repeat snapshots cannot double credit")
 c.disconnect_server()
 menu.queue_free()
 await get_tree().process_frame
 call_deferred("finish")

func finish():
 preload("res://scripts/core/unit_rig.gd").battle_rigs.clear()
 if OS.has_feature("editor") and ClassDB.class_exists("CSharpScript") and FileAccess.file_exists("res://.godot/mono/temp/bin/Debug/ProjectWar.dll"):
  var cleanup=load("res://scripts/debug/NetworkSmokeCleanup.cs")
  if cleanup!=null and cleanup.can_instantiate():
   cleanup.new().drain()
   await get_tree().process_frame
 print("NETWORK BATTLE ",checks," checks, ",failures," failures")
 get_tree().quit(1 if failures else 0)
