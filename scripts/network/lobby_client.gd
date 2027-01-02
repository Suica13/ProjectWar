extends Node
signal battle_started
signal loading_changed
signal battle_packet(packet:Dictionary)
signal battle_closed(reason:String)
var battle:Dictionary={}
var rtc
var udp
var rtc_interest=preload("res://scripts/network/battle_interest.gd").new()
var rtc_encoders:Dictionary={}
var rtc_events:Dictionary={}
var rtc_count:=0
var worker_ticket:=""
var snapshot_bytes:=0
signal changed
signal room_changed
signal paint_changed(owner: int, unit: String)
const PaintRules = preload("res://scripts/network/unit_paints.gd")
var paint_uploads: Array = []
var paint_fingerprints: Dictionary = {}
var paint_assets: Dictionary = {}
var paint_requests: Array = []
var paint_pending := ""
var pending_start := false

func sync_paint(unit: String = "") -> void:
 if state != "connected" or not worker_ticket.is_empty():
  return
 var schemes := {}
 for slot_config in Session.formation:
  if not slot_config.get("enabled", false):
   continue
  var id := str(slot_config.get("unit", ""))
  var scheme := str(slot_config.get("paint_scheme", "default"))
  if id.is_empty() or scheme == "none":
   continue
  if not schemes.has(id):
   schemes[id] = []
  if not schemes[id].has(scheme):
   schemes[id].append(scheme)
 if not unit.is_empty() and not schemes.has(unit):
  return
 var changed := false
 for old_unit in paint_fingerprints.keys():
  if not schemes.has(old_unit):
   paint_uploads.append({"type":"paint_clear","unit":old_unit})
   paint_fingerprints.erase(old_unit)
   if paint_assets.has(peer_id):
    paint_assets[peer_id].erase(old_unit)
   paint_changed.emit(peer_id,str(old_unit))
   changed = true
 for id in schemes:
  if not unit.is_empty() and id != unit:
   continue
  var items := {}
  for scheme in schemes[id]:
   var path: String = PaintRules.scheme_path(id, scheme)
   if path.is_empty() or not FileAccess.file_exists(path):
    continue
   var doc = JSON.parse_string(FileAccess.get_file_as_string(path))
   if not doc is Dictionary:
    continue
   var maps: Dictionary = PaintRules.document_maps(id, doc)
   for source in maps:
    var key: String = str(source) if scheme == "default" else scheme + "|" + str(source)
    items[key] = maps[source]
  var fingerprint := JSON.stringify(items).sha256_text()
  if paint_fingerprints.get(id, "") == fingerprint:
   continue
  paint_fingerprints[id] = fingerprint
  changed = true
  if paint_assets.has(peer_id):
   paint_assets[peer_id].erase(id)
   paint_changed.emit(peer_id,id)
  paint_uploads.append({"type":"paint_clear","unit":id})
  for key in items:
   paint_uploads.append({"type":"paint_set","unit":id,"key":str(key),"map":items[key]})
   _cache_paint(peer_id,id,str(key),items[key])
 if changed:
  paint_uploads.append({"type":"paint_done"})

func _cache_paint(owner: int, unit: String, key: String, raw_mapping: Dictionary) -> void:
 var source := key.get_slice("|", 1) if key.contains("|") else key
 var mapping:Dictionary=PaintRules.validate_mapping(unit,source,raw_mapping)
 if mapping.is_empty():
  return
 var image:Image=PaintRules.render(source,mapping)
 if image==null:
  return
 if not paint_assets.has(owner):
  paint_assets[owner]={}
 if not paint_assets[owner].has(unit):
  paint_assets[owner][unit]={}
 paint_assets[owner][unit][key]={"hash":PaintRules.mapping_hash(mapping),"texture":PaintRules.battle_texture(source, image)}
 paint_changed.emit(owner,unit)

func paint_texture(owner: int, unit: String, layer: String, path: String, scheme: String = "default") -> Texture2D:
 return PaintRules.layer_texture(paint_assets.get(owner, {}).get(unit, {}), path, layer, scheme)

func _paint_manifest(owner: int, items: Array) -> void:
 if owner <= 0:
  return
 var wanted := {}
 var next_requests: Array = []
 for entry in items:
  if not entry is Dictionary:
   continue
  var unit := str(entry.get("unit", ""))
  var key := str(entry.get("key", ""))
  var hash_value := str(entry.get("hash", ""))
  if hash_value.is_empty():
   continue
  if not wanted.has(unit):wanted[unit] = {}
  wanted[unit][key] = hash_value
  var cached: Dictionary = paint_assets.get(owner, {}).get(unit, {}).get(key, {})
  if str(cached.get("hash", "")) != hash_value:
   next_requests.append({"type": "paint_get", "owner": owner, "unit": unit, "key": key, "hash": hash_value})
 paint_requests = paint_requests.filter(func(request): return int(request.owner) != owner)
 paint_requests.append_array(next_requests)
 if paint_assets.has(owner):
  for unit in paint_assets[owner].keys():
   for key in paint_assets[owner][unit].keys():
    if wanted.get(unit, {}).get(key, "") == "":
     paint_assets[owner][unit].erase(key)
     paint_changed.emit(owner, str(unit))

signal server_status_changed
signal problem(message:String)
const PROTOCOL:=10
const Wire=preload("res://scripts/network/lobby_wire.gd")
var wire
var departing_wire
var departure_deadline:=0
var resume_token := ""
var recoverable_sessions:Dictionary={}
var battle_ticket_path := ""
var reconnect_started := 0
var reconnect_next := 0
var reconnect_timeout_ms := 45000
var state:="disconnected"
var peer_id:=0
var server_name:=""
var endpoint:=""
var players:=0
var latency_ms:=-1
var rooms:Array=[]
var room:Dictionary={}
var last_error:=""
var connection_started:=0
var initial_retries:=0
var last_received:=0
var last_ping:=0
var supports_breakthrough:=false
var hello_sent:=false
var portraits:Dictionary={}
var portrait_requests:Dictionary={}
func room_portrait(key:String)->Texture2D:
 if not key.is_empty() and not portraits.has(key) and not portrait_requests.has(key):
  portrait_requests[key]=true;send({"type":"portrait_get","key":key})
 return preload("res://scripts/network/pilot_portraits.gd").texture(str(portraits.get(key,"")))
func sync_portrait()->void:
 if state=="connected":send({"type":"portrait_set","value":preload("res://scripts/network/pilot_portraits.gd").payload()})
var pending_name:=""
var probes:Dictionary={}
var servers:Array=[{"name":"主要服务器","address":"","state":"未配置","players":0,"latency":-1},{"name":"测试服务器","address":"","state":"未配置","players":0,"latency":-1}]
func _ready() -> void:
 if FileAccess.file_exists("res://data/servers.json"):
  var config=JSON.parse_string(FileAccess.get_file_as_string("res://data/servers.json"))
  if config is Array:
   for i in range(mini(2,config.size())):
    if config[i] is Dictionary:servers[i].address=str(config[i].get("address",""))
func parse_address(value:String) -> Dictionary:
 var text:=value.strip_edges();var host:="";var port_text:=""
 if text.begins_with("["):
  var end:=text.find("]:")
  if end<0:return {}
  host=text.substr(1,end-1);port_text=text.substr(end+2)
 else:
  if text.count(":")!=1:return {}
  host=text.get_slice(":",0);port_text=text.get_slice(":",1)
 if host.is_empty() or not port_text.is_valid_int():return {}
 var port:=int(port_text)
 if port<1 or port>65535 or host.contains("/") or host.contains(" "):return {}
 return {"host":host,"port":port}
# A pilot can restart the app while a stand-in still holds their seat. Only
# send that server's existing ticket, never try to claim a seat by nickname.
func _remember_battle() -> void:
 if battle_ticket_path.is_empty() or resume_token.length()!=64 or not worker_ticket.is_empty():return
 recoverable_sessions[battle_ticket_path]=resume_token
 var file:=FileAccess.open(battle_ticket_path,FileAccess.WRITE)
 if file:file.store_string(resume_token)

func _forget_ticket() -> void:
 recoverable_sessions.erase(battle_ticket_path)
 if not battle_ticket_path.is_empty() and FileAccess.file_exists(battle_ticket_path):
  DirAccess.remove_absolute(ProjectSettings.globalize_path(battle_ticket_path))

func _recovery_token() -> String:
 if recoverable_sessions.has(battle_ticket_path):return recoverable_sessions[battle_ticket_path]
 if not FileAccess.file_exists(battle_ticket_path):return ""
 if Time.get_unix_time_from_system()-FileAccess.get_modified_time(battle_ticket_path)<86400:
  var token:=FileAccess.get_file_as_string(battle_ticket_path)
  if token.length()==64 and token.is_valid_hex_number():return token
 _forget_ticket()
 return ""

func connect_server(address:String,player_name:String) -> bool:
 var target:=parse_address(address)
 if target.is_empty():report("请输入有效的服务器 IP : 端口（IPv6 使用 [地址]:端口）");return false
 disconnect_server(false)
 endpoint=address.strip_edges();pending_name=player_name.strip_edges().left(24)
 if pending_name.is_empty():pending_name="驾驶员"
 battle_ticket_path="user://battle_rejoin_"+(endpoint+"\n"+pending_name).sha256_text()+".session"
 resume_token=_recovery_token() if worker_ticket.is_empty() else ""
 wire=Wire.new();var error=wire.socket.connect_to_host(target.host,target.port)
 if error!=OK:disconnect_server(false);report("无法连接服务器："+error_string(error));return false
 initial_retries=0
 state="connecting";hello_sent=false;connection_started=Time.get_ticks_msec();last_received=connection_started;last_error="";changed.emit();return true
func disconnect_server(notify:bool=true,return_battle:=false) -> void:
 close_rtc()
 if not resume_token.is_empty() and (state=="reconnecting" or not battle.is_empty() or rooms.any(func(r):return r.get("returning",false))):
  recoverable_sessions[battle_ticket_path]=resume_token
 if wire!=null:
  if state=="connected":
   # The server reserves seats on a broken TCP connection. Give an explicit
   # goodbye time to drain even when the socket only accepts a partial write.
   if departing_wire!=null:departing_wire.close()
   departing_wire=wire
   departure_deadline=Time.get_ticks_msec()+1000
   var goodbye:={"type":"bye"}
   if return_battle and not battle.is_empty():
    goodbye.return_battle=battle.id
   departing_wire.send(goodbye)
   _poll_departure()
  else:wire.close()
  wire=null
 resume_token="";reconnect_started=0
 battle={}
 paint_uploads.clear();paint_requests.clear();paint_pending="";paint_assets.clear();paint_fingerprints.clear();pending_start=false
 state="disconnected";peer_id=0;players=0;latency_ms=-1;rooms.clear();room={};server_name=""
 if notify:changed.emit();room_changed.emit()
func report(text:String) -> void:
 GameAudio.cue("error")
 last_error=text;problem.emit(text);changed.emit()
func send(packet:Dictionary) -> void:
 if state=="connected" and wire!=null:
  wire.send(packet)
  wire.flush()
func refresh_rooms() -> void:send({"type":"list"});ping()
func ping() -> void:
 if state!="connected" or wire==null:return
 last_ping=Time.get_ticks_msec()
 wire.send_probe({"type":"ping","stamp":last_ping})
func create_room(title:String,capacity:int,_authority_mode:String="host",map_id:String="NEWCITY_01",variant:String="base_assault",matchup:String="order",attacker:=0) -> void:
 if variant=="breakthrough" and not supports_breakthrough:return
 sync_paint();send({"type":"create","variant":variant,"matchup":matchup,"attacker":attacker,"name":title,"map":map_id,"capacity":capacity,"authority_mode":"host","formation":Session.submitted_formation()})
func join_room(id:int, battle_id:int=0, team:int=-1) -> void:
 sync_paint()
 var request:={"type":"join","room_id":id,"formation":Session.submitted_formation()}
 if battle_id>0:
  request.battle_id=battle_id
 if team>=0:request.team=team
 send(request)
func leave_room() -> void:send({"type":"leave"})
func set_ready(value:bool) -> void:
 if value and not Session.formation_issues().is_empty():
  last_error=" / ".join(Session.formation_issues());changed.emit();return
 if value:sync_paint();send({"type":"loadout","formation":Session.submitted_formation()})
 send({"type":"ready","ready":value})
func update_formation() -> void:
 if state == "connected" and not room.is_empty():sync_paint();send({"type":"loadout","formation":Session.submitted_formation()})
func kick_member(id:int) -> void:send({"type":"kick","id":id})
func start_battle() -> void:
 sync_paint()
 pending_start = true
func loading_progress(percent:int) -> void:
 if battle.is_empty() or not battle.has("loading_progress") or battle.get("released",false):return
 var step:=clampi(percent,0,99)
 if step<int(battle.loading_progress.get(str(peer_id),0))+5:return
 battle.loading_progress[str(peer_id)]=step
 send({"type":"battle_progress","battle_id":battle.id,"progress":step})

func confirm_loaded() -> void:
 if battle.is_empty():return
 battle.local_ready=true
 battle_send("battle_loaded")

func battle_send(kind:String,data:Dictionary={}) -> void:
 if battle.is_empty():return
 if kind in ["battle_input","battle_events"] and udp!=null and udp.streams.get(1,{}).get("delta_v4",false):
  var payload:=preload("res://scripts/network/battle_codec.gd").pack_bytes(data)
  udp.send_packet(1,{"type":kind,"battle_id":battle.id,"data":payload},true,true,not data.has("view"))
  return
 var encoded=preload("res://scripts/network/battle_codec.gd").pack(data)
 if kind=="battle_snapshot":snapshot_bytes=encoded.length()
 if kind in ["battle_input","battle_deploy","battle_events"] and udp!=null:
  udp.send_packet(1,{"type":kind,"battle_id":battle.id,"data":encoded})
 elif kind in ["battle_input","battle_deploy"] and rtc!=null:
  rtc.send_packet(int(battle.authority),{"type":kind,"battle_id":battle.id,"data":encoded})
 else:send({"type":kind,"battle_id":battle.id,"data":encoded})
func set_team(value:int) -> void:send({"type":"team","team":value})
func chat(text:String) -> void:send({"type":"chat","text":text})
func _poll_departure()->void:
 departing_wire.poll()
 if departing_wire.failed or departing_wire.socket.get_status()!=StreamPeerTCP.STATUS_CONNECTED or Time.get_ticks_msec()>=departure_deadline:
  departing_wire.close()
  departing_wire=null

func _process(_delta:float) -> void:
 if departing_wire!=null:_poll_departure()
 poll_probes()
 for peer in rtc_encoders:
  var output:String=rtc_encoders[peer].poll()
  if not output.is_empty() and rtc!=null and not battle.is_empty():rtc.send_packet(peer,{"type":"battle_snapshot","battle_id":battle.id,"data":output})
 if state=="reconnecting":
  if Time.get_ticks_msec()-reconnect_started>reconnect_timeout_ms:
   disconnect_server();report("重连超时，请重新连接服务器");return
  if wire==null and Time.get_ticks_msec()>=reconnect_next:_retry_connection()
 elif state=="connecting" and wire==null:
  if Time.get_ticks_msec()-connection_started>5000:
   disconnect_server();report("连接失败或超时，请检查地址与服务端");return
  if Time.get_ticks_msec()>=reconnect_next:
   var started:=connection_started
   _retry_connection()
   connection_started=started
   if wire==null:
    disconnect_server();report("连接失败或超时，请检查地址与服务端");return
 if state=="connected" and wire!=null:
  if not paint_uploads.is_empty() and wire.outgoing.size()<100000:
   send(paint_uploads.pop_front())
  elif pending_start and paint_uploads.is_empty() and wire.outgoing.size()<100000:
   pending_start=false;send({"type":"loadout","formation":Session.submitted_formation()});send({"type":"start"})
  if paint_pending.is_empty() and not paint_requests.is_empty() and wire.outgoing.size()<100000:
   var request:Dictionary=paint_requests.pop_front()
   paint_pending=str(request.owner)+"|"+str(request.unit)+"|"+str(request.key)
   send(request)
 if wire==null:return
 var active=wire
 for packet in active.poll():receive(packet)
 if wire!=active:return
 var status=wire.socket.get_status();var now:=Time.get_ticks_msec()
 if active.failed or status==StreamPeerTCP.STATUS_ERROR or status==StreamPeerTCP.STATUS_NONE or (state in ["connecting","reconnecting"] and now-connection_started>5000) or now-last_received>15000:
  # Simultaneous launches can overflow a Windows TCP accept backlog. Only
  # retry a closed socket with no reply inside the original five seconds.
  if state=="connecting" and status in [StreamPeerTCP.STATUS_ERROR,StreamPeerTCP.STATUS_NONE] and active.received_bytes==0 and resume_token.is_empty() and initial_retries<2 and now-connection_started<4250:
   initial_retries+=1
   wire.close();wire=null;hello_sent=false
   reconnect_next=now+150*initial_retries+posmod(hash(pending_name)+OS.get_process_id(),230)
   return
  if not resume_token.is_empty():
   wire.close();wire=null;hello_sent=false
   if state!="reconnecting":reconnect_started=now
   state="reconnecting";reconnect_next=now+850+posmod(peer_id*73,300);last_error="连接中断，正在自动重连…";changed.emit();return
  var was_connecting:=state=="connecting";disconnect_server();report("连接失败或超时，请检查地址与服务端" if was_connecting else "与服务器的连接已断开，请重新连接");return
 if status==StreamPeerTCP.STATUS_CONNECTED and not hello_sent:
  var fresh_scene:=state=="connecting" and not resume_token.is_empty() and battle.is_empty()
  wire.socket.set_no_delay(true);hello_sent=true;wire.send({"type":"worker","token":worker_ticket} if not worker_ticket.is_empty() else {"type":"hello","protocol":PROTOCOL,"name":pending_name,"resume":resume_token,"return_to_lobby":fresh_scene,"loading_progress":true,"hot_join":true,"breakthrough":true})
  wire.flush()
 if state=="connected" and now-last_ping>=3000:ping()
func _ready_room(state_data: Dictionary) -> bool:
 if state_data.get("state","") != "waiting": return false
 var humans := 0
 for member in state_data.get("members",[]):
  if member.get("bot",false): continue
  humans += 1
  if not member.get("connected",true) or (int(member.id) != int(state_data.host) and not member.get("ready",false)): return false
 return humans >= 2

# Compare room snapshots once at reception. Lobby, deployment and battle chat
# can all be alive together and may rebuild their history independently.
func _room_notices(next_room:Dictionary) -> void:
 if room.is_empty() or next_room.is_empty() or room.id!=next_room.id:return
 var existing:={}
 var self_name:=pending_name
 for member in room.members:
  existing[int(member.id)]=true
  if int(member.id)==peer_id:self_name=member.name
 for member in next_room.members:
  var id:=int(member.id)
  if id>0 and id!=peer_id and not existing.has(id) and not member.get("bot",false):
   GameAudio.cue("player_join")
   break
 var before:Array=room.messages
 var after:Array=next_room.messages
 if after.is_empty():return
 # Older servers send name/text only. Match the retained suffix when history rolls over.
 var start:=mini(before.size(),after.size())
 if after.back().has("seq"):
  var last:=0 if before.is_empty() else int(before.back().get("seq",0))
  start=after.size()
  while start>0 and int(after[start-1].get("seq",0))>last:start-=1
 else:
  while start>0 and before.slice(before.size()-start)!=after.slice(0,start):start-=1
 for i in range(start,after.size()):
  var message:Dictionary=after[i]
  if message.has("sender_id"):
   if int(message.sender_id)<=0 or int(message.sender_id)==peer_id:continue
  elif message.name=="系统" or message.name==self_name:continue
  GameAudio.cue("incoming_chat",0.48)
  break

func receive(p:Dictionary) -> void:
 if not valid_packet(p):
  disconnect_server();report("服务器返回了无效的协议数据");return
 last_received=Time.get_ticks_msec()
 match p.get("type",""):
  "server_shutdown":disconnect_server();report(str(p.reason))
  "battle_begin":battle=p.battle;_remember_battle();setup_rtc();last_error="";battle_started.emit()
  "battle_resume":
   if battle.is_empty() or battle.get("id")!=p.battle.id:
    battle=p.battle;_remember_battle();setup_rtc();battle_started.emit()
   else:
    var previous_authority:int=int(battle.authority)
    var ready_before_disconnect:bool=battle.get("local_ready",false)
    battle=p.battle;setup_rtc()
    if ready_before_disconnect and not battle.get("released",false):confirm_loaded()
    battle_packet.emit({"type":"battle_roster","battle_id":battle.id})
    if previous_authority!=int(battle.authority):battle_packet.emit({"type":"battle_authority","battle_id":battle.id,"authority":int(battle.authority)})
   loading_changed.emit()
   changed.emit()
  "battle_progress":
   if battle.has("loading_progress") and p.battle_id==battle.id:
    battle.loading_progress[str(int(p.peer))]=int(p.progress)
    loading_changed.emit()
  "battle_go","battle_input","battle_deploy","battle_snapshot","battle_events","battle_authority","battle_takeover","battle_peer_left","battle_peer_returned":
   if not battle.is_empty() and p.get("battle_id")==battle.id:
    if p.type=="battle_go":battle.released=true
    if p.type=="battle_authority":
     battle.authority=int(p.authority)
     # Central UDP endpoint does not change when simulation ownership changes.
     # Reconnecting every subscriber here creates a synchronized handshake outage.
     if battle.get("transport","")!="central_udp":setup_rtc()
    battle_packet.emit(p)
  "battle_closed":close_rtc();battle={};battle_closed.emit(str(p.get("reason","")))
  "welcome":
   supports_breakthrough=p.get("breakthrough",false)==true
   recoverable_sessions.erase(battle_ticket_path)
   resume_token=str(p.get("token",resume_token));reconnect_started=0
   peer_id=int(p.get("peer_id",0));server_name=str(p.get("name","服务器"));state="connected";last_error="";portrait_requests.clear();ping();sync_portrait();sync_paint();changed.emit()
  "rtc_signal":
   if rtc!=null and int(p.battle_id)==int(battle.get("id",-1)):rtc.accept_signal(int(p.peer),p.signal)
  "portrait":portraits[str(p.key)]=str(p.value);room_changed.emit()
  "paint_manifest":_paint_manifest(int(p.owner),p.items)
  "paint_missing":paint_pending=""
  "paint_asset":
   paint_pending=""
   if PaintRules.mapping_hash(p.map)==str(p.hash):
    _cache_paint(int(p.owner),str(p.unit),str(p.key),p.map)
  "rooms":rooms=p.get("rooms",[]);players=int(p.get("players",0));changed.emit()
  "room":
   var next_room:Dictionary=p.get("room",{})
   if room.is_empty() and not next_room.is_empty():GameAudio.cue("room")
   if _ready_room(next_room) and not _ready_room(room):GameAudio.cue("ready")
   _room_notices(next_room)
   room=next_room;last_error=""
   if not battle.is_empty() and next_room.get("battle",{}).get("id")==battle.id and battle.members!=next_room.battle.members:
    battle.members=next_room.battle.members
    battle_packet.emit({"type":"battle_roster","battle_id":battle.id})
   room_changed.emit()
  "left":
   room={}
   # The server's grace period can expire while this app is suspended.
   # A stand-in now owns the slot, so leave the stale world before rejoining.
   if not battle.is_empty():
    close_rtc();battle={};battle_closed.emit("")
   room_changed.emit()
  "kicked":room={};report(str(p.message));room_changed.emit()
  "ping_probe":send({"type":"ping_reply","stamp":p.stamp})
  "pong":
   var stamp:=int(p.stamp)
   if stamp!=last_ping:return
   var received:int=wire.reply_ms if wire!=null and wire.reply_ms>=stamp else last_received
   latency_ms=maxi(0,received-stamp);players=int(p.players);changed.emit()
  "error":
   var text=str(p.get("message","服务器拒绝了请求"))
   if state in ["connecting","reconnecting"] and not resume_token.is_empty() and ("重连" in text or "会话" in text):
    _forget_ticket();resume_token=""
    if wire!=null:wire.close()
    _retry_connection();state="connecting";return
   if state in ["connecting","reconnecting"]:disconnect_server()
   report(text)
func refresh_servers() -> void:
 for probe in probes.values():probe.wire.close()
 probes.clear()
 for i in range(servers.size()):
  var item:Dictionary=servers[i];var target:=parse_address(str(item.address));item.players=0;item.latency=-1
  if target.is_empty():item.state="未配置";continue
  var channel=Wire.new();var error=channel.socket.connect_to_host(target.host,target.port)
  if error!=OK:item.state="离线";continue
  item.state="检测中";probes[i]={"wire":channel,"start":Time.get_ticks_msec(),"sent":false,"sent_at":0}
 server_status_changed.emit()
func poll_probes() -> void:
 for i in probes.keys():
  var probe:Dictionary=probes[i];var channel=probe.wire;var done:=false
  for packet in channel.poll():
   if packet.get("type")=="status":
    servers[i].state="在线" if packet.get("protocol")==PROTOCOL else "版本不兼容"
    var received:int=channel.reply_ms if channel.reply_ms>=0 else Time.get_ticks_msec()
    servers[i].players=int(packet.get("players",0));servers[i].latency=maxi(0,received-int(probe.sent_at));done=true
  if not done and (channel.failed or channel.socket.get_status() in [StreamPeerTCP.STATUS_NONE,StreamPeerTCP.STATUS_ERROR] or Time.get_ticks_msec()-int(probe.start)>2500):servers[i].state="离线";done=true
  if done:channel.close();probes.erase(i);server_status_changed.emit();continue
  if channel.socket.get_status()==StreamPeerTCP.STATUS_CONNECTED and not probe.sent:
   channel.socket.set_no_delay(true)
   probe.sent=true;probe.sent_at=Time.get_ticks_msec();channel.send_probe({"type":"status"})
func _exit_tree() -> void:
 disconnect_server(false)
 if departing_wire!=null:departing_wire.close();departing_wire=null
 for probe in probes.values():probe.wire.close()

func numeric(value) -> bool:return value is int or value is float
func valid_packet(p:Dictionary) -> bool:
 match p.get("type"):
  "battle_begin","battle_resume":return p.get("battle") is Dictionary and p.battle.get("members") is Array and p.battle.get("room") is Dictionary and numeric(p.battle.get("authority")) and numeric(p.battle.get("id"))
  "battle_closed","server_shutdown":return p.get("reason") is String
  "battle_progress":return numeric(p.get("battle_id")) and numeric(p.get("peer")) and numeric(p.get("progress"))
  "battle_go":return numeric(p.get("battle_id"))
  "ping_probe":return numeric(p.get("stamp"))
  "battle_snapshot":return numeric(p.get("battle_id")) and preload("res://scripts/network/battle_codec.gd").valid_payload(p.get("data"))
  "battle_input":return numeric(p.get("battle_id")) and preload("res://scripts/network/battle_codec.gd").valid_payload(p.get("data"))
  "battle_deploy","battle_events":return numeric(p.get("battle_id")) and p.get("data") is String and p.data.length()<=120000
  "battle_authority":return numeric(p.get("battle_id")) and numeric(p.get("authority"))
  "battle_takeover":return numeric(p.get("battle_id")) and p.get("snapshot") is String and p.snapshot.length()<=120000 and p.get("departed") is Array
  "battle_peer_left","battle_peer_returned":return numeric(p.get("battle_id")) and numeric(p.get("peer"))
  "welcome":return p.get("protocol")==PROTOCOL and numeric(p.get("peer_id")) and float(p.peer_id)>0 and p.get("name") is String
  "pong":return numeric(p.get("stamp")) and numeric(p.get("players"))
  "error":return p.get("message") is String
  "portrait":return p.get("key") is String and p.get("value") is String and p.value.length()<=24000
  "paint_manifest":return numeric(p.get("owner")) and p.get("items") is Array and p.items.size()<=128
  "paint_missing":return true
  "paint_asset":return numeric(p.get("owner")) and p.get("unit") is String and p.get("key") is String and p.get("hash") is String and p.get("map") is Dictionary and p.map.size()<=PaintRules.MAX_COLORS and JSON.stringify(p.map).length()<=PaintRules.MAX_MAP_BYTES
  "rtc_signal":return numeric(p.get("peer")) and numeric(p.get("battle_id")) and p.get("signal") is Dictionary
  "left":return true
  "kicked":return p.get("message") is String
  "rooms":
   if not p.get("rooms") is Array or p.rooms.size()>64 or not numeric(p.get("players")):return false
   for item in p.rooms:
    if not item is Dictionary or not valid_summary(item):return false
   return true
  "room":
   var r=p.get("room")
   if not r is Dictionary or not r.get("name") is String or not numeric(r.get("id")) or not numeric(r.get("host")) or not numeric(r.get("capacity")):return false
   if not r.get("members") is Array or r.members.size()>100 or not r.get("messages") is Array or r.messages.size()>60:return false
   if not r.get("settings") is Dictionary or not r.settings.get("map") is String:return false
   for key in ["duration","unit_cost_limit","formation_cost_limit"]:
    if not numeric(r.settings.get(key)):return false
   if not r.settings.get("faction") is bool or not r.settings.get("submode") is String:return false
   if r.settings.submode=="expedition":
    if int(r.capacity)!=5 or r.members.size()>5:return false
   elif not int(r.capacity) in [18,36,50]:return false
   for m in r.members:
    if not m is Dictionary or not numeric(m.get("id")) or not m.get("name") is String or not m.get("ready") is bool or (m.get("team")!=0 and m.get("team")!=1):return false
   for m in r.messages:
    if not m is Dictionary or not m.get("name") is String or not m.get("text") is String:return false
   return true
 return false
func valid_summary(r:Dictionary) -> bool:
 if not r.get("settings",{}) is Dictionary or not r.get("teams",[]) is Array:return false
 for team in r.get("teams",[]):
  if not numeric(team) or (team!=0 and team!=1):return false
 for field in ["humans","bots","gauge"]:
  if not r.has(field):continue
  var pair=r[field]
  if not pair is Array or pair.size()!=2 or not numeric(pair[0]) or not numeric(pair[1]):return false
 if r.has("remaining") and (not numeric(r.remaining) or not numeric(r.get("battle_id")) or not numeric(r.get("initial")) or not r.has("gauge") or not r.has("settings")):return false
 return r.get("name") is String and r.get("state") is String and numeric(r.get("id")) and numeric(r.get("players")) and numeric(r.get("capacity"))

func _retry_connection() -> void:
 var target:=parse_address(endpoint)
 if target.is_empty():disconnect_server();return
 wire=Wire.new();hello_sent=false;connection_started=Time.get_ticks_msec();last_received=connection_started
 if wire.socket.connect_to_host(target.host,target.port)!=OK:
  wire.close();wire=null;reconnect_next=Time.get_ticks_msec()+1000

func setup_rtc()->void:
 if battle.get("transport","")=="central_udp":
  if udp!=null and udp.token==str(battle.udp_token) and udp.ready():return
  close_rtc()
  udp=preload("res://scripts/network/udp_battle_transport.gd").new();add_child(udp)
  udp.packet_received.connect(func(_peer,packet):receive(packet))
  udp.transport_error.connect(report)
  var udp_port:int=int(battle.udp_port)
  if OS.has_feature("editor"):
   for arg in OS.get_cmdline_user_args():
    if arg.begins_with("--test-udp-port=") and int(arg.get_slice("=",1))>0:udp_port=int(arg.get_slice("=",1))
  udp.connect_to(str(parse_address(endpoint).host),udp_port,str(battle.udp_token));return
 if rtc==null:
  rtc=preload("res://scripts/network/rtc_battle_transport.gd").new();add_child(rtc)
  rtc.packet_received.connect(func(packet):battle_packet.emit(packet))
  rtc.transport_error.connect(report)
 rtc.setup(self,battle)
func close_rtc()->void:
 if udp!=null:udp.shutdown();udp.queue_free();udp=null
 if rtc!=null:rtc.shutdown();rtc.queue_free();rtc=null
 for encoder in rtc_encoders.values():encoder.reset()
 rtc_encoders.clear();rtc_events.clear();rtc_count=0;rtc_interest.views.clear();rtc_interest.groups.clear()
func publish_battle_snapshot(snapshot:Dictionary)->void:
 if rtc==null:return
 rtc_count+=1;rtc_interest.groups.clear()
 for member in battle.members:
  var peer:int=int(member.id)
  if peer<=0 or peer==peer_id or member.get("bot",false):continue
  if not rtc_events.has(peer):rtc_events[peer]=[]
  rtc_events[peer].append_array(snapshot.get("events",[]))
  if rtc_events[peer].size()>512:rtc_events[peer]=rtc_events[peer].filter(func(event):return event[0]!="effect" and not (event[0]=="event" and event[2] in ["fire","footstep","boost","landing","meleeHit"]))
  if not rtc.ready(peer) or rtc.backlog(peer)>3:continue
  if not rtc_encoders.has(peer):rtc_encoders[peer]=preload("res://scripts/network/snapshot_encoder.gd").new()
  if rtc_encoders[peer].busy():continue
  var visible:Dictionary=rtc_interest.select(snapshot,peer,rtc_count%10==0)
  visible.events=rtc_events[peer];rtc_events[peer]=[]
  rtc_encoders[peer].submit(visible,rtc_count%20==0,true)
