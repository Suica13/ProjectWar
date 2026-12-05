extends Node
signal battle_started
signal battle_packet(packet:Dictionary)
signal battle_closed(reason:String)
var battle:Dictionary={}
var worker_ticket:=""
var snapshot_bytes:=0
signal changed
signal room_changed
signal server_status_changed
signal problem(message:String)
const PROTOCOL:=4
const Wire=preload("res://scripts/network/lobby_wire.gd")
var wire
var resume_token := ""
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
var last_received:=0
var last_ping:=0
var hello_sent:=false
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
func connect_server(address:String,player_name:String) -> bool:
 var target:=parse_address(address)
 if target.is_empty():report("请输入有效的服务器 IP : 端口（IPv6 使用 [地址]:端口）");return false
 disconnect_server(false)
 endpoint=address.strip_edges();pending_name=player_name.strip_edges().left(24)
 if pending_name.is_empty():pending_name="驾驶员"
 wire=Wire.new();var error=wire.socket.connect_to_host(target.host,target.port)
 if error!=OK:disconnect_server(false);report("无法连接服务器："+error_string(error));return false
 state="connecting";hello_sent=false;connection_started=Time.get_ticks_msec();last_received=connection_started;last_error="";changed.emit();return true
func disconnect_server(notify:bool=true) -> void:
 if wire!=null:
  if state=="connected":wire.send({"type":"bye"});wire.poll()
  wire.close();wire=null
 resume_token="";reconnect_started=0
 battle={}
 state="disconnected";peer_id=0;players=0;latency_ms=-1;rooms.clear();room={};server_name=""
 if notify:changed.emit();room_changed.emit()
func report(text:String) -> void:last_error=text;problem.emit(text);changed.emit()
func send(packet:Dictionary) -> void:
 if state=="connected" and wire!=null:wire.send(packet)
func refresh_rooms() -> void:send({"type":"list"});ping()
func ping() -> void:
 last_ping=Time.get_ticks_msec();send({"type":"ping","stamp":last_ping})
func create_room(title:String,capacity:int,authority_mode:String="host",map_id:String="NEWCITY_01") -> void:send({"type":"create","name":title,"map":map_id,"capacity":capacity,"authority_mode":authority_mode,"formation":Session.formation})
func join_room(id:int) -> void:send({"type":"join","room_id":id,"formation":Session.formation})
func leave_room() -> void:send({"type":"leave"})
func set_ready(value:bool) -> void:
 if value and not Session.formation_issues().is_empty():
  last_error=" / ".join(Session.formation_issues());changed.emit();return
 if value:send({"type":"loadout","formation":Session.formation})
 send({"type":"ready","ready":value})
func update_formation() -> void:
 if state == "connected" and not room.is_empty():send({"type":"loadout","formation":Session.formation})
func kick_member(id:int) -> void:send({"type":"kick","id":id})
func start_battle() -> void:
 send({"type":"loadout","formation":Session.formation});send({"type":"start"})
func battle_send(kind:String,data:Dictionary={}) -> void:
 if battle.is_empty():return
 var encoded=preload("res://scripts/network/battle_codec.gd").pack(data)
 if kind=="battle_snapshot":snapshot_bytes=encoded.length()
 send({"type":kind,"battle_id":battle.id,"data":encoded})
func set_team(value:int) -> void:send({"type":"team","team":value})
func chat(text:String) -> void:send({"type":"chat","text":text})
func _process(_delta:float) -> void:
 poll_probes()
 if state=="reconnecting":
  if Time.get_ticks_msec()-reconnect_started>reconnect_timeout_ms:
   disconnect_server();report("重连超时，请重新连接服务器");return
  if wire==null and Time.get_ticks_msec()>=reconnect_next:_retry_connection()
 if wire==null:return
 var active=wire
 for packet in active.poll():receive(packet)
 if wire!=active:return
 var status=wire.socket.get_status();var now:=Time.get_ticks_msec()
 if active.failed or status==StreamPeerTCP.STATUS_ERROR or status==StreamPeerTCP.STATUS_NONE or (state in ["connecting","reconnecting"] and now-connection_started>5000) or now-last_received>15000:
  if not resume_token.is_empty():
   wire.close();wire=null;hello_sent=false
   if state!="reconnecting":reconnect_started=now
   state="reconnecting";reconnect_next=now+1000;last_error="连接中断，正在自动重连…";changed.emit();return
  var was_connecting:=state=="connecting";disconnect_server();report("连接失败或超时，请检查地址与服务端" if was_connecting else "与服务器的连接已断开，请重新连接");return
 if status==StreamPeerTCP.STATUS_CONNECTED and not hello_sent:
  wire.socket.set_no_delay(true);hello_sent=true;wire.send({"type":"worker","token":worker_ticket} if not worker_ticket.is_empty() else {"type":"hello","protocol":PROTOCOL,"name":pending_name,"resume":resume_token})
 if state=="connected" and now-last_ping>=3000:ping()
func receive(p:Dictionary) -> void:
 if not valid_packet(p):
  disconnect_server();report("服务器返回了无效的协议数据");return
 last_received=Time.get_ticks_msec()
 match p.get("type",""):
  "server_shutdown":disconnect_server();report(str(p.reason))
  "battle_begin":battle=p.battle;last_error="";battle_started.emit()
  "battle_resume":
   if battle.is_empty() or battle.get("id")!=p.battle.id:
    battle=p.battle;battle_started.emit()
   else:battle=p.battle
   changed.emit()
  "battle_go","battle_input","battle_deploy","battle_snapshot","battle_authority","battle_takeover","battle_peer_left","battle_peer_returned":
   if not battle.is_empty() and p.get("battle_id")==battle.id:
    if p.type=="battle_authority":battle.authority=int(p.authority)
    battle_packet.emit(p)
  "battle_closed":battle={};battle_closed.emit(str(p.get("reason","")))
  "welcome":
   resume_token=str(p.get("token",resume_token));reconnect_started=0
   peer_id=int(p.get("peer_id",0));server_name=str(p.get("name","服务器"));state="connected";last_error="";ping();changed.emit()
  "rooms":rooms=p.get("rooms",[]);players=int(p.get("players",0));changed.emit()
  "room":room=p.get("room",{});last_error="";room_changed.emit()
  "left":room={};room_changed.emit()
  "kicked":room={};report(str(p.message));room_changed.emit()
  "ping_probe":send({"type":"ping_reply","stamp":p.stamp})
  "pong":
   var stamp=int(p.get("stamp",last_received));latency_ms=maxi(0,last_received-stamp);players=int(p.get("players",players));changed.emit()
  "error":
   var text=str(p.get("message","服务器拒绝了请求"))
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
    servers[i].players=int(packet.get("players",0));servers[i].latency=maxi(0,Time.get_ticks_msec()-int(probe.sent_at));done=true
  if not done and (channel.failed or channel.socket.get_status() in [StreamPeerTCP.STATUS_NONE,StreamPeerTCP.STATUS_ERROR] or Time.get_ticks_msec()-int(probe.start)>2500):servers[i].state="离线";done=true
  if done:channel.close();probes.erase(i);server_status_changed.emit();continue
  if channel.socket.get_status()==StreamPeerTCP.STATUS_CONNECTED and not probe.sent:
   probe.sent=true;probe.sent_at=Time.get_ticks_msec();channel.send({"type":"status"})
func _exit_tree() -> void:
 disconnect_server(false)
 for probe in probes.values():probe.wire.close()

func numeric(value) -> bool:return value is int or value is float
func valid_packet(p:Dictionary) -> bool:
 match p.get("type"):
  "battle_begin","battle_resume":return p.get("battle") is Dictionary and p.battle.get("members") is Array and p.battle.get("room") is Dictionary and numeric(p.battle.get("authority")) and numeric(p.battle.get("id"))
  "battle_closed","server_shutdown":return p.get("reason") is String
  "battle_go":return numeric(p.get("battle_id"))
  "ping_probe":return numeric(p.get("stamp"))
  "battle_input","battle_deploy","battle_snapshot":return numeric(p.get("battle_id")) and p.get("data") is String and p.data.length()<=120000
  "battle_authority":return numeric(p.get("battle_id")) and numeric(p.get("authority"))
  "battle_takeover":return numeric(p.get("battle_id")) and p.get("snapshot") is String and p.snapshot.length()<=120000 and p.get("departed") is Array
  "battle_peer_left","battle_peer_returned":return numeric(p.get("battle_id")) and numeric(p.get("peer"))
  "welcome":return p.get("protocol")==PROTOCOL and numeric(p.get("peer_id")) and float(p.peer_id)>0 and p.get("name") is String
  "pong":return numeric(p.get("stamp")) and numeric(p.get("players"))
  "error":return p.get("message") is String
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
   if not int(r.capacity) in [18,36,50]:return false
   for m in r.members:
    if not m is Dictionary or not numeric(m.get("id")) or not m.get("name") is String or not m.get("ready") is bool or (m.get("team")!=0 and m.get("team")!=1):return false
   for m in r.messages:
    if not m is Dictionary or not m.get("name") is String or not m.get("text") is String:return false
   return true
 return false
func valid_summary(r:Dictionary) -> bool:
 return r.get("name") is String and r.get("state") is String and numeric(r.get("id")) and numeric(r.get("players")) and numeric(r.get("capacity"))

func _retry_connection() -> void:
 var target:=parse_address(endpoint)
 if target.is_empty():disconnect_server();return
 wire=Wire.new();hello_sent=false;connection_started=Time.get_ticks_msec();last_received=connection_started
 if wire.socket.connect_to_host(target.host,target.port)!=OK:
  wire.close();wire=null;reconnect_next=Time.get_ticks_msec()+1000
