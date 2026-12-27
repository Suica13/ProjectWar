extends SceneTree
var failures := 0
var checks := 0
func _initialize(): call_deferred("run")
func check(value, title):
 checks += 1
 print("PASS: " if value else "FAIL: ", title)
 if not value: failures += 1
func run():
 var session = root.get_node("Session")
 session.reset_formation(); session.create_room(); session.room.team_size = 3; session.room.enemies = 1
 var screen = load("res://scenes/battle/battle_screen.tscn").instantiate(); root.add_child(screen)
 screen.set_process(false); screen.set_physics_process(false)
 var w = screen.world; w.set_physics_process(false)
 screen.selection_remaining = 0; screen._deploy(); screen.intro_remaining = 0; w.suspended = false
 var a = w.player; a.invulnerable = 0
 screen._combat_event(a, "hit", {}); check(screen.impact == 0, "ordinary damage does not shake camera")
 screen._combat_event(a, "shieldBreak", {}); check(screen.impact > 0, "shield destruction shakes camera")
 a.hp = 10
 a.apply_weapon_hit({"trueDamage":20,"damage":20}, a.position, null)
 check(a.hp == -10 and not a.exploded, "lethal overkill retained without instant explosion")
 check(a.collision_layer == 2, "wreck keeps collision")
 check(screen.deploying and not screen.deployment.visible, "death transition initially hides deployment")
 w.spatial.rebuild(w.actors)
 check(a in w.spatial.nearby_damage(a.position,100), "wreck included in damage queries")
 check(a not in w.spatial.nearby(a.position,100), "wreck excluded from AI living queries")
 var kills = w.kills
 a.apply_weapon_hit({"trueDamage":a.attributes.hp*.25,"damage":1}, a.position, null)
 check(a.exploded and not a.visual.visible, "negative quarter health immediately explodes")
 check(w.kills == kills, "wreck damage never awards a second kill")
 var contact = w.actors.back()
 contact.set_deployment_pending(false)
 contact.position = a.position + Vector2(20,0)
 var transition: Dictionary = a.model.presentation.deathTransition
 var effects = screen.hud.get_node("ScreenEffects")
 var static_frames := {}
 for tick in range(3 * 60):
  var alpha: float = effects.death_black_alpha(transition, tick / 60.0 - screen.death_black_time())
  if alpha > 0.0: static_frames[int(alpha * transition.frames)] = true
 check(static_frames.size() == int(transition.frames), "all 18 static frames play at 60 Hz")
 check(is_equal_approx(effects.death_black_alpha(transition, -0.72), 0.5), "static darkens gradually over 1.44 seconds")
 screen._process(2.99)
 w.fog_of_war.refresh(w)
 check(w.fog_of_war.death_view and not contact.fog_hidden and not screen.spectating and w.camera_target == null, "immediate explosion still sees the field at 2.99 s")
 screen._process(0.01)
 check(not w.fog_of_war.death_view and screen.spectating and w.camera_target != null, "replay hands off to teammate at three seconds")
 check(effects.death_black_alpha(transition, 0.0) == 1.0 and effects.death_black_alpha(transition, 2.0) == 1.0, "camera handoff stays black for two seconds")
 check(is_equal_approx(effects.death_black_alpha(transition, 2.32), 0.5) and is_zero_approx(effects.death_black_alpha(transition, 2.64)), "teammate view fades in over 0.64 seconds")
 screen._process(screen.death_transition_duration()-3.0+.01)
 check(screen.spectating and screen.selection_remaining > 10.9 and not screen.deployment.visible, "ten second spectator gate starts after transition")
 check(is_instance_valid(w.camera_target) and w.camera_target != a, "camera follows nearest living teammate")
 var target = w.camera_target
 check(w.fog_of_war!=null and w.fog_of_war.observer==target, "spectating uses followed pilot's sight")
 await process_frame
 await process_frame
 check(screen.spectator_bar.visible and screen.spectator_bar.get_node("Bar/Observer/Pilot").text==target.pilot_label(),"observer strip identifies teammate")
 press_button(screen.spectator_bar.get_node("Bar/Next"))
 check(w.camera_target != target, "next teammate selected")
 check(w.fog_of_war.observer==w.camera_target, "next teammate switches sight immediately")
 press_button(screen.spectator_bar.get_node("Bar/Previous"))
 check(w.camera_target == target, "previous teammate selected")
 screen._cycle_spectator(1)
 check(w.camera_target!=target,"spectator key cycling preserved")
 screen._cycle_spectator(-1)
 screen._process(9.8); check(not screen.deployment.visible, "deployment still hidden before ten seconds")
 screen._process(1.3); check(screen.deployment.visible and screen.selection_remaining == 0, "deployment appears at one-second blackout after spectating")
 for other in w.actors:
  if other != a and other.team == a.team: other.hp = 0
 screen._cycle_spectator(0); check(w.camera_target == null, "no teammates fallback is safe")
 a.restore(); a.invulnerable = 0; screen.deploying = false; w.gauge[a.team] = 1
 a.apply_weapon_hit({"trueDamage":a.attributes.hp+1,"damage":1}, a.position, null)
 screen._process(1)
 check(w.ended and not screen.deploying and screen.hud.has_node("BattleResult"), "zero gauge death shows result without reopening deployment")
 check(not screen.spectator_bar.visible,"observer controls close with match")
 check(not screen.resume_button.visible, "result cannot resume finished battle")
 print("CHECKS ",checks," FAILURES ",failures)
 quit(1 if failures else 0)

func press_button(button: Button):
 var event:=InputEventMouseButton.new()
 event.position=button.get_global_rect().get_center()
 event.button_index=MOUSE_BUTTON_LEFT
 event.pressed=true
 root.push_input(event,true)
 event.pressed=false
 root.push_input(event,true)
