extends RefCounted
var server
var serial:=0
const Codec=preload("res://scripts/network/battle_codec.gd")
const Delta=preload("res://scripts/network/snapshot_delta.gd")
const Encoder=preload("res://scripts/network/snapshot_encoder.gd")
const Interest=preload("res://scripts/network/battle_interest.gd")
var streams:Dictionary={}
func stream(rid:int)->Dictionary:
 if not streams.has(rid):streams[rid]={"source":Delta.new(),"interest":Interest.new(),"peers":{},"event_queues":{},"count":0,"latest":{}}
 return streams[rid]
func formation(value) -> Array:
 if not value is Array or value.size()!=4:return []
 var catalog=JSON.parse_string(FileAccess.get_file_as_string("res://data/catalog.json"))
 var result:Array=[]
 for slot in value:
  if not slot is Dictionary:return []
  var matches=catalog.units.filter(func(unit):return unit.id==slot.get("unit"))
  if matches.is_empty():return []
  if not matches[0].kits.any(func(kit):return kit.id==slot.get("kit")):return []
  var item={"unit":slot.unit,"kit":slot.kit,"enabled":slot.get("enabled",true)==true,"shield":slot.get("shield",true)==true}
  var paint_scheme:=str(slot.get("paint_scheme","default"))
  if paint_scheme=="default" or paint_scheme=="none" or paint_scheme.length()==16 and paint_scheme.is_valid_hex_number():
   item.paint_scheme=paint_scheme
  else:return []
  if slot.get("shield_id") is String:item.shield_id=slot.shield_id.left(80)
  for key in ["main_slots","secondary_slots"]:
   if slot.get(key) is Array:
    if slot[key].size()>16 or not slot[key].all(func(v):return (v is int or v is float) and v>=0 and v<128):return []
    item[key]=slot[key].map(func(v):return int(v))
  result.append(item)
 return result
func handle(id:int,p:Dictionary) -> bool:
 var kind=p.get("type","")
 if not kind in ["ai","kick","loadout","start","battle_progress","battle_loaded","battle_input","battle_deploy","battle_snapshot","battle_events","rtc_signal","battle_end","battle_return"]:return false
 var rid=int(server.clients[id].room)
 if not server.rooms.has(rid):server.fail(id,"尚未加入房间");return true
 var room:Dictionary=server.rooms[rid]
 if server.relief.pending.has(id):
  if p.get("battle_id")!=room.battle.id:return true
  if kind=="battle_loaded":server.relief.commit(server,id,room)
  elif kind=="battle_return":server.relief.cancel(server,id)
  return true
 if server.clients[id].has("settlement") and kind!="battle_return":return true
 if kind in ["loadout","ai","start"] and room.state!="waiting":server.fail(id,"对战已启动，不能修改房间");return true
 match kind:
  "battle_events":
   if not room.has("battle") or p.get("battle_id")!=room.battle.id or id!=int(room.battle.authority):return true
   if not p.get("data") is String or p.data.length()>120000:return true
   for member in room.members:
    if int(member.id)>0 and int(member.id)!=id:server.udp.send_packet(int(member.id),p)
  "rtc_signal":
   if not room.has("battle") or p.get("battle_id")!=room.battle.id:return true
   if not p.get("signal") is Dictionary or JSON.stringify(p.signal).length()>32000:return true
   var target:=int(p.get("target",0));var auth:=int(room.battle.authority)
   if target==0 and id==auth:
    checkpoint(rid).rtc.accept_signal(id,p.get("signal",{}));return true
   if id!=auth and target!=auth:return true
   if not server.clients.has(target) or int(server.clients[target].room)!=rid:return true
   if not p.get("signal") is Dictionary or JSON.stringify(p.signal).length()>32000:return true
   server.send(target,{"type":"rtc_signal","battle_id":room.battle.id,"peer":id,"signal":p.signal})
  "battle_checkpoint":
   if not room.has("battle") or int(room.battle.authority)!=id or p.get("battle_id")!=room.battle.id:return true
   if not p.get("data") is String or p.data.length()>120000:return true
   var value:Dictionary=Codec.unpack(p.data)
   if value.get("full") is Dictionary:stream(rid).latest=value.full
  "loadout":
   if room.settings.get("briefing",false) and room.members.any(func(m):return int(m.id)==id and m.ready):return true
   var slots=formation(p.get("formation"))
   if slots.is_empty():server.fail(id,"无效编组");return true
   for m in room.members:
    if int(m.id)==id and m.get("formation",[])!=slots:m.formation=slots;m.ready=false
   server.publish_room(rid)
  "kick":
   if int(room.host)!=id:server.fail(id,"\u53ea\u6709\u623f\u4e3b\u53ef\u4ee5\u79fb\u9664\u73a9\u5bb6");return true
   if room.state!="waiting":server.fail(id,"\u623f\u95f4\u5f00\u59cb\u540e\u4e0d\u80fd\u79fb\u9664\u73a9\u5bb6");return true
   var target=int(p.get("id",0))
   if target==id or not target in room.members.map(func(m):return int(m.id)) or not server.clients.has(target):server.fail(id,"\u8be5\u73a9\u5bb6\u4e0d\u5728\u623f\u95f4\u5185");return true
   if server.clients[target].has("settlement"):return true
   var kicked_name=str(room.members.filter(func(m):return int(m.id)==target)[0].name)
   room.members=room.members.filter(func(m):return int(m.id)!=target)
   server.clients[target].room=0
   server.send(target,{"type":"kicked","message":"\u623f\u4e3b\u5df2\u5c06\u4f60\u79fb\u51fa\u623f\u95f4"})
   server.room_message(rid,"\u7cfb\u7edf",kicked_name+" \u5df2\u88ab\u623f\u4e3b\u79fb\u51fa\u623f\u95f4")
   server.publish_room(rid);server.broadcast_list()
  "ai":
   if room.settings.get("submode")=="expedition":return true
   if int(room.host)!=id:server.fail(id,"只有房主可以管理 AI");return true
   var team=int(p.get("team",-1)) if p.get("team") is float or p.get("team") is int else -1
   var action=p.get("action","")
   if action=="clear":room.members=room.members.filter(func(m):return not m.get("bot",false))
   elif action=="remove":room.members=room.members.filter(func(m):return not (m.get("bot",false) and m.id==p.get("id")))
   elif team in [0,1] and action in ["add","fill"]:
    var count=room.members.filter(func(m):return int(m.team)==team).size()
    var amount=mini(1,int(room.capacity)/2-count) if action=="add" else int(room.capacity)/2-count
    for i in range(amount):
     serial+=1;room.members.append({"id":-serial,"name":"AI-%03d"%serial,"team":team,"ready":true,"bot":true})
   else:server.fail(id,"无效 AI 操作");return true
   server.publish_room(rid);server.broadcast_list()
  "start":
   if room.members.any(func(m):return m.get("settling",false)):server.fail(id,"请等待其他玩家完成结算");return true
   if room.settings.get("submode")=="expedition" and not room.settings.get("briefing",false):server.fail(id,"请先确认行动编组");return true
   if int(room.host)!=id:server.fail(id,"只有房主可以开始作战");return true
   for m in room.members:
    if m.get("bot",false):continue
    if not m.get("formation") is Array or (int(m.id)!=id and not m.ready):server.fail(id,"请等待所有玩家提交编组并准备");return true
   for m in room.members:
    if m.get("bot",false):continue
    var issues=Session.formation_issues(m,room.settings)
    if not issues.is_empty():server.fail(id,str(m.name)+": "+" · ".join(issues));return true
   serial+=1
   room.battle={"individual_results":true,"loading_progress":{},"id":serial,"authority":id,"mode":"host","seed":randi(),"room":room.settings.duplicate(true),"members":room.members.duplicate(true),"capacity":room.capacity}
   room.state="loading";room.loaded=[];room.started_at=Time.get_ticks_msec()
   print("BATTLE START room=",rid," mode=",room.battle.mode)
   begin(rid,id)
   server.publish_room(rid);server.broadcast_list()
  "battle_progress","battle_loaded","battle_input","battle_deploy":
   if not room.has("battle") or p.get("battle_id")!=room.battle.id:return true
   if kind in ["battle_progress","battle_loaded"]:
    if room.state!="loading" or id in room.loaded:return true
    if kind=="battle_loaded":
     room.loaded.append(id)
     publish_progress(room,id,100)
     release_if_ready(room,rid)
    elif (p.get("progress") is int or p.get("progress") is float):
     # Intermediate milestones cannot open the barrier. Limit fan-out to 5% steps.
     var percent:=clampi(int(p.progress),0,99)
     if percent>=int(room.battle.loading_progress.get(str(id),0))+5:publish_progress(room,id,percent)
   else:
    if kind=="battle_input" and p.get("data") is PackedByteArray:
     if p.data.is_empty() or p.data.size()>12000:return true
    elif not p.get("data") is String or p.data.length()>16000:return true
    # Unchanged subscriptions need no decompression or re-encoding here.
    # Only the host reads the owner state and validates gameplay events.
    if kind=="battle_input" and not (p.get("same_view")==true and server.udp.streams.get(id,{}).get("delta_v4",false)):
     var input:Dictionary=Codec.unpack(p.data)
     stream(rid).interest.view(id,input.get("view"))
    server.udp.send_packet(int(room.battle.authority),{"type":kind,"battle_id":room.battle.id,"peer":id,"data":p.data})
  "battle_snapshot":
   if not room.has("battle") or int(room.battle.authority)!=id or p.get("battle_id")!=room.battle.id:return true
   if not Codec.valid_payload(p.get("data")):return true
   var channel:Dictionary=stream(rid)
   queue_snapshot(channel,id,p)
  "battle_end":
   if room.has("battle") and int(room.battle.authority)==id and p.get("battle_id")==room.battle.id:
    if not p.get("data","") is String or p.get("data","").length()>120000:return true
    finish_room(rid,p.get("data",""))
  "battle_return":
   var receipt:Dictionary=server.clients[id].get("settlement",{})
   if not receipt.is_empty():
    if p.get("battle_id")!=receipt.battle_id:return true
    server.clients[id].erase("settlement")
    for m in room.members:
     if int(m.id)==id:m.erase("settling")
    server.send(id,{"type":"battle_closed","reason":""})
    server.publish_room(rid)
   elif not room.has("battle") or p.get("battle_id")!=room.battle.id:return true
   elif int(room.host)==id:reset_room(rid,"房主结束了对战")
   else:
    server.send(id,{"type":"battle_closed","reason":""})
    server.leave_room(id,true);server.send(id,{"type":"left"});server.broadcast_list()
 return true
# One decoder and one replaceable pending frame per room. Never accumulate
# a playback backlog when several large worlds arrive on the same tick.
func queue_snapshot(channel:Dictionary,id:int,p:Dictionary):
 if channel.has("decoding"):
  channel.pending=p
  return
 var job:={"authority":id,"battle_id":p.battle_id,"decoder":channel.source,"data":p.data}
 channel.decoding=job
 channel.task=WorkerThreadPool.add_task(decode_source.bind(job),true,"Decode battle state")

static func decode_source(job:Dictionary):
 var packet:=Codec.unpack(job.data)
 job.snapshot=job.decoder.receive_stream(packet,true)
 job.refresh=packet.has("retain")

func reset_source(channel:Dictionary):
 if channel.has("decoding"):
  WorkerThreadPool.wait_for_task_completion(channel.task)
  channel.erase("decoding")
 channel.erase("pending")
 channel.source.reset()

func poll_source(rid:int,channel:Dictionary):
 if not channel.has("decoding"):return
 var job:Dictionary=channel.decoding
 if not WorkerThreadPool.is_task_completed(channel.task):return
 WorkerThreadPool.wait_for_task_completion(channel.task)
 channel.erase("decoding")
 var room:Dictionary=server.rooms[rid]
 var id:int=job.authority
 if channel.has("pending"):
  var pending:Dictionary=channel.pending
  channel.erase("pending")
  queue_snapshot(channel,id,pending)
 var snapshot:Dictionary=job.snapshot
 if snapshot.is_empty() or room.battle.id!=job.battle_id or int(room.battle.authority)!=id:return
 if job.refresh:server.udp.acknowledge(id,room.battle.id,snapshot.seq)
 channel.latest=snapshot;channel.count+=1;channel.interest.groups.clear()
 var now:=Time.get_ticks_msec()
 var coarse:bool=now>=channel.get("map_due",0)
 if coarse:channel.map_due=now+1000
 for m in room.members:
  var peer:int=int(m.id)
  if peer<=0 or peer==id or not server.clients.has(peer) or server.clients[peer].get("detached",false):continue
  if not channel.event_queues.has(peer):channel.event_queues[peer]=[]
  for event in snapshot.get("events",[]):
   if critical_event(event):channel.event_queues[peer].append(event)
  # Skip obsolete snapshots before encoding; never queue seconds of stale combat.
  if channel.event_queues[peer].size()>2048:
   server.clients[peer].wire.failed=true;channel.event_queues[peer]=[];continue
  if server.clients[peer].wire.outgoing.size()>65536:continue
  if not channel.peers.has(peer):channel.peers[peer]=Encoder.new()
  if channel.peers[peer].busy():continue
  var visible:Dictionary=channel.interest.select(snapshot,peer,coarse,server.udp.compact_view(peer),server.udp.streams.get(peer,{}).get("delta_v4",false))
  visible.events=visible.events.filter(func(event):return not critical_event(event))
  visible.events.append_array(channel.event_queues[peer])
  channel.event_queues[peer]=[]
  server.udp.submit_snapshot(peer,room.battle.id,channel.peers[peer],visible)

func publish_progress(room:Dictionary,peer:int,percent:int):
 room.battle.loading_progress[str(peer)]=percent
 for m in room.members:
  if int(m.id)!=peer and server.clients.get(int(m.id),{}).get("loading_progress",false):
   server.send(int(m.id),{"type":"battle_progress","battle_id":room.battle.id,"peer":peer,"progress":percent})

func release_if_ready(room:Dictionary,rid:int)->bool:
 if room.state!="loading":return false
 # departure runs before leave_room removes the seat. Also exclude disconnected seats.
 var humans:Array=room.members.filter(func(m):return not m.get("bot",false) and m.get("connected",true) and not int(m.id) in room.battle.get("departed",[]))
 if humans.is_empty() or not humans.all(func(m):return int(m.id) in room.loaded):return false
 room.state="playing"
 room.battle.released=true
 for m in humans:server.send(int(m.id),{"type":"battle_go","battle_id":room.battle.id})
 server.publish_room(rid);server.broadcast_list()
 return true

func begin(rid:int,authority:int):
 var room:Dictionary=server.rooms[rid];room.battle.authority=authority
 room.battle.transport="central_udp"
 for m in room.members:
  if int(m.id)>0:server.send(int(m.id),{"type":"battle_begin","battle":room.battle})
# The final event uses the ordered lobby connection. Keep it off public room
# updates and replay it only to a reconnecting peer still viewing results.
func finish_room(rid:int,data:String):
 var room:Dictionary=server.rooms[rid]
 var receipt:={"type":"battle_events","battle_id":room.battle.id,"data":data}
 for member in room.members:
  if member.get("bot",false):continue
  var peer:=int(member.id)
  if not server.clients.has(peer):continue
  member.ready=false
  member.settling=true
  server.clients[peer].settlement=receipt
  if peer!=int(room.battle.authority) and not data.is_empty():server.send(peer,receipt)
 clear_stream(rid)
 room.settings.erase("briefing");room.settings.erase("mission_seed")
 room.erase("battle");room.erase("loaded");room.erase("started_at")
 room.state="waiting"
 server.publish_room(rid);server.broadcast_list()

func reset_room(rid:int,reason:String):
 if not server.rooms.has(rid):return
 var room:Dictionary=server.rooms[rid]
 print("BATTLE CLOSED room=",rid," reason=",reason)
 for member in room.members:
  if int(member.id)>0:server.send(int(member.id),{"type":"battle_closed","reason":reason})
  member.ready=member.get("bot",false)
 clear_stream(rid)
 room.settings.erase("briefing");room.settings.erase("mission_seed")
 room.erase("battle");room.state="waiting"
 server.publish_room(rid);server.broadcast_list()
func critical_event(event:Array)->bool:
 return preload("res://scripts/network/battle_events.gd").critical(event)
func clear_stream(rid:int):
 server.relief.clear(server,rid)
 if not streams.has(rid):return
 reset_source(streams[rid])
 if streams[rid].has("checkpoint"):streams[rid].checkpoint.queue_free()
 for encoder in streams[rid].peers.values():encoder.reset()
 streams.erase(rid)
func tick():
 for peer in server.relief.pending.keys():
  if Time.get_ticks_msec()>server.relief.pending[peer].expires:server.relief.cancel(server,peer)
 for rid in streams.keys():
  if not server.rooms.has(rid) or not server.rooms[rid].has("battle"):clear_stream(rid);continue
  var channel:Dictionary=streams[rid]
  poll_source(rid,channel)
  for peer in channel.peers.keys():
   var encoded:PackedByteArray=channel.peers[peer].poll_bytes()
   if not server.clients.has(peer) or server.clients[peer].get("detached",false):
    if not channel.peers[peer].busy():channel.peers.erase(peer)
    continue
   if not encoded.is_empty():
    # Only keyframes need a redundant chunk. An ordinary delta is superseded
    # on the next tick and is never a prerequisite for the following frame.
    server.udp.send_packet(peer,{"type":"battle_snapshot","battle_id":server.rooms[rid].battle.id,"data":encoded},false,not channel.peers[peer].independent_delta)
 for rid in server.rooms.keys():
  var room:Dictionary=server.rooms[rid]
  if room.state=="loading" and Time.get_ticks_msec()-int(room.started_at)>60000:reset_room(rid,"玩家加载超时")
func candidate_ping(member:Dictionary)->int:
 var ping:int=int(member.get("ping",-1))
 return ping if ping>=0 else 2147483647
func departure(id:int,rid:int):
 if not server.rooms.has(rid):return
 var room:Dictionary=server.rooms[rid]
 var candidates:Array=[]
 for member in room.members:
  var candidate:=int(member.id)
  if candidate<=0 or candidate==id or member.get("bot",false) or not server.clients.has(candidate) or server.clients[candidate].get("detached",false):continue
  candidates.append(member)
 candidates.sort_custom(func(a,b):return candidate_ping(a)<candidate_ping(b))
 if room.has("battle"):
  var departed:Array=room.battle.get("departed",[])
  if id in departed:return
  departed.append(id);room.battle.departed=departed
  var previous_authority:=int(room.battle.get("authority",0))
  var is_host_authority:bool=room.battle.get("mode","host")=="host" and previous_authority==id
  if int(room.host)==id and not candidates.is_empty():
   var next_host:=int(candidates[0].id)
   room.host=next_host
   if is_host_authority:
    room.battle.authority=next_host
    var channel:=stream(rid)
    reset_source(channel)
    for encoder in channel.peers.values():encoder.reset()
    channel.peers.clear()
    for member in room.members:
     var recipient:=int(member.id)
     if recipient>0 and recipient!=id:server.send(recipient,{"type":"battle_authority","battle_id":room.battle.id,"authority":next_host})
    # Keep the relay's shared anchor immutable. Only a legacy successor
    # needs weapon definitions expanded before the migration packet.
    var checkpoint:Dictionary=channel.latest
    if checkpoint.get("authority_state",{}).has("salvos") and not server.udp.streams.get(next_host,{}).get("delta_v2",false):
     checkpoint=checkpoint.duplicate(true)
     if not Codec.expand_salvos(checkpoint):checkpoint={}
    server.send(next_host,{"type":"battle_takeover","battle_id":room.battle.id,"snapshot":Codec.pack(checkpoint),"departed":departed})
    if room.state=="playing":server.send(next_host,{"type":"battle_go","battle_id":room.battle.id})
   server.room_message(rid,"\u7cfb\u7edf","\u623f\u4e3b\u79bb\u7ebf\uff0c\u623f\u4e3b\u6743\u5df2\u79fb\u4ea4\u7ed9 "+str(candidates[0].name)+"\uff08\u5f53\u524d Ping \u6700\u4f4e\uff09")
  var authority:=int(room.battle.get("authority",0))
  if authority>0 and authority!=id:server.send(authority,{"type":"battle_peer_left","battle_id":room.battle.id,"peer":id})
  if room.state=="loading":
   publish_progress(room,id,-1)
   if release_if_ready(room,rid):return
  server.publish_room(rid);server.broadcast_list()
 elif int(room.host)==id and not candidates.is_empty():
  room.host=int(candidates[0].id)
  server.room_message(rid,"\u7cfb\u7edf","\u623f\u4e3b\u79bb\u7ebf\uff0c\u623f\u4e3b\u6743\u5df2\u79fb\u4ea4\u7ed9 "+str(candidates[0].name)+"\uff08\u5f53\u524d Ping \u6700\u4f4e\uff09")
  server.publish_room(rid);server.broadcast_list()

func rejoined(peer:int,rid:int)->void:
 if not server.rooms.has(rid):return
 var room:Dictionary=server.rooms[rid]
 if not room.has("battle"):return
 room.battle.departed=room.battle.get("departed",[]).filter(func(value):return int(value)!=peer)
 if room.state=="loading":publish_progress(room,peer,100 if peer in room.loaded else 0)
 var channel:=stream(rid)
 if channel.peers.has(peer):channel.peers[peer].reset();channel.peers.erase(peer)
 channel.event_queues.erase(peer)
 var authority:=int(room.battle.get("authority",0))
 if authority==peer:reset_source(channel)
 if authority>0 and authority!=peer:server.send(authority,{"type":"battle_peer_returned","battle_id":room.battle.id,"peer":peer})

func shutdown():
 for rid in streams.keys():clear_stream(rid)

func checkpoint(rid:int):
 var channel:Dictionary=stream(rid)
 if not channel.has("checkpoint"):
  var node=preload("res://server/rtc_checkpoint.gd").new();server.add_child(node);channel.checkpoint=node;node.configure(server,rid)
 return channel.checkpoint
