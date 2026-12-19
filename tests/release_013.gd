extends SceneTree
var failures:=0
var checks:=0
func _initialize():call_deferred("run")
func check(ok:bool,title:String):
 checks+=1;print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func run():
 create_timer(35).timeout.connect(func():quit(1))
 root.size=Vector2i(1280,720)
 var session=root.get_node("Session")
 session.reset_formation();session.create_room();session.settings.particles=true
 check(session.room.faction and session.room.capacity==18,"new rooms default to faction restriction and M-map 18v18")
 var rules=load("res://scripts/core/map_rules.gd")
 check(rules.team_capacity("DENSE_FOREST")==9 and rules.team_capacity("ORBITAL_FRONT_3BASE")==25,"S and L maps define 9v9 and 25v25")
 session.room.team_size=1;session.room.enemies=1;session.room.faction=false
 var screen=load("res://scenes/battle/battle_screen.tscn").instantiate();root.add_child(screen)
 screen.set_process(false);screen.set_physics_process(false)
 var w=screen.world;w.set_physics_process(false);w.ai_enabled=false
 var a=w.player;a.configure(session.default_config("RGM_79_G"));a.invulnerable=0;a.entry_remaining=0
 screen.message_panel.hide();screen.tactical.hide();screen._layout()
 check(is_equal_approx(screen.hud.get_node("Vitals").get_rect().end.x-screen.hud.get_node("UnitIdentity").position.x,screen.weapon_bar.size.x),"combined identity and vitals panel matches weapon-panel width")
 a.dp=250;screen._process(0.2)
 check(screen.hud.get_node("Vitals/DP").value==750,"DP displays remaining capacity")
 check(screen.hud.get_node("Vitals/DP/DPText").get_theme_font_size("font_size")==screen.hud.get_node("Vitals/HP/HPText").get_theme_font_size("font_size"),"HP and DP use matching font sizes")
 check(load("res://assets/ui/generated/warning.png").get_width()==64,"warning texture imports at 64 pixels")
 var melee:int=a.model.main_slots[0];var weapon:Dictionary=a.arsenal.weapon(melee)
 var original_speed=weapon.get("boostLungeSpeedPercent",50);var original_heat=weapon.get("boostLungeHeat",10)
 weapon.boostLungeSpeedPercent=80;weapon.boostLungeHeat=17
 a.boosting=true;a.boost_heat=20;a.arsenal._begin_melee(melee,0)
 check(a.boost_heat==37 and is_equal_approx(a.arsenal.boost_lunge_multiplier(),1.8),"weapon-owned first-stage boost heat and speed apply once")
 a.arsenal._step_melee(0.01);check(a.boost_heat==37,"holding melee does not repeatedly consume boost fuel")
 a.arsenal._begin_melee(melee,1);check(a.boost_heat==37 and a.arsenal.boost_lunge_multiplier()==1,"second stage has no first-stage boost bonus")
 weapon.boostLungeSpeedPercent=original_speed;weapon.boostLungeHeat=original_heat;a.arsenal.combo=-1;a.boosting=false
 var body:=StaticBody2D.new();body.position=Vector2(200,200);body.set_meta("building_id","test-melee");body.collision_layer=1
 var shape:=CollisionShape2D.new();var rect:=RectangleShape2D.new();rect.size=Vector2(60,60);shape.shape=rect;body.add_child(shape);w.city.add_child(body)
 w.city.buildings["test-melee"]={"hp":100000.0,"body":body,"wall":Rect2(170,170,60,60),"headquarters":false,"owner":-1,"index":0}
 # Match map initialization so the melee query can find the synthetic wall.
 w.city.index_building("test-melee", w.city.buildings["test-melee"].wall)
 await physics_frame
 a.position=Vector2(260,200);a.facing=PI
 var strike:Dictionary=weapon.duplicate(true);strike.hit_ids={};strike.melee_stage={"strikes":1,"maxTargets":2}
 w.projectile_system.melee(a,Vector2.LEFT,strike)
 var hp:float=w.city.buildings["test-melee"].hp
 check(hp<100000,"melee damages building collision bounds")
 w.projectile_system.melee(a,Vector2.LEFT,strike);check(w.city.buildings["test-melee"].hp==hp,"same melee stage damages a building once")
 var grenade:Dictionary={}
 for item in a.model.weapons:
  if item.get("parameters",{}).get("kind","")=="grenade":grenade=item.duplicate(true);break
 check(not grenade.is_empty(),"grenade fixture present")
 a.position=Vector2(1500,1500);a.order_target=a.position+Vector2(300,0);w.camera.position=a.position;w.render_rect=Rect2(a.position-Vector2(800,450),Vector2(1600,900))
 w.projectile_system.fire(a,a.position,Vector2.RIGHT,grenade)
 var p=w.projectiles.back()
 var half_flight:float=p.flight*0.5
 for tick in range(60):w.projectile_system.step(half_flight/60.0)
 check(w.projectile_system.visual_position(p).y<p.position.y-50 and not w.projectile_system.trails.is_empty(),"grenade flies in an arc with a visible trail")
 w.projectile_system.active.clear()
 var bullet:Dictionary=a.weapon_data(1).duplicate(true);bullet.tuning=bullet.tuning.duplicate();bullet.tuning.lifetime=0.001;bullet.explicitLifetime=true
 w.projectile_system.fire(a,a.position,Vector2.RIGHT,bullet)
 var before:int=w.effects.size();w.projectile_system.step(0.02)
 check(w.effects.size()>before and w.projectiles.is_empty(),"ordinary projectile expiry produces impact feedback and recycles")
 screen.first_deployment=true;screen.deploying=true;screen.selected_formation=0;screen.selected_base=1;screen.selection_remaining=0;screen._deploy()
 check(a.position==w.spawn_position(a.team,a.spawn_index,1),"player deployment uses AI open-grid allocator")
 check(w.deployment_counts(1).values().reduce(func(x,y):return x+y,0)==w.actors.size(),"base plans account for every actor")
 screen.message_panel.hide();screen._process(a.Entry.DROP)
 check(w.suspended and screen.hud.get_node("Notice").modulate.a==0,"landing waits before battle CUTIN")
 screen._process(1.25)
 check(w.suspended and screen.hud.get_node("Notice").modulate.a>0,"CUTIN fades in after one second while actions remain locked")
 screen._process(0.8)
 check(not w.suspended and a.invulnerable==0,"only CUTIN fade-out completion unlocks initial deployment without invulnerability")
 screen.deploying=false;screen.deployment.hide();screen.message_panel.hide()
 screen.battle_chat.open();screen.battle_chat.chat.get_node("Compose/Input").text="013 chat check";screen.battle_chat.chat.send()
 check(session.room_messages[-1].contains("013 chat check"),"battle chat shares real room message pipeline")
 screen.battle_chat.close()
 # Two fingers can establish independent floating centers anywhere in their half.
 for pair in [[3,Vector2(350,400)],[4,Vector2(800,400)]]:
  var event:=InputEventScreenTouch.new();event.index=pair[0];event.position=pair[1];event.pressed=true;screen._input(event)
 check(screen.touches.has(3) and screen.touches.has(4) and screen.touch_zones.move==Vector2(350,400) and screen.touch_zones.aim==Vector2(800,400),"independent dual floating stick origins")
 screen._clear_inputs()
 a.configure(session.default_config("MS_09"));a.submerged=true;a.elevation=-15
 check(not a.visual.visibility_state().onLand,"submerged hover unit has no land cushion layer")
 screen.queue_free();await process_frame;await process_frame
 print("RELEASE 013 ",checks," checks, ",failures," failures");quit(failures)
