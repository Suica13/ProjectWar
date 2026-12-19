extends RefCounted
var server
var serial:=0
var workers:Dictionary={}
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
 if not kind in ["ai","kick","loadout","start","battle_loaded","battle_input","battle_deploy","battle_snapshot","battle_events","rtc_signal","battle_end","battle_return"]:return false
 var rid=int(server.clients[id].room)
 if not server.rooms.has(rid):server.fail(id,"尚未加入房间");return true
 var room:Dictionary=server.rooms[rid]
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
   if room.settings.get("submode")=="expedition" and not room.settings.get("briefing",false):server.fail(id,"请先确认行动编组");return true
   if int(room.host)!=id:server.fail(id,"只有房主可以开始作战");return true
   for m in room.members:
    if m.get("bot",false):continue
    if not m.get("formation") is Array or (int(m.id)!=id and not m.ready):server.fail(id,"请等待所有玩家提交编组并准备");return true
   for m in room.members:
    if m.get("bot",false):continue
    var previous_room=Session.room;var previous_formation=Session.formation
    Session.room=room.settings.duplicate(true);Session.room.player_team=int(m.team);Session.formation=m.formation
    var issues=Session.formation_issues()
    Session.room=previous_room;Session.formation=previous_formation
    if not issues.is_empty():server.fail(id,str(m.name)+": "+" · ".join(issues));return true
   if room.get("authority_mode","host")=="server" and workers.size()>=8:server.fail(id,"服务端模拟进程已满（8 场），请稍后重试或使用房主权威");return true
   serial+=1
   room.battle={"id":serial,"authority":id,"mode":room.get("authority_mode","host"),"seed":randi(),"room":room.settings.duplicate(true),"members":room.members.duplicate(true),"capacity":room.capacity}
   room.state="loading";room.loaded=[];room.started_at=Time.get_ticks_msec()
   print("BATTLE START room=",rid," mode=",room.battle.mode)
   if room.battle.mode=="server":spawn_worker(rid)
   else:begin(rid,id)
   server.publish_room(rid);server.broadcast_list()
  "battle_loaded","battle_input","battle_deploy":
   if not room.has("battle") or p.get("battle_id")!=room.battle.id:return true
   if kind=="battle_loaded":
    if not id in room.loaded:room.loaded.append(id)
    var humans=room.members.filter(func(m):return not m.get("bot",false) and m.get("connected",true))
    if humans.all(func(m):return int(m.id) in room.loaded):
     room.state="playing";server.send(int(room.battle.authority),{"type":"battle_go","battle_id":room.battle.id});server.publish_room(rid);server.broadcast_list()
   else:
    if not p.get("data") is String or p.data.length()>16000:return true
    if kind=="battle_input":
     var input:Dictionary=Codec.unpack(p.data)
     stream(rid).interest.view(id,input.get("view"))
    server.udp.send_packet(int(room.battle.authority),{"type":kind,"battle_id":room.battle.id,"peer":id,"data":p.data})
  "battle_snapshot":
   if not room.has("battle") or int(room.battle.authority)!=id or p.get("battle_id")!=room.battle.id:return true
   if not p.get("data") is String or p.data.length()>120000:return true
   var channel:Dictionary=stream(rid)
   var snapshot:Dictionary=channel.source.decode(Codec.unpack(p.data),false)
   if snapshot.is_empty():return true
   channel.latest=snapshot;channel.count+=1;channel.interest.groups.clear()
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
    var visible:Dictionary=channel.interest.select(snapshot,peer,channel.count%20==0)
    visible.events=visible.events.filter(func(event):return not critical_event(event))
    visible.events.append_array(channel.event_queues[peer])
    channel.event_queues[peer]=[]
    channel.peers[peer].submit(visible,true,true)
  "battle_end":
   if room.has("battle") and int(room.battle.authority)==id and p.get("battle_id")==room.battle.id:
    room.state="finished";server.publish_room(rid);server.broadcast_list()
  "battle_return":
   if room.state=="finished":reset_room(rid,"")
   elif room.has("battle") and int(room.host)==id:reset_room(rid,"房主结束了对战")
   else:
    server.send(id,{"type":"battle_closed","reason":""})
    server.leave_room(id);server.send(id,{"type":"left"});server.broadcast_list()
 return true
func begin(rid:int,authority:int):
 var room:Dictionary=server.rooms[rid];room.battle.authority=authority
 room.battle.transport="central_udp"
 for m in room.members:
  if int(m.id)>0:server.send(int(m.id),{"type":"battle_begin","battle":room.battle})
 if authority!=int(room.host):server.send(authority,{"type":"battle_begin","battle":room.battle})
func spawn_worker(rid:int):
 var room:Dictionary=server.rooms[rid]
 var token=Crypto.new().generate_random_bytes(24).hex_encode()
 var path="user://workers/%d-%d.json" % [rid,room.battle.id]
 DirAccess.make_dir_recursive_absolute("user://workers")
 var file=FileAccess.open(path,FileAccess.WRITE)
 if file==null:reset_room(rid,"无法创建权威模拟进程配置");return
 file.store_string(JSON.stringify({"token":token,"room":rid,"port":server.listener.get_local_port()}));file.close()
 var args:PackedStringArray=["--headless","--log-file",ProjectSettings.globalize_path("user://workers/room-%d.log"%rid)]
 if OS.has_feature("editor"):args.append_array(["--path",ProjectSettings.globalize_path("res://"),"--script","res://server/worker_main.gd"])
 args.append_array(["--","--battle-worker="+ProjectSettings.globalize_path(path),"--mute-audio"])
 var pid=OS.create_process(OS.get_executable_path(),args,false)
 if pid<0:reset_room(rid,"无法启动权威模拟进程");return
 print("WORKER room=",rid," pid=",pid)
 workers[rid]={"pid":pid,"token":token,"path":path,"peer":0}
func authenticate(id:int,p:Dictionary) -> bool:
 if p.get("type")!="worker":return false
 for rid in workers:
  var worker:Dictionary=workers[rid]
  if worker.peer!=0 or p.get("token")!=worker.token:continue
  worker.peer=id;worker.token="";server.clients[id].room=rid;server.clients[id].name="[Simulation]";server.clients[id].worker=true
  server.send(id,{"type":"welcome","peer_id":id,"name":server.server_name,"protocol":server.PROTOCOL})
  begin(rid,id);return true
 server.fail(id,"无效模拟进程凭证");return true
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
 stop_worker(rid)
 server.publish_room(rid);server.broadcast_list()
func stop_worker(rid:int):
 if not workers.has(rid):return
 var worker:Dictionary=workers[rid];workers.erase(rid)
 if OS.is_process_running(int(worker.pid)):OS.kill(int(worker.pid))
 if FileAccess.file_exists(worker.path):DirAccess.remove_absolute(worker.path)
func critical_event(event:Array)->bool:
 return preload("res://scripts/network/battle_events.gd").critical(event)
func clear_stream(rid:int):
 if not streams.has(rid):return
 if streams[rid].has("checkpoint"):streams[rid].checkpoint.queue_free()
 for encoder in streams[rid].peers.values():encoder.reset()
 streams.erase(rid)
func tick():
 for rid in streams.keys():
  if not server.rooms.has(rid) or not server.rooms[rid].has("battle"):clear_stream(rid);continue
  var channel:Dictionary=streams[rid]
  for peer in channel.peers.keys():
   var encoded:String=channel.peers[peer].poll()
   if not server.clients.has(peer) or server.clients[peer].get("detached",false):
    if not channel.peers[peer].busy():channel.peers.erase(peer)
    continue
   if not encoded.is_empty():server.udp.send_packet(peer,{"type":"battle_snapshot","battle_id":server.rooms[rid].battle.id,"data":encoded},false)
 for rid in server.rooms.keys():
  var room:Dictionary=server.rooms[rid]
  if room.state=="loading" and Time.get_ticks_msec()-int(room.started_at)>60000:reset_room(rid,"玩家或模拟进程加载超时")
 for rid in workers.keys():
  if not OS.is_process_running(int(workers[rid].pid)):reset_room(rid,"服务端模拟进程已停止")
func candidate_ping(member:Dictionary)->int:
 var ping:int=int(member.get("ping",-1))
 return ping if ping>=0 else 2147483647
func departure(id:int,rid:int):
 if not server.rooms.has(rid):return
 var room:Dictionary=server.rooms[rid]
 if server.clients.has(id) and server.clients[id].get("worker",false):
  # stop_worker removes the record before shutdown. Ignore delayed disconnects
  # from that process even if another battle has started in the same room.
  if not workers.has(rid) or int(workers[rid].peer)!=id:return
  reset_room(rid,"\u670d\u52a1\u7aef\u6218\u6597\u8fdb\u7a0b\u8fde\u63a5\u4e2d\u65ad");return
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
    stream(rid).source.reset()
    for member in room.members:
     var recipient:=int(member.id)
     if recipient>0 and recipient!=id:server.send(recipient,{"type":"battle_authority","battle_id":room.battle.id,"authority":next_host})
    server.send(next_host,{"type":"battle_takeover","battle_id":room.battle.id,"snapshot":Codec.pack(stream(rid).latest),"departed":departed})
    if room.state=="playing":server.send(next_host,{"type":"battle_go","battle_id":room.battle.id})
   server.room_message(rid,"\u7cfb\u7edf","\u623f\u4e3b\u79bb\u7ebf\uff0c\u623f\u4e3b\u6743\u5df2\u79fb\u4ea4\u7ed9 "+str(candidates[0].name)+"\uff08\u5f53\u524d Ping \u6700\u4f4e\uff09")
  var authority:=int(room.battle.get("authority",0))
  if authority>0 and authority!=id:server.send(authority,{"type":"battle_peer_left","battle_id":room.battle.id,"peer":id})
  if room.state=="loading":
   var loading_humans:Array=room.members.filter(func(m):return not m.get("bot",false) and m.get("connected",true))
   if loading_humans.all(func(m):return int(m.id) in room.loaded):
    room.state="playing"
    var loading_authority:=int(room.battle.authority)
    server.send(loading_authority,{"type":"battle_go","battle_id":room.battle.id})
    server.broadcast_list()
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
 var channel:=stream(rid)
 if channel.peers.has(peer):channel.peers[peer].reset();channel.peers.erase(peer)
 channel.event_queues.erase(peer)
 var authority:=int(room.battle.get("authority",0))
 if authority==peer:channel.source.reset()
 if authority>0 and authority!=peer:server.send(authority,{"type":"battle_peer_returned","battle_id":room.battle.id,"peer":peer})

func shutdown():
 for rid in streams.keys():clear_stream(rid)
 for rid in workers.keys():stop_worker(rid)

func checkpoint(rid:int):
 var channel:Dictionary=stream(rid)
 if not channel.has("checkpoint"):
  var node=preload("res://server/rtc_checkpoint.gd").new();server.add_child(node);channel.checkpoint=node;node.configure(server,rid)
 return channel.checkpoint
