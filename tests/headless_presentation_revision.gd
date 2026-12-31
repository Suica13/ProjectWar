extends SceneTree
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
 print("PASS: " if ok else "FAIL: ",label)
 if not ok:failures+=1
func run():
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=18;session.room.enemies=18
 root.get_node("LobbyClient").worker_ticket="headless-fixture"
 var w=load("res://scripts/battle_world.gd").new();root.add_child(w)
 check(w.headless_worker and not w.visible,"worker world keeps presentation tree hidden")
 check(w.propulsion_fx.batch==null and w.propulsion_fx.jet_batch==null,"worker skips propulsion GPU allocations")
 check(w.environment_fx.wake_batch==null and w.environment_fx.wake_node==null,"worker skips environment particle GPU allocations")
 check(w.blade_trails.material==null and not w.blade_trails.visible,"worker skips blade rendering")
 check(w.city.building_sprites.is_empty(),"worker skips map sprites")
 check(w.actors.all(func(a):return a.visual.sprites.values().all(func(sprite):return sprite.texture==null)),"worker skips unit textures")
 # Initial deployment drives these methods explicitly even while simulation is suspended.
 w.propulsion_fx.step(0.1);w.environment_fx.step(0.1);w.blade_trails.step(0.1);w.propulsion_fx.burst(w.player,"landing",89)
 check(w.propulsion_fx.trails.is_empty() and w.environment_fx.wakes.is_empty(),"worker deployment does not generate effects")
 for a in w.actors:a.position=a.initial_position;a.set_deployment_pending(false)
 w.suspended=false
 for frame in range(120):await physics_frame
 check(w.elapsed>1.9 and w.ai_updates>0,"headless authority still simulates AI and battle time")
 w.queue_free();await process_frame;await process_frame
 print("HEADLESS PRESENTATION failures=",failures);quit(failures)
