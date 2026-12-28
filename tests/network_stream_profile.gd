extends SceneTree
# Exercise either negotiated stream layout with deterministic drops between refreshes.
# This fixture counts compressed payload bytes (excludes FEC, UDP and ENet).
const Encoder=preload("res://scripts/network/snapshot_encoder.gd")
const Decoder=preload("res://scripts/network/snapshot_delta.gd")
const Interest=preload("res://scripts/network/battle_interest.gd")
const Codec=preload("res://scripts/network/battle_codec.gd")
const Replica=preload("res://scripts/network/replica_codec.gd")
const COUNT:=180
var failures:=0
var v4:bool="--v3" not in OS.get_cmdline_user_args()

func _initialize():call_deferred("run")

func transmit(link: Dictionary, frame: Dictionary, drop: bool) -> Dictionary:
 var encoder=link.encoder
 if not encoder.submit_stream(frame,link.ack,true,true,v4):
  failures+=1
  return {}
 WorkerThreadPool.wait_for_task_completion(encoder.task)
 encoder.task=-1
 var bytes:PackedByteArray=encoder.encoded_bytes
 link.bytes+=bytes.size()
 link.max=maxi(link.max,bytes.size())
 link.samples+=1
 var packet=Codec.unpack(bytes)
 if drop and not packet.has("retain"):
  link.dropped+=1
  return {}
 var state:Dictionary=link.decoder.receive_stream(packet,link.host)
 if state.is_empty() or state.seq!=frame.seq or (not link.host and not Replica.expand(state)):
  failures+=1
  return {}
 if link.host and (state.get("render_weapons") != frame.render_weapons or state.authority_state.actions != Codec.pool_salvos(frame).authority_state.actions):
  failures+=1
  push_error("Migration state mismatch at "+str(frame.seq))
 if packet.has("retain"): link.ack=frame.seq
 if packet.has("maps") and link.samples%10==3:
  for path in ["maps","set"]:
   for key in packet[path]:
    link.keys[key]=link.keys.get(key,0)+Codec.pack_bytes({"v":packet[path][key]}).size()
  if link.host:
   var subset:Dictionary={}
   var auth:Dictionary=packet.maps.get("authority_state",{}).get("maps",{})
   for k in auth:link.keys["auth/"+k]=link.keys.get("auth/"+k,0)+Codec.pack_bytes({"a":auth[k]}).size()
   var acts:Dictionary=auth.get("actions",{}).get("maps",{})
   for id in acts:
    for k in acts[id].set:
     if not subset.has(k):subset[k]=[]
     subset[k].append(acts[id].set[k])
   for k in subset:link.keys["act/"+k]=link.keys.get("act/"+k,0)+Codec.pack_bytes({"a":subset[k]}).size()
 return state

func stream(up: bool)->Dictionary:
 return {"encoder":Encoder.new(),"decoder":Decoder.new(),"ack":-1,"bytes":0,"max":0,"samples":0,"dropped":0,"host":up,"keys":{}}

func run():
 var session=root.get_node("Session")
 session.reset_formation()
 session.create_room()
 session.select_map("DENSE_FOREST")
 var per_side:=18 if "--18v18" in OS.get_cmdline_user_args() else 50
 session.room.team_size=per_side
 session.room.enemies=per_side
 seed(1818)
 var world=load("res://scripts/battle_world.gd").new()
 root.add_child(world)
 world.set_physics_process(false)
 world.projectile_system.rng.seed=1818
 world.part_debris.rng.seed=1818
 world.suspended=false
 var net=load("res://scripts/network/online_battle.gd").new()
 net.world=world
 net.phase="playing"
 var sub:=Interest.new()
 var up:=stream(true)
 var down:=stream(false)
 for actor in world.actors:
  var i:int=actor.spawn_index
  actor.position=Vector2(2650+750*actor.team+(i%5)*90-180,1400+floori(i/5.0)*150)
  actor.set_deployment_pending(false)
  actor.invulnerable=10000
 world.player.owner_peer=2
 var shot_count:=0
 var near:=0
 var short:=0
 var worst:=0.0
 var total_usec:=0
 for i in COUNT:
  for step in 3:
   await physics_frame
   world._physics_process(1.0/60.0)
  var start:=Time.get_ticks_usec()
  var snapshot:Dictionary=net.make_snapshot()
  total_usec+=Time.get_ticks_usec()-start
  shot_count+=snapshot.shots.size()
  var received:=transmit(up,snapshot,i%19==7)
  if received.is_empty():continue
  sub.groups.clear()
  sub.view(2,Rect2(world.player.position-Vector2(800,450),Vector2(1600,900)))
  var selected:=sub.select(received,2,i%20==0,true,v4)
  near+=selected.actors.size()
  var view:=transmit(down,selected,i%23==3)
  if not view.is_empty():
   for j in selected.shots.size():
    var packed=selected.shots[j]
    if packed is PackedByteArray and packed.size()==Replica.STRAIGHT_BYTES:
     short+=1
     var pos:Vector2=view.shots[j][2]
     var error:=INF
     for shot in received.shots:
      if shot[0]==view.shots[j][0] and shot[11]==view.shots[j][11]:
       error=minf(error,pos.distance_to(shot[2]))
     worst=maxf(worst,error)
 # An empty scene or a silently disabled encoder must not appear to save bytes.
 if world.actors.size()!=2*per_side or shot_count==0 or up.samples!=COUNT or down.samples!=COUNT-up.dropped or up.dropped==0 or down.dropped==0:
  push_error("Incomplete battle sample or loss simulation")
  failures+=1
 if worst>0.5 or (v4 and short==0) or (not v4 and short!=0):
  push_error("Unexpected straight projectile layout or position error")
  failures+=1
 print("Rebuilt straight shots=",short," max_error=",worst)
 for link in [up,down]:
  print("STREAM ","host" if link.host else "guest"," payload=",link.bytes," max=",link.max," samples=",link.samples," dropped=",link.dropped," sampled_fields=",JSON.stringify(link.keys))
  link.encoder.reset()
 print("V4 actors=" if v4 else "V3 actors=",world.actors.size()," shots=",shot_count," selected=",near," mean_snapshot_us=",total_usec/float(COUNT)," failures=",failures)
 net.free()
 world.queue_free()
 await process_frame
 quit(int(failures>0))
