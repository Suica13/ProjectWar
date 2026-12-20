extends SceneTree

var failures := 0
func _initialize(): call_deferred("run")

func check(ok: bool, message: String):
 print("PASS: " if ok else "FAIL: ",message)
 if not ok: failures+=1

func run():
 var session=root.get_node("Session")
 session.reset_formation()
 session.create_room()
 session.room.team_size=1
 session.room.enemies=1
 var screen=load("res://scenes/battle/battle_screen.tscn").instantiate()
 root.add_child(screen)
 screen.set_process(false)
 screen.set_physics_process(false)
 screen.world.set_physics_process(false)
 screen.selection_remaining=0
 screen._deploy()
 screen.intro_remaining=0
 var a=screen.world.player
 var feed=screen.hud.get_node("ScorePopup")
 screen._combat_event(screen.world.actors[1],"killScore",{"score":300})
 check(feed.rows.is_empty(),"ignore other players")
 screen._combat_event(a,"killScore",{"score":475})
 screen._process(0.1)
 check(feed.visible and feed.rows[0].text.ends_with("+475"),"score visible")
 screen._combat_event(a,"baseScore",{"score":10})
 screen._process(0.1)
 check(feed.rows.size()==2 and feed.rows[0].text.ends_with("+10") and feed.rows[1].text.ends_with("+475"),"separate awards scroll down")
 for award in [["assistScore",75],["captureScore",200],["baseDamageScore",50]]:
  screen._combat_event(a,award[0],{"score":award[1]})
  screen._process(0.2)
 check(feed.rows.size()==4 and feed.rows.front().text.ends_with("+50") and feed.rows.back().text.ends_with("+10"),"latest four scores, newest first")
 feed.advance(1.85,false)
 check(feed.rows.size()==3 and feed.rows.back().text.ends_with("+75"),"old scores expire independently")
 feed.advance(0.6,false)
 check(not feed.visible and feed.rows.is_empty(),"score list clears after final fade")
 screen._combat_event(a,"assistScore",{"score":50})
 feed.advance(0.1,true)
 check(not feed.visible,"hidden on deployment")
 feed.advance(3,true)
 check(feed.rows.is_empty(),"hidden scores expire")
 screen.queue_free()
 await process_frame
 quit(failures)
