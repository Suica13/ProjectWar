extends SceneTree

class Relay:
 var battles = load("res://server/battle_rooms.gd").new()
 var rooms := {}
 var clients: Dictionary = {1:{"name":"Host","hot_join":true}}
 var error := ""
 var sent := {}
 func fail(_id,reason):error=reason
 func send(id,message):sent[id]=message
 func broadcast_list():pass
 func room_message(_id,_sender,_message):pass
 func publish_room(_id):pass
 func paint_manifest(_id):pass

var failures:=0
var checks:=0
func _initialize():call_deferred("run")
func check(ok:bool,what:String):
 checks+=1
 if not ok:failures+=1;print("FAIL ",what)

func run():
 var session=root.get_node("Session")
 session.reset_formation()
 var relay:=Relay.new()
 var rules=load("res://server/reinforcements.gd").new()
 var members:=[{"id":1,"team":0,"name":"Host"},{"id":-1,"team":1,"bot":true},{"id":-2,"team":0,"bot":true},{"id":-3,"team":1,"bot":true}]
 var room:={"id":7,"state":"playing","name":"Test","settings":{"map":"DENSE_FOREST","faction":false},"capacity":4,"members":members,"loaded":[1],
  "battle":{"id":3,"authority":1,"members":members.duplicate(true),"loading_progress":{},"released":true}}
 var frame:={"time":240.0,"remaining":360.0,"phase":"playing","gauge":[9000,6000],"actors":[]}
 for i in 4:
  var fields:=[]
  fields.resize(rules.hp_index+1)
  fields[rules.hp_index]=0 if i==3 else 5000
  frame.actors.append([i,Vector2.ZERO,{},fields])
 relay.battles.streams[7]={"latest":frame}
 var packet={"battle_id":3,"formation":session.submitted_formation()}
 for id in range(2,7):relay.clients[id]={"hot_join":true,"room":0,"name":"Pilot%d"%id}
 check(rules.summary(relay,room).teams==[0,1],"room offers both teams regardless of human balance")
 var payload=JSON.parse_string(JSON.stringify(rules.summary(relay,room)))
 var client=root.get_node("LobbyClient")
 check(client.valid_summary(payload),"wire format numeric teams")
 client.set_process(false)
 client.state="connected"
 var closed=payload.duplicate(true)
 closed.id=8
 closed.remaining=60
 closed.teams=[]
 client.rooms=[closed,payload]
 var browser=load("res://scenes/main_menu/pages/lobby/room_browser.tscn").instantiate()
 root.add_child(browser)
 check(not browser.has_node("Actions/Quick") and not browser.room_nodes[7].get_node("Line/Action/Join").disabled and browser.room_nodes[8].get_node("Line/Action/Join").disabled,"only eligible rows allow joining")
 browser.get_node("Heading/Available").button_pressed=true
 check(not browser.room_nodes[8].visible and browser.room_nodes[7].visible,"joinable filter")
 var waiting=room.duplicate(true)
 waiting.state="waiting";waiting.erase("battle")
 var pregame=rules.summary(relay,waiting)
 check(pregame.teams==[0,1] and not pregame.has("battle_id"),"pregame identifies both replaceable sides")
 client.rooms=[pregame];browser.refresh()
 var waiting_button=browser.room_nodes[7].get_node("Line/Action/Join")
 check(not waiting_button.disabled and browser.room_nodes[7].visible,"AI-filled waiting room stays joinable")
 waiting_button.pressed.emit()
 check(is_instance_valid(browser.team_picker) and not browser._team_card(0).get_node("Join").disabled and not browser._team_card(1).get_node("Join").disabled,"select team before launch")
 waiting.members[2]={"team":0,"id":42}
 client.rooms=[rules.summary(relay,waiting)];browser.refresh()
 check(browser._team_card(0).get_node("Join").disabled and not browser._team_card(1).get_node("Join").disabled,"no humans displaced in the pregame")
 waiting.members[1]={"team":1,"id":43};waiting.members[3]={"team":1,"id":44}
 client.rooms=[rules.summary(relay,waiting)];browser.refresh()
 check(waiting_button.disabled and not browser.room_nodes[7].visible,"human-only full room remains unavailable")
 client.rooms=[closed,payload];browser.refresh()
 check(browser.team_picker==null,"launch invalidates open waiting-room picker")
 var previous=browser.room_nodes[7]
 payload.remaining-=1
 browser.refresh()
 check(previous==browser.room_nodes[7],"reuse rows on clock update")
 browser.get_node("Heading/Available").button_pressed=false
 var action=previous.get_node("Line/Action/Join")
 action.pressed.emit()
 check(is_instance_valid(browser.team_picker) and browser.team_picker.visible and browser.pending_join<0,"join opens the side picker before sending")
 check(not browser._team_card(0).get_node("Join").disabled and not browser._team_card(1).get_node("Join").disabled,"both buttons available")
 payload.teams=[1]
 browser.refresh()
 check(browser._team_card(0).get_node("Join").disabled and not browser._team_card(1).get_node("Join").disabled,"last seat taken while choosing")
 browser._select_team(0)
 check(browser.pending_join==-1,"stale seat cannot redirect")
 browser._close_teams()
 payload.teams=[0,1]
 payload.settings.unit_cost_limit=1
 payload.settings.formation_cost_limit=2
 browser.refresh()
 check(not action.disabled and action.text==browser.tr("编组不符"),"incompatible squads can still inspect rules")
 action.pressed.emit()
 check(browser.team_picker.get_node("Form/Rules").text.contains(browser.tr("单位 COST 上限")) and browser.team_picker.get_node("Form/Rules").text.contains(browser.tr("编组 COST 上限")),"rule caps displayed")
 check(browser._team_card(0).get_node("Join").disabled and browser._team_card(1).get_node("Join").disabled and browser._team_card(1).get_node("Scroll/Details").text.contains("COST"),"slot reasons for incompatible squad")
 client.rooms=[]
 browser.refresh()
 check(browser.team_picker==null,"closed battle dismisses picker")
 check(browser.room_nodes.is_empty() and browser.get_node("Table/Column/Scroll/Rows/Empty").visible,"empty room list")
 browser.free()
 client.state="disconnected"
 check(rules.choose_slot(room,frame,[0,1])==3,"legacy requests prefer dead AI")
 for invalid in [-1,2,0.5,"0",true]:
  rules.request(relay,2,room,packet.merged({"team":invalid}))
  check(rules.pending.is_empty(),"reject invalid team "+str(invalid))
 rules.request(relay,2,room,packet.merged({"team":0.0}))
 check(rules.pending.has(2) and rules.pending[2].index==2 and rules.pending[2].member.team==0,"prefer chosen larger team over dead AI on other team")
 check(rules.summary(relay,room).teams==[1],"hide side with its final seat reserved")
 rules.request(relay,3,room,packet.merged({"team":0}))
 check(not rules.pending.has(3),"no fallback to other team")
 rules.cancel(relay,2)
 var ef_slots=packet.formation.duplicate(true)
 for slot in ef_slots:slot.enabled=false
 ef_slots[0]=session.default_config("RGM_79")
 ef_slots[0].enabled=true
 room.settings.faction=true
 room.settings.submode="UC0079"
 rules.request(relay,2,room,{"battle_id":3,"formation":ef_slots,"team":1})
 check(not rules.pending.has(2) and "阵营" in relay.error,"check selected faction only")
 rules.request(relay,2,room,{"battle_id":3,"formation":ef_slots,"team":0})
 check(rules.pending.has(2),"matching faction can choose larger team")
 rules.cancel(relay,2)
 room.settings.faction=false
 check(rules.choose_slot(room,frame,[1])==3,"dead AI preferred over first living AI")
 frame.actors[3][3][rules.hp_index]=10
 check(rules.choose_slot(room,frame,[1])==1,"living replacement when no dead AI")
 frame.actors[3][3][rules.hp_index]=0
 frame.remaining=119.9
 rules.request(relay,2,room,packet)
 check(rules.pending.is_empty(),"final two minutes locked")
 frame.remaining=120.0
 relay.clients[1].hot_join=false
 check(rules.summary(relay,room).teams.is_empty(),"legacy room locked")
 relay.clients[1].hot_join=true
 rules.request(relay,2,room,packet)
 check(rules.pending.has(2) and rules.pending[2].index==3 and room.members[3].id==-3,"reserve without removing AI")
 check(rules.summary(relay,room).humans==[1,0],"loading not counted yet")
 rules.cancel(relay,2)
 check(relay.clients[2].room==0 and room.members[3].id==-3 and rules.pending.is_empty(),"cancel restores slot")
 rules.request(relay,2,room,packet)
 rules.pending[2].expires=0
 rules.commit(relay,2,room)
 check(rules.pending.is_empty() and room.members[3].id==-3 and relay.clients[2].room==0,"timed out load cannot evict AI")
 rules.request(relay,2,room,packet)
 rules.request(relay,3,room,packet)
 rules.request(relay,4,room,packet)
 rules.request(relay,5,room,packet)
 check(rules.pending.size()==3 and not rules.pending.has(5) and rules.summary(relay,room).teams.is_empty(),"last seat cannot be double booked")
 var expected_seats:={}
 for id in rules.pending:expected_seats[id]=rules.pending[id].index
 rules.commit(relay,4,room)
 rules.commit(relay,2,room)
 rules.commit(relay,3,room)
 check(room.loaded.size()==4 and [2,3,4].all(func(id):return room.members[expected_seats[id]].id==id and room.battle.members[expected_seats[id]].id==id),"out of order completions")
 check(rules.summary(relay,room).teams.is_empty(),"no AI remaining")
 # A returning player uses the server session and original roster even when
 # fresh reinforcements are closed. A matching display name is insufficient.
 var seat:int=expected_seats[2]
 var bot:={"id":-10,"name":"Stand-in","team":room.members[seat].team,"bot":true}
 relay.rooms[7]=room
 rules.reserve(room,2,seat,bot)
 room.members[seat]=bot
 room.battle.members[seat]=bot.duplicate()
 room.battle.departed=[2]
 rules.played[7]={"pilot2":true}
 check(rules.choose_slot(room,frame,[0,1])==-1 and rules.summary(relay,room).teams.is_empty(),"stand-in unavailable for fresh recruits")
 relay.clients[5].name="Pilot2"
 check(not rules.can_return(room,5) and rules.already_played(room,5,"Pilot2"),"matching name cannot claim the seat")
 frame.remaining=10.0
 rules.request(relay,2,room,{"battle_id":2})
 check(not rules.pending.has(2),"stale battle id cannot reclaim the seat")
 rules.request(relay,2,room,{"battle_id":3})
 check(rules.pending.has(2) and rules.pending[2].index==seat and relay.sent[2].battle.returning and relay.sent[2].battle.departed.is_empty(),"return in last two minutes with original roster")
 rules.cancel(relay,2)
 check(rules.can_return(room,2) and rules.holds_seat(2),"cancelled load remains retryable")
 rules.clear(relay,7)
 check(not rules.holds_seat(2) and not bot.has("stand_in"),"no stale reservation after battle")
 var budget=load("res://scripts/core/battle_budget.gd").new()
 budget.reinforce(0,300.0)
 check(budget.at_base(0) and budget.balance(0)==5000,"full spending power")
 budget.accounts[0].income=1000
 budget.accounts[0].spent=1600
 var result=budget.settle(0,[{"team":0}],600.0)[0]
 check(result.opening==2500 and result.bonus==2500 and result.total==4400,"proportional grant and bonus, all score and spending")
 print("HOT JOIN ",checks," checks, ",failures," failures")
 quit(1 if failures else 0)
