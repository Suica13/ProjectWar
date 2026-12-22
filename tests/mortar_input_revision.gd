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
 var map=screen.tactical.find_child("Map",true,false)
 for touch in [false,true]:
  a.configure(session.default_config("RX_75R"))
  a.entry_remaining=0
  a.set_deployment_pending(false)
  a.position=Vector2(4000,3000)
  a.facing=PI
  a.slot=a.model.main_slots[2]
  screen._open_artillery(a.slot)
  await process_frame
  await process_frame
  var rect=map.map_rect()
  var input=InputEventScreenTouch.new() if touch else InputEventMouseButton.new()
  if not touch:input.button_index=MOUSE_BUTTON_LEFT
  input.pressed=true
  input.position=rect.position+rect.size*(a.position+Vector2(500,0))/Vector2(session.city.width,session.city.height)
  map._gui_input(input)
  check(screen.tactical.visible and screen.pending_artillery.is_empty(),"inside dead zone does not fire")
  input.position=rect.position+rect.size*(a.position+Vector2(1200,0))/Vector2(session.city.width,session.city.height)
  map._gui_input(input)
  check(not screen.tactical.visible and screen.pending_artillery.get("artillery_slot",-1)==a.slot,"one valid click closes map, touch="+str(touch))
  screen.fire_input=true
  screen._physics_process(0.016)
  var command=w.commands.get(a.actor_id,{})
  check(command.has("artillery_slot"),"confirmed target dispatched")
  screen._physics_process(0.016)
  check(not screen.tactical.visible and not w.commands.get(a.actor_id,{}).has("artillery_slot"),"held fire suppressed during command latency")
  w._apply_command(a,command)
  check(a.arsenal.aiming_artillery==a.slot,"turning to target")
  screen.fire_input=false
  screen._physics_process(0.016)
  screen.fire_input=true
  screen._physics_process(0.016)
  check(not screen.tactical.visible,"cannot reopen during turn")
  a.arsenal.interrupt_artillery()
  screen.fire_input=false
  screen._physics_process(0.016)
  screen.fire_input=true
  screen._physics_process(0.016)
  check(screen.tactical.visible,"next fresh fire can target again")
  screen._close_tactical()
  screen._physics_process(0.016)
 screen.queue_free()
 await process_frame
 await process_frame
 print("MORTAR INPUT failures=",failures)
 quit(failures)
