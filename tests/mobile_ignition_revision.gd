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
 var editor=load("res://scripts/ui/touch_layout_editor.gd").new()
 root.add_child(editor)
 await process_frame
 for key in ["WeaponBar/Secondary","Vitals","WeaponBar/Primary"]:
  var expected:Rect2=screen.hud.get_node(key).get_global_rect()
  expected.position-=screen.hud.global_position
  check(editor._fixed_area(key)==expected,"touch editor matches battle "+key)
 editor.queue_free()
 var layout=screen.touch_layout
 layout.load_options({"aim":{"x":0.32,"y":0.45},"move":{"x":0.68,"y":0.45}})
 screen._layout()
 var left:Vector2=screen.hud.global_position+layout.bounds.aim.get_center()
 var right:Vector2=screen.hud.global_position+layout.bounds.move.get_center()
 touch(screen,11,left,true);touch(screen,12,right,true)
 check(screen.touches[11].zone=="move" and screen.touches[12].zone=="aim","custom homes never override left/right halves")
 drag(screen,11,right);drag(screen,12,left)
 check(screen.move_input.x>0 and screen.touches[12].zone=="aim","crossing center keeps original stick ownership")
 touch(screen,11,right,false);touch(screen,12,left,false)
 layout.load_options({});screen._layout()
 var form=screen.mobile_controls.get_node("Skills/Transform")
 for flight in [true,false]:
  a.abilities.flight_spec={"type":"flight"} if flight else {}
  a.abilities.transform_spec={} if flight else {"type":"transform"}
  screen._update_mobile_controls()
  var point:Vector2=form.get_global_rect().get_center()
  touch(screen,13,point,true)
  screen._physics_process(0.016)
  var form_cmd:Dictionary=w.commands[a.actor_id]
  check(form.visible and form_cmd.flight==flight and form_cmd.transform!=flight,"single form control routes flight="+str(flight))
  touch(screen,13,point,false)
 a.abilities.refresh_specs()
 screen._update_mobile_controls()
 var gauge:ProgressBar=screen.hud.get_node("Vitals/Thruster")
 var fill:StyleBoxFlat=gauge.get_theme_stylebox("fill")
 var track:StyleBoxFlat=gauge.get_theme_stylebox("background")
 var normal:=fill.bg_color
 var empty:=track.bg_color
 a.boost_exhausted=true;a.boost_heat=a.motor.boost_capacity;screen._update_ring(a)
 check(gauge.value==0 and track.bg_color.r>track.bg_color.b and track.bg_color!=empty,"empty overheat track is red")
 a.boost_heat*=0.5;screen._update_ring(a)
 check(gauge.value>0 and fill.bg_color.r>fill.bg_color.b,"cooldown fills red")
 a.boost_exhausted=false;a.boost_heat=0;screen._update_ring(a)
 check(fill.bg_color==normal and track.bg_color==empty,"cooling restores normal gauge")
 # A dry scene may have a full-screen weather effect. Isolate submersion.
 screen.set_weather("clear",0.0)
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
 var aim_pad=screen.mobile_controls.get_node("aim")
 check(not aim_pad.visible and screen.mobile_controls.get_node("fire").is_visible_in_tree(),"no fixed aim pad and separate fire button")
 touch(screen,1,Vector2(200,500),true);touch(screen,2,Vector2(805,500),true)
 check(aim_pad.is_visible_in_tree() and aim_pad.get_global_rect().get_center()==Vector2(805,500),"aim pad appears under right finger")
 drag(screen,1,Vector2(235,500));drag(screen,2,Vector2(840,500))
 check(screen.move_input.length()>0 and not screen.boost_input and not screen.fire_input,"inner stages move and aim without boost or firing")
 drag(screen,1,Vector2(285,500));drag(screen,2,Vector2(905,500))
 screen._update_stick_aim(0.1)
 screen._physics_process(0.016)
 check(screen.boost_input and not screen.fire_input and not w.commands[a.actor_id].fire,"full aim drag does not shoot")
 var fire:Vector2=screen.touch_zones.fire
 touch(screen,7,fire,true)
 screen._physics_process(0.016)
 check(screen.fire_input and w.commands[a.actor_id].fire and screen.boost_input and screen.touches.has(2),"fire while boosting and aiming")
 drag(screen,1,Vector2(270,500));drag(screen,2,Vector2(858,500))
 check(screen.boost_input and screen.fire_input,"boost hysteresis and independent fire hold")
 touch(screen,7,fire,false)
 screen._physics_process(0.016)
 check(not w.commands[a.actor_id].fire and screen.touches.has(2),"fire release leaves aim active")
 drag(screen,1,Vector2(230,500));drag(screen,2,Vector2(835,500))
 check(not screen.boost_input and not screen.fire_input,"returning to inner stage releases boost")
 var slot:int=a.slot
 touch(screen,3,screen.primary_card.get_global_rect().get_center(),true)
 check(screen.primary_card.fill_material!=screen.secondary_card.fill_material,"weapon icons have independent fill states")
 var wheel = screen.weapon_wheel
 check(wheel.visible and not wheel.secondary and wheel.slots.size()>1,"main card opens the weapon wheel")
 if wheel.visible and wheel.slots.size()>1:
  var index := 1 if wheel.slots[0]==slot else 0
  var chosen: int = wheel.slots[index]
  var at: Vector2 = wheel.global_position+wheel.size/2+Vector2.from_angle(index*TAU/wheel.slots.size()-PI/2)*wheel._radius()*0.8
  drag(screen,3,at)
  touch(screen,3,at,false)
  check(not wheel.visible and screen.requested_slot==chosen and chosen!=slot,"sliding off the main card selects a specific weapon")
 var secondary:Button=screen.weapon_bar.get_node("Secondary")
 touch(screen,4,secondary.get_global_rect().get_center(),true)
 check(wheel.visible and wheel.secondary and not screen.secondary_input,"secondary card opens the offhand wheel without firing")
 if wheel.visible:
  touch(screen,4,secondary.get_global_rect().get_center(),false)
  var at: Vector2 = wheel.global_position+wheel.size/2-Vector2.DOWN*wheel._radius()*0.8
  var chosen: int = wheel.slots[0]
  touch(screen,6,at,true)
  touch(screen,6,at,false)
  check(not wheel.visible and screen.requested_secondary_slot==chosen and not screen.secondary_input,"tap selects a secondary weapon without firing")
 check(screen.touches.has(1) and screen.touches.has(2),"card touches preserve both held joysticks")
 # Submit the two wheel choices and the neutral release before the next fire input.
 var primary_target:int = screen.requested_slot
 var offhand_target:int = screen.requested_secondary_slot
 screen._physics_process(1.0/60.0)
 var selected:Dictionary = w.commands[a.actor_id]
 check(selected.get("slot",-1)==primary_target and selected.get("secondary_slot",-1)==offhand_target and not selected.fire and not selected.secondary and not wheel.wait_release,"weapon choices reach simulation without stray fire")
 touch(screen,5,screen.touch_zones.secondary,true)
 check(screen.secondary_input,"independent secondary firing button")
 touch(screen,5,screen.touch_zones.secondary,false);touch(screen,1,Vector2(230,500),false);touch(screen,2,Vector2(835,500),false)
 check(not screen.boost_input and not screen.fire_input and screen.move_input==Vector2.ZERO,"releasing fingers clears combat inputs")
 check(not aim_pad.visible,"floating aim pad disappears on release")
 var next_origin:=Vector2(850,350)
 touch(screen,8,next_origin,true)
 check(screen.touch_zones.aim==next_origin,"new touch can aim from another part of right half")
 drag(screen,8,next_origin+Vector2(220,0))
 check(screen.touch_zones.aim.x>next_origin.x and not screen.fire_input,"long swipe shifts the base without shooting")
 touch(screen,9,fire,true)
 touch(screen,8,next_origin,false)
 screen._physics_process(0.016)
 check(w.commands[a.actor_id].fire and not aim_pad.visible,"aim release does not interrupt held fire")
 touch(screen,9,fire,false)
 touch(screen,9,fire,true);touch(screen,9,fire,false)
 screen._physics_process(0.016)
 check(w.commands[a.actor_id].fire,"short tap delivered before next physics frame")
 screen._physics_process(0.016)
 check(not w.commands[a.actor_id].fire,"short tap delivered only once")
 touch(screen,9,fire,true)
 var cancel:=InputEventScreenTouch.new();cancel.index=9;cancel.position=fire;cancel.canceled=true;screen._input(cancel)
 screen._physics_process(0.016)
 check(not w.commands[a.actor_id].fire,"canceled touch cannot leave fire held")
 screen._clear_inputs();a.abilities.by_id.emergency_evasion={};a.abilities.runtime_mechanics=true;a.boost_exhausted=false;a.abilities.evasion=0
 screen._update_mobile_controls()
 check(not screen.hud.get_node("MapButton").visible,"phone uses radar instead of separate map button")
 touch(screen,8,screen.minimap_rect.get_center(),true)
 check(screen.tactical.visible and screen.touches.is_empty(),"radar opens tactical map without capturing a stick")
 screen._close_tactical()
 var relay=load("res://scripts/network/online_battle.gd").new()
 relay.command({"boost":true,"stick_boost":true})
 var sample:Dictionary=relay.Codec.unpack(relay.Codec.pack(relay.pending))
 check(sample.get("stick_boost",false),"network sample preserves touch boost source")
 relay.command({"boost":true})
 check(not relay.pending.has("stick_boost"),"next physical input cannot inherit touch boost source")
 relay.free()
 for key in ["guard","secondary","reload","tackle"]:
  touch(screen,4,screen.touch_zones[key],true)
  screen._physics_process(0.016)
  check(w.commands[a.actor_id].get(key,false),"repositioned button issues "+key)
  touch(screen,4,screen.touch_zones[key],false)
 for i in 2:
  touch(screen,5,Vector2(190,500),true)
  drag(screen,5,Vector2(285,500))
  screen._physics_process(0.016);w._apply_command(a,w.commands[a.actor_id]);a.abilities.step(0.016)
  check(a.order_boost and a.abilities.evasion==0 and not a.boost_exhausted,"rapid stick pulls only boost")
  touch(screen,5,Vector2(285,500),false)
  screen._physics_process(0.016);w._apply_command(a,w.commands[a.actor_id]);a.abilities.step(0.016)
 touch(screen,6,screen.touch_zones.evade,true)
 screen._physics_process(0.016);w._apply_command(a,w.commands[a.actor_id])
 check(a.abilities.evasion>0 and a.invulnerable>0,"phone evasion button executes actual dodge and protection")
 screen._clear_inputs()
 a.abilities.reset();a.abilities.by_id.emergency_evasion={};a.abilities.runtime_mechanics=true;a.boost_exhausted=false;a.boost_heat=0
 for pressed in [true,false,true]:
  w.submit_command(a.actor_id,{"boost":pressed})
  w._apply_command(a,w.commands[a.actor_id]);a.abilities.step(0.016)
 check(a.abilities.evasion>0,"keyboard and gamepad boost button double-tap still triggers evasion")
 a.configure(session.default_config("RX_79_BD_1"));a.entry_remaining=0;screen._update_mobile_controls()
 check(screen.mobile_controls.get_node("Skills/System").visible,"usable system appears above thruster")
 check(screen.mobile_controls.get_node("Skills").get_global_rect().end.y<screen.weapon_bar.get_global_rect().position.y,"skills sit above weapon cards")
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
 for angle in [0.0,1.7,-2.6]:
  a.visual.rotation=angle
  var origin:Transform2D=w.propulsion_fx.ignition_frame(a)
  var center:Transform2D=w.propulsion_fx.exhaust_frame(a)
  check(origin.origin.distance_to(center*Vector2(-7*0.95,0))<0.01,"ignition follows nozzle midpoint "+str(angle))
 a.in_space=true;w.combat_fx.ignite(a);check(w.combat_fx.ignitions.has(a.actor_id),"space ignition retains start effect")
 a.configure(session.default_config("RX_75"));w.combat_fx.ignitions.clear();w.combat_fx.ignite(a)
 check(w.combat_fx.ignitions.is_empty(),"tank never receives MS ignition effect")
 a.configure(session.default_config("MS_08TX"));a.entry_remaining=0
 a.slot=a.weapon_ids.find("ZN_Shotgun");a.visual.weapon_slot=a.slot
 w.render_rect=Rect2(a.position-Vector2(500,500),Vector2(1000,1000))
 var barrel:Sprite2D=a.visual.sprites.ZN_Shotgun
 for angle in [0.0,1.2,-2.3]:
  a.visual.rotation=angle;a.facing=angle
  var point:Vector2=a.visual.muzzle_position(a.slot)
  w.projectile_system.fire(a,point,Vector2.from_angle(angle),a.weapon_data(a.slot))
  check(barrel.to_local(w.effects.back().position).distance_to(Vector2(-1.5,-13))<0.01,"Efreet muzzle flash at visible barrel tip "+str(angle))
 a.configure(session.default_config("RGM_79"));var enemy=w.actors[1];enemy.invulnerable=0;enemy.shield_hp=0
 var weapon:Dictionary=a.weapon_data(1).duplicate(true);weapon.trueDamage=enemy.hp+1
 enemy.apply_weapon_hit(weapon,enemy.position,a)
 var row=screen.hud.get_node("Feed").get_child(0)
 check(enemy.defeat_weapon.id==weapon.id and row.get_node("Weapon").texture!=null,"kill feed uses actual lethal weapon icon")
 check(row.get_node("Attacker").get_theme_color("font_color")==screen.team_color(a.team) and row.get_node("Victim").get_theme_color("font_color")==screen.team_color(enemy.team),"killer and victim IDs use their team colors")
 check(screen.hud.get_node("ChatToggle").position.x>=screen.hud.get_node("Radar").get_rect().end.x,"chat button beside radar")
 screen.touch_mode=false;screen._layout();screen._update_mobile_controls()
 check(not screen.mobile_controls.visible and screen.weapon_bar.get_rect()==original,"desktop layout unchanged after mobile mode")
 screen.touch_mode=true
 for dimensions in [Vector2i(1280,720),Vector2i(1920,1080),Vector2i(2340,1080),Vector2i(2400,1080),Vector2i(2796,1290),Vector2i(2048,1536)]:
  root.size=dimensions
  for i in 4:await process_frame
  screen._layout();screen._update_mobile_controls()
  var fire_rect:Rect2=screen.mobile_controls.get_node("fire").get_global_rect()
  var pads:=["lock","reload","tackle","secondary","fire","guard"]
  var zones:Dictionary=screen.touch_zones
  check(zones.lock.y<zones.tackle.y and zones.tackle.y<zones.fire.y and zones.tackle.x>zones.lock.x,str(dimensions)+" tackle in former reload position")
  check(zones.guard.y<zones.secondary.y and zones.secondary.x<zones.fire.x,str(dimensions)+" guard above secondary")
  check(screen.mobile_controls.get_node("reload").get_global_rect().position.y>=screen.status.get_global_rect().end.y and zones.reload.y<zones.lock.y,str(dimensions)+" reload below FPS")
  for i in pads.size():
   var key:String=pads[i]
   var bounds:Rect2=screen.mobile_controls.get_node(key).get_global_rect()
   var clear:bool=screen.hud.get_global_rect().encloses(bounds) and not bounds.intersects(screen.weapon_bar.get_global_rect())
   clear=clear and not bounds.intersects(screen.hud.get_node("Vitals/Skills").get_global_rect())
   for j in i:
    clear=clear and zones[key].distance_to(zones[pads[j]])>screen._touch_radius(key)+screen._touch_radius(pads[j])
   check(clear and bounds.get_center().is_equal_approx(zones[key]),str(dimensions)+" safe, separate touch zone "+key)
  var aim_origin:Vector2=screen.size*Vector2(0.65,0.45)
  touch(screen,1,aim_origin,true)
  touch(screen,2,fire_rect.get_center(),true)
  check(aim_pad.visible and screen.touch_zones.aim==aim_origin and screen.fire_input,str(dimensions)+" independent aim and fire")
  touch(screen,1,aim_origin,false);touch(screen,2,fire_rect.get_center(),false)
  screen._clear_inputs()
 screen.queue_free();await process_frame;await process_frame
 print("MOBILE IGNITION failures=",failures);quit(failures)
