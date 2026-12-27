extends SceneTree
const OwnerDelta = preload("res://scripts/network/owner_delta.gd")
const Codec = preload("res://scripts/network/battle_codec.gd")
var failures := 0
func check(ok: bool, label: String):
 if not ok:
  failures += 1
  if failures < 6: push_error(label)

func _initialize():call_deferred("run")

func run():
 var c=root.get_node("LobbyClient")
 var session=root.get_node("Session")
 var cfg=session.default_config("RGM_79","machine_gun")
 var formation=[cfg,cfg,cfg,cfg]
 c.battle={"id":67,"authority":1,"members":[{"id":1,"team":0,"name":"Host","formation":formation},{"id":2,"team":1,"name":"Owner","formation":formation}],"room":{"map":"DENSE_FOREST","duration":180},"capacity":2,"seed":1}
 c.peer_id=2
 load("res://scripts/network/online_battle.gd").configure_session()
 var guest=load("res://scripts/battle_world.gd").new()
 root.add_child(guest)
 guest.set_physics_process(false)
 guest.set_process(false)
 var net=guest.network
 net.set_physics_process(false)
 net.phase="playing"
 net.owners.initialized=true
 var a=guest.player
 a.set_deployment_pending(false)
 a.entry_remaining=0
 var slot:int=a.model.main_slots[1]
 a.slot=slot
 var shot:Dictionary=a.weapon_data(slot).duplicate()
 shot.runtime_slot=slot
 shot.guidance_target=null
 var view:=Rect2(500,500,1600,900)
 var legacy:=OwnerDelta.new()
 var receiver:=OwnerDelta.new()
 var report:={}
 for mode in ["idle","boost","fire"]:
  var old:=0
  var now:=0
  for i in 120:
   var trigger:bool=mode=="fire" and i%3==0
   var moving:bool=mode!="idle"
   var cmd:={"move":Vector2.RIGHT if moving else Vector2.ZERO,"aim":Vector2.RIGHT,"target":a.position+Vector2(690,0),"aim_zoom":0.8,"scoped":false,"fire":trigger,"boost":moving,"guard":false,"secondary":false,"system":false,"flight":false,"transform":false}
   a.order_move=cmd.move
   a.order_target=cmd.target
   a.boosting=moving
   a.velocity=cmd.move*180
   a.visual.advance_animation(0.05)
   a.position+=a.velocity*0.05
   a.boost_heat+=0.5 if moving else 0.0
   a.order_fire=trigger
   net.sequence+=1
   net.compact_inputs=false
   if trigger:net.owners.outbox=[[net.sequence,["shot",a.position,a.order_aim,net.owners.shot_payload(a,shot),-1]]]
   var state=net.owners.capture(a)
   var baseline={"seq":net.sequence,"command":cmd,"view":view,"owner_delta":legacy.encode(state,net.sequence,net.sequence%10==0)}
   old+=9+Codec.pack_bytes(baseline).size()
   net.compact_inputs=true
   if trigger:
    var ref=net.owners.shot_payload(a,shot)
    check(ref is Array,"ordinary bullet referenced")
    var resolved:Dictionary=net.owners.resolve_shot(a,ref,net.sequence)
    check(resolved.projectile==shot.projectile and resolved.owner_event==net.sequence and resolved.tuning==shot.tuning,"slot payload roundtrip")
    net.owners.outbox=[[net.sequence,["shot",a.position,a.order_aim,ref,-1]]]
   var packet=net.input_packet(cmd,view)
   var bytes:=Codec.pack_bytes(packet)
   now+=9+bytes.size()
   var received:=Codec.unpack(bytes)
   var decoded:=receiver.decode(received.owner_delta)
   check(decoded==net.owners.capture(a),mode+" tick "+str(i))
   if decoded.has("motion"):decoded.motion[6][slot]=-99
   net.owners.outbox.clear()
   if i==27:
    var bad:Dictionary=received.owner_delta.duplicate(true)
    bad.input_v1[1]=-2
    check(receiver.decode(bad).is_empty(),"reject malformed base")
  report[mode]={"legacy":old,"compact":now,"saved_percent":snappedf(100.0*(old-now)/old,0.1)}
  check(now<old,"wire bytes decrease")
 for command in [{"pilot":"exit"},{"return_destination":"HQ"},{"interact":true},{"support_point":Vector2.ONE},{"build_kind":"radar","build_point":Vector2(1400,1100)}]:
  net.sequence+=1
  check(net.input_packet(command,view).command==command,"preserve host command")
 net.owner_encoder.reset()
 net.sequence=301
 a.velocity=Vector2.ZERO
 a.visual.attack_clip=""
 a.visual.state_clip=""
 check(net.input_packet({},view,true).has("view"),"reconnect view sent")
 net.sequence+=1
 a.visual.clock+=0.05
 a.motor.boost_age+=0.05
 check(net.input_packet({},view,true).is_empty(),"clock-only sample can wait one tick")
 check(not net.input_packet({},view,false).has("view"),"heartbeat omits unchanged camera")
 net.sequence+=1
 check(net.input_packet({"interact":true},view,true).has("owner_delta"),"no delay to repair or interact")
 net.sequence+=1
 a.velocity=Vector2(160,0)
 check(net.input_packet({},view,true).has("owner_delta"),"no delay to movement")
 net.sequence+=1
 var pan:=Rect2(view.position+Vector2(17,0),view.size)
 check(net.input_packet({},pan,true).has("view"),"relay gets panning updates")
 net.input_clock=0
 net.owners.queue(["fx","evasion",{}])
 check(net.input_clock>=0.05,"flush evasion with next simulation step")
 net.owners.outbox.clear()
 shot.tuning=shot.tuning.duplicate()
 shot.tuning.speed*=1.5
 check(net.owners.shot_payload(a,shot) is Dictionary,"modified shot uses full fallback")
 check(net.owners.resolve_shot(a,[slot,"wrong",0],10).is_empty(),"mismatched slot")
 net.compact_inputs=false
 check(not net.input_packet({},view).owner_delta.has("input_v1"),"legacy fallback")
 guest.queue_free()
 c.battle={}
 await process_frame
 print("INPUT ",JSON.stringify(report)," failures=",failures)
 quit(int(failures>0))
