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
var snapshot_budget_bytes:=4500000.0
const CHUNK:=1000
func allow_snapshot(target:int,bytes:int)->bool:
 if not server_mode:return true
 var now:=Time.get_ticks_msec()
 var rate:=snapshot_budget_bytes/maxi(1,connections.size())
 var budget:Dictionary=budgets.get(target,{"at":now,"credit":maxf(131072.0,rate*0.2)})
 budget.credit=minf(maxf(131072.0,rate*0.2),float(budget.credit)+rate*(now-int(budget.at))/1000.0);budget.at=now
 budgets[target]=budget
 if float(budget.credit)<bytes:dropped_snapshots+=1;return false
 budget.credit-=bytes;return true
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
 authenticated=false;binary_ready=false;parity_ready=false;hello_at=0;peer=ENetMultiplayerPeer.new()
 peer.create_client(endpoint,port,3);retry_at=Time.get_ticks_msec()+2000;connected_at=Time.get_ticks_msec();_signals()
func _signals()->void:
 peer.peer_connected.connect(func(id):peer.get_peer(id).set_timeout(32,3000,8000))
 peer.peer_disconnected.connect(func(id):
  if identities.has(id):
   var identity:int=int(identities[id])
   if int(connections.get(identity,0))==id:connections.erase(identity);budgets.erase(identity);binary_peers.erase(identity);parity_peers.erase(identity)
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
func send_packet(target:int,packet:Dictionary,reliable:bool=true)->void:
 if peer==null or peer.get_connection_status()!=MultiplayerPeer.CONNECTION_CONNECTED:return
 var recipient:int=int(connections.get(target,0)) if server_mode else 1
 if recipient<=0:return
 var bytes:=var_to_bytes(wire_packet(packet,bool(binary_peers.get(target,false)) if server_mode else binary_ready))
 if bytes.size()>131072:return
 if reliable:transmit(recipient,bytes,true)
 else:
  var count:=int(ceil(float(bytes.size())/CHUNK))
  var use_parity:bool=count>1 and (bool(parity_peers.get(target,false)) if server_mode else parity_ready)
  var overhead:=var_to_bytes(["state_p" if use_parity else "state",0,count,bytes.size(),0,PackedByteArray()]).size()+3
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
   hello_at=Time.get_ticks_msec();send_packet(1,{"type":"udp_hello","token":token,"binary":true,"parity":true})
 for i in range(mini(peer.get_available_packet_count(),256)):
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
      if connections.has(id):identities.erase(connections[id])
      connections[id]=source;identities[source]=id;binary_peers[id]=packet.get("binary",false)==true;parity_peers[id]=packet.get("parity",false)==true;send_packet(id,{"type":"udp_ready","binary":true,"parity":true});break
    continue
   var id:int=int(identities.get(source,0))
   if id<=0 or not lobby.clients.has(id) or lobby.clients[id].get("detached",false):continue
   if packet.get("type") in ["battle_input","battle_deploy","battle_snapshot","battle_events"]:packet_received.emit(id,packet)
  elif source==1:
   if packet.get("type")=="udp_ready":authenticated=true;reported=false;binary_ready=packet.get("binary",false)==true;parity_ready=packet.get("parity",false)==true
   elif authenticated:packet_received.emit(1,packet)
func shutdown()->void:
 if peer!=null:peer.close();peer=null
 authenticated=false;connections.clear();identities.clear();partial.clear();latest.clear();budgets.clear();binary_peers.clear();binary_ready=false;parity_peers.clear();parity_ready=false
func _exit_tree()->void:shutdown()
