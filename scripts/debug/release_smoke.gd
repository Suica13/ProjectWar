extends Node
var root: Window
var failures:=0
func _ready():
 root=get_tree().root
 call_deferred("run")
func check(ok:bool,title:String):
 print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func run():
 get_tree().create_timer(30).timeout.connect(func():get_tree().quit(1))
 print("PACKAGE VERSION ",ProjectSettings.get_setting("application/config/version")," GAMEPADS ",Input.get_connected_joypads())
 var s=root.get_node("Session");s.reset_formation();s.create_room();s.room.team_size=1;s.room.enemies=1
 var battle=load("res://scenes/battle/battle_screen.tscn").instantiate();root.add_child(battle)
 battle.set_process(false);battle.set_physics_process(false);battle.world.set_physics_process(false)
 battle.deploying=false;battle.deployment.hide();battle.message_panel.hide();battle.tactical.hide();battle.world.suspended=false
 battle._update_cursor()
 check(Input.mouse_mode==Input.MOUSE_MODE_HIDDEN,"packaged battle hides mouse")
 var event:=InputEventKey.new();event.keycode=KEY_ESCAPE;event.physical_keycode=KEY_ESCAPE;event.pressed=true;battle._input(event)
 check(is_instance_valid(battle.settings_overlay) and Input.mouse_mode==Input.MOUSE_MODE_VISIBLE,"packaged ESC opens settings and cursor")
 check(battle.settings_overlay.tabs.get_node("Sound/masterRow/master").cells.size()==10,"packaged volume has ten cells")
 battle._input(event);battle._update_cursor()
 check(Input.mouse_mode==Input.MOUSE_MODE_HIDDEN,"closing packaged settings hides cursor")
 check(root.has_node("Gamepad"),"packaged controller input available")
 battle.queue_free();await get_tree().process_frame
 print("PACKAGE SMOKE failures=",failures);get_tree().quit(failures)
