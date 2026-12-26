extends SceneTree
var failures:=0
var checks:=0
func _initialize():call_deferred("run")
func check(ok:bool,title:String):
 checks+=1;print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func run():
 create_timer(25).timeout.connect(func():quit(1))
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1
 var pad=root.get_node("Gamepad")
 var screen=load("res://scenes/battle/battle_screen.tscn").instantiate();root.add_child(screen)
 screen.set_process(false);screen.set_physics_process(false);screen.world.set_physics_process(false)
 screen.deploying=false;screen.deployment.hide();screen.intro_remaining=0;screen.message_panel.hide();screen.world.suspended=false
 pad.ui_enabled=false
 var motion:=InputEventJoypadMotion.new();motion.device=9;motion.axis=JOY_AXIS_LEFT_X;motion.axis_value=0.1;pad._input(motion)
 check(pad.stick(JOY_AXIS_LEFT_X,JOY_AXIS_LEFT_Y)==Vector2.ZERO,"stick drift filtered by radial dead zone")
 motion.axis_value=1;pad._input(motion)
 motion.axis=JOY_AXIS_RIGHT_Y;motion.axis_value=1;pad._input(motion)
 motion.axis=JOY_AXIS_TRIGGER_RIGHT;motion.axis_value=1;pad._input(motion)
 motion.axis=JOY_AXIS_TRIGGER_LEFT;pad._input(motion)
 var button:=InputEventJoypadButton.new();button.device=9;button.button_index=JOY_BUTTON_LEFT_SHOULDER;button.pressed=true;pad._input(button)
 screen._update_stick_aim(0.016)
 screen._physics_process(0.016)
 var command:Dictionary=screen.world.commands[screen.world.player.actor_id]
 check(command.move==Vector2.RIGHT,"left stick produces movement command")
 check(command.aim.y>0 and command.aim.distance_to(screen.stick_aim_offset)<0.01,"right stick advances the shared world-space aim cursor")
 check(command.fire and command.guard and command.boost,"triggers and shoulder reach common combat command path")
 button.button_index=JOY_BUTTON_RIGHT_STICK;pad._input(button);screen._input(button);screen._physics_process(0.016)
 check(screen.world.commands[screen.world.player.actor_id].get("tackle",false),"right stick click sends tackle")
 button.button_index=JOY_BUTTON_X;pad._input(button);screen._input(button);screen._physics_process(0.016)
 check(screen.world.commands[screen.world.player.actor_id].get("reload_secondary",false),"LT plus X reloads secondary")
 screen.world.player.set_deployment_pending(false)
 screen.world.player.entry_remaining=0
 button.button_index=JOY_BUTTON_Y;pad._input(button);screen._input(button)
 check(screen.weapon_wheel.visible and not screen.weapon_wheel.secondary,"Y opens primary immediately")
 button.button_index=JOY_BUTTON_DPAD_RIGHT;pad._input(button);screen._input(button)
 check(screen.weapon_wheel.selected>=0 and screen.requested_slot<0 and not screen.weapon_wheel.pad_held(screen.pad_keys.form),"D-pad selects without committing or activating form")
 button.button_index=JOY_BUTTON_Y;button.pressed=false;pad._input(button);screen._input(button)
 check(not screen.weapon_wheel.visible and screen.requested_slot>=0,"Y release confirms main weapon")
 button.button_index=JOY_BUTTON_DPAD_RIGHT;pad._input(button);screen._input(button)
 button.pressed=true
 button.button_index=JOY_BUTTON_START;pad._input(button);screen._input(button)
 check(is_instance_valid(screen.settings_overlay),"Menu opens settings")
 button.button_index=JOY_BUTTON_B;pad._input(button);screen._input(button)
 check(not is_instance_valid(screen.settings_overlay),"B closes settings")
 await process_frame
 button.button_index=JOY_BUTTON_BACK;pad._input(button);screen._input(button)
 check(screen.tactical.visible,"View opens tactical map")
 screen._input(button);check(not screen.tactical.visible,"View closes tactical map")
 screen.deploying=true;screen.deployment.show();var base:int=screen.selected_base
 button.button_index=JOY_BUTTON_RIGHT_SHOULDER;pad._input(button);screen._input(button)
 check(screen.selected_base==posmod(base+1,screen.spawn_choices.size()),"deployment shoulder cycles base")
 Input.joy_connection_changed.emit(9,false)
 check(not pad.active and pad.axes.is_empty() and not pad.held(JOY_BUTTON_LEFT_SHOULDER),"unplug releases every held control")
 pad.active=true;var mouse:=InputEventMouseMotion.new();mouse.relative=Vector2(10,0);pad._input(mouse)
 check(not pad.active,"mouse movement returns input to keyboard and mouse")
 screen.queue_free();await process_frame
 print("GAMEPAD ",checks," checks, ",failures," failures");quit(failures)
