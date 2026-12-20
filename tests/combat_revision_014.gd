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
 var world=load("res://scripts/battle_world.gd").new();root.add_child(world);world.set_physics_process(false);world.ai_enabled=false
 var a=world.player;a.invulnerable=0;a.shield_hp=0;a.guarding=false
 a.model=a.model.duplicate(true)
 a.model.unit.defenses={"shell":{"percent":20.0,"flat":30.0},"beam":{"percent":10.0,"flat":5.0},"melee":{"percent":25.0,"flat":20.0},"dp":{"percent":20.0,"flat":10.0}}
 for spec in [["shell",770.0],["beam",895.0],["melee",730.0],["meleeShell",770.0],["meleeBeam",895.0]]:
  a.hp=10000;a.apply_weapon_hit({"damageComponents":{spec[0]:1000.0}},a.position,null)
  check(is_equal_approx(10000-a.hp,spec[1]),"percent and flat armor apply to "+spec[0])
 a.hp=10000;a.dp=0;a.apply_weapon_hit({"damage":1000,"nativePayload":{"DpDamage":100.0}},a.position,null)
 check(is_equal_approx(a.dp,70),"DP percent and flat resistance apply")
 a.hp=10000;a.abilities.evasion=0.5;a.apply_weapon_hit({"damage":1000,"type":"shell"},a.position,null)
 check(is_equal_approx(10000-a.hp,385),"evasion halves post-armor damage without invulnerability")
 a.dp=0;a.apply_weapon_hit({"damage":0,"nativePayload":{"DpDamage":100.0}},a.position,null)
 check(is_equal_approx(a.dp,35),"evasion halves final DP after percent and flat armor")
 a.abilities.evasion=0;a.dp=0;a.apply_weapon_hit({"damage":0,"nativePayload":{"DpDamage":100.0}},a.position,null)
 check(is_equal_approx(a.dp,70),"DP damage returns to normal after evasion")
 a.abilities.evasion=0;a.hp=10000;a.tackle_remaining=0.5
 a.apply_weapon_hit({"damage":1000,"type":"melee"},a.position,null)
 check(is_equal_approx(10000-a.hp,365),"tackle halves final melee damage")
 a.hp=10000;a.apply_weapon_hit({"damage":1000,"type":"shell"},a.position,null)
 check(is_equal_approx(10000-a.hp,770),"tackle does not reduce ranged HP damage")
 a.tackle_remaining=0;a.boosting=true;a.velocity=Vector2(100,0);a.motor.boost_impulse_pending=true
 a.motor.apply_start_impulse(Vector2.RIGHT,100)
 var first:Vector2=a.velocity
 a.motor.apply_start_impulse(Vector2.UP,100)
 check(a.velocity==first and first.x>100 and first.y==0,"startup impulse runs once and cannot turn at an acute angle")
 a.configure(session.default_config("RX_75R"))
 check(a.motor.boost_allowed,"mass production Guntank enables thruster")
 for weapon in a.model.weapons:
  for combo in weapon.get("combos",[]):check(str(combo.clip).begins_with("Common_Melee_"),"Guntank melee uses arm attack animations")
 var balance=load("res://scripts/core/weapon_balance.gd")
 var model={"unit":{"id":"test"},"weapons":[{"id":"mortar","damage":100.0,"explosionDamage":100.0,"mortar":{"range":1000.0},"damageComponents":{"shell":100.0},"damageProfile":{"area":{"components":{"shell":100.0}}}},{"id":"ZN_MS_06K_BigGun","damage":100.0,"tuning":{"interval":1.0}}]}
 balance.apply(model)
 check(model.weapons[0].damage==200 and model.weapons[0].damageProfile.area.components.shell==200 and model.weapons[0].mortar.range==1200,"mortar doubles direct and area damage and adds 200 range")
 check(model.weapons[1].damage==75 and model.weapons[1].tuning.interval==3,"Zaku Big Gun damage and interval adjusted")
 var icon=load("res://assets/ui/abilities/EmergencyEvasionController.png")
 check(icon is Texture2D,"original evasion icon imports successfully")
 world.queue_free();await process_frame;await process_frame
 print("COMBAT REVISION ",checks," checks, ",failures," failures");quit(failures)
