extends SceneTree
func _initialize(): call_deferred("run")
func capture(name):
 for i in range(5):
  var screen = root.get_child(root.get_child_count()-1).battle_screen
  screen.message_panel.hide(); screen.world.suspended=false; screen._process(0.016)
  await process_frame
 await RenderingServer.frame_post_draw
 root.get_texture().get_image().save_png("res://artifacts/verification/combat-"+name+".png")
 print("Captured ",name)
func run():
 root.size = Vector2i(1280, 864)
 var session = root.get_node("Session"); session.reset_formation(); session.create_room(); session.room.team_size = 1; session.room.enemies = 1
 var menu = load("res://scenes/main_menu/menu.tscn").instantiate(); root.add_child(menu); session.room.ready = true; await menu.start_battle()
 var screen = menu.battle_screen; screen.selection_remaining = 0; screen._deploy(); screen.intro_remaining = 0; screen.world.suspended = false
 screen.set_physics_process(false); screen.set_process(false)
 var world = screen.world; world.set_physics_process(false); world.ai_enabled = false
 var a = world.player; var b = world.actors[1]
 for actor in [a,b]: actor.Entry.reset(actor); actor.invulnerable = 0
 a.position = Vector2(1900,3400); b.position = Vector2(2100,3500); b.velocity=Vector2(0,100); world.camera.position = a.position
 screen.lock_target = b; screen._process(0.1); root.get_node("MapCache").refresh()
 await capture("hud")
 a.stun_remaining=1; screen._process(0.1); await capture("stagger")
 a.stun_remaining=0; screen._toggle_map(); await capture("map"); screen._toggle_map()
 a.slot=0; a.order_aim=Vector2.RIGHT; a.facing=0; a.arsenal.trigger(0)
 for i in range(20): world._physics_process(1.0/60)
 screen._process(0.1); await capture("blade")
 a.arsenal.combo=-1; a.order_boost=true; a.order_move=Vector2.RIGHT
 for i in range(30): world._physics_process(1.0/60)
 screen._process(0.1); await capture("boost")
 screen._combat_event(a,"killScore",{"score":475}); screen._process(0.1); await capture("score")
 a.configure(session.default_config("RGM_79")); b.configure(session.default_config("RGM_79"));a.position=Vector2(1900,3400);b.position=Vector2(2000,3400);world.camera.position=a.position
 for actor in [a,b]: actor.invulnerable=0;actor.slot=0;actor.arsenal.trigger(0);actor.arsenal.combo_age=0.2
 a.facing=0;b.facing=PI;world.melee_system.try_clash(a,b);screen._process(0.1);await capture("clash")
 print("effects ", root.get_node("Catalog").effects.keys().filter(func(k): return "Boost" in k or "Land" in k or "Dust" in k))
 menu.queue_free(); await process_frame; await process_frame; quit()
