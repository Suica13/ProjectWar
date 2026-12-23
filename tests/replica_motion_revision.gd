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
 peer.entry_remaining=1.0
 check(not online.can_lead(peer),"no prediction during entry")
 peer.entry_remaining=0.0
 peer.abilities.evasion=0.12
 check(not online.can_lead(peer),"no prediction during roll")
 peer.abilities.evasion=0.0
 peer.visual.replica_lead=Vector2(1,0)
 peer.visual.position=Vector2(1,-peer.elevation)
 net._enable_authority()
 check(peer.visual.position==Vector2(0,-peer.elevation) and peer.visual.replica_lead==Vector2.ZERO,"takeover restores simulation pose")
 w.queue_free()
 lobby.battle={}
 await process_frame
 print("REPLICA MOTION ",checks," checks, ",failures," failures")
 quit(int(failures>0))
