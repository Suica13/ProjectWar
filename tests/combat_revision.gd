extends SceneTree
var failures := 0
var checks := 0
func _initialize(): call_deferred("run")
func check(value,title):
 checks += 1
 print("PASS: " if value else "FAIL: ",title)
 if not value: failures += 1
func run():
 root.size = Vector2i(1280,720)
 var session = root.get_node("Session"); session.reset_formation(); session.create_room(); session.settings.particles=true; session.room.team_size=7;session.room.enemies=6
 var screen = load("res://scenes/battle/battle_screen.tscn").instantiate();root.add_child(screen)
 var world = screen.world; world.set_physics_process(false);screen.set_physics_process(false);screen.set_process(false)
 var a=world.player;var b=world.actors[7]
 var spawn_counts := [0,0,0,0,0,0]
 for actor in world.actors:
  if actor.is_player: continue
  var best := INF;var nearest := -1
  for i in range(session.city.bases.size()):
   var base: Dictionary=session.city.bases[i]
   if int(base.owner)!=actor.team: continue
   var distance: float=actor.position.distance_squared_to(Vector2(base.x,base.y))
   if distance<best:best=distance;nearest=i
  spawn_counts[nearest]+=1
 check(spawn_counts == [2,2,2,2,2,2],"AI evenly distributed across three bases per team")
 var terrain: Sprite2D=world.city.get_children().filter(func(node):return node is Sprite2D and node.region_enabled)[0]
 check(terrain.region_rect.end.x <= terrain.texture.get_width() and terrain.region_rect.end.y<=terrain.texture.get_height(),"terrain source rect never exceeds actual pixel dimensions")
 check(terrain.region_rect.size*terrain.scale == Vector2(1024,1024),"512 pixel terrain scales to 1024 world units")
 check(session.city.sprites.size()==115,"five capture structures and five lights included")
 var cache=root.get_node("MapCache");cache.age=0;var rev:int=cache.revision;cache._process(0.9)
 check(cache.revision==rev,"map snapshot does not update before one second")
 cache._process(0.11);check(cache.revision==rev+1,"map snapshot updates once per second")
 check(screen.hud.get_node("Radar").backdrop.texture == screen.deployment.find_child("Map",true,false).backdrop.texture,"radar and deployment share atlas texture")
 a.configure(session.default_config("RGM_79"));b.configure(session.default_config("RGM_79"));a.position=Vector2(4000,3000);b.position=Vector2(4300,3000)
 a.invulnerable=0;b.invulnerable=0;b.shield_hp=0;b.facing=PI;b.model.unit.defenses={}
 var maximum:float=b.model.unit.duel.dpMax;var threshold:float=maximum*float(b.model.unit.duel.get("dazeThresholdRate",0.75))
 b.apply_weapon_hit({"damage":1,"nativePayload":{"DpDamage":threshold+1}},a.position,a)
 check(b.stun_remaining>0 and not b.health.knocked_down,"DP threshold produces small stagger")
 b.health.step(0.2);var remaining:float=b.stun_remaining
 b.apply_weapon_hit({"damage":1,"nativePayload":{"DpDamage":1},"statusStun":9},a.position,a)
 check(is_equal_approx(b.stun_remaining,remaining),"small stagger cannot be restarted by DP or stun status")
 b.apply_weapon_hit({"damage":1,"nativePayload":{"DpDamage":maximum}},a.position,a)
 check(b.health.knocked_down,"small stagger can upgrade to large stagger")
 b.health.step(0.2);remaining=b.stun_remaining
 b.apply_weapon_hit({"damage":1,"nativePayload":{"DpDamage":maximum},"statusStun":9},a.position,a)
 check(is_equal_approx(b.stun_remaining,remaining),"large stagger cannot restart or extend")
 b.health.step(remaining+0.01)
 check(b.dp==0 and b.stun_remaining==0 and not b.health.knocked_down and b.visual.state_clip.is_empty(),"large stagger end clears DP and all stagger state")
 b.health.protection=0;b.dp=0;b.apply_weapon_hit({"damage":1,"nativePayload":{"DpDamage":threshold+1}},a.position,a);b.health.step(b.stun_remaining+0.01)
 check(b.dp==0 and b.visual.state_clip.is_empty(),"small stagger end also clears DP")
 a.slot=1;b.velocity=Vector2(0,100)
 var lead:Vector2=screen.Aim.lead(a,b)
 check(lead.y>b.position.y,"ranged lock computes projectile interception")
 a.slot=0;check(screen.Aim.lead(a,b)==b.position,"melee lock targets actor directly")
 a.slot=1;a.arsenal.channel_remaining=2;var slot:int=a.slot
 world._apply_command(a,{"move":Vector2.RIGHT,"boost":true,"slot":0,"reload":true,"secondary":true,"system":true,"flight":true,"transform":true})
 check(a.slot==slot and a.order_move==Vector2.ZERO and not a.order_boost and not a.order_secondary and not a.order_system and not a.order_transform,"channel blocks all conflicting authoritative inputs")
 a.switch_weapon(0);a.arsenal.cycle_secondary();check(a.slot==slot,"direct switch cannot bypass channel")
 a.arsenal.channel_remaining=0;a.order_move=Vector2.RIGHT;a.order_aim=Vector2.RIGHT;a.motor.step(1.0/60);var speed:float=a.velocity.length();a.order_move=Vector2.ZERO;a.motor.step(1.0/60)
 check(a.velocity.length()>0 and a.velocity.length()<speed,"release retains decaying inertia")
 a.order_boost=true;a.motor.step(1.0/60)
 check(a.boosting and a.boost_heat>=20,"boost ignition consumes start fuel")
 world.propulsion_fx.step(0.04);check(not world.propulsion_fx.trails.is_empty(),"boost emits mounted exhaust trails")
 a.order_boost=false;a.motor.step(1.0/60);a.elevation=5;world.propulsion_fx.bursts.clear();a.UnitEnvironment.step(a,0.1);check(world.propulsion_fx.bursts.size()==1,"boost descent emits one landing effect")
 check(world.propulsion_fx.bursts.back().height==4.0 and world.propulsion_fx.bursts.back().count==12,"low landing uses actual drop height and fewer sparks")
 a.elevation=90;a.landing_peak=90
 for i in range(12): a.UnitEnvironment.step(a,0.1)
 check(world.propulsion_fx.bursts.back().height==89.0 and world.propulsion_fx.bursts.back().count==24,"high landing remembers peak height and caps sparks at half the old count")
 check(world.propulsion_fx.landing_count(1000)==24,"extreme height cannot exceed landing particle budget")
 a.boost_heat=125;a.boosting=true;a.order_boost=true;a.motor.step(1.0/60)
 check(a.boost_exhausted and not a.boosting,"empty thruster enters overheat")
 a.order_boost=false;a.motor.step(10);check(not a.boost_exhausted,"overheat clears only after recovery")
 var p0:Dictionary=a.visual.pose_for("OnMovingWalk",0.1);var p1:Dictionary=a.visual.pose_for("OnMovingWalk",0.1+1.0/60)
 check(p0!=p1,"walk samples no longer quantized to 30 FPS")
 screen.selection_remaining=0;screen._deploy();screen.intro_remaining=0;world.suspended=false;screen._combat_event(a,"killScore",{"score":475});screen._process(0.1)
 var feed=screen.hud.get_node("ScorePopup")
 check(feed.visible and feed.rows[0].text.ends_with("+475"),"kill score presentation visible")
 screen._combat_event(a,"baseScore",{"score":10});screen._process(0.1)
 check(feed.rows.size()==2 and feed.rows[0].text.ends_with("+10") and feed.rows[1].text.ends_with("+475"),"separate awards scroll down")
 check(screen.player_marker.material==screen.ring_material and screen.hud.has_node("Vitals/Thruster"),"thruster shown on the ring and under HP")
 for i in range(4):await process_frame
 screen._layout()
 check(is_equal_approx(screen.weapon_bar.get_rect().get_center().x,screen.size.x/2) and screen.weapon_bar.get_rect().end.y<=720,"weapon panel aligns bottom center at 720p")
 a.configure(session.default_config("RGM_79"));b.configure(session.default_config("RGM_79"))
 a.position=Vector2(4000,3000);b.position=Vector2(4100,3000);a.facing=0;b.facing=PI;a.invulnerable=0;b.invulnerable=0
 a.slot=0;b.slot=0;a.arsenal.trigger(0);b.arsenal.trigger(0);a.arsenal.combo_age=0.2;b.arsenal.combo_age=0.2
 world.spatial.rebuild(world.actors)
 world.projectile_system.melee(a,Vector2.RIGHT,a.arsenal.melee_payload)
 check(not a.clash.is_empty(),"real melee contact enters clash before damage")
 screen._process(0.1)
 check(screen.hud.get_node("Clash").visible and screen.hud.get_node("Clash/OwnPortrait").texture!=null and screen.hud.get_node("Clash/EnemyPortrait").texture!=null,"clash HUD binds both portraits and progress")
 check(not a.try_fire(),"clash disallows starting another weapon action")
 a.clash.clear();b.clash.clear();a.stun_remaining=0;a.entry_remaining=0;a.order_fire=false;a.order_boost=false
 a.abilities.evasion=a.abilities.EVASION_DURATION;a.abilities.evade_direction=Vector2.DOWN
 var rotation_sum:=0.0
 for i in range(7):
  a.tick(a.abilities.EVASION_DURATION/7.0)
  var angle:float=a.abilities.evasion_rotation()
  check(is_equal_approx(angle,TAU*(1.0-pow(1.0-float(i+1)/7.0,2.0))) or (i==6 and a.abilities.evasion==0),"evasion spin advances through one full turn: %d" % i)
  if i<6:check(a.velocity.is_equal_approx(Vector2.DOWN*300) and is_equal_approx(a.visual.rotation,a.facing+angle),"spin keeps evade direction and applies after native motor")
 a.abilities.evasion=0;a.tick(0.01)
 check(is_equal_approx(a.visual.rotation,a.facing),"evasion restores normal facing on completion")
 screen.queue_free();await process_frame;await process_frame
 print("COMBAT REVISION ",checks," checks, ",failures," failures");quit(failures)
