extends RefCounted
var server
var serial:=0
var workers:Dictionary={}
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
  if slot.get("shield_id") is String:item.shield_id=slot.shield_id.left(80)
  for key in ["main_slots","secondary_slots"]:
   if slot.get(key) is Array:
    if slot[key].size()>16 or not slot[key].all(func(v):return (v is int or v is float) and v>=0 and v<128):return []
    item[key]=slot[key].map(func(v):return int(v))
  result.append(item)
 return result if result.any(func(slot):return slot.enabled) else []
func handle(id:int,p:Dictionary) -> bool:
 var kind=p.get("type","")
 if not kind in ["ai","loadout","start","battle_loaded","battle_input","battle_deploy","battle_snapshot","battle_end","battle_return"]:return false
 var rid=int(server.clients[id].room)
 if not server.rooms.has(rid):server.fail(id,"尚未加入房间");return true
 var room:Dictionary=server.rooms[rid]
 if kind in ["loadout","ai","start"] and room.state!="waiting":server.fail(id,"对战已启动，不能修改房间");return true
 match kind:
  "loadout":
   var slots=formation(p.get("formation"))
   if slots.is_empty():server.fail(id,"无效编组");return true
   for m in room.members:
    if int(m.id)==id and m.get("formation",[])!=slots:m.formation=slots;m.ready=false
   server.publish_room(rid)
  "ai":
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
    var humans=room.members.filter(func(m):return not m.get("bot",false))
    if humans.all(func(m):return int(m.id) in room.loaded):
     room.state="playing";server.send(int(room.battle.authority),{"type":"battle_go","battle_id":room.battle.id});server.publish_room(rid);server.broadcast_list()
   else:
    if not p.get("data") is String or p.data.length()>16000:return true
    server.send(int(room.battle.authority),{"type":kind,"battle_id":room.battle.id,"peer":id,"data":p.data})
  "battle_snapshot":
   if not room.has("battle") or int(room.battle.authority)!=id or p.get("battle_id")!=room.battle.id:return true
   if not p.get("data") is String or p.data.length()>120000:return true
   for m in room.members:
    if int(m.id)>0 and int(m.id)!=id:server.send(int(m.id),{"type":"battle_snapshot","battle_id":room.battle.id,"data":p.data})
  "battle_end":
   if room.has("battle") and int(room.battle.authority)==id and p.get("battle_id")==room.battle.id:
    room.state="finished";server.publish_room(rid);server.broadcast_list()
  "battle_return":
   if room.state=="finished":reset_room(rid,"")
   elif room.has("battle") and int(room.host)==id:reset_room(rid,"房主结束了对战")
   else:server.leave_room(id);server.send(id,{"type":"left"});server.broadcast_list()
 return true
func begin(rid:int,authority:int):
 var room:Dictionary=server.rooms[rid];room.battle.authority=authority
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
 room.erase("battle");room.state="waiting"
 stop_worker(rid)
 server.publish_room(rid);server.broadcast_list()
func stop_worker(rid:int):
 if not workers.has(rid):return
 var worker:Dictionary=workers[rid];workers.erase(rid)
 if OS.is_process_running(int(worker.pid)):OS.kill(int(worker.pid))
 if FileAccess.file_exists(worker.path):DirAccess.remove_absolute(worker.path)
func tick():
 for rid in server.rooms.keys():
  var room:Dictionary=server.rooms[rid]
  if room.state=="loading" and Time.get_ticks_msec()-int(room.started_at)>60000:reset_room(rid,"玩家或模拟进程加载超时")
 for rid in workers.keys():
  if not OS.is_process_running(int(workers[rid].pid)):reset_room(rid,"服务端模拟进程已停止")
func departure(id:int,rid:int):
 if server.rooms.has(rid) and server.rooms[rid].has("battle"):
  # Do not silently migrate a running simulation without a full recovery checkpoint.
  reset_room(rid,"参战玩家断开，对战已返回房间")
func shutdown():
 for rid in workers.keys():stop_worker(rid)
