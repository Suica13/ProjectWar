extends SceneTree
var failed := 0
var checks := 0
func _initialize() -> void: call_deferred("run")
func check(value: bool, title: String) -> void:
 checks += 1
 print(("PASS: " if value else "FAIL: ") + title)
 if not value: failed += 1
func run() -> void:
 var session = root.get_node("Session")
 session.reset_formation(); session.create_room(); session.room.team_size=1; session.room.enemies=1
 var world=load("res://scripts/battle_world.gd").new(); root.add_child(world)
 world.set_physics_process(false); world.ai_enabled=false
 await physics_frame
 var a=world.player; var b=world.actors[1]
 a.configure(session.default_config("RGM_79")); b.configure(session.default_config("RGM_79"))
 a.position=Vector2(4000,3000); b.position=Vector2(4100,3000)
 a.invulnerable=0; b.invulnerable=0; a.facing=0; b.facing=PI
 check(world.melee_system.tackle_grade(a)==1,"GM has source MOD level-one tackle")
 a.configure(session.default_config("RX_75"))
 check(world.melee_system.tackle_grade(a)==2,"Guntank has source MOD level-two tackle")
 a.entry_remaining=0; a.stun_remaining=0; a.boost_exhausted=false
 a.boost_heat=a.motor.boost_capacity-50
 check(world.melee_system.try_tackle(a) and a.boost_heat==a.motor.boost_capacity and a.boost_exhausted,"level-two tackle with less than 100 remaining overheats")
 a.configure(session.default_config("Type61"))
 check(world.melee_system.tackle_grade(a)==0 and not world.melee_system.try_tackle(a),"tank without melee cannot tackle")
 a.configure(session.default_config("RGM_79")); a.set_deployment_pending(false)
 a.boost_heat=5.0
 world.submit_command(a.actor_id,{"tackle":true})
 check(world.commands.get(a.actor_id,{}).get("tackle",false),"local transport preserves E tackle command")
 world._apply_command(a,world.commands[a.actor_id])
 check(a.tackle_remaining>0 and a.boost_heat==130 and not a.boost_exhausted,"E command spends 125 thruster points")
 world.commands.clear()
 a.visual.moving=true
 a.visual.update_pose(0.45)
 a.tackle_remaining=0
 a.visual.update_pose(0.0)
 check(a.visual.current_pose.LeftLeg.y==a.visual.current_pose.Body.y,"coasting does not replace tackle legs with a walk")
 a.visual.moving=false
 a.visual.update_pose(0.16)
 var halfway:Dictionary=a.visual.current_pose
 var idle:Dictionary=a.visual.pose_for("Common_Idle",0.0)
 var push:Dictionary=a.visual.pose_for("Common_Push_A",0,false)
 for bone in ["Body","Pelvis","LeftLeg","RightLeg","LeftFoot","RightFoot"]:
  var mid_y:=lerpf(float(push[bone].y),float(idle[bone].y),0.5)
  check(is_equal_approx(halfway[bone].y,mid_y),"halfway from tackle to stationary rest for "+bone)
 a.visual.update_pose(0.18)
 check(a.visual.attack_clip.is_empty(),"recovery releases idle pose")
 a.configure(session.default_config("RGM_79")); b.configure(session.default_config("RGM_79"))
 a.position=Vector2(4000,3000); b.position=Vector2(4060,3000)
 for actor in [a,b]:
  actor.slot=actor.model.main_slots[0]
  actor.arsenal.trigger(actor.slot)
  actor.velocity=Vector2(245,-33);actor.knockback=Vector2(120,75)
  actor.order_move=Vector2.RIGHT;actor.order_boost=true
  actor.motor.boost_impulse_pending=true
  actor.visual.replica_lead=Vector2(18,0)
 a.arsenal.combo_age=.2; b.arsenal.combo_age=.2
 check(world.melee_system.try_clash(a,b),"clash engages")
 check(is_equal_approx(a.position.distance_to(b.position),88.0) and ((a.position+b.position)*.5).is_equal_approx(Vector2(4030,3000)),"clash opens a half-body gap around the original midpoint")
 var blade_contacts:Array[Vector2]=[]
 var directions:Array[Vector2]=[]
 for actor in [a,b]:
  check(actor.velocity.is_zero_approx() and actor.knockback.is_zero_approx() and not actor.motor.boost_impulse_pending and not actor.order_boost and actor.order_move.is_zero_approx() and actor.visual.replica_lead.is_zero_approx(),"clash cancels pending boost, drift and render lead")
  actor.visual.update_pose(0)
  actor.visual.update_pose(0)
  for saber in actor.visual.energy_sabers.values():
   if not saber.sprite.visible: continue
   blade_contacts.append(saber.sprite.to_global(Vector2(0,saber.grip.x-8)))
   directions.append(saber.sprite.global_transform.y.normalized())
 check(blade_contacts.size()==2 and blade_contacts[0].distance_to(blade_contacts[1])<1.0 and absf(directions[0].dot(directions[1]))<.5,"both displayed blades cross inside their cutting edges")
 check(a.visual.current_pose.get("Body",{}).get("dir",0)==-30.0,"clash forces dedicated pose")
 var arm:float=a.visual.current_pose.RightArm.dir
 var fixed=a.position
 a.position+=Vector2(80,0); world.melee_system.step(.016)
 check(a.position.distance_to(fixed)<.01,"clash holds fixed position")
 a.visual.update_pose(0)
 check(absf(a.visual.current_pose.RightArm.dir-arm)>0.01 and absf(a.visual.current_pose.RightArm.dir-arm)<2.1,"clash vibrates only the weapon arm")
 var ai_progress_before:float=a.clash.record.progress
 for frame in range(60):world.melee_system.step(0.016)
 check(not a.clash.is_empty() and absf(a.clash.record.progress-ai_progress_before)<0.5,"AI clash presses are paced without instant victory")
 var base_gain:float=world.melee_system.clash_press_gain(a)
 a.model.unit=a.model.unit.duplicate(true)
 a.model.unit.attackBonuses={"melee":100.0}
 check(world.melee_system.clash_press_gain(a)>base_gain*1.5,"melee attack bonus increases each clash press")

 world.melee_system._release(a);world.melee_system._release(b);world.melee_system.clashes.clear()
 a.configure(session.default_config("RGM_79")); b.configure(session.default_config("RGM_79"))
 a.set_deployment_pending(false);b.set_deployment_pending(false)
 a.position=Vector2(4000,3000); b.position=Vector2(4045,3000)
 a.invulnerable=0;b.invulnerable=0;a.facing=0;b.facing=PI
 a.slot=0;b.slot=0;b.arsenal.trigger(0)
 check(world.melee_system.try_tackle(a),"tackle starts")
 world.spatial.rebuild(world.actors);world.melee_system.step(.016)
 check(a.tackle_remaining==0 and a.arsenal.melee_active() and not a.arsenal.special_stage.is_empty(),"tackle counters melee target")
 check(a.position.distance_to(b.position)<60 and b.stun_remaining>0,"tackle counter aligns and staggers target")
 a.configure(session.default_config("MS_09"));a.position=Vector2(4000,3000);a.invulnerable=0
 check(a.motor.hover,"hover unit detected")
 a.visual.boosting=true; a.visual.moving=false; a.elevation=5
 var hover_state:Dictionary=a.visual.visibility_state()
 check(hover_state.moving and hover_state.onLand,"hover effect remains active at ground boost elevation")
 a.shield_hp=0; a.dp=0; a.tackle_remaining=0
 var probe:Dictionary={"type":"shell","trueDamage":0,"damageProfile":{"direct":{"dp":200.0}}}
 a.health.apply(probe,a.position+Vector2(100,0),b)
 var normal_dp:float=a.dp
 a.dp=0; a.tackle_remaining=1
 a.health.apply(probe,a.position+Vector2(100,0),b)
 check(normal_dp>0 and absf(a.dp-normal_dp*0.5)<0.01,"tackle halves final DP damage")
 a.tackle_remaining=0
 a.position=Vector2(4000,3000); a.velocity=Vector2.ZERO; a.order_move=Vector2.RIGHT; a.order_boost=true; a.boosting=true; a.boost_exhausted=false; a.boost_heat=0; a.motor.boost_held=true
 a.motor.step(0.016)
 var hover_velocity:float=a.velocity.length()
 a.position=Vector2(4000,3000); a.velocity=Vector2.ZERO; a.boosting=true; a.boost_exhausted=false; a.boost_heat=0; a.motor.boost_held=true
 var standard:Dictionary=a.model.duplicate(true)
 standard.unit.abilities=standard.unit.abilities.filter(func(skill):return skill.id!="hover_movement")
 a.motor.configure(standard)
 a.motor.step(0.016)
 var ordinary_velocity:float=a.velocity.length()
 check(hover_velocity>0 and ordinary_velocity>0 and absf(hover_velocity/ordinary_velocity-0.51)<0.08,"hover boost acceleration follows twofold inertia")
 a.configure(session.default_config("RGM_79"));b.configure(session.default_config("RGM_79"))
 a.position=Vector2(4000,3000);b.position=a.position+Vector2(60,0)
 world.camera.position=a.position
 a.tackle_direction=0.0;a.elevation=6;b.elevation=2
 var contacts: Array = []
 world.combat_event.connect(func(who,event,_detail):
  if event=="tackleHit":contacts.append(who))
 world.melee_system.tackle_damage(a,b)
 var bursts=world.effects.filter(func(e):return e.get("attachment",{}).has("tackle_contact"))
 check(contacts==[a] and bursts.size()==1,"one impact signal and burst for an ordinary tackle")
 if not bursts.is_empty():
  var burst:Dictionary=bursts[0]
  check(burst.position.is_equal_approx(Vector2(4030,2996)) and burst.pulse.kind==20,"tackle pulse appears at contact")
  check(not root.get_node("Catalog").effects[burst.asset].sounds.is_empty(),"contact uses an audible hit asset")
 for actor in [a,b]:
  actor.configure(session.default_config("RGM_79"))
  actor.set_deployment_pending(false)
  actor.invulnerable=0;actor.shield_hp=0;actor.entry_remaining=0
 a.position=Vector2(4000,3000);b.position=a.position+Vector2(60,0)
 b.hp=0;b.exploded=false;b.death_age=0.2
 world.spatial.rebuild(world.actors)
 a.tackle_remaining=1;a.tackle_direction=0
 world.melee_system.step_tackles(a)
 check(b.hp<0 and a.tackle_remaining==0 and b.knockback==Vector2.ZERO,"tackle damages a dying wreck without starting a clash")
 var hit_hq:=false
 for building in world.city.buildings.values():
  if not building.headquarters or building.owner==a.team:continue
  var hp_before=building.hp
  a.position=Vector2(building.wall.position.x-32,building.wall.get_center().y)
  a.tackle_remaining=1;a.tackle_direction=0
  world.spatial.rebuild(world.actors)
  world.melee_system.step_tackles(a)
  hit_hq=building.hp<hp_before and a.tackle_remaining==0
  var after:float=building.hp
  world.melee_system.step_tackles(a)
  check(building.hp==after,"one hit per tackle on HQ")
  break
 check(hit_hq,"tackle damages enemy HQ")
 a.configure(session.default_config("MS_09R"))
 var launch=load("res://scripts/ui/pegasus_launch.gd").new()
 root.add_child(launch)
 launch.setup(a)
 var launch_state:Dictionary=launch.rig.visibility_state()
 check(launch_state.moving and launch_state.thrustActive and not launch_state.onLand,"Rick Dom launches under thrust without ground contact")
 check(not launch.rig.sprites.has("Hover"),"Rick Dom hover layer is hidden in the launch rig")
 launch.free()
 var hud=load("res://scenes/battle/components/mobile_controls.tscn").instantiate()
 root.add_child(hud)
 check(hud.has_node("tackle"),"mobile tackle control exists")
 hud.queue_free();world.queue_free();await process_frame
 print("TACKLE HOVER CLASH ",checks," checks, ",failed," failures")
 quit(failed)
