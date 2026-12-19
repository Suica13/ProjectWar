extends SceneTree
const Delta=preload("res://scripts/network/snapshot_delta.gd")
const Interest=preload("res://scripts/network/battle_interest.gd")
const Replica=preload("res://scripts/network/replica_codec.gd")
const Schema=preload("res://scripts/network/snapshot_schema.gd")
var failures:=0
func check(ok:bool,label:String):
 print("PASS: " if ok else "FAIL: ",label)
 if not ok:failures+=1

func actor(id:int)->Array:
 var values:=[]
 values.resize(Schema.ACTOR_FIELDS.size())
 var sample:={"velocity":Vector2(41.02,3.2),"facing":1.7,"boost_heat":12.0,"order_target":Vector2(123,456),"order_aim":Vector2.RIGHT}
 for key in sample:
  values[Schema.ACTOR_FIELDS.find(key)]=sample[key]
 var visual:=[]
 visual.resize(Schema.VISUAL_FIELDS.size())
 visual[0]=255.999
 return [id,Vector2(123.37,456.67),{},values,[0],visual,[0],"",false,0.0]

func _initialize():
 var gun:={"id":"test"}
 var extra:={"owner_event":-1,"remaining":200.0,"hp":0.0,"start":Vector2(30,40),"initial_elevation":0.0,"target":-1,"bomb_height":0.0}
 var shot:=[1,"test",Vector2(50,75),Vector2.from_angle(0.21),300.0,0.3,1.0,2.0,false,Vector2.ZERO,1.0,4294967295,extra]
 var state:={"seq":1,"actors":[actor(0),actor(1)],"phase":"intro","active_owners":[11,22],"render_weapons":{4294967295:gun},"shots":[shot]}
 var interest=Interest.new()
 var writer=Delta.new()
 var reader=Delta.new()
 var first:=writer.encode(interest.select(state,11,false,true),true)
 first.retain=-1
 check(reader.receive_stream(first).actors==state.actors,"entry uses full precision")
 state.seq=2;state.phase="playing"
 interest.groups.clear()
 var original:=state.duplicate(true)
 var view:=interest.select(state,11,false,true)
 var other:=interest.select(state,22,false,true)
 check(view.actors[0]==state.actors[0] and other.actors[1]==state.actors[1],"owner precision retained across shared views")
 check(view.actors[1][1] is PackedByteArray and view.shots[0] is PackedByteArray,"remote motion and ordinary shot compacted")
 var restored:=reader.receive_stream(writer.encode(view,false,false))
 check(Replica.expand(restored),"entry to compact delta")
 var row:Array=restored.actors[1]
 check(row[1].distance_to(state.actors[1][1])<0.09 and row[3][2].distance_to(state.actors[1][3][2])<0.09,"position and velocity precision")
 check(absf(row[3][3]-1.7)<0.0001 and absf(row[5][0]-255.999)<0.002,"angle and clock rollover")
 var restored_shot:Array=restored.shots[0]
 check(restored_shot[11]==shot[11] and restored_shot[1]==gun.id and restored_shot[3].distance_to(shot[3])<0.0001,"shot weapon key and direction")
 check(state==original and reader.anchors[1].actors==state.actors,"authority and retained anchor immutable")
 check(interest.select(state,11,false).actors==state.actors,"legacy subscriber receives intact rows")
 for key in ["target","bomb_height","owner_event","bolt_tint"]:
  var special:=shot.duplicate(true)
  special[12][key]=1
  check(Replica.shot(special,gun) is Array,"preserve "+key)
 check(not Replica.expand({"actors":[[]]}) and not Replica.expand({"shots":[PackedByteArray()]}),"reject truncated data")
 print("REPLICA failures=",failures)
 quit(1 if failures else 0)
