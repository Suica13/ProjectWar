extends SceneTree
func _initialize(): call_deferred("run")
func capture(name):
 await process_frame; await RenderingServer.frame_post_draw
 root.get_texture().get_image().save_png("res://artifacts/verification/"+name+".png")
func run():
 root.size=Vector2i(1280,720)
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=3;session.room.enemies=1
 var screen=load("res://scenes/battle/battle_screen.tscn").instantiate();root.add_child(screen)
 screen.set_process(false);screen.set_physics_process(false)
 var w=screen.world;w.set_physics_process(false)
 screen.selection_remaining=0;screen._deploy();screen.intro_remaining=0;w.suspended=false
 for a in w.actors: a.Entry.reset(a)
 Input.warp_mouse(Vector2(640,300)); screen._combat_event(w.player,"stagger",{}); screen._process(.1)
 await capture("death-warning-aim")
 w.player.invulnerable=0;w.player.hp=10;w.player.apply_weapon_hit({"trueDamage":20,"damage":20},w.player.position,null)
 screen._process(screen.death_transition_duration()+.05)
 await capture("death-spectate")
 screen._process(5)
 await capture("death-deployment")
 w.finish_match(); screen._process(.1)
 await capture("death-result")
 quit()
