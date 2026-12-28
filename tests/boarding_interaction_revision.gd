extends SceneTree
var failures := 0
func _initialize(): call_deferred("run")
func check(ok: bool, title: String):
 print("PASS: " if ok else "FAIL: ", title)
 if not ok: failures += 1
func run():
 var session = root.get_node("Session")
 session.reset_formation(); session.create_room(); session.room.team_size = 3; session.room.enemies = 1; session.select_map("NEWCITY_01")
 var screen = load("res://scenes/battle/battle_screen.tscn").instantiate(); root.add_child(screen)
 screen.set_process(false); screen.set_physics_process(false)
 var w = screen.world; w.set_physics_process(false); w.ai_enabled = false
 screen.selection_remaining = 0; screen._deploy(); screen.intro_remaining = 0; w.suspended = false
 var a = w.player
 var pad=root.get_node("Gamepad")
 TranslationServer.set_locale("zh")
 screen.deploying=false
 screen.deployment.hide()
 screen.message_panel.hide()
 screen.touch_mode=false
 pad.active=false
 w.elapsed=5
 var grid=w.city.grid
 for x in range(4,grid.region.size.x-3):
  var cell=Vector2i(x,10)
  if not grid.is_point_solid(cell) and not grid.is_point_solid(cell+Vector2i.RIGHT) and not grid.is_point_solid(cell+Vector2i.RIGHT*2):
   a.position=grid.get_point_position(cell)
   break
 a.facing=0
 a.set_deployment_pending(false)
 a.entry_remaining=0
 a.invulnerable=0
 check(w.pilots.transfer(w,a,false),"dismount")
 var own=w.pilots.hulls[a.actor_id]
 a.tick(0.6)
 w.elapsed+=2
 w.camera.position=a.position
 w.camera.zoom=Vector2.ONE*1.25
 w.camera.reset_smoothing()
 w.camera.force_update_scroll()
 w.render_rect=Rect2(a.position-Vector2(800,450),Vector2(1600,900))
 # Physics is paused here. Newly deployed hulls start hidden until the next sight update.
 if w.fog_of_war != null: w.fog_of_war.refresh(w,0.25)
 for unit in [a,own]:
  unit.presentation_active=true
  unit.visible=true
  unit.visual.show()
  unit.visual.update_pose(0,true)
 screen._update_interaction()
 var label=screen.interaction_label
 var keycap=screen.interaction_key
 check(screen.focused_hull==own and label.text=="登机" and keycap.visible and keycap.text=="V","own machine and keyboard hint")
 var key=InputEventKey.new()
 key.keycode=KEY_V
 key.pressed=true
 screen._input(key)
 key.pressed=false
 screen._input(key)
 check(screen.pilot_request=="board" and screen.pilot_target_id==own.actor_id,"V submits own hull")
 screen._clear_inputs()
 screen.keys.pilot=KEY_J
 screen._update_interaction()
 check(label.text=="登机" and keycap.text=="J","remapped keyboard")
 var other=w.actors[1]
 var ally=w.pilots.allocate(w,other)
 w.pilots.restore_state(ally,session.default_config("RGM_79"),{})
 ally.set_deployment_pending(false)
 ally.position=a.position+Vector2(48,0)
 if w.fog_of_war != null: w.fog_of_war.refresh(w,0.25)
 screen._update_interaction()
 check(screen.focused_hull==ally,"nearby friendly hull available while owner lives")
 w.pilots.hulls.erase(other.actor_id)
 w.pilots.abandoned[ally.actor_id]=a.team
 screen._update_interaction()
 check(screen.focused_hull==ally and screen.interaction_outline.subject==ally.visual,"nearest abandoned ally outlined")
 pad.active=true
 screen.pad_keys.pilot=JOY_BUTTON_X+1
 screen._update_interaction()
 check(label.text=="登机" and keycap.text=="X","remapped gamepad label")
 pad.active=false
 ally.team=1-a.team
 w.pilots.abandoned[ally.actor_id]=ally.team
 screen.keys.pilot=KEY_V
 screen._update_interaction()
 check(label.text=="缴获" and keycap.text=="V" and screen.interaction_outline.self_modulate==screen.CAPTURE_TINT,"capture label and outline")
 screen.touch_mode=true
 screen._layout()
 screen._update_interaction()
 screen._update_instruments(0.016)
 check(screen.pilot_button.caption=="缴获" and label.text=="点击缴获" and not keycap.visible,"mobile capture button and hint")
 var touch=InputEventScreenTouch.new()
 touch.index=2
 touch.position=screen.interaction_prompt.get_global_rect().get_center()
 touch.pressed=true
 screen._input(touch)
 touch.pressed=false
 screen._input(touch)
 screen._physics_process(0.016)
 var cmd=w.commands.get(a.actor_id,{})
 check(cmd.get("pilot")=="board" and cmd.get("board_target")==ally.actor_id,"tap submits highlighted ID")
 ally.position+=Vector2(200,0)
 w._apply_command(a,cmd)
 check(a.on_foot(),"stale request never redirects to another machine")
 own.stun_remaining=1
 screen._update_interaction()
 check(not screen.interaction_prompt.visible and not screen.interaction_outline.visible,"hide when no target")
 ally.position=a.position+Vector2(48,0)
 ally.team=a.team
 w.pilots.abandoned[ally.actor_id]=a.team
 screen.touch_mode=false
 screen._update_interaction()
 var anchor=ally.position
 var pad_button=InputEventJoypadButton.new()
 pad_button.device=9
 pad_button.button_index=JOY_BUTTON_A
 pad_button.pressed=true
 screen._input(pad_button)
 pad_button.pressed=false
 screen._input(pad_button)
 check(screen.pilot_request=="board","pad pilot action")
 screen._physics_process(0.016)
 w._apply_command(a,w.commands.get(a.actor_id,{}))
 check(not a.on_foot() and a.position==anchor and w.pilots.captured.get(a.actor_id)==ally.actor_id,"pad boards friendly abandoned machine")
 screen._update_interaction()
 check(not screen.interaction_prompt.visible,"boarding clears hint")
 print("INTERACTION failures=",failures)
 quit(failures)
