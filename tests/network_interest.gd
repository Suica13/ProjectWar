extends SceneTree
const Delta=preload("res://scripts/network/snapshot_delta.gd")
const Interest=preload("res://scripts/network/battle_interest.gd")
const Codec=preload("res://scripts/network/battle_codec.gd")
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
 print("PASS: " if ok else "FAIL: ",label)
 if not ok:failures+=1
func run():
 var sender=Delta.new();var receiver=Delta.new();var interest=Interest.new()
 var snapshot={"seq":1,"phase":"playing","active_owners":[11,22,0],"actors":[[0,Vector2.ZERO,{},[0,0,Vector2.ZERO,0.0,100,0,0,0,0,false,0,0,[],0,0,0,0,0,false],[1],[0],[0],"",false,0.0],[1,Vector2(9000,9000),{},[0,0,Vector2.ZERO,0.0,100,0,0,0,0,false,0,0,[],0,0,0,0,0,false],[1],[0],[0],"",false,0.0],[2,Vector2(200,200),{},[0,0,Vector2.ZERO,0.0,100,0,0,0,0,false,0,0,[],0,0,0,0,0,false],[1],[0],[0],"",false,0.0]],"shots":[],"render_weapons":{},"events":[],"gauge":[5000,5000]}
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
