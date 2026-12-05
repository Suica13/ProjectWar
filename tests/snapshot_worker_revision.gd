extends SceneTree
func _initialize():call_deferred("run")
func run():
 create_timer(20).timeout.connect(func():quit(2))
 var s=root.get_node("Session");s.reset_formation();s.create_room();s.room.team_size=3;s.room.enemies=3
 var w=load("res://scripts/battle_world.gd").new();root.add_child(w);w.set_physics_process(false)
 var n=load("res://scripts/network/online_battle.gd").new();n.world=w;n.phase="playing"
 n.slot_ready={11:[0,1,2,3]};n.selections={11:{"slot":0,"base":0}}
 n.owners.seen_events={0:1}
 w.actors[0].arsenal.jobs=[{"remaining":0.2,"slot":0,"payload":{"id":"guided","guidance_target":w.actors[1],"damageComponents":{"shell":123}}}]
 w.actors[0].arsenal.melee_payload={"inactive_attack":true}
 var state:Dictionary=n.make_snapshot();var frozen:Dictionary=state.duplicate(true)
 var active_only:bool=state.authority_state.actions[0].payload.is_empty() and state.authority_state.actions[0].jobs[0].guidance_id==1
 w.actors[0].arsenal.jobs[0].payload.damageComponents.shell=987
 var encoder=load("res://scripts/network/snapshot_encoder.gd").new();encoder.submit(state,true,true)
 for a in w.actors:
  a.position+=Vector2(30,20);a.config.transformed=true;a.ammo[0]-=1;a.arsenal.reserves[0]-=1
  a.arsenal.heats[0]=80;a.turret_angles.extra=40;a.broken_parts.test=true
 for formation in w.ai_formations.values():formation.ready[0]=44;formation.active=2
 w.gauge[0]-=100;w.control_points[0].owner=1;w.match_stats[0]={"kills":2};n.owners.seen_events[0]=77
 n.slot_ready[11][0]=90;n.selections[11].slot=3;n.events.append(["event",0,"stun",{}])
 var unchanged:bool=state==frozen and active_only
 while encoder.busy():
  var encoded:String=encoder.poll()
  if not encoded.is_empty():
   var decoded=load("res://scripts/network/battle_codec.gd").unpack(encoded)
   unchanged=unchanged and decoded.full==frozen
  await process_frame
 print("SNAPSHOT WORKER immutable=",unchanged)
 encoder.reset();n.free();w.queue_free();await process_frame;quit(0 if unchanged else 1)
