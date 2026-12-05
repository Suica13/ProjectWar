extends SceneTree
var failures:=0
var checks:=0
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
 checks+=1
 if not ok:failures+=1;print("FAIL: ",label)
func run():
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=8;session.room.enemies=8
 var w=load("res://scripts/battle_world.gd").new();root.add_child(w);w.set_physics_process(false)
 var rng:=RandomNumberGenerator.new();rng.seed=79005
 var found=w.actors.duplicate();found.clear()
 for round_index in range(30):
  for actor in w.actors:
   actor.position=Vector2(rng.randf_range(-100,9000),rng.randf_range(-100,6000));actor.hp=0 if rng.randf()<0.2 else 100;actor.exploded=rng.randf()<0.1
  w.spatial.rebuild(w.actors)
  # Cross cells and revive actors without rebuilding, as during the live tick.
  for index in range(w.actors.size()):
   var actor=w.actors[index]
   if index%3==0:
    actor.position=Vector2(rng.randf_range(-100,9000),rng.randf_range(-100,6000));actor.hp=100;actor.exploded=false
   w.spatial.relocate(index)
  for query in range(80):
   var point:=Vector2(rng.randf_range(-500,9500),rng.randf_range(-500,6500));var radius:=rng.randf_range(1,4000);var wrecks:=query%2==0
   w.spatial.query_into(found,point,radius,wrecks)
   var expected:Array=[]
   for actor in w.actors:
    if not actor.exploded and (actor.hp>0 or wrecks) and point.distance_squared_to(actor.position)<=radius*radius:expected.append(actor.actor_id)
   var actual:Array=found.map(func(actor):return actor.actor_id);actual.sort();expected.sort()
   check(actual==expected,"spatial query "+str(round_index)+"/"+str(query))
 # Same-sized replacement must refresh object identity, not retain an old array.
 var reversed=w.actors.duplicate();reversed.reverse();w.spatial.rebuild(reversed)
 check(w.spatial.actors[0]==reversed[0],"same-sized source replacement")
 var audio=root.get_node("GameAudio");audio.enabled=true
 for i in range(w.actors.size()):
  var actor=w.actors[i];actor.hp=100 if i<12 else 0;actor.exploded=false;actor.boosting=true;actor.position=Vector2(i*10,0)
 audio.update_engines(w.actors,Vector2.ZERO);await process_frame
 var owners=audio.engine_owners.duplicate();var starts=audio.engine_play_starts;var loads=audio.sound_loads
 for i in range(12):w.actors[i].position=Vector2((12-i)*10,0)
 for i in range(10):audio.update_engines(w.actors,Vector2.ZERO);await process_frame
 check(audio.engine_owners==owners,"distance reordering preserves voice ownership")
 check(audio.engine_play_starts==starts,"stable engines do not restart")
 check(audio.sound_loads==loads,"stable engines do not reload resources")
 check(audio.engines.size()==12 and audio.pool.size()==48,"bounded engine and one-shot voices")
 audio.apply_settings();check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")),"test mute survives settings update")
 for actor in w.actors:actor.position=Vector2(99999,99999)
 audio.update_engines(w.actors,Vector2.ZERO)
 check(audio.engine_owners.count(-1)==12,"out-of-range voices released")
 check(audio.engines.all(func(voice):return not voice.playing),"out-of-range loops stopped")
 audio.stop_battle();w.queue_free();await process_frame
 print("OPTIMIZATION REGRESSION ",checks," checks, ",failures," failures")
 quit(1 if failures else 0)
