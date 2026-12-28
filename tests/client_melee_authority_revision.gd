extends SceneTree
var failures:=0
var host
var guest
var lobby
var session
var codec=preload("res://scripts/network/battle_codec.gd")
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
 print("PASS: " if ok else "FAIL: ",label)
 if not ok:failures+=1
func reset_pair():
 for w in [host,guest]:
  w.melee_system.clashes.clear();w.network.melee.pending.clear();w.network.melee.presses.clear()
  for a in w.actors:
   a.configure(session.default_config("RGM_79"));a.set_deployment_pending(false)
   a.entry_remaining=0;a.invulnerable=0;a.shield_hp=0
   a.position=Vector2(1000 if a.actor_id==1 else 1060,1000)
   a.facing=0 if a.actor_id==1 else PI
   a.slot=0;a.arsenal.switch_remaining=0
  w.spatial.rebuild(w.actors)
 guest.network.owners.outbox.clear()
 guest.network.owners.initialized=true;guest.network.interest_ids={0:true,1:true}
 lobby.peer_id=2
func deliver():
 var sender=preload("res://scripts/network/owner_delta.gd").new()
 var receiver=preload("res://scripts/network/owner_delta.gd").new()
 var state=receiver.decode(codec.unpack(codec.pack(sender.encode(guest.network.owners.capture(guest.player),1,true))))
 lobby.peer_id=1;host.network.owners.accept(host.actors[1],state);lobby.peer_id=2
func snapshot():
 lobby.peer_id=1;var packet=codec.unpack(codec.pack(host.network.make_snapshot()))
 lobby.peer_id=2;guest.network.apply_snapshot(packet)
func arm(a):
 a.invulnerable=0;a.stun_remaining=0;a.arsenal.weapon_ready[0]=0;a.arsenal.trigger(0);a.arsenal.combo_age=.25
func run():
 lobby=root.get_node("LobbyClient");session=root.get_node("Session")
 var c=session.default_config("RGM_79");var formation=[c,c,c,c]
 lobby.battle={"id":902,"authority":1,"members":[{"id":1,"team":0,"name":"Host","formation":formation},{"id":2,"team":1,"name":"Guest","formation":formation}],"room":{"map":"DENSE_FOREST","duration":180},"capacity":2,"seed":1}
 lobby.peer_id=1;load("res://scripts/network/online_battle.gd").configure_session()
 host=load("res://scripts/battle_world.gd").new();root.add_child(host)
 lobby.peer_id=2;load("res://scripts/network/online_battle.gd").configure_session()
 # Keep the two copies of the map from blocking each other's melee rays.
 var client_view=SubViewport.new()
 client_view.world_2d=World2D.new()
 root.add_child(client_view)
 guest=load("res://scripts/battle_world.gd").new();client_view.add_child(guest)
 for w in [host,guest]:w.set_physics_process(false);w.set_process(false);w.network.set_physics_process(false);w.network.phase="playing";w.suspended=false
 reset_pair()
 var a=guest.player;var b=guest.actors[0];var ra=host.actors[1];var rb=host.actors[0]
 arm(a)
 var payload:Dictionary=a.arsenal.melee_payload
 guest._fire(a,a.position,Vector2.RIGHT,payload)
 check(guest.network.owners.outbox.any(func(e):return e[1][0]=="melee_hit"),"local melee reports visible contact before any network response")
 rb.position+=Vector2(1000,0);var before:float=rb.hp
 deliver()
 check(rb.hp<before,"delayed melee contact still hits target that moved on authority")
 var after:float=rb.hp
 guest._fire(a,a.position,Vector2.RIGHT,payload);deliver()
 check(rb.hp==after,"same swing cannot damage target twice")
 reset_pair();arm(a)
 b.elevation=30
 guest._fire(a,a.position,Vector2.RIGHT,a.arsenal.melee_payload)
 check(not guest.network.owners.outbox.any(func(e):return e[1][0]=="melee_hit"),"guest skips air-ground hit prediction")
 b.elevation=1
 guest._fire(a,a.position,Vector2.RIGHT,a.arsenal.melee_payload)
 guest.network.melee.report_pair("tackle_hit",a,b)
 rb.elevation=30
 var airborne_hp:float=rb.hp
 deliver()
 check(rb.hp==airborne_hp and rb.knockback.is_zero_approx(),"authority rejects cross-height melee and tackle after takeoff")
 reset_pair()
 b.hp=0;rb.hp=0;b.exploded=false;rb.exploded=false
 guest.spatial.rebuild(guest.actors)
 guest.melee_system.try_tackle(a)
 guest.melee_system.step_tackles(a)
 deliver()
 check(rb.hp<0,"guest tackle damages wreck on authority")
 reset_pair()
 var hit_hq:=false
 for id in guest.city.buildings:
  var building=guest.city.buildings[id]
  if not building.headquarters or building.owner==a.team:continue
  a.position=Vector2(building.wall.position.x-32,building.wall.get_center().y)
  ra.position=a.position
  var hp_before=host.city.buildings[id].hp
  guest.spatial.rebuild(guest.actors)
  guest.melee_system.try_tackle(a)
  guest.melee_system.step_tackles(a)
  deliver()
  hit_hq=host.city.buildings[id].hp<hp_before
  break
 check(hit_hq,"guest tackle damages enemy HQ on authority")
 # Fortress wall IDs include punctuation and digits and must survive the wire unchanged.
 reset_pair()
 var hit_wall:=false
 for id in guest.city.buildings:
  var wall=guest.city.buildings[id]
  if wall.get("kind","")!="wall1v" or wall.owner!=a.team:continue
  a.position=wall.wall.get_center()-Vector2(65,0)
  ra.position=a.position
  guest.spatial.rebuild(guest.actors)
  arm(a)
  guest._fire(a,a.position,Vector2.RIGHT,a.arsenal.melee_payload)
  var wall_before:float=host.city.buildings[id].hp
  deliver()
  hit_wall=host.city.buildings[id].hp<wall_before
  break
 check(hit_wall,"guest melee damages its team's exact fortress wall on authority")
 # Two opposing owners can submit contact; the first encounter wins arbitration.
 reset_pair();arm(a);arm(b)
 check(guest.melee_system.try_clash(a,b),"clash engages immediately on owner")
 var position:Vector2=a.position;var facing:float=a.facing
 var rival_anchor:Vector2=b.position
 b.visual.replica_lead=Vector2(-21,4)
 snapshot()
 check(not a.clash.is_empty() and a.position.distance_to(position)<.01,"unacknowledged clash survives older authoritative snapshot")
 guest.network.present(.05)
 check(b.position.distance_to(rival_anchor)<.01 and b.visual.replica_lead.is_zero_approx() and absf(a.position.distance_to(b.position)-88.0)<.01,"stale replica motion cannot slide a clash opponent out of contact")
 check(absf(angle_difference(a.visual.rotation,facing))<.001 and a.visual.weapon_slot==int(a.clash.slot),"presentation preserves clash facing and melee weapon slot")
 rb.position+=Vector2(900,0);rb.arsenal.combo=-1
 deliver()
 check(not ra.clash.is_empty() and ra.position.distance_to(position)<.01,"authority accepts observed clash without rechecking stale swing window")
 snapshot()
 # Three presses all happen between two owner-state packets.
 for i in range(3):
  a.order_fire=false;guest.melee_system.step_client(.1)
  a.order_fire=true;guest.melee_system.step_client(.1)
 check(int(a.clash.accepted)==3,"local clash progress responds immediately to each press")
 deliver()
 check(int(ra.clash.accepted)==3 and is_equal_approx(float(ra.clash.record.progress),float(a.clash.record.progress)),"batched clash clicks survive network sampling without loss")
 snapshot()
 var held_count:int=a.clash.accepted
 guest.melee_system.step_client(.1)
 check(int(a.clash.accepted)==held_count,"acknowledged snapshot cannot turn held fire into another clash press")
 var progress:float=ra.clash.record.progress;deliver()
 check(is_equal_approx(float(ra.clash.record.progress),progress),"duplicate press reports do not add progress")
 # Turn the aim away while sending owner state; the clash still owns facing.
 a.facing=2.0;deliver();host.melee_system.hold(ra)
 check(absf(angle_difference(ra.facing,float(ra.clash.facing)))<.001,"incoming movement cannot rotate a locked clash")
 for i in range(5):
  if a.clash.is_empty():break
  a.order_fire=false;guest.melee_system.step_client(.1)
  a.order_fire=true;guest.melee_system.step_client(.1)
 check(a.clash.is_empty() and not a.arsenal.special_stage.is_empty(),"winning owner starts finisher immediately")
 deliver()
 check(ra.clash.is_empty() and not ra.arsenal.special_stage.is_empty(),"authority resolves the same finisher from discrete presses")
 snapshot()
 for i in 120:a.arsenal.step(1.0/60)
 lobby.peer_id=1
 for i in 120:host.network.owners.step_remote(ra,1.0/60)
 snapshot()
 check(not a.arsenal.action_locked() and not ra.arsenal.action_locked(),"both peers unlock after the confirmed finisher")
 # The remote player crosses the threshold just before learning about two opposing taps.
 reset_pair()
 lobby.peer_id=1;host.melee_system.start_clash(ra,rb,0,0);snapshot()
 var interest=preload("res://scripts/network/battle_interest.gd").new()
 interest.view(2,Rect2(8000,8000,640,360))
 var remote_view:Dictionary=interest.select(host.network.make_snapshot(),2,false,true)
 check(remote_view.actors.size()==2 and remote_view.interest.has(rb.actor_id),"off-screen camera keeps both clash participants in the guest stream")
 host.melee_system.accept_press(rb,2,1.0)
 for i in 10:
  if a.clash.is_empty():break
  a.order_fire=false;guest.melee_system.step_client(.1)
  a.order_fire=true;guest.melee_system.step_client(.1)
 check(a.clash.is_empty() and not a.arsenal.special_stage.is_empty(),"guest predicts victory before opposing taps arrive")
 before=rb.hp
 guest.network.melee.hit(a,b,a.arsenal.melee_payload,b.position)
 deliver()
 check(rb.hp==before,"a predicted finisher cannot damage a still-contesting opponent")
 check(not ra.clash.is_empty() and ra.arsenal.special_stage.is_empty(),"unconfirmed victory cannot leave a finisher in the locked authority state")
 snapshot()
 check(not a.clash.is_empty() and a.arsenal.special_stage.is_empty(),"guest resumes contested clash with no stale finisher")
 for i in 4:
  if a.clash.is_empty():break
  a.order_fire=false;guest.melee_system.step_client(.1)
  a.order_fire=true;guest.melee_system.step_client(.1)
 deliver();snapshot()
 check(ra.clash.is_empty() and ra.arsenal.melee_active() and a.arsenal.melee_active(),"continued taps can still trigger the confirmed finisher")
 # No further guest messages arrive until after the hit window.
 lobby.peer_id=1
 for i in 48:host.network.owners.step_remote(ra,1.0/60)
 check(rb.hp<before,"confirmed finisher hits even with a stalled guest")
 var confirmed_hp:float=rb.hp
 lobby.peer_id=2
 guest.network.melee.hit(a,b,a.arsenal.melee_payload,b.position)
 deliver()
 check(ra.arsenal.combo_age>.7,"a stale guest frame cannot rewind the attack")
 lobby.peer_id=1
 for i in 72:host.network.owners.step_remote(ra,1.0/60)
 lobby.peer_id=2;deliver()
 check(not ra.arsenal.action_locked(),"a delayed final frame cannot restart the completed attack")
 snapshot()
 check(rb.hp==confirmed_hp and not ra.arsenal.action_locked() and not a.arsenal.action_locked(),"one hit and both peers unlocked after guest suspension")
 # Losing a participant to a life reset must not immobilize the survivor forever.
 reset_pair()
 host.melee_system.start_clash(ra,rb,0,0)
 rb.clash.clear();host.melee_system.step(.1)
 check(ra.clash.is_empty() and not ra.arsenal.action_locked() and host.melee_system.clashes.is_empty(),"lost participant releases the remaining player")
 reset_pair();arm(b)
 a.boost_heat=5
 check(guest.melee_system.try_tackle(a) and a.boost_heat==130 and not a.boost_exhausted,"local tackle spends 125 points")
 guest.melee_system.step_client(.016)
 check(a.tackle_remaining==0 and not a.arsenal.special_stage.is_empty() and b.stun_remaining>0,"local tackle counter starts immediately with aligned target")
 var counter_pos:Vector2=a.position
 snapshot()
 check(not a.arsenal.special_stage.is_empty() and a.position.distance_to(counter_pos)<.01,"stale snapshot does not cancel predicted tackle counter")
 rb.arsenal.combo=-1;rb.position+=Vector2(1000,0)
 deliver()
 check(ra.boost_heat==130 and not ra.boost_exhausted,"host accepts the owner's tackle cost exactly once")
 check(not ra.arsenal.special_stage.is_empty() and rb.stun_remaining>0,"delayed tackle counter remains valid after remote attack window ends")
 check(ra.position.distance_to(rb.position)<60 and absf(angle_difference(ra.facing,ra.position.angle_to_point(rb.position)))<.001,"counter aligns both position and facing")
 snapshot()
 # A finisher retains one attack id across all of its collision ticks.
 var finisher:Dictionary=a.arsenal.melee_payload
 var life_before:float=rb.hp
 guest._fire(a,a.position,Vector2.from_angle(a.facing),finisher);deliver()
 var life_after:float=rb.hp
 check(life_after<life_before,"owner counter finisher applies damage after delayed acknowledgement")
 guest._fire(a,a.position,Vector2.from_angle(a.facing),finisher);deliver()
 check(rb.hp==life_after,"counter finisher cannot apply duplicate damage")
 # Targets from a prior deployment must never damage a new life.
 reset_pair();arm(a);guest._fire(a,a.position,Vector2.RIGHT,a.arsenal.melee_payload)
 host.network.owners.spawned(rb);before=rb.hp;deliver()
 check(rb.hp==before,"old-life melee report cannot hit a redeployed target")
 reset_pair()
 for actor in [a,ra]:
  actor.configure({"unit":"RX_78NT_1","kit":"beam_rifle","shield":true})
  actor.set_deployment_pending(false);actor.entry_remaining=0;actor.invulnerable=0
 host.network.owners.spawned(ra)
 snapshot()
 a.order_secondary=true
 for tick in 12:a.arsenal.step(1.0/60)
 check(a.arsenal.wrist_active and not a.arsenal.jobs.is_empty(),"guest wrist burst starts")
 a.boosting=true;a.facing=2.4;ra.facing=0
 ra.parts.break_part(ra,"leftArm")
 snapshot()
 check(a.broken_parts.has("leftArm") and a.arsenal.jobs.is_empty() and not a.arsenal.wrist_active,"arm loss cancels guest burst after motion reconciliation")
 check(is_equal_approx(a.facing,2.4),"damage revision does not snap local boost heading")
 host.queue_free();guest.queue_free();lobby.battle={};await process_frame
 print("CLIENT MELEE AUTHORITY failures=",failures);quit(failures)
