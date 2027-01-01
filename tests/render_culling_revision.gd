extends SceneTree
var failures := 0
var checks := 0
func _initialize(): call_deferred("run")
func check(value,title):
 checks+=1;print("PASS: " if value else "FAIL: ",title)
 if not value:failures+=1
func frame():
 await process_frame; await RenderingServer.frame_post_draw
func run():
 root.size=Vector2i(1000,600)
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=2;session.room.enemies=1
 var w=load("res://scripts/battle_world.gd").new();root.add_child(w);w.set_physics_process(false);w.ai_enabled=false
 for actor in w.actors:actor.position=actor.initial_position;actor.set_deployment_pending(false)
 var a=w.player;var hidden=w.actors[-1];hidden.position=Vector2(6500,3000);hidden.order_move=Vector2.RIGHT
 w._physics_process(1.0/60);await frame()
 var submitted=hidden.visual.last_submit_tick;var age=hidden.sim_time
 for i in range(10):w._physics_process(1.0/60);await frame()
 check(not hidden.visible and not hidden.presentation_active,"offscreen actor hidden")
 check(hidden.visual.last_submit_tick==submitted,"offscreen model does not submit rendered animation")
 check(hidden.sim_time>age,"offscreen actor simulation continues")
 check(not hidden.is_processing() and not hidden.visual.is_processing(),"offscreen render callbacks sleep while simulation continues")
 hidden.presentation_active=true
 check(not hidden.is_processing() and not hidden.visual.is_processing(),"no duplicate per-node rendering")
 var view=w._collect_view()
 check(view.size()==w.spatial.actors.size() and view[w.spatial.actors.find(hidden)]>0,"one positive sample stride per visible actor")
 hidden.presentation_active=false
 check(w._collect_view()[w.spatial.actors.find(hidden)]==0,"sleeping actor has no draw slot")
 var draws=[];a.draw.connect(func():draws.append(a.hp));a.queue_redraw();await frame()
 check(not draws.is_empty() and draws[-1]>0,"living overhead UI submitted")
 a.invulnerable=0;a.hp=10;a.apply_weapon_hit({"trueDamage":20,"damage":20},a.position,null);await frame()
 check(draws[-1]<=0,"death invalidates cached overhead drawing")
 check(not a.role_badge.visible,"death hides role badge immediately")
 a.explode();await frame()
 check(draws[-1]<=0 and not a.visual.visible,"explosion leaves no model or overhead UI")
 root.get_texture().get_image().save_png("res://Tester/wreck-ui-cleared.png")
 a.restore();await frame()
 check(draws[-1]>0,"respawn rebuilds overhead drawing")
 check(not w.presentation_contains(hidden.position),"offscreen point excluded from effects")
 print("CHECKS ",checks," FAILURES ",failures);quit(1 if failures else 0)
