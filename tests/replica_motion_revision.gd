extends SceneTree
var failures:=0
var checks:=0
func _initialize():call_deferred("run")

func check(ok:bool,title:String):
 checks+=1
 if not ok:
  failures+=1
  push_error(title)

func run():
 var online=load("res://scripts/network/online_battle.gd")
 var session=root.get_node("Session")
 var lobby=root.get_node("LobbyClient")
 var unit=session.default_config("RGM_79")
 var formation=[unit,unit,unit,unit]
 lobby.battle={"id":43,"authority":1,"members":[{"id":1,"team":0,"name":"host","formation":formation},{"id":2,"team":1,"name":"guest","formation":formation}],"room":{"map":"DENSE_FOREST","duration":180},"capacity":2,"seed":41}
 lobby.peer_id=2
 online.configure_session()
 var w=load("res://scripts/battle_world.gd").new()
 root.add_child(w)
 w.set_physics_process(false)
 w.set_process(false)
 var net=w.network
 net.set_physics_process(false)
 net.phase="loading"
 var late_loading=net.make_snapshot()
 net.receive({"type":"battle_go"})
 net.present(0.25)
 check(net.phase=="overview" and net.intro_age>=0.25,"reliable start animates before UDP")
 net.apply_snapshot(late_loading)
 check(net.phase=="overview" and net.intro_age>=0.25,"late loading sample cannot restart opening")
 net.present(7.0)
 check(net.phase=="overview" and net.intro_age==net.OVERVIEW_DURATION,"no local deployment without authority")
 net.intro_age=0.0
 net.phase="playing"
 w.suspended=false
 var peer=w.actors[0]
 w.player.position=Vector2(1050,1000)
 peer.position=Vector2(1000,1000)
 w.camera.position=w.player.position
 for a in w.actors:
  a.entry_remaining=0
  a.set_deployment_pending(false)
 net.interest_ids={peer.actor_id:true,w.player.actor_id:true}
 net.owners.initialized=true
 check(online.motion_hint(Vector2(800,0),Vector2(40,0),0.05)==Vector2(3,0),"speed limit")
 check(online.motion_hint(Vector2(160,0),Vector2(8,0),0.05)==Vector2(2,0),"12.5 ms lead")
 check(online.motion_hint(Vector2(160,0),Vector2(-8,0),0.05)==Vector2.ZERO,"reversal")
 check(online.motion_hint(Vector2(160,0),Vector2.ZERO,0.05)==Vector2.ZERO,"collision")
 for i in 4:
  peer.velocity=Vector2(200,0)
  peer.position=Vector2(1000+10*i,1000)
  w.elapsed=i*0.05
  var snap=net.make_snapshot()
  net.apply_snapshot(snap)
  net.present(0.05)
  check(peer.position.is_equal_approx(Vector2(1000+10*i,1000)),"replica simulation position")
  var correction:Vector2=peer.visual.replica_lead
  check(correction.is_equal_approx(Vector2(2.5,0) if i>0 else Vector2.ZERO),"visual anticipation after stable motion")
  check(peer.visual.combat_transform().origin.is_equal_approx(peer.global_position-Vector2(0,peer.elevation)),"shield and muzzle stay on the simulation pose")
  check(w.player.visual.replica_lead==Vector2.ZERO,"local player has no extra prediction")
 net.present(0.16)
 check(peer.visual.replica_lead==Vector2.ZERO,"prediction decays on stale state")
 check(peer.position.is_equal_approx(Vector2(1060,1000)),"existing extrapolation remains bounded")
 peer.stun_remaining=1.0
 check(not online.can_lead(peer),"stun cancels lead")
 peer.stun_remaining=0.0
 # A skipped sample during stable motion allows bounded presentation lead.
 var snap_after_loss=net.make_snapshot()
 snap_after_loss.seq+=1
 snap_after_loss.time=w.elapsed+0.10
 snap_after_loss.actors[0][1]=Vector2(1050,1000)
 net.apply_snapshot(snap_after_loss)
 net.present(0.05)
 check(net.jitter_margin>0 and peer.visual.replica_lead.x>2.5 and peer.visual.replica_lead.x<10,"adaptive lead across a dropped update")
 check(w.player.visual.replica_lead==Vector2.ZERO,"loss never advances the locally driven player")
 var stopped=net.make_snapshot()
 stopped.seq=snap_after_loss.seq+1
 stopped.time=w.elapsed+0.05
 stopped.actors[0][1]=Vector2(1050,1000)
 net.apply_snapshot(stopped)
 net.present(0.16)
 check(peer.visual.replica_lead.is_zero_approx() and peer.position.is_equal_approx(Vector2(1050,1000)),"no coasting through a blocked sample")
 peer.entry_remaining=1.0
 check(not online.can_lead(peer),"no prediction during entry")
 peer.entry_remaining=0.0
 peer.abilities.evasion=0.12
 check(not online.can_lead(peer),"no prediction during roll")
 peer.abilities.evasion=0.0
 var fixed:=replay(net,peer,false)
 var adaptive:=replay(net,peer,true)
 print("MOTION REPLAY fixed=",JSON.stringify(fixed)," adaptive=",JSON.stringify(adaptive))
 check(adaptive.mae<fixed.mae,"adaptive lead lowers mean position error in this trace")
 peer.visual.replica_lead=Vector2(1,0)
 peer.visual.position=Vector2(1,-peer.elevation)
 net._enable_authority()
 check(peer.visual.position==Vector2(0,-peer.elevation) and peer.visual.replica_lead==Vector2.ZERO,"takeover restores simulation pose")
 w.queue_free()
 lobby.battle={}
 await process_frame
 print("REPLICA MOTION ",checks," checks, ",failures," failures")
 quit(int(failures>0))

# A 60 Hz replay of a 20 Hz sender. Turn immediately, brake on return, wait,
# then repeat. Vary the path delay between four and eight ticks, drop every
# thirteenth message and let the normal sequence check reject late arrivals.
func sample_path(tick:int)->Vector2:
 var phase:=tick%210
 return Vector2(900+clampi(mini(phase,180-phase),0,90)*200.0/60.0,1000)

func replay(net,peer,adaptive:bool)->Dictionary:
 var body=net.world.player
 var baseline:Dictionary=net.make_snapshot()
 var velocity:int=net.ACTOR_FIELDS.find("velocity")
 var due:={}
 net.targets.clear()
 net.received_sequence=-1
 net.jitter_margin=0.0
 net.last_sample_time=0.0
 net.target_age=0.0
 net.blend_time=0.05
 var errors:=[]
 var total:=0.0
 var drift:=0.0
 var settled:=0.0
 var reordered:=0
 var dropped:=0
 for tick in 840:
  var predicted:=Vector2(1050,1000+tick%100)
  body.position=predicted
  if tick%3==0:
   var index:=tick/3
   if index%13==7:
    dropped+=1
   else:
    var at:int=tick+[6,5,8,4,5,7,8,6,4][index%9]
    if not due.has(at):due[at]=[]
    due[at].append(tick)
  for sent in due.get(tick,[]):
   var frame:Dictionary=baseline.duplicate(true)
   frame.seq=1+int(sent/3)
   frame.time=sent/60.0
   var row:Array=frame.actors[peer.actor_id]
   row[1]=sample_path(sent)
   row[3][velocity]=Vector2(200 if sent%210<90 else -200 if sent%210<180 else 0,0)
   if net.received_sequence>=frame.seq:
    reordered+=1
    var before:int=net.received_sequence
    net.apply_snapshot(frame)
    check(net.received_sequence==before,"out-of-order packet discarded")
    continue
   net.apply_snapshot(frame)
   # Compare the two leads through the very same interpolation path.
   var sample:Dictionary=net.targets[peer.actor_id]
   if not adaptive and not sample.lead.is_zero_approx():
    sample.lead=net.motion_hint(peer.velocity,peer.velocity*0.05,0.05,0.0)
  net.present(1.0/60)
  drift=maxf(drift,body.position.distance_to(predicted)+body.visual.replica_lead.length())
  if tick<60:continue
  var error:=sample_path(tick).distance_to(peer.position+peer.visual.replica_lead)
  errors.append(error)
  total+=error
  if tick%210>=200:settled=maxf(settled,error)
 errors.sort()
 check(reordered>0 and dropped>0,"loss and reordering exercised")
 check(drift<0.01,"a stale pose never rewinds local movement")
 check(settled<0.01,"remote model settles after braking")
 return {"mae":total/errors.size(),"p95":errors[floori(errors.size()*0.95)],"max":errors.back(),"local":drift,"settled":settled,"drops":dropped,"reordered":reordered}
