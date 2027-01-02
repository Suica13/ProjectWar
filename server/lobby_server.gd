extends Node
const Wire=preload("res://scripts/network/lobby_wire.gd")
const PROTOCOL:=10
var relief=preload("res://server/reinforcements.gd").new()
var battles=preload("res://server/battle_rooms.gd").new()
var listener:=TCPServer.new()
var udp=preload("res://scripts/network/udp_battle_transport.gd").new()
var clients:Dictionary={}
var rooms:Dictionary={}
const RECONNECT_GRACE_MS := 60000
var ping_dirty:Dictionary={}
var rate_sample_ms:=0
var network_rates:=Vector2.ZERO
var state_rates:=Vector2.ZERO
var last_rx:=0
var last_tx:=0
var last_state_rx:=0
var last_state_tx:=0
var queued_bytes:=0
var next_peer:=1
var next_room:=1
var server_name:="ProjectWar 主要服务器"
var turn=preload("res://server/turn_credentials.gd").new()
var turn_config_path:=OS.get_executable_path().get_base_dir().path_join("server.cfg")
var port:=13450
var bind_address:="127.0.0.1"
const IDLE_USEC := 16000
const LOBBY_USEC := 8000
const LIVE_USEC := 6944
const JOB_USEC := 2000
var next_control_poll:=0
var list_dirty:=false
var list_due:=0
var closed_rx:=0
var closed_tx:=0
var sample_period_ms:=0
var sample_start_ms:=0
var last_poll_ms:=0
var max_poll_gap_ms:=0
var sample_polls:=0
var sample_draws:=0
var dedicated := bool(ProjectSettings.get_setting("application/run/server_only",false))
func _init()->void:add_child(udp)
static func configure_process() -> void:
 # The frame limiter spins on Windows. Sleep between socket polls and let
 # Godot redraw only invalidated GUI controls, even when the window is visible.
 Engine.max_fps=0
 OS.low_processor_usage_mode=true
 OS.low_processor_usage_mode_sleep_usec=IDLE_USEC
func listen() -> Error:
 battles.server=self
 rate_sample_ms=Time.get_ticks_msec()
 if dedicated:
  for arg in OS.get_cmdline_user_args():
   if arg.begins_with("--stats-seconds="):sample_period_ms=clampi(int(arg.get_slice("=",1)),0,3600)*1000
  sample_start_ms=Time.get_ticks_msec()
  sample_draws=Engine.get_frames_drawn()
 turn.load_config(turn_config_path)
 var error:=listener.listen(port,bind_address)
 if error!=OK:return error
 udp.packet_received.connect(func(id,packet):battles.handle(id,packet))
 error=udp.listen(self,bind_address,listener.get_local_port())
 if error!=OK:listener.stop()
 elif dedicated:configure_process()
 return error
func wake_for_job() -> void:
 if dedicated:OS.low_processor_usage_mode_sleep_usec=JOB_USEC

func sample_rates(now:int)->void:
 # Keep lifetime counters as int64: a float32 accumulator loses small
 # transmissions on a busy relay. Use real elapsed time even during stalls.
 var seconds:=(now-rate_sample_ms)/1000.0
 if seconds<=0:return
 var rx:int=closed_rx+udp.received_bytes
 var tx:int=closed_tx+udp.sent_bytes
 queued_bytes=0
 for client in clients.values():
  rx+=client.wire.received_bytes
  tx+=client.wire.sent_bytes
  queued_bytes+=client.wire.outgoing.size()
 network_rates=Vector2(rx-last_rx,tx-last_tx)/seconds
 state_rates=Vector2(udp.received_state_bytes-last_state_rx,udp.sent_state_bytes-last_state_tx)/seconds
 last_rx=rx
 last_tx=tx
 last_state_rx=udp.received_state_bytes
 last_state_tx=udp.sent_state_bytes
 rate_sample_ms=now

func _process(_delta:float) -> void:
 battles.tick()
 if dedicated:
  # Only wake early while waiting for a decode/encode result. A regular
  # 144 Hz poll would otherwise cost two extra ticks per relayed frame.
  var sleep_us:=IDLE_USEC if clients.is_empty() else LOBBY_USEC
  if not battles.streams.is_empty() or not udp.connections.is_empty():sleep_us=LIVE_USEC
  if battles.waiting_for_worker:sleep_us=JOB_USEC
  OS.low_processor_usage_mode_sleep_usec=sleep_us
 # Control traffic is separate from combat. Never poll all the TCP sockets
 # for each worker completion when many rooms are in flight.
 var now:=Time.get_ticks_msec()
 if now-rate_sample_ms>=1000:
  sample_rates(now)
  for rid in ping_dirty:
   if rooms.has(rid) and rooms[rid].state=="waiting":publish_room(rid)
  ping_dirty.clear()
 if sample_period_ms>0:sample_relay(now)
 if dedicated and now<next_control_poll:return
 next_control_poll=now+6
 while listener.is_connection_available():
  var socket=listener.take_connection()
  if clients.size()>=128:socket.disconnect_from_host();continue
  socket.set_no_delay(true)
  var wire=Wire.new();wire.socket=socket
  clients[next_peer]={"wire":wire,"name":"","room":0,"seen":Time.get_ticks_msec(),"joined":Time.get_ticks_msec(),"window":Time.get_ticks_msec(),"requests":0}
  next_peer+=1
 for id in clients.keys():
  if not clients.has(id):continue
  var c:Dictionary=clients[id];var wire=c.wire
  if c.get("detached",false):
   if now-int(c.seen)>RECONNECT_GRACE_MS:
    # After the automatic reconnect window, retain the pilot's original
    # battle slot behind an AI. A waiting room still loses the offline slot.
    if int(c.room)!=0:
     leave_room(id,true)
     broadcast_list()
    if not relief.holds_seat(id):drop(id)
   continue
  if paint_outbox.has(id) and not paint_outbox[id].is_empty() and wire.outgoing.size()<100000:
   send(id,paint_outbox[id].pop_front())
  for packet in wire.poll():
   if not clients.has(id) or c.get("detached",false):break
   if Time.get_ticks_msec()-int(c.window)>1000:c.window=Time.get_ticks_msec();c.requests=0
   c.requests+=1
   if c.requests>(512 if packet.get("type")=="rtc_signal" else 128):wire.failed=true;break
   c.seen=Time.get_ticks_msec();handle(id,packet)
  # Drain replies in this turn, including a welcome on a resumed socket.
  # Leaving them for the next read poll adds an entire server tick.
  wire.flush()
  if not clients.has(id) or c.get("detached",false):continue
  if wire.failed or wire.socket.get_status()!=StreamPeerTCP.STATUS_CONNECTED or now-int(c.seen)>30000 or (str(c.name).is_empty() and now-int(c.joined)>5000):detach(id)
 if list_dirty and now>=list_due:
  list_dirty=false
  list_due=now+75
  flush_lists()

# Optional per-process diagnostics for comparing a remote VM with local
# replays. No packet bodies, player names, tokens or per-frame log writes.
func sample_relay(now:int) -> void:
 if last_poll_ms>0:max_poll_gap_ms=maxi(max_poll_gap_ms,now-last_poll_ms)
 last_poll_ms=now
 sample_polls+=1
 if now-sample_start_ms<sample_period_ms:return
 var span:=(now-sample_start_ms)/1000.0
 var worst_age:=0
 for channel in battles.streams.values():
  worst_age=maxi(worst_age,now-int(channel.get("last_good_ms",now)))
 var drawn:=Engine.get_frames_drawn()
 print("RELAY pid=%d players=%d battles=%d polls_s=%.1f draws_s=%.1f max_poll_ms=%d oldest_state_ms=%d rx_kbps=%.1f tx_kbps=%.1f queued=%d skipped_total=%d udp_peers=%d state_rx_kbps=%.1f state_tx_kbps=%.1f" % [
  OS.get_process_id(),player_count(),battles.streams.size(),sample_polls/span,
  (drawn-sample_draws)/span,max_poll_gap_ms,worst_age,network_rates.x*0.008,network_rates.y*0.008,queued_bytes,udp.dropped_snapshots,udp.connections.size(),state_rates.x*0.008,state_rates.y*0.008])
 sample_polls=0;max_poll_gap_ms=0;sample_start_ms=now;sample_draws=drawn

func send(id:int,message:Dictionary) -> void:
 if message.get("type") in ["battle_begin","battle_resume"]:
  message=message.duplicate(true)
  if not clients[id].has("udp_token"):clients[id].udp_token=Crypto.new().generate_random_bytes(32).hex_encode()
  message.battle.udp_token=clients[id].udp_token;message.battle.udp_port=listener.get_local_port()
 if clients.has(id) and not clients[id].get("detached",false):clients[id].wire.send(message)
func fail(id:int,text:String) -> void:send(id,{"type":"error","message":text})
func player_count() -> int:
 var count:=0
 for c in clients.values():
  if not str(c.name).is_empty() and not c.get("detached",false):count+=1
 return count
var portraits:Dictionary={}
var paint_outbox:Dictionary={}
const Modes=preload("res://scripts/core/battle_modes.gd")
const PaintRules = preload("res://scripts/network/paint_mapping.gd")

func paint_manifest(rid: int, changed_owner: int = -1) -> void:
 if not rooms.has(rid):
  return
 for member in rooms[rid].members:
  var owner := int(member.id)
  if owner <= 0 or not clients.has(owner) or (changed_owner > 0 and owner != changed_owner):
   continue
  var items: Array = []
  for unit in clients[owner].get("paints", {}):
   for key in clients[owner].paints[unit]:
    items.append({"unit": unit, "key": key, "hash": clients[owner].paints[unit][key].hash})
  for target_member in rooms[rid].members:
   var target := int(target_member.id)
   if target > 0 and clients.has(target):
    if not paint_outbox.has(target):paint_outbox[target]=[]
    paint_outbox[target].append({"type":"paint_manifest","owner":owner,"items":items})

func clean_name(value,limit:int) -> String:
 if not value is String:return ""
 return value.replace("\n"," ").replace("\r"," ").replace("\t"," ").strip_edges().left(limit)
func handle(id:int,p:Dictionary) -> void:
 var c:Dictionary=clients[id];var kind=p.get("type","")
 if kind=="status":send(id,{"type":"status","name":server_name,"players":player_count(),"protocol":PROTOCOL});return
 if kind=="hello":
  if not str(c.name).is_empty():fail(id,"已经连接");return
  if p.get("protocol")!=PROTOCOL:fail(id,"协议版本不兼容");return
  if p.get("resume", "") != "":
   resume_session(id,p);return
  var name:=clean_name(p.get("name"),24)
  if name.is_empty():fail(id,"玩家名称不能为空");return
  c.breakthrough=p.get("breakthrough",false)==true
  c.hot_join=p.get("hot_join",false)==true
  c.loading_progress=p.get("loading_progress",false)==true
  c.name=name;c.token=Crypto.new().generate_random_bytes(32).hex_encode()
  send(id,{"type":"welcome","breakthrough":true,"peer_id":id,"name":server_name,"protocol":PROTOCOL,"token":c.token});broadcast_list();return
 if str(c.name).is_empty():fail(id,"请先连接服务器");return
 if battles.handle(id,p):return
 if c.has("settlement") and kind in ["ready","team","configure","briefing"]:return
 if int(c.room)!=0 and rooms.has(int(c.room)) and rooms[int(c.room)].state!="waiting" and kind in ["configure","team","ready","join"]:fail(id,"对战期间不能修改房间");return
 if kind=="bye":
  var current:Dictionary=rooms.get(int(c.room),{})
  if current.has("battle"):leave_room(id,true)
  if relief.holds_seat(id):
   if int(c.room)!=0:leave_room(id)
   detach(id)
  else:drop(id)
  return
 match kind:
  "paint_clear":
   var unit := str(p.get("unit", ""))
   if unit.length()>80 or not Catalog.index.has(unit):return
   if not c.has("paints"):c.paints={}
   c.paints.erase(unit)
  "paint_set":
   var unit := str(p.get("unit", ""))
   var key := str(p.get("key", ""))
   var raw_map=p.get("map",{})
   var source := key.get_slice("|", 1) if key.contains("|") else key
   var scheme := key.get_slice("|", 0) if key.contains("|") else "default"
   if scheme != "default" and (scheme.length() != 16 or not scheme.is_valid_hex_number()):return
   var mapping:Dictionary=Catalog.validate_paint(unit,source,raw_map)
   if mapping.is_empty():return
   if not c.has("paints"):c.paints={}
   if not c.paints.has(unit):
    if c.paints.size()>=4:return
    c.paints[unit]={}
   var count:=0
   var total:=0
   for saved_unit in c.paints:
    count+=c.paints[saved_unit].size()
    for saved_key in c.paints[saved_unit]:total+=JSON.stringify(c.paints[saved_unit][saved_key].map).length()
   if count>=128 or total+JSON.stringify(mapping).length()>512000:return
   c.paints[unit][key]={"hash":PaintRules.mapping_hash(mapping),"map":mapping}
  "paint_done":
   if rooms.has(int(c.room)):paint_manifest(int(c.room),id)
  "paint_get":
   var owner:=int(p.get("owner",0))
   var unit:=str(p.get("unit",""))
   var key:=str(p.get("key",""))
   if not rooms.has(int(c.room)) or not clients.has(owner) or int(clients[owner].room)!=int(c.room):send(id,{"type":"paint_missing"});return
   var asset:Dictionary=clients[owner].get("paints",{}).get(unit,{}).get(key,{})
   if asset.is_empty() or str(asset.hash)!=str(p.get("hash","")):send(id,{"type":"paint_missing"});return
   send(id,{"type":"paint_asset","owner":owner,"unit":unit,"key":key,"hash":asset.hash,"map":asset.map})
  "portrait_get":
   var key=str(p.get("key",""))
   if portraits.has(key):send(id,{"type":"portrait","key":key,"value":portraits[key]})
  "portrait_set":
   var value=p.get("value","")
   if not value is String or value.length()>24000:return
   if not value.is_empty() and not value.begins_with("jpeg:") and not value.begins_with("res://assets/pilots/"):return
   var key:String=value.sha256_text()
   portraits[key]=value;c.portrait=key
   if rooms.has(int(c.room)):
    for member in rooms[int(c.room)].members:
     if int(member.id)==id:member.portrait=key
    publish_room(int(c.room))
  "ping":
   send(id,{"type":"pong","stamp":p.get("stamp",0),"players":player_count()})
   c.ping_stamp=Time.get_ticks_msec();send(id,{"type":"ping_probe","stamp":c.ping_stamp})
  "ping_reply":
   if not (p.get("stamp") is int or p.get("stamp") is float) or int(p.stamp)!=int(c.get("ping_stamp",-1)):return
   var latency:=clampi(Time.get_ticks_msec()-int(p.stamp),0,30000)
   if rooms.has(int(c.room)):
    for member in rooms[int(c.room)].members:
     if int(member.id)==id:member.ping=latency
    ping_dirty[int(c.room)]=true
  "list":send_list(id)
  "create":
   if int(c.room)!=0:fail(id,"请先离开当前房间");return
   if rooms.size()>=64:fail(id,"服务器房间已满");return
   var name:=clean_name(p.get("name"),48)
   if name.is_empty():fail(id,"请输入房间名");return
   if p.has("capacity") and not (p.capacity is int or p.capacity is float):fail(id,"无效房间人数");return
   var variant=p.get("variant","base_assault")
   var attacking_team=p.get("attacker",0)
   if p.get("matchup","order") not in Modes.MATCHUPS or (attacking_team!=0 and attacking_team!=1):fail(id,"无效房间设置");return
   if variant not in Modes.PLAYABLE:fail(id,"无效房间设置");return
   if variant=="breakthrough" and not c.get("breakthrough",false):fail(id,"战线推进需要更新客户端");return
   var map_id=Modes.ADVANCE_MAP if variant=="breakthrough" else str(p.get("map","NEWCITY_01"))
   if variant!="breakthrough" and map_id==Modes.ADVANCE_MAP:fail(id,"无效地图");return
   var capacity=preload("res://scripts/core/map_rules.gd").team_capacity(map_id)*2
   if capacity<=0:fail(id,"无效地图");return
   var loadout=battles.formation(p.get("formation",[]))
   var rid:=next_room;next_room+=1
   rooms[rid]={"id":rid,"name":name,"host":id,"capacity":int(capacity),"state":"waiting","members":[{"id":id,"name":c.name,"portrait":c.get("portrait",""),"ready":false,"team":0}],"authority_mode":"host","messages":[],"settings":{"map":map_id,"duration":600,"unit_cost_limit":0,"formation_cost_limit":0,"submode":"order","faction":true,"ai_difficulty":"hard","fog_of_war":true}}
   rooms[rid].settings.variant=variant
   rooms[rid].settings.attacker=int(attacking_team)
   rooms[rid].settings.submode=p.get("matchup","order")
   rooms[rid].members[0]["formation"]=loadout
   c.room=rid;paint_manifest(rid);room_message(rid,"系统",str(c.name)+" 创建了房间");publish_room(rid);broadcast_list()
  "join":
   if int(c.room)!=0:fail(id,"请先离开当前房间");return
   var rid:=int(p.get("room_id",0)) if p.get("room_id") is float or p.get("room_id") is int else 0
   if not rooms.has(rid):fail(id,"房间不存在或已关闭");return
   var r:Dictionary=rooms[rid]
   if r.settings.get("variant")=="breakthrough" and not c.get("breakthrough",false):fail(id,"战线推进需要更新客户端");return
   if p.has("battle_id"):
    if r.state!="playing":fail(id,"当前战斗已停止增援");return
    relief.request(self,id,r,p);return
   if r.state!="waiting":fail(id,"房间已满或无法加入");return
   if r.settings.get("briefing",false):fail(id,"小队正在确认编组");return
   var team:=0
   if p.has("team"):
    if not (p.team is int or p.team is float) or (p.team!=0 and p.team!=1):fail(id,"无效队伍");return
    team=int(p.team)
   elif r.settings.get("submode")!="expedition":
    var count:=[0,0]
    for member in r.members:count[int(member.team)]+=1
    if count[1]<count[0]:team=1
    if relief.waiting_seat(r,team)==relief.NO_SEAT:team=1-team
   # Check again at commit time. Another client may have taken this AI.
   var seat:=relief.waiting_seat(r,team)
   if seat==relief.NO_SEAT:fail(id,"该队伍已满");return
   var newcomer={"id":id,"name":c.name,"portrait":c.get("portrait",""),"ready":false,"team":team,"formation":battles.formation(p.get("formation",[]))}
   if seat==relief.OPEN_SEAT:r.members.append(newcomer)
   else:r.members[seat]=newcomer
   c.room=rid
   paint_manifest(rid)
   room_message(rid,"系统",str(c.name)+" 加入了房间");publish_room(rid);broadcast_list()
  "leave":leave_room(id,true);send(id,{"type":"left"});broadcast_list()
  "briefing":
   if not rooms.has(int(c.room)):return
   var r:Dictionary=rooms[int(c.room)]
   if r.state!="waiting" or r.settings.get("submode")!="expedition":return
   if r.members.any(func(m):return m.get("settling",false)):return
   if p.has("entry"):
    if int(r.host)!=id or not r.settings.get("briefing",false) or not (p.entry is int or p.entry is float) or (p.entry!=0 and p.entry!=1):return
    r.settings.entry=int(p.entry)
   elif p.get("open") is bool:
    if p.open and (int(r.host)!=id or r.settings.get("briefing",false)):return
    r.settings.briefing=p.open
    if p.open:r.settings.mission_seed=randi();r.settings.entry=0
    for m in r.members:m.ready=false
   publish_room(int(c.room))
  "ready":
   if not rooms.has(int(c.room)) or not p.get("ready") is bool:fail(id,"无效准备状态");return
   var r:Dictionary=rooms[int(c.room)]
   for member in r.members:
    if int(member.id)==id:
     if p.ready:
      var issues=Session.formation_issues(member,r.settings)
      if not issues.is_empty():
       member.ready=false;publish_room(int(c.room));fail(id," / ".join(issues));return
     member.ready=p.ready
   publish_room(int(c.room));broadcast_list()
  "team":
   if not rooms.has(int(c.room)) or not (p.get("team") is float or p.get("team") is int) or (p.get("team")!=0 and p.get("team")!=1):fail(id,"无效队伍");return
   var r:Dictionary=rooms[int(c.room)]
   if r.settings.get("submode")=="expedition":return
   for member in r.members:
    if int(member.id)==id and int(member.team)!=int(p.team):
     var seat:=relief.waiting_seat(r,int(p.team))
     if seat==relief.NO_SEAT:fail(id,"该队伍已满");return
     if seat>=0:r.members[seat].team=member.team
     member.team=int(p.team);member.ready=false
   publish_room(int(c.room));broadcast_list()
  "chat":
   var rid:=int(c.room)
   if not rooms.has(rid):fail(id,"尚未加入房间");return
   var text:=clean_name(p.get("text"),300)
   if text.is_empty():return
   room_message(rid,str(c.name),text,id);publish_room(rid)
  "configure":
   if not rooms.has(int(c.room)):fail(id,"尚未加入房间");return
   var r:Dictionary=rooms[int(c.room)]
   if int(r.host)!=id:fail(id,"只有房主可以修改设置");return
   if not p.get("settings") is Dictionary:fail(id,"无效房间设置");return
   if r.state!="waiting" or r.settings.get("briefing",false):return
   var allowed:Dictionary={"duration":[180,300,600,1200],"unit_cost_limit":[0,200,250,300,350,400,450,500,550,600,650,700,750,800,900,1000,1250,1500,2000],"formation_cost_limit":[0,500,750,1000,1250,1500,1750,2000,2500,3000,4000,5000,6000],"submode":["order","UC0079","expedition"],"faction":[true,false],"fog_of_war":[true,false],"ai_difficulty":["easy","normal","hard"]}
   var catalog=preload("res://scripts/core/map_rules.gd").catalog()
   var map_ids:Array=[]
   for item in catalog:map_ids.append(item.id)
   allowed.variant=Modes.PLAYABLE
   allowed.attacker=[0,1]
   allowed.map=map_ids
   for key in p.settings:
    if not allowed.has(key) or not allowed[key].any(func(value):return (typeof(value)==typeof(p.settings[key]) or (value is int and p.settings[key] is float)) and value==p.settings[key]):fail(id,"无效房间设置");return
   var next_coop:bool=p.settings.get("submode",r.settings.get("submode"))=="expedition"
   var advance:bool=p.settings.get("variant",r.settings.get("variant"))=="breakthrough"
   if advance:
    if next_coop or p.settings.has("map"):fail(id,"无效房间设置");return
    if r.members.any(func(m):return not m.get("bot",false) and not clients.get(int(m.id),{}).get("breakthrough",false)):
     fail(id,"战线推进需要更新客户端");return
    if r.settings.map!=Modes.ADVANCE_MAP:p.settings.map=Modes.ADVANCE_MAP
   elif r.settings.map==Modes.ADVANCE_MAP and not p.settings.has("map"):p.settings.map="NEWCITY_01"
   if next_coop and r.members.filter(func(m):return not m.get("bot",false)).size()>5:
    fail(id,"合约模式最多支持 5 名玩家");return
   var changed:=false
   if p.settings.has("map") and not next_coop:
    var capacity=preload("res://scripts/core/map_rules.gd").team_capacity(p.settings.map)*2
    var humans=r.members.filter(func(m):return not m.get("bot",false))
    if humans.size()>capacity:fail(id,"目标地图只支持%d人" % capacity);return
    # Keep human seats, remove excess AI, then balance humans only if a team exceeds its new limit.
    for team in [0,1]:
     var team_humans=humans.filter(func(m):return int(m.team)==team)
     while team_humans.size()>capacity/2:
      var member=team_humans.pop_back();member.team=1-team
    for team in [0,1]:
     var excess=r.members.filter(func(m):return int(m.team)==team).size()-capacity/2
     for index in range(r.members.size()-1,-1,-1):
      if excess>0 and r.members[index].get("bot",false) and int(r.members[index].team)==team:r.members.remove_at(index);excess-=1
    r.capacity=capacity
   var was_coop:bool=r.settings.get("submode")=="expedition"
   for key in p.settings:
    if r.settings.get(key)!=p.settings[key]:changed=true
    r.settings[key]=p.settings[key]
   if r.settings.submode=="expedition":
    r.capacity=5
    r.members=r.members.filter(func(m):return not m.get("bot",false))
    for m in r.members:m.team=0
    r.settings.faction=false
   elif was_coop:
    r.capacity=preload("res://scripts/core/map_rules.gd").team_capacity(r.settings.map)*2
    for i in range(r.members.size()):r.members[i].team=i%2
   if changed:
    for member in r.members:member.ready=member.get("bot",false)
   publish_room(int(c.room));broadcast_list()
  "start":
   if not rooms.has(int(c.room)):fail(id,"尚未加入房间");return
   if int(rooms[int(c.room)].host)!=id:fail(id,"只有房主可以开始作战");return
   fail(id,"服务端大厅原型已连接；联网战斗同步尚未接入。")
  _:fail(id,"不支持的请求")
func room_message(rid:int,sender:String,text:String,sender_id:=0) -> void:
 var messages:Array=rooms[rid].messages
 var seq:=1 if messages.is_empty() else int(messages.back().get("seq",0))+1
 messages.append({"name":sender,"text":text,"sender_id":sender_id,"seq":seq})
 if messages.size()>60:messages.pop_front()
func publish_room(rid:int) -> void:
 if not rooms.has(rid):return
 # Shared public room only. Credentials are injected separately in send().
 var frame:=Wire.encode({"type":"room","room":rooms[rid]})
 for member in rooms[rid].members:
  var id:=int(member.id)
  if id>0 and clients.has(id) and not clients[id].get("detached",false):clients[id].wire.send_frame(frame)

func list_summaries()->Array:
 var list:Array=[]
 for r in rooms.values():list.append(relief.summary(self,r))
 return list

func send_list(id:int,common:Array=list_summaries(),players:int=player_count(),frame:=PackedByteArray()) -> void:
 # Only return restrictions are private. Copy the affected items before
 # changing their team choices, so a personal restriction cannot leak.
 var list:Array=[]
 for i in common.size():
  var summary:Dictionary=common[i]
  if not summary.has("battle_id"):continue
  var r:Dictionary=rooms[summary.id]
  var returning:=relief.can_return(r,id)
  if not returning and not relief.already_played(r,id,clients[id].name):continue
  if list.is_empty():list=common.duplicate()
  var item:=summary.duplicate()
  item["returning" if returning else "played"]=true
  item.teams=[]
  list[i]=item
 if list.is_empty() and not frame.is_empty():clients[id].wire.send_frame(frame)
 else:send(id,{"type":"rooms","rooms":common if list.is_empty() else list,"players":players})

func broadcast_list() -> void:
 list_dirty=true

func flush_lists() -> void:
 var common:Array=[]
 var frame:=PackedByteArray()
 var players:=0
 for id in clients:
  var c:Dictionary=clients[id]
  if int(c.room)!=0 or str(c.name).is_empty() or c.get("detached",false):continue
  if frame.is_empty():
   common=list_summaries()
   players=player_count()
   frame=Wire.encode({"type":"rooms","rooms":common,"players":players})
  send_list(id,common,players,frame)
func leave_room(id:int,returnable:=false) -> void:
 if not clients.has(id):return
 clients[id].erase("settlement")
 paint_outbox.erase(id)
 var rid:=int(clients[id].room);clients[id].room=0
 if not rooms.has(rid):return
 if relief.pending.has(id):relief.cancel(self,id);return
 battles.departure(id,rid)
 var r:Dictionary=rooms[rid]
 if r.has("battle"):
  if not relief.played.has(rid):relief.played[rid]={}
  relief.played[rid][str(clients[id].name).to_lower()]=true
 if r.has("battle") and (returnable or Session.has_faction_units(r.settings)):
  # Keep the actor index even when another pilot is still loading.
  var index:int=r.battle.members.find_custom(func(m):return int(m.id)==id)
  var seat:int=r.members.find_custom(func(m):return int(m.id)==id)
  if index>=0 and seat>=0:
   battles.serial+=1
   var bot:={"id":-battles.serial,"name":"AI-%03d"%battles.serial,"team":r.members[seat].team,"ready":true,"bot":true}
   if returnable:relief.reserve(r,id,index,bot)
   r.members[seat]=bot
   r.battle.members[index]=bot.duplicate()
   r.battle.loading_progress.erase(str(id))
   r.loaded.erase(id)
 r.members=r.members.filter(func(m):return int(m.id)!=id)
 var humans=r.members.filter(func(m):return not m.get("bot",false))
 if humans.is_empty():battles.clear_stream(rid);rooms.erase(rid);return
 if int(r.host)==id:
  r.host=int(humans[0].id)
  for m in r.members:m.ready=m.get("bot",false)
  room_message(rid,"系统","房主已离开，房主移交给 "+str(humans[0].name))
 else:room_message(rid,"系统",str(clients[id].name)+" 离开了房间")
 publish_room(rid)
func drop(id:int) -> void:
 if not clients.has(id):return
 leave_room(id)
 paint_outbox.erase(id)
 var wire=clients[id].wire
 closed_rx+=wire.received_bytes
 closed_tx+=wire.sent_bytes
 wire.close();clients.erase(id);broadcast_list()
func _exit_tree() -> void:
 shutdown()
func shutdown() -> void:
 udp.shutdown()
 battles.shutdown()
 for c in clients.values():
  if not c.get("detached",false):c.wire.send({"type":"server_shutdown","reason":"服务器已关闭"});c.wire.poll()
  c.wire.close()
 listener.stop()

func detach(id:int) -> void:
 if not clients.has(id):return
 var c:Dictionary=clients[id]
 if str(c.name).is_empty() or not c.has("token"):drop(id);return
 c.wire.close();c.detached=true;c.seen=Time.get_ticks_msec()
 if relief.pending.erase(id):c.room=0;c.interrupted_join=true
 var room_id:=int(c.room)
 if rooms.has(room_id):
  for member in rooms[room_id].members:
   if int(member.id)==id:member.connected=false
  publish_room(room_id)
 if not c.get("departure_notified",false):
  c.departure_notified=true
  battles.departure(id,int(c.room))
 broadcast_list()

func resume_session(new_id:int,p:Dictionary) -> void:
 var token=p.get("resume")
 if not token is String or token.length()!=64:fail(new_id,"重连凭证无效");return
 for old_id in clients.keys():
  if old_id==new_id:continue
  var old:Dictionary=clients[old_id]
  if old.get("token","")!=token:continue
  # Token possession restores the same peer identity; never duplicate a player or restart a battle.
  if rooms.get(int(old.room),{}).get("settings",{}).get("variant")=="breakthrough" and p.get("breakthrough")!=true:
   fail(new_id,"战线推进需要更新客户端");return
  old.breakthrough=p.get("breakthrough",false)==true
  old.hot_join=p.get("hot_join",false)==true
  old.loading_progress=p.get("loading_progress",false)==true
  # A restarted client has no live world to resume. Let it take back
  # its own stand-in through the normal synchronized late-entry path.
  if p.get("return_to_lobby")==true and rooms.get(int(old.room),{}).has("battle"):
   leave_room(old_id,true)
  closed_rx+=old.wire.received_bytes
  closed_tx+=old.wire.sent_bytes
  old.wire.close();old.wire=clients[new_id].wire;old.detached=false;old.departure_notified=false;old.seen=Time.get_ticks_msec();old.window=old.seen;old.requests=0
  paint_outbox.erase(new_id)
  clients.erase(new_id)
  send(old_id,{"type":"welcome","breakthrough":true,"peer_id":old_id,"name":server_name,"protocol":PROTOCOL,"token":token,"resumed":true})
  var rid=int(old.room)
  if rooms.has(rid):
   for member in rooms[rid].members:
    if int(member.id)==old_id:member.connected=true
   battles.rejoined(old_id,rid)
   publish_room(rid)
   paint_manifest(rid)
   if rooms[rid].has("battle"):send(old_id,{"type":"battle_resume","battle":rooms[rid].battle})
   elif old.has("settlement"):send(old_id,old.settlement)
   else:send(old_id,{"type":"battle_closed","reason":""})
  else:
   if old.erase("interrupted_join"):send(old_id,{"type":"battle_closed","reason":"加载中断，请重新加入"})
   send(old_id,{"type":"left"})
  broadcast_list();return
 fail(new_id,"重连会话已过期，请重新连接服务器")
