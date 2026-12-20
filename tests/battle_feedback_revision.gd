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
 for key in ["EN","Shield","DP"]:check(not screen.hud.has_node("Vitals/"+key),"HUD omits "+key)
 check(screen.hud.get_node("Vitals/HP").value==a.hp,"HUD displays durability")
 var initial_hp:float=a.hp
 var amount:Label=screen.hud.get_node("Vitals/HP/Amount")
 for current in [initial_hp,initial_hp*0.5,0.4,-10.0]:
  a.hp=current
  screen._update_instruments(0.0)
  check(amount.text=="%d / %d"%[maxi(0,ceili(current)),ceili(a.attributes.hp)],"HUD shows remaining and maximum durability for "+str(current))
 a.hp=initial_hp
 screen._update_instruments(0.0)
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
 screen._update_instruments(0.01)
 check(screen.primary_card.recovering and screen.primary_card.fill==0,"automatic reload starts with red icon")
 check(screen.primary_card.ammo_label.text=="0/%d"%arsenal.reserves[1],"ammo counts remain visible during reload")
 arsenal.step_timers_script(arsenal.plans[1].reload_time/2)
 screen._update_instruments(0.01)
 check(is_equal_approx(screen.primary_card.fill,0.5),"reload fills halfway from left")
 arsenal.reload_weapon(1);arsenal.step(30)
 check(a.ammo[1]==cap and arsenal.reserves[1]==cap*4,"reload transfers finite reserve ammo with zero EN")
 screen._update_instruments(0.01)
 check(screen.primary_card.fill==1 and screen.primary_card.flash_left>0,"reload completion flashes yellow")
 screen._update_instruments(0.25)
 check(screen.primary_card.flash_left==0,"yellow flash expires")
 a.ammo[1]=int(cap/2)
 screen._update_instruments(0.01)
 check(is_equal_approx(screen.primary_card.fill,float(a.ammo[1])/cap) and not screen.primary_card.recovering,"magazine fraction sets normal fill")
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
 check(screen.secondary_card.visible and screen.secondary_card.disabled and screen.secondary_card.picture.texture==null and screen.secondary_card.get_node("Empty").visible,"unequipped secondary panel persists with no stale icon or touch target")
 screen._layout()
 var vitals=screen.hud.get_node("Vitals").get_global_rect()
 check(screen.secondary_card.get_global_rect().end.x<vitals.position.x,"secondary left of durability")
 check(screen.primary_card.get_global_rect().position.x>vitals.end.x,"primary right of durability")
 a.slot=0
 var blade:Dictionary=a.weapon_data(0)
 arsenal.weapon_ready[0]=0.5*float(blade.get("recovery",blade.get("tuning",{}).get("interval",0.75)))
 arsenal.switch_remaining=0
 screen._update_instruments(0.01)
 check(screen.primary_card.ammo_label.text=="∞" and screen.primary_card.recovering and is_equal_approx(screen.primary_card.fill,0.5),"melee shows infinity and cooldown fraction")
 a.slot=1
 screen._update_instruments(0.01)
 check(screen.primary_card.flash_left==0 and not screen.primary_card.recovering,"switching weapons cancels cooldown display without a flash")
 screen.queue_free();await process_frame
 print("BATTLE FEEDBACK ",checks," checks, ",failures," failures")
 quit(failures)
