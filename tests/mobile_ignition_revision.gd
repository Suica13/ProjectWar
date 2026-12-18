extends SceneTree
var failures := 0
func _initialize():call_deferred("run")
func check(ok:bool,title:String):
 print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func touch(screen,id:int,point:Vector2,pressed:bool):
 var event:=InputEventScreenTouch.new();event.index=id;event.position=point;event.pressed=pressed;screen._input(event)
func drag(screen,id:int,point:Vector2):
 var event:=InputEventScreenDrag.new();event.index=id;event.position=point;screen._input(event)
func run():
 root.size=Vector2i(1280,720)
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1
 var screen=load("res://scenes/battle/battle_screen.tscn").instantiate();root.add_child(screen)
 screen.set_process(false);screen.set_physics_process(false)
 var w=screen.world;w.set_physics_process(false);w.ai_enabled=false
 screen.selection_remaining=0;screen._deploy();screen.intro_remaining=0;w.suspended=false
 var a=w.player;a.configure(session.default_config("RGM_79"));a.entry_remaining=0
 var original:Rect2=screen.weapon_bar.get_rect()
 screen.touch_mode=true;screen._layout();screen._process(0.2)
 var view=screen.get_node("WorldView")
 check(view.material==null, "dry scene skips full-screen water filter")
 a.submerged=true;screen._process(0.01)
 check(view.material==screen.water_material, "water filter enters on the first wet frame")
 a.submerged=false;screen._process(0.01)
 check(view.material==null, "resurfacing clears the water filter")
 var ring=screen._scope_mask(153.0)
 check(ring.get_surface_count()==1 and is_same(ring,screen._scope_mask(153.0)), "scope reuses a single surface")
 check(not is_same(ring,screen._scope_mask(202.0)), "scope mask follows viewport resize")
 await process_frame
 check(screen.mobile_controls.visible,"phone controls have independent visible scene")
 check(screen.weapon_bar.get_rect()==original,"phone controls preserve authored desktop weapon layout")
 touch(screen,1,Vector2(200,500),true);touch(screen,2,Vector2(1080,500),true)
 drag(screen,1,Vector2(235,500));drag(screen,2,Vector2(1115,500))
 check(screen.move_input.length()>0 and not screen.boost_input and not screen.fire_input,"inner stages move and aim without boost or firing")
 drag(screen,1,Vector2(265,500));drag(screen,2,Vector2(1145,500))
 check(screen.boost_input and screen.fire_input,"outer stages activate boost and primary fire independently")
 drag(screen,1,Vector2(253,500));drag(screen,2,Vector2(1133,500))
 check(screen.boost_input and screen.fire_input,"boundary hysteresis retains outer stage")
 drag(screen,1,Vector2(230,500));drag(screen,2,Vector2(1110,500))
 check(not screen.boost_input and not screen.fire_input,"returning to inner stage releases boost and fire")
 var slot:int=a.slot
 for button in screen.weapons:
  if button.visible: touch(screen,3,button.get_global_rect().get_center(),true);break
 check(screen.requested_slot>=0 and screen.requested_slot!=slot,"main card touch cycles equipped main weapon")
 var secondary:Button=screen.weapon_bar.get_node("Secondary")
 touch(screen,4,secondary.get_global_rect().get_center(),true)
 check(screen.requested_cycle_secondary and not screen.secondary_input,"secondary card cycles instead of firing")
 check(screen.touches.has(1) and screen.touches.has(2),"card touches preserve both held joysticks")
 touch(screen,5,screen.touch_zones.secondary,true)
 check(screen.secondary_input,"independent secondary firing button")
 touch(screen,5,screen.touch_zones.secondary,false);touch(screen,1,Vector2(230,500),false);touch(screen,2,Vector2(1110,500),false)
 check(not screen.boost_input and not screen.fire_input and screen.move_input==Vector2.ZERO,"releasing fingers clears combat inputs")
 screen._clear_inputs();a.abilities.by_id.emergency_evasion={};a.abilities.runtime_mechanics=true;a.boost_exhausted=false;a.abilities.evasion=0
 screen._update_mobile_controls();touch(screen,6,screen.touch_zones.evade,true)
 screen._physics_process(0.016);w._apply_command(a,w.commands[a.actor_id])
 check(a.abilities.evasion>0 and a.invulnerable>0,"phone evasion button executes actual dodge and protection")
 screen._clear_inputs();a.configure(session.default_config("RX_79_BD_1"));a.entry_remaining=0;screen._update_mobile_controls()
 check(screen.mobile_controls.get_node("Skills/System").visible,"usable system appears above thruster")
 check(screen.mobile_controls.get_node("Skills").get_global_rect().end.y<screen.hud.get_node("Thruster").get_global_rect().position.y,"skills sit above thruster")
 a.abilities.cooldown=2;screen._update_mobile_controls()
 check(not screen.mobile_controls.get_node("Skills/System").visible,"unavailable system hidden")
 a.configure(session.default_config("RGM_79"));a.entry_remaining=0;a.order_guard=false;a.order_fire=false;a.order_move=Vector2.RIGHT;a.order_aim=Vector2.RIGHT;a.order_boost=true;a.presentation_active=true
 session.settings.particles=false
 for native in [false,true]:
  a.motor.use_native=native;a.motor.boost_held=false;a.motor.boost_cooldown=0;a.boost_exhausted=false;a.boost_heat=0;a.stun_remaining=0
  w.combat_fx.ignitions.clear();a.motor.step(0.016)
  check(w.combat_fx.ignitions.has(a.actor_id),"real ignition triggers effect with particles disabled, native="+str(native))
 w.elapsed+=0.7;w.combat_fx._process(0)
 check(w.combat_fx.ignitions.is_empty(),"ignition expires without lingering allocations")
 a.in_space=true;w.combat_fx.ignite(a);check(w.combat_fx.ignitions.has(a.actor_id),"space ignition retains start effect")
 a.configure(session.default_config("RX_75"));w.combat_fx.ignitions.clear();w.combat_fx.ignite(a)
 check(w.combat_fx.ignitions.is_empty(),"tank never receives MS ignition effect")
 a.configure(session.default_config("RGM_79"));var enemy=w.actors[1];enemy.invulnerable=0;enemy.shield_hp=0
 var weapon:Dictionary=a.weapon_data(1).duplicate(true);weapon.trueDamage=enemy.hp+1
 enemy.apply_weapon_hit(weapon,enemy.position,a)
 var row=screen.hud.get_node("Feed").get_child(0)
 check(enemy.defeat_weapon.id==weapon.id and row.get_node("Weapon").texture!=null,"kill feed uses actual lethal weapon icon")
 check(row.get_node("Attacker").get_theme_color("font_color")==screen.team_color(a.team) and row.get_node("Victim").get_theme_color("font_color")==screen.team_color(enemy.team),"killer and victim IDs use their team colors")
 check(screen.hud.get_node("ChatToggle").position.y>=screen.hud.get_node("Feed").get_rect().end.y,"chat button below all kill feed rows")
 screen.touch_mode=false;screen._layout();screen._update_mobile_controls()
 check(not screen.mobile_controls.visible and screen.weapon_bar.get_rect()==original,"desktop layout unchanged after mobile mode")
 screen.queue_free();await process_frame;await process_frame
 print("MOBILE IGNITION failures=",failures);quit(failures)
