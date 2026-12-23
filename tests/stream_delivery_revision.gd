extends SceneTree
# Exercise both negotiated legs, delayed ACKs, dropped anchors and exact
# reconstruction. No world scene or online accounts required.
const Delta=preload("res://scripts/network/snapshot_delta.gd")
const Encoder=preload("res://scripts/network/snapshot_encoder.gd")
const Codec=preload("res://scripts/network/battle_codec.gd")
var failures:=0
var checks:=0
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
 checks+=1
 if not ok:
  failures+=1
  push_error(label)

func frame(seq:int,relay:bool)->Dictionary:
 var actors:=[]
 for id in 8:
  if id==1 and seq%5==0:continue
  var motion:=PackedByteArray()
  motion.resize(26)
  for j in 26:motion[j]=(seq*273+id*97+j*23)&255
  var pos=Vector2(seq,id) if relay or id==0 else motion
  actors.append([id,pos,{"kit":0},[seq,5,{"condition":seq%3}],[true],[seq*0.05],[],false])
 if seq%3==0:actors.reverse()
 var result:={"actors":actors,"seq":seq,"stats":{1:{"team":2,"kills":seq}}}
 if relay:
  var w:={"id":"burst","projectile":{"a":1},"tuning":{"range":600}}
  var jobs:=[]
  for i in 12:jobs.append({"slot":1,"remaining":float(i)/10+seq,"payload":w,"guidance_id":i%3})
  result.authority_state={"actions":{0:{"jobs":jobs},1:{"jobs":[]}}}
 return result

func stream(relay:bool):
 var encoder:=Encoder.new()
 var receiver:=Delta.new()
 var ack:=-1
 var anchor:Dictionary
 var renew:=0
 for seq in range(1,39):
  var source:=frame(seq,relay)
  var reference:=source.duplicate(true)
  if seq==15:encoder.retry_at=0
  check(encoder.submit_stream(source,ack,true),"submit")
  check(encoder.bootstrap==(seq==1),"only the first unconfirmed anchor uses the reliable bootstrap channel")
  var text:=encoder.poll()
  while encoder.busy():
   await process_frame
   text=encoder.poll()
  var wire:=Codec.unpack(text)
  check(reference==source,"encoder changed live state")
  if seq==7:
   check(wire.get("base")==1 and wire.get("retain")==1,"patch offers next anchor")
   continue # lost anchor
  if seq in [8,9,11]:continue
  if seq==15:check(wire.has("full"),"timed-out anchor retries as full")
  if wire.has("base"):
   check(wire.base==ack,"never depend on an unacknowledged state")
  if wire.has("retain"):
   renew=seq
  var got:=receiver.receive_stream(wire,relay)
  if relay:
   check(got.get("authority_state",{}).get("salvos",{}).size()==1,"one shared payload for a burst")
   got=got.duplicate(true)
   check(Codec.expand_salvos(got),"takeover expands salvos")
  check(got==reference,"decoded state mismatch at "+str(seq))
  if not relay:got.actors.clear()
  if seq==1:anchor=receiver.anchors[1].duplicate(true)
  if seq<15:check(receiver.anchors[1]==anchor,"mutable anchor")
  if seq==1 or seq==renew+1:ack=renew
  check(receiver.anchors.size()<=2,"anchor window overflow")
 encoder.reset()
 receiver.reset()

func datagrams():
 var t=load("res://scripts/network/udp_battle_transport.gd").new()
 var data:=PackedByteArray()
 data.resize(3992)
 for i in data.size():data[i]=(i*73)&255
 var raw:PackedByteArray=t.state_bytes(4294967399,data)
 var parity:=PackedByteArray()
 parity.resize(1000)
 var parts:=[]
 for i in 4:
  var chunk=raw.slice(i*1000,(i+1)*1000)
  t.xor_chunk(parity,chunk)
  parts.append(t.state_fragment(20,raw.size(),i,true,chunk))
 parts.append(t.state_fragment(20,raw.size(),4,true,parity))
 for missing in 5:
  var result
  for i in [4,2,3,0,1]:
   if i!=missing:result=t.read_compact(10+missing,parts[i])
  check(result is Dictionary and result.data==data and result.battle_id==4294967399,"missing fragment "+str(missing))
  check(t.read_compact(10+missing,parts[0])==null,"stale duplicate")
 check(t.read_compact(15,parts[0].slice(0,9))==null,"short header")
 var from_lobby:Dictionary=JSON.parse_string('{"battle_id":123,"type":"battle_snapshot","data":"AA=="}')
 var binary:Dictionary=t.wire_packet(from_lobby,true)
 check(binary.battle_id is int and binary.battle_id==123 and binary.data is PackedByteArray,"JSON lobby ID enters compact upload path")
 check(from_lobby.battle_id is float and from_lobby.data is String,"conversion leaves control message intact")
 for server in [true,false]:
  t.server_mode=server
  var packet:={"type":"battle_input","battle_id":333,"data":data}
  if not server:packet.peer=41
  var wire=t.input_bytes(packet)
  check(t.read_compact(21,wire)==packet,"input route")
  t.server_mode=not server
  check(t.read_compact(21,wire)==null,"wrong input direction")
 t.free()

func run():
 await stream(false)
 await stream(true)
 datagrams()
 var old=Delta.new()
 var v1=old.encode(frame(1,false),true)
 check(Codec.unpack(Codec.pack(v1))==v1,"legacy full snapshot")
 var invalid=Codec.pool_salvos(frame(1,true))
 invalid.authority_state.salvos.clear()
 check(not Codec.expand_salvos(invalid),"reject missing payload")
 var s:=Delta.new()
 var r:=Delta.new()
 var f:=frame(1,false)
 r.receive_stream({"full":f,"retain":-1})
 s.encode(f,true)
 var p=s.encode(frame(2,false),false,false,true)
 p.motion.resize(p.motion.size()-1)
 check(r.receive_stream(p).is_empty(),"truncated motion block")
 check(r.receive_stream(s.encode(frame(2,false),false,false,true))==frame(2,false),"bad frame did not damage anchor")
 print("STREAM DELIVERY ",checks," checks, ",failures," failures")
 quit(int(failures>0))
