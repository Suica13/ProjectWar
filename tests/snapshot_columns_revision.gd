extends SceneTree
const Resources = preload("res://scripts/network/snapshot_resources.gd")
const Columns = preload("res://scripts/network/snapshot_columns.gd")
const View = preload("res://scripts/network/replica_codec.gd")
const Codec = preload("res://scripts/network/battle_codec.gd")
var failures := 0
var checks := 0
func check(ok:bool,label:String):
 checks+=1
 if not ok:
  push_error(label)
  failures+=1

func _initialize():
 var resources:=Resources.new()
 var gun:={"id":"gun","projectile":{"speed":2000},"tuning":{"heat":15},"runtime_slot":1,"wrist_barrel":0}
 var queued:=gun.duplicate(true)
 queued.erase("wrist_barrel")
 queued.runtime_slot=2
 var base:={"seq":16,"render_weapons":{50:gun},"authority_state":{"salvos":{}}}
 var clean:=base.duplicate(true)
 resources.remember(base,-1,true)
 var acts:={}
 for i in 20:
  acts[i]={"set":{"motor":[0.15*i,true,0.0],"jobs":[{"remaining":i/10.0,"payload":11}]},"remove":[],"maps":{}}
 acts[4].set.erase("motor")
 acts[6].set.unfamiliar={"x":4}
 var original:={"base":16,"seq":27,"maps":{"authority_state":{"maps":{"actions":{"maps":acts},"salvos":{"set":{11:queued}}}}}}
 var packet:Dictionary=original.duplicate(true)
 Columns.pack(packet)
 check(packet.has("a4") and packet.maps.authority_state.maps.actions.maps.size()==1,"mixed sparse columns")
 check(resources.references(packet,true,true,true) and packet.maps.authority_state.maps.salvos.set[11] is Array,"reference acknowledged definition")
 var received:=Codec.unpack(Codec.pack_bytes(packet,true))
 check(Columns.unpack(received) and resources.references(received,false,true) and received==original,"lossless migration data")
 check(base==clean,"unchanged baseline")
 var unknown:=packet.duplicate(true)
 unknown.maps.authority_state.maps.salvos.set[11][1]=51
 check(not resources.references(unknown,false,true),"unknown key rejected")
 var corrupt:=packet.duplicate(true)
 corrupt.a4[2][0].pop_back()
 check(not Columns.unpack(corrupt),"truncated column rejected")
 corrupt=packet.duplicate(true)
 corrupt.a4[0][1]=corrupt.a4[0][0]
 check(not Columns.unpack(corrupt),"duplicate actor rejected")
 packet=original.duplicate(true)
 check(resources.references(packet,true,true) and packet==original,"legacy fallback")
 var family:=Resources.new()
 var sibling:=gun.duplicate(true)
 sibling.category="rifle"
 family.remember({"seq":1,"render_weapons":{5:sibling}},-1,true)
 var alternate:=sibling.duplicate(true)
 alternate.id="second"
 alternate.damage=3210
 alternate.erase("runtime_slot")
 var patch:={"base":1,"maps":{"render_weapons":{"set":{6:alternate}}}}
 check(family.references(patch,true,true,true) and patch.maps.render_weapons.set[6] is Array,"related weapon uses confirmed template")
 check(family.references(patch,false,true) and patch.maps.render_weapons.set[6]==alternate and sibling.id=="gun","retains distinct identity and stats")
 var extra:={"hp":0.0,"start":Vector2(100,99.1),"initial_elevation":1.0,"bomb_height":0.0,"target":-1,"remaining":490.0,"owner_event":-1}
 var shot:=[3,"gun",Vector2(300,99.1),Vector2.RIGHT,2000.0,0.1,0.4,1.0,false,Vector2.ZERO,1.0,50,extra]
 var brief=View.shot(shot,gun,true)
 check(brief is PackedByteArray and brief.size()==View.STRAIGHT_BYTES,"remote straight shot")
 var view:={"shots":[brief],"render_weapons":{50:gun}}
 check(View.expand(view) and view.shots[0][2].distance_to(shot[2])<0.5,"deterministic local position")
 shot[2].y+=2
 check(View.shot(shot,gun,true).size()==View.SHOT_BYTES,"deflected trajectory keeps center")
 var tint:=Color("f06ab3")
 extra.bolt_origin=Vector2(101,103)
 extra.bolt_tint=tint
 extra.bolt_heavy=true
 view.shots=[View.shot(shot,gun,true)]
 check(View.expand(view) and view.shots[0][12].bolt_heavy and view.shots[0][12].bolt_origin==extra.bolt_origin and view.shots[0][12].bolt_tint.is_equal_approx(tint),"beam flash tint and offset")
 check(View.shot(shot,gun) is Array,"legacy beam")
 extra.target=1
 check(View.shot(shot,gun,true) is Array,"guided shots retain full records")
 print("WIRE checks=",checks," failures=",failures)
 quit(int(failures>0))
