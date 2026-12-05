extends SceneTree
var checks:=0
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,title:String):
 checks+=1;print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func run():
 root.size=Vector2i(1280,720)
 var s=root.get_node("Session");s.reset_formation();s.create_room();s.room.team_size=1;s.room.enemies=1
 var screen=load("res://scenes/battle/battle_screen.tscn").instantiate();root.add_child(screen)
 screen.set_process(false);screen.set_physics_process(false)
 var world=screen.world;world.set_physics_process(false)
 var a=world.player;a.configure(s.default_config("RGM_79"));a.entry_remaining=0
 var controller=load("res://scripts/components/weapon_controller.gd")
 for spec in [["beam_gun_single",40],["beam_shotgun",15],["beam_rifle_single",25]]:
  check(controller.magazine_capacity({"template":spec[0],"type":"beam","tuning":{"magazine":0}})==spec[1],"beam magazine capacity "+spec[0])
 var gun:=1
 for slot in range(a.weapon_ids.size()):
  if a.weapon_data(slot).get("template")=="beam_gun_single":gun=slot;break
 check(a.ammo[gun]==0 and a.arsenal.reserve_capacity(gun)==40,"spray gun uses heat and forty total reserve shots")
 a.arsenal.reserves[gun]=0;a.arsenal.resupply(5)
 check(a.arsenal.reserves[gun]==8,"supply pulse adds one fifth of maximum reserve")
 a.configure(s.default_config("RX_75"))
 for slot in range(a.weapon_ids.size()):
  if not a.weapon_data(slot).has("mortar"):continue
  var maximum:int=a.arsenal.reserve_capacity(slot)
  a.arsenal.reserves[slot]=0;a.arsenal.resupply(5)
  check(a.arsenal.reserves[slot]==floori(maximum/5.0),"mortar receives one fifth, not a full magazine")
  a.arsenal.resupply(20)
  check(a.arsenal.reserves[slot]==maximum,"five pulses fill all mortar reserve exactly")
  break
 a.configure(s.default_config("RGM_79"));a.entry_remaining=0;a.invulnerable=0;a.shield_hp=0;a.model.unit.defenses={};a.facing=PI
 a.visual.attack_clip="OnShoot";a.visual.clock=12
 a.apply_weapon_hit({"damage":1,"nativePayload":{"DpDamage":800}},a.position+Vector2.LEFT*100,null)
 check(a.visual.state_clip=="Common_Daze" and a.visual.attack_clip.is_empty() and a.visual.clock==0,"stagger interrupts attack and starts animation at zero")
 a.visual.advance_animation(0.2);a.visual.update_pose(0)
 check(a.visual.current_pose==a.visual.pose_for("Common_Daze",0.2,false),"stagger pose is actually rendered")
 screen.deploying=false;screen.deployment.hide();screen.message_panel.hide();screen.tactical.hide();screen.battle_chat.close();world.suspended=false
 screen._update_cursor()
 if DisplayServer.get_name()!="headless":check(Input.mouse_mode==Input.MOUSE_MODE_HIDDEN,"battle hides system cursor")
 var key:=InputEventKey.new();key.keycode=KEY_ESCAPE;key.physical_keycode=KEY_ESCAPE;key.pressed=true
 screen._input(key)
 check(is_instance_valid(screen.settings_overlay),"ESC opens actual settings panel")
 for setting in ["master","music","sfx","footsteps","propulsion"]:
  var grid=screen.settings_overlay.tabs.get_node("Sound/"+setting+"Row/"+setting)
  check(grid.cells.size()==10,"ten volume cells: "+setting)
  grid.cells[6].pressed.emit();check(is_equal_approx(float(s.settings[setting]),0.7),"volume cell sets seventy percent")
  grid.get_node("Mute").pressed.emit();check(s.settings[setting]==0,"disable sets zero volume")
 screen._input(key);check(not is_instance_valid(screen.settings_overlay),"ESC closes settings")
 a.boost_heat=0;screen.boost_display=-1;screen._update_boost(0.016)
 a.boost_heat=50;screen._update_boost(0.016)
 var bar=screen.hud.get_node("Thruster")
 check(is_equal_approx(bar.value,bar.max_value-50) and bar.step==0,"thruster consumption immediately reflects actual fuel without false remainder")
 check(bar.get_child(0).text=="","thruster has no numeric label")
 screen._combat_event(a,"empty",{})
 check(screen.hud.get_node("WarningCutin").text=="弹药不足","empty magazine cutin says ammunition insufficient")
 screen.queue_free();await process_frame
 print("RELEASE 015 ",checks," checks, ",failures," failures");quit(failures)
