extends SceneTree

class Relay:
 var battles = load("res://server/battle_rooms.gd").new()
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
 check(rules.summary(relay,room).teams==[1],"smaller team")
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
 var previous=browser.room_nodes[7]
 payload.remaining-=1
 browser.refresh()
 check(previous==browser.room_nodes[7],"reuse rows on clock update")
 client.rooms=[]
 browser.refresh()
 check(browser.room_nodes.is_empty() and browser.get_node("Table/Column/Scroll/Rows/Empty").visible,"empty room list")
 browser.free()
 client.state="disconnected"
 check(rules.choose_slot(room,frame,[0,1])==3,"equally balanced teams also prefer dead AI")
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
 var budget=load("res://scripts/core/battle_budget.gd").new()
 budget.reinforce(0,300.0)
 check(budget.at_base(0) and budget.balance(0)==5000,"full spending power")
 budget.accounts[0].income=1000
 budget.accounts[0].spent=1600
 var result=budget.settle(0,[{"team":0}],600.0)[0]
 check(result.opening==2500 and result.bonus==2500 and result.total==4400,"proportional grant and bonus, all score and spending")
 print("HOT JOIN ",checks," checks, ",failures," failures")
 quit(1 if failures else 0)
