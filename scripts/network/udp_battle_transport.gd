extends Node
# Central ENet transport. Reliable commands/events never block the latest-state channel.
signal packet_received(peer:int,packet:Dictionary)
signal transport_error(message:String)
var peer:ENetMultiplayerPeer
var server_mode:=false
var lobby
var endpoint:=""
var port:=0
var token:=""
var authenticated:=false
var connections:Dictionary={}
var identities:Dictionary={}
var sent_bytes:=0
var received_bytes:=0
var retry_at:=0
var hello_at:=0
var connected_at:=0
var reported:=false
var serial:=0
var partial:Dictionary={}
var latest:Dictionary={}
var dropped_snapshots:=0
var budgets:Dictionary={}
var binary_peers:Dictionary={}
var binary_ready:=false
var parity_peers:Dictionary={}
var parity_ready:=false
# Capability is negotiated per leg: an older host or guest can still use
# independent full states with a relay that supports acknowledged deltas.
var streams:Dictionary={}
# A host receives a suggested state interval on keyframe ACKs. This affects
# snapshots only. The simulation and reliable commands keep their own clocks.
var snapshot_interval:=0.05
var upload_budget:=0.0
var mean_frame:=0.0
var reliable_cost:=0
var reliable_since:=0
var reliable_rate:=0.0
const TRAFFIC_LIMIT:=3220000.0
func state_interval()->float:
 if upload_budget<=0:return 0.05
 return clampf(maxf(snapshot_interval,mean_frame/upload_budget),0.05,0.1)

func state_budget()->float:
 return minf(snapshot_budget_bytes,maxf(500000.0,TRAFFIC_LIMIT-reliable_rate))

func _recommend(ack:Dictionary):
 var hosts:=maxi(1,lobby.battles.streams.size())
 var subscribers:=budgets.size()
 if hosts<=5 and subscribers<=25:return
 var frame_cost:=0.0
 for budget in budgets.values():frame_cost+=float(budget.get("mean",0.0))
 ack.interval=clampf(frame_cost/(state_budget()*0.93),0.05,0.1)
 ack.upload=maxf(80000.0,(TRAFFIC_LIMIT-21000.0*subscribers)/hosts)
func compact_view(id:int)->bool:return streams.has(id) and streams[id].get("view_v1",false)
func submit_snapshot(target:int,battle_id:int,encoder,snapshot:Dictionary)->bool:
 if not streams.has(target):return encoder.submit(snapshot,true,true)
 var link:Dictionary=streams[target]
 if link.battle!=battle_id:
  link.battle=battle_id;link.ack=-1
 return encoder.submit_stream(snapshot,link.ack)

func decode_snapshot(source:int,battle_id:int,decoder,packet:Dictionary)->Dictionary:
 if not streams.has(source):return decoder.decode(packet,false)
 var state:Dictionary=decoder.receive_stream(packet)
 if compact_view(source) and not preload("res://scripts/network/replica_codec.gd").expand(state):return {}
 if not state.is_empty() and packet.has("retain"):
  acknowledge(source,battle_id,state.seq)
 return state

func acknowledge(source:int,battle_id:int,seq:int)->void:
 if not streams.has(source):return
 var ack:={"type":"state_ack","battle_id":battle_id,"seq":seq}
 if server_mode:_recommend(ack)
 send_packet(source,ack)

func _ack(id:int,packet:Dictionary)->void:
 if not streams.has(id) or not packet.get("seq") is int:return
 var link:Dictionary=streams[id]
 if link.battle!=packet.get("battle_id"):return
 link.ack=packet.seq
 if not server_mode:
  upload_budget=float(packet.get("upload",0))
  snapshot_interval=clampf(float(packet.get("interval",0.05)),0.05,0.1)

# Leave room on a 30 Mbps uplink for inputs, reliable events and lobby traffic.
var snapshot_budget_bytes:=2650000.0
const BURST_BYTES:=160000.0
var available:=BURST_BYTES
var replenished_at:=0
const CHUNK:=1000
func allow_snapshot(target:int,bytes:int)->bool:
 if not server_mode:
  mean_frame=lerpf(mean_frame,bytes,0.17)
  return true
 var now:=Time.get_ticks_msec()
 var limit:=state_budget()
 available=minf(BURST_BYTES,available+limit*(now-replenished_at)/1000.0)
 replenished_at=now
 # Allow a busier view to borrow from quiet views within the global cap.
 var rate:=1.25*limit/maxi(1,budgets.size())
 var budget:Dictionary=budgets.get(target,{"at":now,"credit":maxf(131072.0,rate*0.2)})
 budget.credit=minf(maxf(131072.0,rate*0.2),float(budget.credit)+rate*(now-int(budget.at))/1000.0);budget.at=now
 budget.mean=lerpf(float(budget.get("mean",bytes)),bytes,0.14)
 budgets[target]=budget
 if available<bytes or float(budget.credit)<bytes:dropped_snapshots+=1;return false
 available-=bytes;budget.credit-=bytes;return true
func transmit(target:int,bytes:PackedByteArray,reliable:bool)->void:
 peer.set_target_peer(target);peer.transfer_channel=0 if reliable else 1
 peer.transfer_mode=MultiplayerPeer.TRANSFER_MODE_RELIABLE if reliable else MultiplayerPeer.TRANSFER_MODE_UNRELIABLE
 if peer.put_packet(bytes)==OK:sent_bytes+=bytes.size()
static func xor_chunk(target:PackedByteArray,chunk:PackedByteArray)->void:
 var aligned:=chunk.size()-chunk.size()%8
 for j in range(0,aligned,8):target.encode_u64(j,target.decode_u64(j)^chunk.decode_u64(j))
 for j in range(aligned,chunk.size()):target[j]=target[j]^chunk[j]
func assemble(source:int,frame:Array):
 if frame.size()!=6 or not frame[0] in ["state","state_p"] or not frame[5] is PackedByteArray:return null
 var parity:bool=frame[0]=="state_p"
 var number:=int(frame[1]);var count:=int(frame[2]);var total:=int(frame[3]);var index:=int(frame[4])
 if count<1 or count>132 or total<1 or total>131072 or count!=int(ceil(float(total)/CHUNK)) or index<0 or index>count or (index==count and not parity):return null
 if frame[5].size()!=(CHUNK if index==count else mini(CHUNK,total-index*CHUNK)) or number<=int(latest.get(source,-1)):return null
 if not partial.has(source):partial[source]={}
 var frames:Dictionary=partial[source]
 if not frames.has(number):
  if frames.size()>=4:frames.erase(frames.keys().min())
  frames[number]={"count":count,"total":total,"chunks":{},"at":Time.get_ticks_msec()}
 var state:Dictionary=frames[number]
 if state.count!=count or state.total!=total:return null
 state.chunks[index]=frame[5]
 var data_count:int=state.chunks.size()-(1 if state.chunks.has(count) else 0)
 if data_count==count-1 and state.chunks.has(count):
  var recovered:PackedByteArray=state.chunks[count].duplicate()
  var missing:=-1
  for i in range(count):
   if not state.chunks.has(i):missing=i;continue
   var chunk:PackedByteArray=state.chunks[i]
   xor_chunk(recovered,chunk)
  recovered.resize(mini(CHUNK,total-missing*CHUNK));state.chunks[missing]=recovered
  data_count=count
 if data_count!=count:return null
 var bytes:=PackedByteArray()
 for i in range(count):bytes.append_array(state.chunks[i])
 latest[source]=number
 for key in frames.keys():
  if key<=number:frames.erase(key)
 return bytes_to_var(bytes)

func listen(owner_node,address:String,listen_port:int)->Error:
 lobby=owner_node;server_mode=true;peer=ENetMultiplayerPeer.new();peer.set_bind_ip(address)
 var result:=peer.create_server(listen_port,128,3)
 if result==OK:_signals()
 else:peer=null
 return result
func connect_to(address:String,remote_port:int,credential:String)->void:
 endpoint=address;port=remote_port;token=credential;_connect()
func _connect()->void:
 if peer!=null:peer.close()
 streams.clear();partial.clear();latest.clear()
 authenticated=false;binary_ready=false;parity_ready=false;hello_at=0;peer=ENetMultiplayerPeer.new()
 peer.create_client(endpoint,port,3);retry_at=Time.get_ticks_msec()+2000;connected_at=Time.get_ticks_msec();_signals()
func _signals()->void:
 peer.peer_connected.connect(func(id):
  var remote:=peer.get_peer(id)
  remote.set_timeout(32,3000,8000)
  # Throttle complete states in allow_snapshot. ENet's random per-packet
  # throttle otherwise discards fragments of nearly every state after RTT spikes.
  remote.throttle_configure(1000,8,0)
 )
 peer.peer_disconnected.connect(func(id):
  if identities.has(id):
   var identity:int=int(identities[id])
   if int(connections.get(identity,0))==id:connections.erase(identity);budgets.erase(identity);binary_peers.erase(identity);parity_peers.erase(identity);streams.erase(identity)
   identities.erase(id)
  partial.erase(id);latest.erase(id)
  if not server_mode:authenticated=false
 )
# Negotiate binary payloads so old protocol-7 peers still receive Base64 strings.
func wire_packet(packet:Dictionary,binary:bool)->Dictionary:
 if not binary or not packet.get("data") is String:return packet
 var result:=packet.duplicate()
 result.data=Marshalls.base64_to_raw(packet.data)
 return result
func application_packet(packet:Dictionary)->Dictionary:
 if packet.get("data") is PackedByteArray:
  packet.data=Marshalls.raw_to_base64(packet.data)
 return packet
func send_packet(target:int,packet:Dictionary,reliable:bool=true,protect:bool=true)->void:
 if peer==null or peer.get_connection_status()!=MultiplayerPeer.CONNECTION_CONNECTED:return
 var recipient:int=int(connections.get(target,0)) if server_mode else 1
 if recipient<=0:return
 var bytes:=var_to_bytes(wire_packet(packet,bool(binary_peers.get(target,false)) if server_mode else binary_ready))
 if bytes.size()>131072:return
 if reliable:
  if server_mode:reliable_cost+=bytes.size()+52*ceili(bytes.size()/1200.0)
  transmit(recipient,bytes,true)
 else:
  var count:=int(ceil(float(bytes.size())/CHUNK))
  var use_parity:bool=protect and count>1 and (bool(parity_peers.get(target,false)) if server_mode else parity_ready)
  var overhead:=var_to_bytes(["state_p" if use_parity else "state",0,count,bytes.size(),0,PackedByteArray()]).size()+52 # Variant padding, ENet, UDP and IPv4
  if not allow_snapshot(target,bytes.size()+count*overhead+(CHUNK+overhead if use_parity else 0)):return
  serial+=1
  var recovery:=PackedByteArray()
  if use_parity:recovery.resize(CHUNK)
  for i in range(count):
   var chunk:=bytes.slice(i*CHUNK,mini(bytes.size(),(i+1)*CHUNK))
   if use_parity:
    xor_chunk(recovery,chunk)
   transmit(recipient,var_to_bytes(["state_p" if use_parity else "state",serial,count,bytes.size(),i,chunk]),false)
  if use_parity:transmit(recipient,var_to_bytes(["state_p",serial,count,bytes.size(),count,recovery]),false)

func ready()->bool:return authenticated and peer!=null and peer.get_connection_status()==MultiplayerPeer.CONNECTION_CONNECTED
func _process(_delta:float)->void:
 if peer==null:return
 peer.poll()
 if server_mode:
  var now:=Time.get_ticks_msec()
  if now-reliable_since>=500:
   var rate:=reliable_cost*1000.0/(now-reliable_since)
   reliable_rate=maxf(rate,lerpf(reliable_rate,rate,0.35))
   reliable_since=now;reliable_cost=0
 for target in budgets.keys():
  if Time.get_ticks_msec()-int(budgets[target].at)>2000:budgets.erase(target)
 for source in partial.keys():
  for number in partial[source].keys():
   if Time.get_ticks_msec()-int(partial[source][number].at)>500:partial[source].erase(number)
  if partial[source].is_empty():partial.erase(source)
 if not server_mode:
  if not authenticated and not reported and Time.get_ticks_msec()-connected_at>8000:
   reported=true;transport_error.emit("战斗 UDP 通道未连接，请检查服务器 UDP 端口与防火墙；正在重试。")
  if peer.get_connection_status()==MultiplayerPeer.CONNECTION_CONNECTING and Time.get_ticks_msec()-connected_at>10000:_connect();return
  if peer.get_connection_status()==MultiplayerPeer.CONNECTION_DISCONNECTED:
   if Time.get_ticks_msec()>=retry_at:_connect()
   return
  if not authenticated and peer.get_connection_status()==MultiplayerPeer.CONNECTION_CONNECTED and Time.get_ticks_msec()-hello_at>500:
   hello_at=Time.get_ticks_msec();send_packet(1,{"type":"udp_hello","token":token,"binary":true,"parity":true,"delta_v1":true,"view_v1":true})
 for i in range(mini(peer.get_available_packet_count(),1024 if server_mode else 256)):
  var source:=peer.get_packet_peer();var bytes:=peer.get_packet();received_bytes+=bytes.size()
  if bytes.size()>131072:continue
  if server_mode and not identities.has(source) and bytes.size()>512:continue
  var packet=bytes_to_var(bytes)
  if packet is Array:packet=assemble(source,packet)
  if not packet is Dictionary:continue
  packet=application_packet(packet)
  if server_mode:
   if packet.get("type")=="udp_hello":
    for id in lobby.clients:
     var client:Dictionary=lobby.clients[id]
     if client.get("detached",false) or str(client.get("udp_token","")).is_empty():continue
     if packet.get("token")==client.udp_token:
      if connections.get(id)!=source:
       if connections.has(id):identities.erase(connections[id])
       streams.erase(id)
       if packet.get("delta_v1")==true:streams[id]={"battle":-1,"ack":-1,"view_v1":packet.get("view_v1")==true}
      connections[id]=source;identities[source]=id;binary_peers[id]=packet.get("binary",false)==true;parity_peers[id]=packet.get("parity",false)==true;send_packet(id,{"type":"udp_ready","binary":true,"parity":true,"delta_v1":streams.has(id),"view_v1":compact_view(id)});break
    continue
   var id:int=int(identities.get(source,0))
   if id<=0 or not lobby.clients.has(id) or lobby.clients[id].get("detached",false):continue
   if packet.get("type")=="state_ack":_ack(id,packet);continue
   if packet.get("type") in ["battle_input","battle_deploy","battle_snapshot","battle_events"]:
    packet_received.emit(id,packet)
  elif source==1:
   if packet.get("type")=="udp_ready":
    if packet.get("delta_v1")==true and not streams.has(1):streams[1]={"battle":-1,"ack":-1,"view_v1":packet.get("view_v1")==true}
    authenticated=true;reported=false;binary_ready=packet.get("binary",false)==true;parity_ready=packet.get("parity",false)==true
   elif authenticated and packet.get("type")=="state_ack":_ack(1,packet)
   elif authenticated:packet_received.emit(1,packet)
func shutdown()->void:
 if peer!=null:peer.close();peer=null
 available=BURST_BYTES;replenished_at=0
 reliable_cost=0;reliable_rate=0;reliable_since=0
 mean_frame=0;snapshot_interval=0.05;upload_budget=0
 authenticated=false;streams.clear();connections.clear();identities.clear();partial.clear();latest.clear();budgets.clear();binary_peers.clear();binary_ready=false;parity_peers.clear();parity_ready=false
func _exit_tree()->void:shutdown()
