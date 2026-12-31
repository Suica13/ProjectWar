extends Node
const AuthorityLink=preload("res://scripts/network/authority_link.gd")
var uplink:AuthorityLink
var paced:Array[PackedByteArray]=[]
var pace_due:=0
var pace_step:=0
var pace_reliable:=false
# Central ENet transport. Reliable commands/events never block the latest-state channel.
signal packet_received(peer:int,packet:Dictionary)
signal transport_error(message:String)
var peer:ENetMultiplayerPeer
var relay_peer:ENetPacketPeer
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
var received_state_bytes:=0
var sent_state_bytes:=0
var retry_at:=0
var hello_at:=0
var last_server_packet:=0
const RECHECK_MS:=1500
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
var next_sweep:=0
var estimate_due:=0
var estimated_subscribers:=-1
var estimated_frame_cost:=0.0
const TRAFFIC_LIMIT:=3220000.0
func state_interval()->float:
 var shared:=clampf(maxf(snapshot_interval,mean_frame/upload_budget),0.05,0.1) if upload_budget>0 else snapshot_interval
 return maxf(shared,uplink.interval(Time.get_ticks_msec())) if uplink!=null else shared

func can_upload(encoder)->bool:
 if uplink==null:return true
 # Do not flood a slow uplink with full states while the initial reliable
 # keyframe is in flight. Never read a candidate until its worker finishes.
 if encoder.busy() or not paced.is_empty():return false
 return not encoder.bootstrap or encoder.candidate.is_empty() or streams.get(1,{}).get("ack",-1)==encoder.candidate.seq or Time.get_ticks_msec()>=encoder.retry_at

# At most one frame is held, only on the host and only for a constrained
# uplink. An entire 15 KB patch sent at once overflows a 640 kbps / 180 ms
# queue even at low frame rates. Keep commands and events on their own lane.
func drain_paced(now:int)->void:
 if paced.is_empty():return
 if not ready():
  paced.clear()
  return
 var burst:=0
 while not paced.is_empty() and now>=pace_due and burst<4:
  transmit(1,paced.pop_front(),pace_reliable,2)
  pace_due+=pace_step
  burst+=1
 if burst==4 and pace_due<now:pace_due=now

func state_budget()->float:
 return minf(snapshot_budget_bytes,maxf(500000.0,TRAFFIC_LIMIT-reliable_rate))

func _recommend(ack:Dictionary):
 var hosts:=maxi(1,lobby.battles.streams.size())
 var subscribers:=budgets.size()
 if hosts<=5 and subscribers<=25:return
 var now:=Time.get_ticks_msec()
 if now>=estimate_due or subscribers!=estimated_subscribers:
  estimate_due=now+100
  estimated_subscribers=subscribers
  estimated_frame_cost=0.0
  for budget in budgets.values():estimated_frame_cost+=float(budget.get("mean",0.0))
 ack.interval=clampf(estimated_frame_cost/(state_budget()*0.93),0.05,0.1)
 ack.upload=maxf(80000.0,(TRAFFIC_LIMIT-21000.0*subscribers)/hosts)
func compact_view(id:int)->bool:return streams.has(id) and streams[id].get("view_v1",false)
func submit_snapshot(target:int,battle_id:int,encoder,snapshot:Dictionary,shared_rows=null)->bool:
 if not streams.has(target):return encoder.submit(snapshot,true,true)
 var link:Dictionary=streams[target]
 if link.battle!=battle_id:
  link.battle=battle_id;link.ack=-1
  if server_mode and link.get("delta_v3",false):encoder.first_advance=posmod(target*17,66)
  elif not server_mode and link.get("flow_v1",false):uplink=AuthorityLink.new()
 if not server_mode and uplink!=null:
  encoder.adaptive_retry_ms=uplink.retry_ms()
  encoder.constrained=uplink.limit>0
 if not encoder.submit_stream(snapshot,link.ack,link.get("delta_v2",false),link.get("delta_v3",false),link.get("delta_v4",false),shared_rows):return false
 link.bootstrap=encoder.bootstrap
 link.refresh=not encoder.independent_delta
 return true

func decode_snapshot(source:int,battle_id:int,decoder,packet:Dictionary)->Dictionary:
 if not streams.has(source):return decoder.decode(packet,false)
 if packet.has("base") and not decoder.anchors.has(packet.base):
  missing_anchor(source,battle_id)
  return {}
 var state:Dictionary=decoder.receive_stream(packet)
 if compact_view(source) and not preload("res://scripts/network/replica_codec.gd").expand(state):return {}
 if not state.is_empty():
  accepted_state(source)
  if packet.has("retain"):acknowledge(source,battle_id,state.seq)
 return state

func reset_stream(id:int)->void:
 if not server_mode:
  uplink=null
  paced.clear()
 if not streams.has(id):return
 var link:Dictionary=streams[id]
 link.battle=-1;link.ack=-1
 link.erase("missing_since")
 if link.has("flow"):link.flow=AuthorityLink.Receiver.new()

func accepted_state(id:int)->void:
 if streams.has(id):streams[id].erase("missing_since")

# A late patch is harmless. Repeated undecodable patches after a reconnect
# should prompt a new baseline instead of waiting for a periodic keyframe.
func missing_anchor(id:int,battle_id:int)->void:
 if not streams.has(id):return
 var link:Dictionary=streams[id]
 var now:=Time.get_ticks_msec()
 if not link.has("missing_since"):link.missing_since=now
 if now-link.missing_since<650 or now<link.get("next_request",0):return
 link.next_request=now+1500
 acknowledge(id,battle_id,-1)

func acknowledge(source:int,battle_id:int,seq:int,standby:=false)->void:
 if not streams.has(source):return
 var ack:={"type":"state_ack","battle_id":battle_id,"seq":seq}
 if server_mode:_recommend(ack)
 if server_mode and standby:ack.interval=0.1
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
# Packet tags outside the Variant type range. Use only on negotiated UDP
# connections. Legacy, RTC and lobby packets keep their original envelopes.
const STATE:=0xd2
const PROTECTED_STATE:=0xd3
const INPUT:=0xd4
const RELAY_INPUT:=0xd5
const INPUT_SAME_VIEW:=0xd6
const HEADER:=10

static func state_bytes(battle_id:int,data:PackedByteArray)->PackedByteArray:
 var bytes:=PackedByteArray()
 bytes.resize(8)
 bytes.encode_s64(0,battle_id)
 bytes.append_array(data)
 return bytes

static func state_fragment(number:int,total:int,index:int,parity:bool,chunk:PackedByteArray)->PackedByteArray:
 var bytes:=PackedByteArray()
 bytes.resize(HEADER)
 bytes[0]=PROTECTED_STATE if parity else STATE
 bytes.encode_u32(1,number)
 bytes.encode_u32(5,total)
 bytes[9]=index
 bytes.append_array(chunk)
 return bytes

static func input_bytes(packet:Dictionary,same_view:=false)->PackedByteArray:
 var bytes:=PackedByteArray()
 var relay:=packet.has("peer")
 bytes.resize(17 if relay else 9)
 bytes[0]=RELAY_INPUT if relay else (INPUT_SAME_VIEW if same_view else INPUT)
 bytes.encode_s64(1,packet.battle_id)
 if relay:bytes.encode_s64(9,packet.peer)
 bytes.append_array(packet.data)
 return bytes

func read_compact(source:int,bytes:PackedByteArray):
 if bytes.is_empty():return null
 if bytes[0] in [INPUT,RELAY_INPUT,INPUT_SAME_VIEW]:
  var relay:=bytes[0]==RELAY_INPUT
  var offset:=17 if relay else 9
  if relay==server_mode or bytes.size()<=offset or bytes.size()>offset+12000:return null
  var packet:={"type":"battle_input","battle_id":bytes.decode_s64(1),"data":bytes.slice(offset)}
  if relay:packet.peer=bytes.decode_s64(9)
  elif bytes[0]==INPUT_SAME_VIEW:packet.same_view=true
  return packet
 if bytes[0] not in [STATE,PROTECTED_STATE] or bytes.size()<=HEADER or bytes.size()>HEADER+CHUNK:return null
 var total:=bytes.decode_u32(5)
 if total<=8 or total>90008:return null
 return assemble(source,["state_p" if bytes[0]==PROTECTED_STATE else "state",bytes.decode_u32(1),ceili(float(total)/CHUNK),total,bytes[9],bytes.slice(HEADER)],true)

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
func transmit(target:int,bytes:PackedByteArray,reliable:bool,channel:=0)->void:
 peer.set_target_peer(target);peer.transfer_channel=channel if reliable else 1
 peer.transfer_mode=MultiplayerPeer.TRANSFER_MODE_RELIABLE if reliable else MultiplayerPeer.TRANSFER_MODE_UNRELIABLE
 if peer.put_packet(bytes)==OK:sent_bytes+=bytes.size()
static func xor_chunk(target:PackedByteArray,chunk:PackedByteArray)->void:
 var aligned:=chunk.size()-chunk.size()%8
 for j in range(0,aligned,8):target.encode_u64(j,target.decode_u64(j)^chunk.decode_u64(j))
 for j in range(aligned,chunk.size()):target[j]=target[j]^chunk[j]
func assemble(source:int,frame:Array,compact:=false):
 if frame.size()!=6 or not frame[0] in ["state","state_p"] or not frame[5] is PackedByteArray:return null
 var parity:bool=frame[0]=="state_p"
 var number:=int(frame[1]);var count:=int(frame[2]);var total:=int(frame[3]);var index:=int(frame[4])
 if count<1 or count>132 or total<1 or total>131072 or count!=int(ceil(float(total)/CHUNK)) or index<0 or index>count or (index==count and not parity):return null
 if frame[5].size()!=(CHUNK if index==count else mini(CHUNK,total-index*CHUNK)) or number<=int(latest.get(source,-1)):return null
 if not partial.has(source):partial[source]={}
 var frames:Dictionary=partial[source]
 if not frames.has(number):
  if frames.size()>=4:frames.erase(frames.keys().min())
  frames[number]={"count":count,"total":total,"compact":compact,"parity":parity,"chunks":{},"at":Time.get_ticks_msec()}
 var state:Dictionary=frames[number]
 if state.count!=count or state.total!=total or state.compact!=compact or state.parity!=parity:return null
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
 if compact:return {"type":"battle_snapshot","battle_id":bytes.decode_s64(0),"data":bytes.slice(8)}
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
 relay_peer=null
 paced.clear()
 uplink=null;mean_frame=0;snapshot_interval=0.05;upload_budget=0
 streams.clear();partial.clear();latest.clear()
 authenticated=false;binary_ready=false;parity_ready=false;hello_at=-500;last_server_packet=0;peer=ENetMultiplayerPeer.new()
 peer.create_client(endpoint,port,3);retry_at=Time.get_ticks_msec()+2000;connected_at=Time.get_ticks_msec();_signals()
func _signals()->void:
 peer.peer_connected.connect(func(id):
  var remote:=peer.get_peer(id)
  if not server_mode:relay_peer=remote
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
  if not server_mode:
   relay_peer=null
   connected_at=Time.get_ticks_msec()
   authenticated=false
 )
# Negotiate binary payloads so old protocol-7 peers still receive Base64 strings.
func wire_packet(packet:Dictionary,binary:bool)->Dictionary:
 var data = packet.get("data")
 if not binary:
  if not data is PackedByteArray:return packet
  return application_packet(packet.duplicate())
 if not (data is String or data is PackedByteArray):return packet
 if data is PackedByteArray and packet.get("battle_id") is int:return packet
 var result:=packet.duplicate()
 # JSON lobby IDs arrive as floats. Preserve exact integral IDs so that
 # client uploads negotiate the same framing as server downloads.
 var battle_id=packet.get("battle_id")
 if battle_id is float and battle_id>=0 and battle_id<=9007199254740991.0 and floorf(battle_id)==battle_id:
  result.battle_id=int(battle_id)
 if data is String:result.data=Marshalls.base64_to_raw(data)
 return result
func application_packet(packet:Dictionary)->Dictionary:
 if packet.get("data") is PackedByteArray:
  packet.data=Marshalls.raw_to_base64(packet.data)
 return packet
func send_packet(target:int,packet:Dictionary,reliable:bool=true,protect:bool=true,same_view:=false)->void:
 if peer==null or peer.get_connection_status()!=MultiplayerPeer.CONNECTION_CONNECTED:return
 if not server_mode and not _relay_connected():return
 var recipient:int=int(connections.get(target,0)) if server_mode else 1
 if recipient<=0:return
 var wire:=wire_packet(packet,bool(binary_peers.get(target,false)) if server_mode else binary_ready)
 var compact:bool=streams.get(target,{}).get("delta_v2",false) and wire.get("data") is PackedByteArray and wire.get("battle_id") is int
 var framed:bool=compact and not reliable and wire.type=="battle_snapshot" and wire.size()==3
 var bytes:PackedByteArray
 if framed:bytes=state_bytes(wire.battle_id,wire.data)
 elif compact and reliable and wire.type=="battle_input" and wire.has("peer")==server_mode and wire.size()==(4 if server_mode else 3):
  bytes=input_bytes(wire,same_view and streams[target].get("delta_v4",false))
 else:bytes=var_to_bytes(wire)
 if bytes.size()>131072:return
 if reliable:
  if server_mode:reliable_cost+=bytes.size()+52*ceili(bytes.size()/1200.0)
  transmit(recipient,bytes,true)
 else:
  var count:=int(ceil(float(bytes.size())/CHUNK))
  # Until the first ACK, losing a large initial state can starve all viewers.
  # Keep its reliable fragments off the input channel. The normal reassembler
  # still rejects late fragments once a newer state has arrived.
  var bootstrap:bool=framed and streams[target].get("bootstrap",false)
  var use_parity:bool=not bootstrap and protect and count>1 and (bool(parity_peers.get(target,false)) if server_mode else parity_ready)
  if use_parity and framed and not server_mode and uplink!=null and not streams[target].get("refresh",true):
   use_parity=uplink.needs_parity(Time.get_ticks_msec())
  var overhead:=HEADER+52 if framed else var_to_bytes(["state_p" if use_parity else "state",0,count,bytes.size(),0,PackedByteArray()]).size()+52 # Variant padding, ENet, UDP and IPv4
  if not allow_snapshot(target,bytes.size()+count*overhead+(CHUNK+overhead if use_parity else 0)):return
  var sent_before:=sent_bytes
  serial+=1
  var pace:=false
  if not server_mode and uplink!=null and framed:
   uplink.sent(serial,bytes.size()+count*overhead+(CHUNK+overhead if use_parity else 0),Time.get_ticks_msec())
   if uplink.limit>0 and count>=5 and bytes.size()>uplink.limit*0.062:
    pace=true
    pace_reliable=bootstrap
    pace_step=ceili((CHUNK+overhead)*1000000.0/maxf(36000.0,uplink.limit))
    pace_due=Time.get_ticks_usec()-pace_step*2
  var recovery:=PackedByteArray()
  if use_parity:recovery.resize(CHUNK)
  for i in range(count):
   var chunk:=bytes.slice(i*CHUNK,mini(bytes.size(),(i+1)*CHUNK))
   if use_parity:
    xor_chunk(recovery,chunk)
   var datagram:=state_fragment(serial,bytes.size(),i,use_parity,chunk) if framed else var_to_bytes(["state_p" if use_parity else "state",serial,count,bytes.size(),i,chunk])
   if pace:paced.append(datagram)
   else:transmit(recipient,datagram,bootstrap,2)
  if use_parity:
   var extra:=state_fragment(serial,bytes.size(),count,true,recovery) if framed else var_to_bytes(["state_p",serial,count,bytes.size(),count,recovery])
   if pace:paced.append(extra)
   else:transmit(recipient,extra,false)
  if pace:drain_paced(Time.get_ticks_usec())
  if server_mode and wire.type=="battle_snapshot":sent_state_bytes+=sent_bytes-sent_before

func _relay_connected()->bool:
 # ENet may already have torn down its channels one tick before the
 # multiplayer wrapper emits peer_disconnected.
 return relay_peer!=null and relay_peer.get_state()==ENetPacketPeer.STATE_CONNECTED
func ready()->bool:return authenticated and peer!=null and peer.get_connection_status()==MultiplayerPeer.CONNECTION_CONNECTED and _relay_connected()
func _process(_delta:float)->void:
 if peer==null:return
 # ENet rejects poll() on a closed instance. Keep the retry timer running
 # without flooding the log every render frame during an outage.
 if peer.get_connection_status()!=MultiplayerPeer.CONNECTION_DISCONNECTED:peer.poll()
 if not paced.is_empty():drain_paced(Time.get_ticks_usec())
 if server_mode:
  var now:=Time.get_ticks_msec()
  if now-reliable_since>=500:
   var rate:=reliable_cost*1000.0/(now-reliable_since)
   reliable_rate=maxf(rate,lerpf(reliable_rate,rate,0.35))
   reliable_since=now;reliable_cost=0
 var tick:=Time.get_ticks_msec()
 if tick>=next_sweep:
  next_sweep=tick+100
  for target in budgets.keys():
   if tick-int(budgets[target].at)>2000:budgets.erase(target)
  for source in partial.keys():
   var frames:Dictionary=partial[source]
   for number in frames.keys():
    # A paced reliable recovery can span a slow uplink for more than
    # half a second. The four-frame cap and latest serial still apply.
    if tick-int(frames[number].at)>(2800 if server_mode and frames[number].total>=12000 else 500):frames.erase(number)
   if frames.is_empty():partial.erase(source)
 if not server_mode:
  if authenticated and not _relay_connected():
   connected_at=tick
   authenticated=false
  if not authenticated and not reported and Time.get_ticks_msec()-connected_at>8000:
   reported=true;transport_error.emit("战斗 UDP 通道未连接，请检查服务器 UDP 端口与防火墙；正在重试。")
  if peer.get_connection_status()==MultiplayerPeer.CONNECTION_CONNECTING and Time.get_ticks_msec()-connected_at>10000:_connect();return
  if peer.get_connection_status()==MultiplayerPeer.CONNECTION_DISCONNECTED:
   authenticated=false
   if Time.get_ticks_msec()>=retry_at:_connect()
   return
  # TCP may still show the seat as online after the relay has lost its UDP
  # route. Reuse the reliable hello on this peer before forcing a reconnect.
  # A live route just repeats udp_ready and keeps its acknowledged anchors.
  var silent:=authenticated and tick-maxi(last_server_packet,hello_at)>=RECHECK_MS and peer.get_available_packet_count()==0
  if peer.get_connection_status()==MultiplayerPeer.CONNECTION_CONNECTED and (silent or (not authenticated and tick-hello_at>=500)):
   hello_at=tick;send_packet(1,{"type":"udp_hello","token":token,"binary":true,"parity":true,"delta_v1":true,"view_v1":true,"delta_v2":true,"delta_v3":true,"delta_v4":true,"flow_v1":true})
 for i in range(mini(peer.get_available_packet_count(),1024 if server_mode else 256)):
  var source:=peer.get_packet_peer();var bytes:=peer.get_packet();received_bytes+=bytes.size()
  if bytes.size()>131072:continue
  if server_mode and not identities.has(source) and bytes.size()>512:continue
  if bytes.is_empty():continue
  if not server_mode and source==1:last_server_packet=tick
  var packet
  if bytes[0]>=STATE:
   if bytes[0]==AuthorityLink.TAG:
    if not server_mode and source==1 and authenticated and uplink!=null:uplink.receipt(bytes,Time.get_ticks_msec())
    continue
   var link_id:int=identities.get(source,-1) if server_mode else 1
   var stream:Dictionary=streams.get(link_id,{})
   if not stream.get("delta_v2",false):continue
   if server_mode and bytes[0] in [STATE,PROTECTED_STATE]:received_state_bytes+=bytes.size()
   packet=read_compact(source,bytes)
   if server_mode and stream.has("flow") and bytes.size()>HEADER and bytes.size()<=HEADER+CHUNK and bytes[0] in [STATE,PROTECTED_STATE]:
    var receipt:PackedByteArray=stream.flow.observe(bytes.decode_u32(1),bytes.size()+52,packet is Dictionary,Time.get_ticks_msec())
    if not receipt.is_empty():transmit(source,receipt,false)
  else:
   packet=bytes_to_var(bytes)
   if packet is Array:
    if server_mode:received_state_bytes+=bytes.size()
    packet=assemble(source,packet)
  if not packet is Dictionary:continue
  # Owner inputs remain binary across the relay. Legacy recipients still
  # receive text from wire_packet when the connection lacks binary support.
  if packet.get("type") not in ["battle_snapshot","battle_input"] and not (server_mode and packet.get("type")=="battle_events"):packet=application_packet(packet)
  if server_mode:
   if packet.get("type")=="udp_hello":
    for id in lobby.clients:
     var client:Dictionary=lobby.clients[id]
     if client.get("detached",false) or str(client.get("udp_token","")).is_empty():continue
     if packet.get("token")==client.udp_token:
      if connections.get(id)!=source:
       if connections.has(id):identities.erase(connections[id])
       streams.erase(id)
       if packet.get("delta_v1")==true:streams[id]={"battle":-1,"ack":-1,"view_v1":packet.get("view_v1")==true,"delta_v2":packet.get("delta_v2")==true,"delta_v3":packet.get("delta_v2")==true and packet.get("delta_v3")==true,"delta_v4":packet.get("delta_v2")==true and packet.get("delta_v3")==true and packet.get("delta_v4")==true}
       if packet.get("flow_v1")==true and streams.get(id,{}).get("delta_v4",false):
        streams[id].flow=AuthorityLink.Receiver.new()
      connections[id]=source;identities[source]=id;binary_peers[id]=packet.get("binary",false)==true;parity_peers[id]=packet.get("parity",false)==true
      var caps:Dictionary=streams.get(id,{})
      send_packet(id,{"type":"udp_ready","binary":true,"parity":true,"delta_v1":streams.has(id),"view_v1":compact_view(id),"delta_v2":caps.get("delta_v2",false),"delta_v3":caps.get("delta_v3",false),"delta_v4":caps.get("delta_v4",false),"flow_v1":caps.has("flow")});break
    continue
   var id:int=int(identities.get(source,0))
   if id<=0 or not lobby.clients.has(id) or lobby.clients[id].get("detached",false):continue
   if packet.get("type")=="state_ack":_ack(id,packet);continue
   if packet.get("type") in ["battle_input","battle_deploy","battle_snapshot","battle_events"]:
    packet_received.emit(id,packet)
  elif source==1:
   if packet.get("type")=="udp_ready":
    if packet.get("delta_v1")==true and not streams.has(1):streams[1]={"battle":-1,"ack":-1,"view_v1":packet.get("view_v1")==true,"delta_v2":packet.get("delta_v2")==true,"delta_v3":packet.get("delta_v2")==true and packet.get("delta_v3")==true,"delta_v4":packet.get("delta_v2")==true and packet.get("delta_v3")==true and packet.get("delta_v4")==true}
    if packet.get("flow_v1")==true and streams.get(1,{}).get("delta_v4",false):streams[1].flow_v1=true
    authenticated=true;reported=false;binary_ready=packet.get("binary",false)==true;parity_ready=packet.get("parity",false)==true
   elif authenticated and packet.get("type")=="state_ack":_ack(1,packet)
   elif authenticated:packet_received.emit(1,packet)
func shutdown()->void:
 uplink=null
 relay_peer=null
 paced.clear()
 if peer!=null:peer.close();peer=null
 available=BURST_BYTES;replenished_at=0
 reliable_cost=0;reliable_rate=0;reliable_since=0
 mean_frame=0;snapshot_interval=0.05;upload_budget=0
 authenticated=false;streams.clear();connections.clear();identities.clear();partial.clear();latest.clear();budgets.clear();binary_peers.clear();binary_ready=false;parity_peers.clear();parity_ready=false
func _exit_tree()->void:shutdown()
