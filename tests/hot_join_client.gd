extends SceneTree
var failures := 0
var checks := 0
func _initialize():call_deferred("run")
func arg(key:String)->String:
 for value in OS.get_cmdline_user_args():
  if value.begins_with("--"+key+"="):return value.get_slice("=",1)
 return ""
func check(ok:bool,title:String):
 checks+=1
 print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func until(predicate:Callable,seconds:=20.0)->bool:
 var end=Time.get_ticks_msec()+int(seconds*1000)
 while not predicate.call() and Time.get_ticks_msec()<end:await process_frame
 return predicate.call()
# Keep the target in the guest's high-rate view. The normal owner projectile
# must find the collision and the host must accept the resulting hit report.
func target_test(world, shooter, index:int):
 await until(func():return shooter.entry_remaining<=0,6)
 var target=world.actors[index]
 world.damage_contributors.erase(index)
 target.configure(root.get_node("Session").default_config("RGM_79"))
 target.set_deployment_pending(false)
 target.entry_remaining=0
 target.invulnerable=0
 target.shield_hp=0
 target.position=shooter.position+Vector2(160,0)
 target.velocity=Vector2.ZERO
 target.order_move=Vector2.ZERO
 target.order_boost=false
 target.order_fire=false
 target.reset_physics_interpolation()
 var hp:float=target.hp
 check(await until(func():return target.hp<hp and world.damage_contributors.get(index,{}).has(shooter.actor_id),10),"host applied guest damage to actor "+str(index))
 target.position=target.initial_position

func shoot_test(world,index:int):
 var shooter=world.player
 var target=world.actors[index]
 if not await until(func():return shooter.entry_remaining<=0 and target.position.distance_to(shooter.position)<230 and not target.awaiting_deployment,8):
  check(false,"target in view "+str(index));return
 var hp:float=target.hp
 var gun:int=shooter.model.main_slots[1]
 var weapon:Dictionary=shooter.weapon_data(gun).duplicate()
 weapon.runtime_slot=gun
 for attempt in 3:
  var direction:Vector2=shooter.position.direction_to(target.position)
  world.network.owners.shot(shooter,target.position-direction*82,direction,weapon)
  if await until(func():return target.hp<hp,1):break
 check(target.hp<hp,"guest received confirmed damage for actor "+str(index))

func run():
 root.set_meta("network_smoke_running",true)
 var host:=arg("role")=="host"
 var c=root.get_node("LobbyClient")
 var session=root.get_node("Session")
 session.reset_formation()
 session.settings.particles=false
 session.pilot_name="Relief-"+arg("role")
 c.problem.connect(func(message):print("NETWORK PROBLEM ",message))
 c.battle_closed.connect(func(reason):print("NETWORK CLOSED ",reason))
 c.connect_server(arg("endpoint"),session.pilot_name)
 if not await until(func():return c.state=="connected"):check(false,"connect");quit(1);return
 var menu=load("res://scenes/main_menu/menu.tscn").instantiate()
 root.add_child(menu)
 if host:
  c.create_room("Reinforcement",18,"host","DENSE_FOREST")
  if not await until(func():return not c.room.is_empty()):check(false,"room creation");quit(1);return
  c.send({"type":"configure","settings":{"faction":false}})
  for team in [0,1]:c.send({"type":"ai","action":"fill","team":team})
  if not await until(func():return c.room.members.size()==18):check(false,"fill");quit(1);return
  c.start_battle()
 else:
  menu.show_page("room_browser")
  for i in 60:
   c.refresh_rooms()
   await create_timer(0.7).timeout
   if not c.rooms.is_empty() and c.rooms[0].has("battle_id") and not c.rooms[0].get("teams",[]).is_empty():break
  if c.rooms.is_empty() or not c.rooms[0].has("battle_id") or c.rooms[0].get("teams",[]).is_empty():check(false,"live listing "+str(c.rooms));quit(1);return
  var row=c.rooms[0]
  check(row.players==18 and int(row.humans[0])==1 and int(row.humans[1])==0 and row.teams.size()==2 and int(row.teams[0])==0 and int(row.teams[1])==1 and row.remaining>=120 and row.gauge.size()==2,"both sides offer AI seats despite different player counts")
  var panel=menu.page_content.get_child(0)
  var join=panel.room_nodes[int(row.id)].get_node("Line/Action/Join")
  check(not join.disabled,"room row allows joining")
  join.pressed.emit()
  check(is_instance_valid(panel.team_picker) and not panel._team_card(0).get_node("Join").disabled and not panel._team_card(1).get_node("Join").disabled,"select either side")
  panel._team_card(1).get_node("Join").pressed.emit()
 if not await until(func():return is_instance_valid(menu.battle_screen),25):check(false,"battle start "+c.last_error);quit(1);return
 var screen=menu.battle_screen
 var world=screen.world
 var net=world.network
 if host:
  if not await until(func():return net.phase=="playing",35):check(false,"opening");quit(1);return
  if not await until(func():return world.actors.any(func(a):return a.team==1 and a.owner_peer>0),40):check(false,"no replacement");quit(1);return
  var actor=world.actors.filter(func(a):return a.team==1 and a.owner_peer>0)[0]
  check(world.actors.size()==18 and not world.ai_formations.has(actor.actor_id),"replace a bot in place")
  check(world.economy.at_base(actor.actor_id) and actor.awaiting_deployment and world.stats_for(actor).points==0,"fresh reserve pilot")
  check(await until(func():return not actor.awaiting_deployment and actor.hp>0),"host accepts deployment")
  check(actor.config.unit=="MS_06F" and net.active_slots[actor.owner_peer]==4,"host deployed faction slot")
  # Keep base turrets and unrelated AI shots out of both damage probes.
  world.ai_enabled=false
  world.ground_defense=null
  for unit in world.actors:
   unit.order_fire=false
   unit.order_secondary=false
  await target_test(world,actor,0)
  var peer=actor.owner_peer
  world.economy.accounts[actor.actor_id].income=321
  world.stats_for(actor).points=321
  net.slot_ready[peer][1]=world.elapsed+200
  check(await until(func():return actor.owner_peer==0 and world.ai_formations.has(actor.actor_id) and world.economy.accounts.has(actor.actor_id)),"explicit exit leaves temporary AI in control")
  check(await until(func():return actor.owner_peer==peer and not world.ai_formations.has(actor.actor_id),35),"original pilot reclaims actor")
  check(world.stats_for(actor).points>=321 and net.active_slots[peer]==4 and net.slot_ready[peer][1]>world.elapsed,"score, active slot and repairs survive")
  check(await until(func():return net.input_sequences.get(peer,-1)>0,8),"new client can steer")
  await target_test(world,actor,1)
  await create_timer(3.0).timeout
 else:
  if not await until(func():return not is_instance_valid(menu.loading_screen),20):check(false,"sync timeout");quit(1);return
  check(net.phase=="playing" and not screen.overview and not screen.first_deployment and screen.deployment.visible and screen.selection_remaining==0,"skip opening and enter deployment")
  check(world.player.team==1 and world.economy.balance(world.player.actor_id)==5000,"chosen team and full initial budget")
  await create_timer(0.6).timeout
  screen.deployment_cards[4].pressed.emit()
  screen._deploy()
  check(await until(func():return not screen.deploying and world.player.hp>0 and not world.player.awaiting_deployment),"guest deployed")
  check(world.player.config.unit=="MS_06F" and world.actors.size()==18,"guest controls new life")
  await shoot_test(world,0)
  var previous=c.battle.id
  var peer=c.peer_id
  var original=world.player.actor_id
  await create_timer(1.0).timeout
  screen._leave_to_main()
  check(await until(func():return c.state=="disconnected" and c.departing_wire==null and menu.battle_screen==null),"return to main")
  c.connect_server(arg("endpoint"),session.pilot_name)
  if not await until(func():return c.state=="connected" and not c.rooms.is_empty() and c.rooms[0].get("returning",false),8):check(false,"return listing "+str(c.rooms)+" "+c.last_error);quit(1);return
  menu.show_page("room_browser")
  var action=menu.page_content.get_child(0).room_nodes[int(c.rooms[0].id)].get_node("Line/Action/Join")
  check(c.peer_id==peer and not action.disabled,"reserved seat available")
  action.pressed.emit()
  if not await until(func():return is_instance_valid(menu.battle_screen) and not is_instance_valid(menu.loading_screen),30):check(false,"return sync "+c.last_error);quit(1);return
  screen=menu.battle_screen
  world=screen.world
  net=world.network
  check(c.battle.id==previous and world.player.actor_id==original and world.player.team==1 and world.player.owner_peer==peer,"same battle and original actor")
  check(not screen.deploying and not screen.deployment.visible and world.player.config.unit=="MS_06F","live actor resumes in field")
  await shoot_test(world,1)
  check(world.economy.balance(original)>=5321 and net.slot_ready[peer][1]>world.elapsed,"account and repairs replicated")
  await create_timer(1.0).timeout
 # Exercise the real room exit while the engine can still process queued
 # frees and the final network disconnect.
 if is_instance_valid(menu.battle_screen):
  menu.battle_screen._leave_to_main()
 check(await until(func():return c.state=="disconnected" and c.departing_wire==null and menu.battle_screen==null,8),"final battle teardown")
 await process_frame
 print("NETWORK BATTLE ",checks," checks, ",failures," failures")
 quit(1 if failures else 0)
