extends SceneTree
const Delta=preload("res://scripts/network/snapshot_delta.gd")
const Interest=preload("res://scripts/network/battle_interest.gd")
const Codec=preload("res://scripts/network/battle_codec.gd")
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
 print("PASS: " if ok else "FAIL: ",label)
 if not ok:failures+=1
func stream_checks(snapshot:Dictionary):
 var encoder=load("res://scripts/network/snapshot_encoder.gd").new()
 var reader=Delta.new()
 var ack:=-1
 var base:=-1
 var got_delta:=false
 # The first refresh is lost, the second arrives with delayed confirmation.
 for i in range(1,35):
  var frame:=snapshot.duplicate(true)
  frame.seq=i;frame.actors[0][1]=Vector2(i,2)
  frame.recovery={0:{"position":Vector2(i,1),"state":[i]}}
  if i%2==0:frame.actors.pop_back();frame.recovery.clear()
  if i==20:encoder.retry_at=0
  encoder.submit_stream(frame,ack)
  var encoded:String=encoder.poll()
  while encoded.is_empty():
   await process_frame
   encoded=encoder.poll()
  var packet:=Codec.unpack(encoded)
  if i in [5,15]:continue
  if packet.has("base"):
   got_delta=true
   if packet.base!=base:check(false,"only acknowledged bases are sent")
  if i==1:
   ack=i;base=i
   check(packet.has("retain"),"first frame offers an anchor")
  if i==20:check(packet.get("retain")==1,"retry retains the confirmed anchor")
  if i==22:ack=20;base=20
  var actual:=reader.receive_stream(packet)
  if actual!=frame:check(false,"independent delta frame %d"%i)
  actual.actors.clear()
  if i==6:check(Delta.new().receive_stream(packet).is_empty(),"unknown base cannot alter state")
 check(got_delta and reader.anchors.size()<=2,"loss recovery uses bounded independent bases")
 reader.reset();encoder.reset()
 check(reader.anchors.is_empty() and encoder.confirmed.is_empty(),"migration clears retained stream data")

func run():
 var sender=Delta.new();var receiver=Delta.new();var interest=Interest.new()
 var snapshot={"seq":1,"phase":"playing","active_owners":[11,22,0],"actors":[[0,Vector2.ZERO,{},[0,0,Vector2.ZERO,0.0,100,0,0,0,0,false,0,0,[],0,0,0,0,0,false],[1],[0],[0],"",false,0.0],[1,Vector2(9000,9000),{},[0,0,Vector2.ZERO,0.0,100,0,0,0,0,false,0,0,[],0,0,0,0,0,false],[1],[0],[0],"",false,0.0],[2,Vector2(200,200),{},[0,0,Vector2.ZERO,0.0,100,0,0,0,0,false,0,0,[],0,0,0,0,0,false],[1],[0],[0],"",false,0.0]],"shots":[],"render_weapons":{},"events":[],"gauge":[5000,5000]}
 await stream_checks(snapshot)
 check(receiver.decode(sender.encode(snapshot))==snapshot,"full baseline roundtrip")
 for n in range(2,100):
  snapshot.recovery={"actors":{0:{"jobs":[],"energy":n},1:{"motor":[n,2]}}}
  if n%2==0:snapshot.recovery.actors.erase(1)
  snapshot.seq=n;snapshot.actors[0][1]+=Vector2(3,5);snapshot.actors[0][3][0]-=1
  if n==10:snapshot.actors[0][4].append(2)
  var decoded:Dictionary=receiver.decode(Codec.unpack(Codec.pack(sender.encode(snapshot))))
  if decoded!=snapshot:check(false,"delta roundtrip frame %d"%n)
 check(receiver.baseline==snapshot,"mutable arrays and changing array lengths")
 receiver.reset();snapshot.seq+=1
 check(receiver.decode(sender.encode(snapshot)).is_empty(),"missing baseline rejected")
 snapshot.seq+=1
 check(receiver.decode(sender.encode(snapshot,true))==snapshot,"full packet repairs missing baseline")
 interest.view(11,Rect2(-640,-360,1280,720))
 var visible:Dictionary=interest.select(snapshot,11,false)
 check(visible.actors.size()==2 and not 1 in visible.interest,"far actor excluded from high rate detail")
 var markers:Array=interest.select(snapshot,11,true).map_actors
 check(markers[0][2]==100 and markers[0][3]==false,"coarse marker uses health and exploded fields")
 check(interest.select(snapshot,11,true).map_actors.size()==3,"global one-second recovery includes far actors")
 interest.groups.clear();interest.view(11,Rect2(8000,8000,1280,720))
 visible=interest.select(snapshot,11,false)
 check(0 in visible.interest and 1 in visible.interest,"spectator view retains owned actor and new location")
 snapshot.events=[["effect","x",Vector2.ZERO,0,0],["death",0,1,{}]]
 interest.groups.clear();visible=interest.select(snapshot,11,false)
 check(visible.events.size()==1 and visible.events[0][0]=="death","global combat result survives spatial effect culling")
 print("NETWORK INTEREST failures=",failures)
 quit(1 if failures else 0)
