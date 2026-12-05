extends SceneTree
const Encoder=preload("res://scripts/network/snapshot_encoder.gd")
const Interest=preload("res://scripts/network/battle_interest.gd")
func _initialize():call_deferred("run")
func run():
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=50;session.room.enemies=50
 root.get_node("LobbyClient").worker_ticket="benchmark"
 var world=load("res://scripts/battle_world.gd").new();root.add_child(world);world.suspended=false
 for actor in world.actors:actor.position=actor.initial_position;actor.set_deployment_pending(false)
 var net=load("res://scripts/network/online_battle.gd").new();net.world=world;net.phase="playing"
 var interest=Interest.new();var encoders:Array=[]
 for i in range(36):
  encoders.append(Encoder.new());interest.view(i+1,Rect2(world.actors[i].position-Vector2(960,540),Vector2(1920,1080)))
 var prepared:=0;var delivered:=0;var skipped:=0;var bytes:=0;var ticks:=0;var main_times:Array=[];var encode_times:Array=[]
 var source_times:Array=[];var route_times:Array=[]
 var started:=Time.get_ticks_msec()
 while Time.get_ticks_msec()-started<20000:
  await physics_frame
  for encoder in encoders:
   var packet:String=encoder.poll()
   if not packet.is_empty():delivered+=1;bytes+=packet.length();encode_times.append(encoder.encode_usec/1000.0)
  ticks+=1
  if ticks%6!=0:continue
  var begin:=Time.get_ticks_usec();var snapshot:Dictionary=net.make_snapshot();source_times.append((Time.get_ticks_usec()-begin)/1000.0);var routed:=Time.get_ticks_usec();interest.groups.clear();prepared+=1
  for i in range(encoders.size()):
   if encoders[i].busy():skipped+=1;continue
   encoders[i].submit(interest.select(snapshot,i+1,prepared%10==0),prepared%20==0,true)
  route_times.append((Time.get_ticks_usec()-routed)/1000.0)
  main_times.append((Time.get_ticks_usec()-begin)/1000.0)
 var report={"actors":100,"subscribers":36,"seconds":(Time.get_ticks_msec()-started)/1000.0,"source_snapshots":prepared,"delivered":delivered,"busy_skipped":skipped,"bytes":bytes,"source_build_ms":stats(source_times),"routing_ms":stats(route_times),"main_thread_ms":stats(main_times),"encode_worker_ms":stats(encode_times)}
 print("FANOUT ",JSON.stringify(report));FileAccess.open("res://Tester/network-fanout.json",FileAccess.WRITE).store_string(JSON.stringify(report,"  "))
 for encoder in encoders:encoder.reset()
 net.free();world.queue_free();await process_frame;quit()
func stats(values:Array)->Dictionary:
 values.sort();var total:=0.0
 for value in values:total+=value
 return {"mean":total/maxi(1,values.size()),"p95":values[int((values.size()-1)*0.95)] if not values.is_empty() else 0}
