extends SceneTree
var failures := 0
var checks := 0
var empty_events := 0
func _initialize(): call_deferred("run")
func check(value, title):
 checks += 1
 print("PASS: " if value else "FAIL: ", title)
 if not value: failures += 1
func run():
 root.size = Vector2i(1280,720)
 var session = root.get_node("Session")
 session.reset_formation(); session.create_room(); session.room.team_size=1; session.room.enemies=1; session.room.faction=false
 check(session.can_start(), "host can start without confirmation")
 session.room.is_host=false;check(not session.can_start(),"client cannot start match");session.room.is_host=true
 var screen = load("res://scenes/battle/battle_screen.tscn").instantiate();root.add_child(screen)
 screen.set_process(false);screen.set_physics_process(false);screen.world.set_physics_process(false)
 var a=screen.world.player
 screen.selection_remaining=0.01;screen._process(0.02)
 check(not screen.deploying and screen.intro_remaining>0,"opening countdown automatically deploys")
 screen._process(0.02)
 check(screen.hud.get_node("Notice").text=="作战开始","opening only shows battle start cutin")
 check(a.visual.shield_visible== (a.shield_hp>0),"shield state updated during initial drop")
 screen._process(a.Entry.INTRO)
 check(not screen.world.suspended,"opening CUTIN completion unlocks gameplay")
 for key in ["EN","Shield"]:check(not screen.hud.get_node("Vitals/"+key).visible,"HUD hides "+key)
 check(screen.hud.get_node("Vitals/DP").visible,"HUD displays DP below HP")
 check(screen.hud.get_node("Feed").position.x<100 and screen.hud.get_node("Feed").position.y>200,"kill feed below minimap")
 a.configure(session.default_config("RGM_79_G"));a.entry_remaining=a.Entry.DROP
 a.tick(a.Entry.DROP+0.01)
 check(a.entry_remaining==0,"redeployment has no post landing wait")
 check(a.visual.shield_visible== (a.shield_hp>0),"redeployment shield remains visible")
 a.invulnerable=0;a.velocity=Vector2(300,0);a.stun_remaining=1;a.order_move=Vector2.RIGHT
 a.motor.step(1.0/60)
 check(a.velocity.x>0 and a.velocity.x<300,"stagger preserves velocity and brakes")
 a.stun_remaining=0;a.velocity=Vector2(300,0);var pos:Vector2=a.position;a.die(null);a.tick(1.0/60)
 check(a.velocity.x>0 and a.velocity.x<300 and a.position.x>pos.x,"destroyed unit continues inertial movement")
 check(screen.hud.get_node("WarningCutin").text=="机体损毁","death warning connected")
 a.configure(session.default_config("RGM_79_G"));a.slot=1;a.energy=0;a.invulnerable=0
 a.feedback.connect(func(_actor,event,_details): if event=="empty": empty_events+=1)
 var arsenal=a.arsenal;var cap:int=a.capacity(1)
 check(cap>0 and arsenal.reserves[1]==cap*5,"all ranged weapons have magazine plus five spare magazines")
 check(arsenal.trigger(1),"zero EN does not block ranged fire")
 arsenal.step(0.1)
 check(a.ammo[1]<cap,"projectile emission consumes magazine")
 arsenal.jobs.clear();arsenal.weapon_ready[1]=0;a.ammo[1]=0
 arsenal.trigger(1);arsenal.trigger(1)
 check(empty_events==1 and arsenal.reloads[1]>0,"empty attempts warn once and automatically reload")
 screen._update_weapon_button(screen.weapons[1],1,"2")
 check(screen.weapons[1].self_modulate.r>screen.weapons[1].self_modulate.g,"empty weapon card turns red")
 check(screen.weapons[1].get_node("Card/Ammo").text.contains("%.1fs"%arsenal.reloads[1]),"weapon card shows automatic reload countdown")
 arsenal.reload_weapon(1);arsenal.step(30)
 check(a.ammo[1]==cap and arsenal.reserves[1]==cap*4,"reload transfers finite reserve ammo with zero EN")
 a.ammo[1]=0;arsenal.reserves[1]=2;arsenal.reload_weapon(1);arsenal.step(30)
 check(a.ammo[1]==2 and arsenal.reserves[1]==0,"partial reload cannot create ammunition")
 a.ammo[1]=0;arsenal.reload_weapon(1)
 check(arsenal.reloads[1]==0,"no reload without reserve")
 arsenal.resupply(10)
 check(arsenal.reserves[1]==cap*2,"base supply restores one magazine every five seconds")
 arsenal.jobs=[{"payload":{"volley":{"schedule":[]},"locksActions":false},"remaining":3,"slot":1}]
 check(not arsenal.action_locked(),"ordinary scheduled weapon does not lock movement")
 arsenal.jobs[0].payload.locksActions=true
 check(arsenal.action_locked(),"explicit boolean enables action lock")
 arsenal.jobs.clear();arsenal.reset();a.slot=0;a.order_fire=true
 arsenal.step(0.01)
 check(arsenal.combo==0,"first click starts first melee stage")
 var first:Dictionary=arsenal.weapon(0).combos[0]
 arsenal.step(float(first.get("hitEnd",0.4))+0.1)
 check(arsenal.combo==0 and not arsenal.combo_buffered,"holding first click does not auto chain")
 a.order_fire=false;arsenal.step(0.01);a.order_fire=true;arsenal.step(0.01);arsenal.step(0.01)
 check(arsenal.combo==1,"new player click chooses second stage timing")
 var serial:int=arsenal.serial
 a.clash={"held":false};a.order_fire=false;arsenal.step(0.1);a.order_fire=true;arsenal.step(0.1)
 check(arsenal.serial==serial,"clash tapping cannot replay melee animation")
 a.clash.clear()
 check(a.pilot_label()==session.pilot_name and a.role_badge!=null,"overhead HUD uses pilot name and role badge")
 for event in ["daze","stagger","shieldBreak","empty"]:
  screen._combat_event(a,event,{})
  check(not screen.hud.get_node("WarningCutin").text.is_empty() and not screen.hud.get_node("WarningCutin").text.contains("⚠"),"warning cutin "+event)
  a.secondary_slot=-1;screen.deploying=false;screen._process(0.2)
 check(screen.hud.get_node("WeaponBar/Secondary").visible and screen.hud.get_node("WeaponBar/Secondary").disabled,"empty secondary slot remains visible")
 screen._layout()
 check(is_equal_approx(screen.hud.get_node("Vitals").get_rect().end.x-screen.hud.get_node("UnitIdentity").position.x,screen.weapon_bar.size.x),"combined identity and vitals width matches weapon panel")
 check(is_equal_approx(screen.hud.get_node("Vitals").position.y,screen.weapon_bar.position.y),"vitals and weapon panel share bottom row")
 screen.queue_free();await process_frame
 print("BATTLE FEEDBACK ",checks," checks, ",failures," failures")
 quit(failures)
