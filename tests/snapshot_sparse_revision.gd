extends SceneTree
# Ordered, reordered and moving interest windows. Deliberately drop
# refreshes, mutate guest arrays and then decode against the same anchor.
const Encoder=preload("res://scripts/network/snapshot_encoder.gd")
const Delta=preload("res://scripts/network/snapshot_delta.gd")
const Codec=preload("res://scripts/network/battle_codec.gd")
const Replica=preload("res://scripts/network/replica_codec.gd")
var checks:=0
var failures:=0

func _initialize():call_deferred("run")

func check(ok:bool,label:String):
 checks+=1
 if not ok:
  failures+=1
  push_error(label)

func frame(tick:int,relay:bool)->Dictionary:
 var units:=[]
 var keys:={}
 var actions:={}
 for id in 12:
  if id==4 and tick%7==0:continue
  var p=Vector2(id*100,tick)
  if not relay and id!=0:
   var motion:=PackedByteArray()
   motion.resize(Replica.MOTION_BYTES)
   for i in motion.size():motion[i]=(i+tick*23+id*49)&255
   p=motion
  var hp:=[]
  hp.resize(42);hp.fill(0)
  hp[4]=10000.0-id*tick
  hp[12]=[3,5,tick%4,0,17]
  hp[28]={"leftArm":tick>19}
  var guns:=[]
  guns.resize(20);guns.fill(false)
  guns[0]=[0.,0.,tick/60.0,0.,0.]
  guns[1]=[{"payload":{"locksActions":false}}] if tick%4==0 else []
  guns[5]=[0.,0.,0.,tick*0.2,0.]
  guns[16]=tick/5
  var visual:=[tick%6,false,true]
  units.append([id,p,{"kit":tick/17},hp,guns,visual,[tick,0.0],str(tick%3),false,tick/12.0])
  var jobs:=[]
  if id==0 and tick%8<4:jobs.append({"payload":{"id":"burst","damage":2500},"slot":1,"remaining":tick/30.0})
  actions[id]={"jobs":jobs}
 if tick%11==0:units.reverse()
 if tick%8<4:keys[121]={"id":"r","power":15 if tick>=32 else 13}
 var packet:={"actors":units,"seq":tick,"render_weapons":keys}
 if relay:packet.authority_state={"actions":actions}
 return packet

func series(relay:bool):
 var tx:=Encoder.new()
 var rx:=Delta.new()
 var retained:={}
 var references:=0
 for tick in 159:
  var source:=frame(tick,relay)
  var untouched:=source.duplicate(true)
  var refresh:=tick%4==0
  var full:=tick==0 or tick==28 or tick==144
  tx._encode_stream(source,tx.confirmed,refresh,full,true,true)
  check(source==untouched,"encoder changed its input")
  if tick==24 or tick==95:continue
  var p:=Codec.unpack(tx.encoded_bytes)
  check(p.has("v3") and (full or p.has("layout")),"sparse stream")
  if p.get("maps",{}).get("render_weapons",{}).get("set",{}).get(121,1)==null:references+=1
  if tick==3:
   var bad:=p.duplicate(true)
   bad.layout.resize(bad.layout.size()-1)
   check(rx.receive_stream(bad,relay).is_empty(),"reject truncated header")
   bad=p.duplicate(true)
   bad.rows.pop_back()
   check(rx.receive_stream(bad,relay).is_empty(),"reject missing value")
   bad=p.duplicate(true)
   bad.layout[0]=255
   check(rx.receive_stream(bad,relay).is_empty(),"reject invalid column")
   bad=p.duplicate(true)
   bad.maps.render_weapons={"set":{987654:null},"maps":{},"remove":[]}
   check(rx.receive_stream(bad,relay).is_empty(),"reject missing weapon reference")
  var state:=rx.receive_stream(p,relay)
  check(not state.is_empty(),"decoded %d"%tick)
  if state.is_empty():break
  if refresh:tx.confirmed=tx.candidate
  if relay:state=state.duplicate(true)
  check(Codec.expand_salvos(state) and state==untouched,"lossless including bursts %d"%tick)
  check(rx.anchors.size()<=2 and rx.resources.anchors.size()<=2,"bounded history")
  if not relay:
   state.actors[0][3][12].clear()
   state.actors[0][4][5].clear()
   for weapon in state.render_weapons.values():weapon.clear()
  if tick==12:retained=rx.anchors[tick].duplicate(true)
  if tick==15:check(retained==rx.anchors[12],"retained anchor")
 check(references>0,"reused confirmed definition")
 tx.reset();rx.reset()
 check(rx.resources.anchors.is_empty() and tx.delta.resources.anchors.is_empty(),"reset")

func run():
 var udp=load("res://scripts/network/udp_battle_transport.gd").new()
 for fast in [false,true]:
  var snapshot:={"full":frame(15,true)}
  var raw:=Codec.pack_bytes(snapshot,fast)
  var text:=Codec.pack_state(snapshot,fast)
  var envelope:={"type":"battle_snapshot","battle_id":123.0,"data":raw}
  var binary:Dictionary=udp.wire_packet(envelope,true)
  check(binary.battle_id is int and binary.data==Marshalls.base64_to_raw(text),"unchanged binary framing")
  check(udp.wire_packet(binary,false).data==text and binary.data is PackedByteArray,"legacy text fallback leaves input untouched")
  check(Codec.unpack(text)==snapshot and Codec.unpack(raw)==snapshot,"raw and text roundtrip")
 udp.free()
 var large:=PackedByteArray()
 large.resize(Codec.MAX_BYTES+1)
 check(not Codec.valid_payload(large) and not Codec.valid_payload(0),"binary payload limit")
 series(false)
 series(true)
 var tx:=Encoder.new()
 var rx:=Delta.new()
 for i in 9:
  var source:=frame(i,false)
  var ack:int=tx.candidate.get("seq",-1)
  check(tx.submit_stream(source,ack,true,true),"worker accepted")
  var text:Variant
  while tx.busy():
   text=tx.poll_bytes() if i%2==0 else tx.poll()
   if text.is_empty():await process_frame
  var read=load("res://scripts/network/online_battle.gd").SnapshotRead.new()
  read.task=WorkerThreadPool.add_task(read.decode.bind(rx,text,false))
  while not WorkerThreadPool.is_task_completed(read.task):await process_frame
  WorkerThreadPool.wait_for_task_completion(read.task)
  check(read.state==source,"asynchronous decode %d"%i)
 tx.reset()
 print("SPARSE SNAPSHOT ",checks," checks, ",failures," failures")
 quit(int(failures>0))
