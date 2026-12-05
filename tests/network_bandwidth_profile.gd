extends SceneTree
const Delta=preload("res://scripts/network/snapshot_delta.gd")
const Interest=preload("res://scripts/network/battle_interest.gd")
const Codec=preload("res://scripts/network/battle_codec.gd")
func _initialize():call_deferred("run")
func run():
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=50;session.room.enemies=50
 var world=load("res://scripts/battle_world.gd").new();root.add_child(world)
 world.suspended=false
 for actor in world.actors:actor.position=actor.initial_position;actor.set_deployment_pending(false)
 var net=load("res://scripts/network/online_battle.gd").new();net.world=world;net.phase="playing"
 world.player.owner_peer=11
 var delta=Delta.new();var peer_delta=Delta.new();var interest=Interest.new()
 var full_bytes:=0;var delta_bytes:=0;var interest_bytes:=0;var total_usec:=0;var counts:=0;var near:=0
 for tick in range(120):
  for f in range(6):await physics_frame
  var start:=Time.get_ticks_usec()
  var snapshot:Dictionary=net.make_snapshot()
  full_bytes+=Codec.pack(snapshot).length()
  delta_bytes+=Codec.pack(delta.encode(snapshot,tick%20==0)).length()
  interest.groups.clear();interest.view(11,Rect2(world.player.position-Vector2(1000,600),Vector2(2000,1200)))
  var selected:Dictionary=interest.select(snapshot,11,tick%10==0)
  near+=selected.actors.size();interest_bytes+=Codec.pack(peer_delta.encode(selected,tick%20==0)).length()
  counts+=1;total_usec+=Time.get_ticks_usec()-start
 var report={"actors":world.actors.size(),"samples":counts,"full_bytes_per_snapshot":full_bytes/counts,"uplink_delta_bytes_per_snapshot":delta_bytes/counts,"peer_interest_delta_bytes_per_snapshot":interest_bytes/counts,"selected_actors_mean":float(near)/counts,"benchmark_work_ms":total_usec/float(counts)/1000}
 print("BANDWIDTH ",JSON.stringify(report))
 FileAccess.open("res://Tester/network-bandwidth.json",FileAccess.WRITE).store_string(JSON.stringify(report,"  "))
 net.free();world.queue_free();await process_frame;quit()
