extends SceneTree
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,title:String):
 print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func run():
 create_timer(25).timeout.connect(func():quit(2))
 root.size=Vector2i(1280,720)
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=2;session.room.enemies=2
 var screen=load("res://scenes/battle/battle_screen.tscn").instantiate();root.add_child(screen)
 var world=screen.world;world.set_physics_process(false);world.ai_enabled=false;screen.set_process(false)
 check(world.camera.limit_left<0 and world.camera.limit_right>session.city.width,"camera is independent of map limits")
 var map=screen.deployment.find_child("Map",true,false)
 map.planned_counts={str(map.map.bases[0].id):2};map.if_markers_redraw()
 check(map.interaction_overlay.z_index>map.markers.z_index,"interaction cursors draw above objective markers")
 var capture:=DisplayServer.get_name()!="headless"
 for i in range(6):await process_frame
 if capture:
  await RenderingServer.frame_post_draw
  root.get_texture().get_image().save_png("res://artifacts/verification/deployment-layout.png")
 var original_view:Rect2=map.get_global_rect()
 var wheel:=InputEventMouseButton.new()
 wheel.button_index=MOUSE_BUTTON_WHEEL_UP
 wheel.pressed=true
 map._gui_input(wheel)
 var drag:=InputEventMouseMotion.new()
 drag.button_mask=MOUSE_BUTTON_MASK_RIGHT
 var target_index:int=map.spawn_choices.size()-1
 var target:Dictionary=map.spawn_choices[target_index]
 var rect:Rect2=map.map_rect()
 drag.relative=map.size/2-rect.position-rect.size*Vector2(target.x,target.y)/Vector2(map.map.width,map.map.height)
 map._gui_input(drag)
 var click:=InputEventMouseButton.new()
 click.button_index=MOUSE_BUTTON_LEFT
 click.position=map.size/2
 click.pressed=true
 map._gui_input(click)
 check(map.zoom>1 and not map.pan.is_zero_approx() and screen.selected_base==target_index,"deployment picks the HQ after zoom and pan")
 check(map.get_global_rect()==original_view,"zoom leaves the decorative frames outside the viewport")
 screen.deployment.hide();screen.deploying=false;screen._toggle_map()
 var tactical=screen.tactical
 check(tactical.visible,"M map opens")
 check(tactical.find_child("Map",true,false).tactical_grid,"tactical grid enabled")
 var support=tactical.find_child("Support",true,false)
 var slots=support.find_children("Support?","PanelContainer",false,false)
 check(slots.size()==6 and support.find_children("CallSupport","Button",true,false).size()==3,"only implemented support cards expose call buttons")
 for slot in [2,3,5]:
  check(not support.get_node("Support"+str(slot)).has_node("CallSupport"),"reserved support card %d stays inert"%slot)
 for i in range(6):await process_frame
 if capture:
  await RenderingServer.frame_post_draw
  root.get_texture().get_image().save_png("res://artifacts/verification/tactical-layout.png")
 tactical.find_child("Close",true,false).pressed.emit()
 check(not tactical.visible,"return button closes tactical map")
 world.camera.position=Vector2.ZERO;world.camera.zoom=Vector2.ONE*0.4;world.camera.force_update_scroll()
 for i in range(6):await process_frame
 if capture:
  await RenderingServer.frame_post_draw
  root.get_texture().get_image().save_png("res://artifacts/verification/outside-map.png")
 screen.queue_free();await process_frame;await process_frame
 var room=load("res://scenes/main_menu/pages/lobby/room.tscn").instantiate();root.add_child(room)
 room.mode_picker.selectors[0].item_selected.emit(1)
 check(room.get_node("Actions/Start").disabled and not room.settings.get_node("Matchup").visible,"contract preview hides team matchup and prevents launch")
 room.mode_picker.selectors[0].item_selected.emit(0)
 room.change_submode("expedition")
 check(session.room.submode!="expedition","locked mode cannot be selected")
 session.room.submode="expedition";session.room.briefing=true;room.refresh()
 check(room.get_node("Actions/Start").disabled and not is_instance_valid(room.briefing_panel),"saved contract room cannot start or open briefing")
 room.queue_free();await process_frame
 print("TACTICAL LAYOUT failures=",failures);quit(failures)
