extends Node
# Two reliable SCTP/DTLS/UDP streams. Application ACKs preserve ordering across ICE restarts.
const CHUNK:=10000
const MAX_PENDING:=256
var lobby
var battle_id:=0
var authority:=0
var ice:Array=[]
var links:Dictionary={}
var sent_bytes:=0
var received_bytes:=0
var closed:=false
var relay_candidates:=0
var relay_only:=Array(OS.get_cmdline_user_args()).has("--rtc-relay-only")
signal packet_received(packet:Dictionary)
signal transport_error(message:String)
func setup(client,battle:Dictionary)->void:
 lobby=client
 if battle_id!=int(battle.id):shutdown();closed=false;battle_id=int(battle.id)
 authority=int(battle.authority);ice=battle.get("ice_servers",[])
 if lobby.peer_id==authority:
  if battle.get("checkpoint_rtc",false) and entry(0).pc==null:connect_peer(0,int(entry(0).generation)+1)
  for member in battle.members:
   var peer:int=int(member.id)
   if peer>0 and peer!=authority and not member.get("bot",false):
    var link=entry(peer)
    if link.pc==null:connect_peer(peer,int(link.generation)+1)
func entry(peer:int)->Dictionary:
 if not links.has(peer):links[peer]={"pc":null,"channels":[],"generation":0,"serial":[0,0],"next":[1,1],"pending":[{},{}],"partial":[{},{}],"started":Time.get_ticks_msec(),"retry":0,"reported":false}
 return links[peer]
func signal_peer(peer:int,payload:Dictionary)->void:
 lobby.send({"type":"rtc_signal","battle_id":battle_id,"target":peer,"signal":payload})
func connect_peer(peer:int,generation:int)->void:
 var link=entry(peer)
 if link.pc!=null:link.pc.close()
 var pc:=WebRTCPeerConnection.new()
 link.pc=pc;link.generation=generation;link.channels=[];link.started=Time.get_ticks_msec();link.partial=[{},{}]
 var error:=pc.initialize({"iceServers":ice,"libdatachannel":{"enableIceTcp":false,"enableIceUdpMux":false,"portRangeBegin":40000,"portRangeEnd":40999}})
 if error!=OK:transport_error.emit("WebRTC initialization failed: "+error_string(error));return
 for index in range(2):link.channels.append(pc.create_data_channel("commands" if index==0 else "snapshots",{"negotiated":true,"id":index,"ordered":true}))
 pc.session_description_created.connect(func(type,sdp):
  if link.pc!=pc:return
  pc.set_local_description(type,sdp);sdp=filter_sdp(sdp);signal_peer(peer,{"kind":"sdp","generation":generation,"type":type,"sdp":sdp}))
 pc.ice_candidate_created.connect(func(media,index,candidate):
  if " typ relay" in candidate:relay_candidates+=1
  if link.pc==pc and (not relay_only or " typ relay" in candidate):signal_peer(peer,{"kind":"ice","generation":generation,"media":media,"index":index,"candidate":candidate}))
 if lobby.peer_id==authority:pc.create_offer()
func accept_signal(peer:int,data:Dictionary)->void:
 if closed or peer==lobby.peer_id:return
 if lobby.peer_id!=authority and peer!=authority:return
 var link=entry(peer);var generation:int=int(data.get("generation",0))
 if data.get("kind")=="restart":
  if lobby.peer_id==authority:connect_peer(peer,int(link.generation)+1)
  return
 if data.get("kind")=="sdp" and data.get("type")=="offer":
  if peer!=authority or generation<int(link.generation):return
  if generation!=int(link.generation) or link.pc==null:connect_peer(peer,generation)
 if link.pc==null or generation!=int(link.generation):return
 if data.get("kind")=="sdp":link.pc.set_remote_description(str(data.type),str(data.sdp))
 elif data.get("kind")=="ice":link.pc.add_ice_candidate(str(data.media),int(data.index),str(data.candidate))
func ready(peer:int)->bool:
 var link=links.get(peer,{})
 return not link.is_empty() and link.channels.size()==2 and link.channels.all(func(channel):return channel!=null and channel.get_ready_state()==WebRTCDataChannel.STATE_OPEN)
func backlog(peer:int,stream:int=1)->int:
 var link=entry(peer);return link.pending[stream].size()
func send_packet(peer:int,packet:Dictionary)->bool:
 if closed:return false
 var stream:=1 if packet.type in ["battle_snapshot","battle_checkpoint"] else 0
 var link=entry(peer)
 if link.pending[stream].size()>=MAX_PENDING:
  if not link.reported:link.reported=true;transport_error.emit("WebRTC send queue full; reconnecting battle channel")
  return false
 var bytes:=var_to_bytes(packet)
 if bytes.size()>262144:return false
 link.serial[stream]+=1
 var seq:int=link.serial[stream];var frames:Array=[]
 var count:=ceili(float(bytes.size())/CHUNK)
 for part in range(count):frames.append(var_to_bytes({"seq":seq,"part":part,"count":count,"body":bytes.slice(part*CHUNK,mini((part+1)*CHUNK,bytes.size()))}))
 link.pending[stream][seq]={"frames":frames,"sent":0}
 return true
func _process(_delta:float)->void:
 if closed or lobby==null:return
 var now:=Time.get_ticks_msec()
 for peer in links.keys():
  var link:Dictionary=links[peer]
  if link.pc==null:continue
  link.pc.poll()
  if not ready(peer):
   if now-int(link.started)>15000 and now-int(link.retry)>15000:
    link.retry=now
    if lobby.peer_id==authority:connect_peer(peer,int(link.generation)+1)
    else:signal_peer(peer,{"kind":"restart","generation":link.generation})
   if now-int(link.started)>10000 and not link.reported:
    link.reported=true;transport_error.emit("WebRTC connection unavailable; check UDP and TURN configuration")
   continue
  link.reported=false
  for stream in range(2):
   var channel:WebRTCDataChannel=link.channels[stream]
   while channel.get_available_packet_count()>0:
    var bytes:=channel.get_packet();received_bytes+=bytes.size()
    if bytes.size()<=16384:accept_frame(peer,stream,bytes_to_var(bytes))
   for seq in link.pending[stream].keys():
    if channel.get_buffered_amount()>131072:break
    var item:Dictionary=link.pending[stream][seq]
    if int(item.sent)>0 and now-int(item.sent)<1000:continue
    var success:=true
    for frame in item.frames:
     if channel.put_packet(frame)!=OK:success=false;break
     sent_bytes+=frame.size()
    if success:item.sent=now
func acknowledge(link:Dictionary,stream:int)->void:
 if link.channels.size()==2 and link.channels[stream]!=null and link.channels[stream].get_ready_state()==WebRTCDataChannel.STATE_OPEN:
  link.channels[stream].put_packet(var_to_bytes({"ack":int(link.next[stream])-1}))
func accept_frame(peer:int,stream:int,frame)->void:
 if not frame is Dictionary:return
 var link=entry(peer)
 if frame.has("ack"):
  if not frame.ack is int or int(frame.ack)>int(link.serial[stream]):return
  for seq in link.pending[stream].keys():
   if seq<=int(frame.ack):link.pending[stream].erase(seq)
  return
 if not frame.get("seq") is int or not frame.get("part") is int or not frame.get("count") is int or not frame.get("body") is PackedByteArray:return
 var seq:int=frame.seq;var count:int=frame.count;var part:int=frame.part
 if seq<int(link.next[stream]):acknowledge(link,stream);return
 if seq>=int(link.next[stream])+MAX_PENDING or count<1 or count>27 or part<0 or part>=count or frame.body.size()>CHUNK:return
 if not link.partial[stream].has(seq):link.partial[stream][seq]={"count":count,"parts":{}}
 var item:Dictionary=link.partial[stream][seq]
 if count!=int(item.count):return
 item.parts[part]=frame.body
 while link.partial[stream].has(int(link.next[stream])):
  var current:Dictionary=link.partial[stream][int(link.next[stream])]
  if current.parts.size()!=int(current.count):break
  var raw:=PackedByteArray()
  for index in range(int(current.count)):raw.append_array(current.parts[index])
  link.partial[stream].erase(int(link.next[stream]));link.next[stream]+=1
  var packet=bytes_to_var(raw)
  if packet is Dictionary and int(packet.get("battle_id",-1))==battle_id:
   var kind:String=str(packet.get("type",""))
   if peer==authority and (kind=="battle_snapshot" or lobby.peer_id==0 and kind=="battle_checkpoint") or lobby.peer_id==authority and kind in ["battle_input","battle_deploy"]:
    packet.peer=peer;packet_received.emit(packet)
 acknowledge(link,stream)
func shutdown()->void:
 closed=true
 for link in links.values():
  if link.pc!=null:link.pc.close()
 links.clear()
func _exit_tree()->void:shutdown()

func filter_sdp(sdp:String)->String:
 if not relay_only:return sdp
 var lines:PackedStringArray=[]
 for line in sdp.split("\n"):
  if not line.begins_with("a=candidate:") or " typ relay" in line:lines.append(line)
 return "\n".join(lines)
