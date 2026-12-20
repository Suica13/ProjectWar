extends SceneTree
var failures:=0
var checks:=0
func _initialize():call_deferred("run")
func check(ok:bool,title:String):
 checks+=1;print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func run():
 create_timer(30).timeout.connect(func():quit(1))
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1
 var screen=load("res://scenes/battle/battle_screen.tscn").instantiate();root.add_child(screen)
 screen.set_process(false);screen.set_physics_process(false)
 var w=screen.world;w.set_physics_process(false);w.ai_enabled=false
 var a=w.player;a.configure(session.default_config("RGM_79_G"));a.entry_remaining=0;a.velocity=Vector2.ZERO;a.order_move=Vector2.ZERO;a.order_fire=false;a.order_secondary=false;a.boosting=false;a.stun_remaining=0
 a.set_deployment_pending(false)
 var base:Dictionary=session.city.bases.filter(func(item):return int(item.owner)==a.team)[0]
 a.position=Vector2(base.x,base.y)+Vector2(w.base_radius(base)-30,0)
 a.hp=a.attributes.hp*0.5;a.arsenal.reserves.fill(0)
 w._step_objectives(1.9)
 check(not a.supplying and is_equal_approx(a.hp,a.attributes.hp*0.5),"no resupply before two idle seconds")
 w._step_objectives(0.1);w._step_objectives(1.0)
 check(a.supplying and is_equal_approx(a.hp,a.attributes.hp*0.55),"two-second threshold then five percent HP per second")
 var gun:int=a.model.main_slots[1]
 w._step_objectives(0.99)
 check(a.capacity(gun)>0 and a.arsenal.reserves[gun]==0,"no spare magazine before two supply seconds")
 w._step_objectives(0.01)
 check(a.arsenal.reserves[gun]==2*a.capacity(gun),"two spare magazines after four idle seconds")
 w._step_objectives(2.0)
 check(a.arsenal.reserves[gun]==mini(4*a.capacity(gun),a.arsenal.reserve_capacity(gun)),"another pulse after two seconds")
 w._step_objectives(50.0)
 check(a.hp==a.attributes.hp and a.arsenal.reserves[gun]==a.arsenal.reserve_capacity(gun),"HP and spare ammunition clamp at maxima")
 w._apply_command(a,{"move":Vector2.RIGHT})
 check(not a.supplying and a.arsenal.supply_elapsed==0,"movement input immediately cancels supply")
 a.order_move=Vector2.ZERO;a.velocity=Vector2(3,0);w._step_objectives(3)
 check(not a.supplying,"coasting unit cannot resupply")
 a.velocity=Vector2.ZERO;w._step_objectives(2.1)
 w._apply_command(a,{"fire":true})
 check(not a.supplying and w.supply_idle[a.actor_id]==0,"short attack input resets idle timer")
 a.order_fire=false;a.position=Vector2(base.x,base.y)+Vector2(w.base_radius(base)+10,0);w._step_objectives(3)
 check(not a.supplying,"outside base halo cannot resupply")
 a.position=Vector2(base.x,base.y);a.team=1-int(base.owner);w._step_objectives(3)
 check(not a.supplying,"enemy base cannot supply")
 a.team=int(base.owner);a.hp=0;w._step_objectives(3)
 check(not a.supplying and a.hp==0,"supply cannot revive destroyed units")
 a.configure(session.default_config("RGM_79_G"));a.entry_remaining=0
 for id in ["RX_75","RX_75R","MS_06K","RTX_440"]:
  a.configure(session.default_config(id))
  for slot in a.model.main_slots+a.model.secondary_slots:
   if a.weapon_data(slot).has("mortar"):check(a.arsenal.reserves[slot]==a.capacity(slot)*3,"mortar starts with three spare magazines: "+id)
 a.configure(session.default_config("RGM_79_G"));a.entry_remaining=0;a.slot=1
 # A selectable secondary slot exercises the same server-side command path as keyboard/touch.
 var secondary:= -1
 for index in range(a.weapon_ids.size()):
  if index!=1 and a.capacity(index)>0:secondary=index;break
 check(secondary>=0,"secondary reload fixture has a ranged alternate slot")
 a.secondary_slot=secondary;a.ammo[1]=0;a.ammo[secondary]=0
 w._apply_command(a,{"reload":true,"reload_secondary":true})
 check(a.arsenal.reloads[secondary]>0 and a.arsenal.reloads[1]==0,"secondary reload targets secondary only")
 a.arsenal.reloads.fill(0);w._apply_command(a,{"reload":true})
 check(a.arsenal.reloads[1]>0 and a.arsenal.reloads[secondary]==0,"plain reload targets main only")
 a.arsenal.reloads.fill(0);a.position=Vector2(4000,3000);a.velocity=Vector2.ZERO
 w._apply_command(a,{"move":Vector2.RIGHT,"boost":true,"guard":true});a.motor.step(1.0/60)
 check(a.boosting and a.guarding,"boosting and guarding coexist")
 check(w.city.coverage.z_index>2,"objective halos render above terrain and building tiles")
 screen.deploying=false;screen.intro_remaining=0;screen.deployment.hide();screen.message_panel.hide();screen.tactical.hide();w.suspended=false
 a.arsenal.reloads.fill(0);a.guarding=false;a.order_guard=false;a.boosting=false;a.order_boost=false;a.velocity=Vector2.ZERO
 var space:=InputEventKey.new();space.physical_keycode=KEY_SPACE;space.pressed=true;Input.parse_input_event(space);Input.flush_buffered_events()
 screen.requested_reload=true;screen._physics_process(1.0/60)
 check(w.commands[a.actor_id].get("guard",false) and w.commands[a.actor_id].get("reload_secondary",false),"Space plus R preserves defense and secondary reload through input transport")
 w._apply_command(a,w.commands[a.actor_id]);check(a.arsenal.reloads[secondary]>0,"actual player command reloads secondary")
 var release_space=space.duplicate();release_space.pressed=false;Input.parse_input_event(release_space);Input.flush_buffered_events()
 var q:=InputEventKey.new();q.physical_keycode=KEY_Q;q.pressed=true;Input.parse_input_event(q);Input.flush_buffered_events()
 screen._physics_process(1.0/60)
 check(w.commands[a.actor_id].get("secondary",false) and not w.commands[a.actor_id].get("guard",false),"Q remains secondary fire and does not defend")
 var release_q=q.duplicate();release_q.pressed=false;Input.parse_input_event(release_q);Input.flush_buffered_events()
 a.guarding=false;a.order_guard=false;a.order_move=Vector2.ZERO;a.supplying=true;screen._process(0.2)
 check(screen.hud.get_node("SupplyStatus").visible,"supply status displayed alongside gauges")
 check(not screen.hud.has_node("UnitIdentity"),"no bottom unit identity panel")
 check(not screen.hud.get_node("SupplyStatus").get_rect().intersects(screen.hud.get_node("Vitals").get_rect()),"supply label avoids durability bar")
 screen._show_warning("受阻");var warning=screen.hud.get_node("WarningCutin");warning.visible=true;warning._process(0.3)
 check(warning.modulate.a<1 and warning.ICON!=null and warning.text=="受阻","warning uses generated icon and breathing opacity")
 if DisplayServer.get_name()!="headless":
  a.position=Vector2(base.x,base.y)+Vector2(w.base_radius(base)-70,0);w.camera.position=a.position
  a.slot=int(a.model.main_slots[0]);a.arsenal.reloads.fill(0);a.visual.boosting=false
  var pointer:=InputEventMouseMotion.new();pointer.position=Vector2(760,400);Input.parse_input_event(pointer);Input.flush_buffered_events();screen._process(0.1)
  w.city.coverage.queue_redraw();screen._layout();screen.deployment.hide();screen.message_panel.hide();screen.hud.get_node("Notice").text=""
  for i in range(5):
   screen.message_panel.hide();w.suspended=false;screen.deployment.hide();screen._process(0.016)
   await process_frame
  await RenderingServer.frame_post_draw
  root.get_texture().get_image().save_png("res://artifacts/verification/supply-hud.png")
 screen.queue_free();await process_frame;await process_frame
 print("SUPPLY HUD ",checks," checks, ",failures," failures");quit(failures)
