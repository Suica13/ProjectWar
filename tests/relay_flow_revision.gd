extends SceneTree

const Link = preload("res://scripts/network/authority_link.gd")
const Wire = preload("res://scripts/network/lobby_wire.gd")
const Codec = preload("res://scripts/network/battle_codec.gd")
var errors := 0
var checks := 0

func check(ok: bool, label: String) -> void:
 checks += 1
 if not ok:
  printerr("FAIL: ",label)
  errors += 1

func _initialize():
 call_deferred("run")

func run():
 var link := Link.new()
 var receiver := Link.Receiver.new()
 var last: PackedByteArray
 for i in range(1, 101):
  var t := i * 50
  link.sent(i, 4000, t)
  var receipt := receiver.observe(i, 4000, true, t+130)
  if not receipt.is_empty():
   link.receipt(receipt,t+260)
   last=receipt
 check(link.interval(5260)==Link.NORMAL,"constant 260 ms RTT keeps 20 Hz")
 check(not link.needs_parity(5260),"steady deltas release parity")
 var count := link.receipt_count
 link.receipt(last,5500)
 link.receipt(last.slice(0,4),5500)
 check(link.receipt_count==count,"duplicate and partial reports ignored")
 check(link.interval(7500)==Link.MAX_INTERVAL,"unresponsive link yields bandwidth")
 for i in range(101, 146):
  var t := i*50
  link.sent(i,4000,t)
  var receipt := receiver.observe(i,1700,i%2==0,t+280)
  if not receipt.is_empty():link.receipt(receipt,t+480)
 check(link.limit>0 and link.interval(7730)>0.05 and link.interval(7730)<=0.125,"loss plus growing backlog reduces only snapshot frequency")
 check(link.needs_parity(7730),"weak uplink protects multipart frames")
 for i in range(146, 900):
  var t := i*50
  link.sent(i,4000,t)
  var receipt := receiver.observe(i,4000,true,t+130)
  if not receipt.is_empty():link.receipt(receipt,t+260)
 check(link.interval(45210)==Link.NORMAL,"sustained clean path restores normal rate")

 var lobby = load("res://server/lobby_server.gd").new()
 lobby.battles.server=lobby
 lobby.udp.received_bytes=1<<38
 lobby.udp.sent_bytes=1<<37
 lobby.sample_rates(1000)
 lobby.udp.received_bytes+=250000
 lobby.udp.sent_bytes+=600
 lobby.udp.received_state_bytes+=240000
 lobby.udp.sent_state_bytes+=500
 lobby.sample_rates(3000)
 check(lobby.network_rates==Vector2(125000,300),"small TX after large totals uses actual elapsed time")
 check(lobby.state_rates==Vector2(120000,250),"snapshot rates exclude other traffic")
 var members:=[]
 for i in range(1,4):
  members.append({"id":i,"name":"Pilot %d"%i,"team":i%2,"ping":100-i*10})
  lobby.clients[i]={"room":1,"name":members[-1].name,"wire":Wire.new()}
  lobby.udp.connections[i]=i+500
  lobby.udp.streams[i]={"battle":7,"ack":41,"delta_v2":true}
 var room:={"id":1,"members":members,"name":"Main","host":1,"state":"playing","messages":[],
  "battle":{"id":7,"authority":1,"transport":"central_udp","mode":"host","members":members.duplicate(true)}}
 lobby.rooms[1]=room
 lobby.publish_room(1)
 var common:PackedByteArray = lobby.clients[2].wire.outgoing.duplicate()
 lobby.send(1,{"type":"left"})
 check(lobby.clients[2].wire.outgoing==common and lobby.clients[3].wire.outgoing==common,"private response cannot leak into another socket queue")
 var channel:Dictionary=lobby.battles.stream(1)
 channel.latest={"phase":"playing","seq":65,"authority_state":{"stats":[20,21]}}
 channel.last_good_ms=1000
 channel.last_input={2:6700,3:4999}
 lobby.battles.check_stall(1,room,channel,6999)
 check(room.host==1,"brief outage keeps the host")
 lobby.battles.check_stall(1,room,channel,8800)
 check(room.host==1,"no transfer if all UDP links are stale")
 channel.last_input[2]=8700
 lobby.battles.check_stall(1,room,channel,8800)
 check(room.host==2 and room.battle.authority==2,"fresh input preferred over stale low ping")
 check(room.members.size()==3 and room.battle.get("departed",[]).is_empty(),"old host remains seated")
 check(lobby.udp.streams[1].ack==-1 and lobby.udp.streams[2].ack==-1,"both directions drop old baselines")
 var takeover:={}
 for line in lobby.clients[2].wire.outgoing.get_string_from_utf8().split("\n",false):
  var packet=JSON.parse_string(line)
  if packet.type=="battle_takeover":takeover=packet
 check(not takeover.is_empty() and Codec.unpack(takeover.snapshot)==channel.latest,"successor receives full checkpoint")
 check(not "battle_takeover" in lobby.clients[3].wire.outgoing.get_string_from_utf8(),"only successor receives simulation state")
 lobby.battles.handle(1,{"type":"battle_snapshot","battle_id":7,"data":Codec.pack({"full":channel.latest})})
 check(not channel.has("decoding"),"stale authority cannot resume publishing")
 var after:=Time.get_ticks_msec()+7100
 channel.last_input[1]=after
 lobby.battles.check_stall(1,room,channel,after)
 check(room.host==2,"avoid immediate transfer back")
 lobby.udp.streams[1].missing_since=1
 lobby.udp.accepted_state(1)
 check(not lobby.udp.streams[1].has("missing_since"),"valid snapshot cancels anchor request")
 lobby.battles.shutdown()
 lobby.free()
 print("RELAY FLOW ",checks," checks, ",errors," failures")
 quit(1 if errors else 0)
