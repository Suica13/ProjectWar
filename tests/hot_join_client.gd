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
   if not c.rooms.is_empty() and not c.rooms[0].get("teams",[]).is_empty():break
  if c.rooms.is_empty() or c.rooms[0].get("teams",[]).is_empty():check(false,"live listing "+str(c.rooms));quit(1);return
  var row=c.rooms[0]
  check(row.players==18 and int(row.humans[0])==1 and int(row.humans[1])==0 and row.teams.size()==1 and int(row.teams[0])==1 and row.remaining>=120 and row.gauge.size()==2,"full room offers AI seat to smaller team")
  var panel=menu.page_content.get_child(0)
  var join=panel.room_nodes[int(row.id)].get_node("Line/Action/Join")
  check(not join.disabled,"room row allows joining")
  join.pressed.emit()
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
  check(await until(func():return actor.owner_peer==0 and world.ai_formations.has(actor.actor_id) and not world.economy.accounts.has(actor.actor_id)),"explicit exit returns seat to AI")
  await create_timer(5.0).timeout
 else:
  if not await until(func():return not is_instance_valid(menu.loading_screen),20):check(false,"sync timeout");quit(1);return
  check(net.phase=="playing" and not screen.overview and not screen.first_deployment and screen.deployment.visible and screen.selection_remaining==0,"skip opening and enter deployment")
  check(world.player.team==1 and world.economy.balance(world.player.actor_id)==5000,"balanced team and full initial budget")
  await create_timer(0.6).timeout
  screen.deployment_cards[4].pressed.emit()
  screen._deploy()
  check(await until(func():return not screen.deploying and world.player.hp>0 and not world.player.awaiting_deployment),"guest deployed")
  check(world.player.config.unit=="MS_06F" and world.actors.size()==18,"guest controls new life")
  var previous=c.battle.id
  var room_id=c.room.id
  c.battle_send("battle_return")
  check(await until(func():return c.battle.is_empty() and c.room.is_empty()),"leave while match continues")
  check(await until(func():return not c.rooms.is_empty() and c.rooms[0].get("played",false) and c.rooms[0].teams.is_empty(),3.0),"lobby no longer offers same battle")
  c.join_room(int(room_id),int(previous))
  check(await until(func():return "断线重连" in c.last_error,2.0),"no duplicate budget on repeat join")
 print("NETWORK BATTLE ",checks," checks, ",failures," failures")
 quit(1 if failures else 0)
