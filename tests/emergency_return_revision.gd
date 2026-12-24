extends SceneTree
var failures := 0
func _initialize() -> void: call_deferred("run")
func check(ok: bool, label: String) -> void:
 print("PASS: " if ok else "FAIL: ", label)
 if not ok: failures += 1
func run() -> void:
 var session = root.get_node("Session")
 session.reset_formation(); session.create_room(); session.room.team_size = 1; session.room.enemies = 1
 var screen = load("res://scenes/battle/battle_screen.tscn").instantiate(); root.add_child(screen)
 screen.set_process(false); screen.set_physics_process(false)
 var world = screen.world; world.set_physics_process(false); world.ai_enabled = false; world.suspended = false
 var actor = world.player; actor.set_deployment_pending(false); actor.position = world.camera.position; actor.entry_remaining = 0; actor.invulnerable = 0
 check(actor.model.animations.has("QuitPilot"), "imported disembark animation available")
 screen.deploying = false; screen.intro_remaining = 0
 var z := InputEventKey.new(); z.pressed = true; z.keycode = KEY_Z; z.physical_keycode = KEY_Z
 screen._input(z); screen._physics_process(0.016)
 check(screen.emergency_page.visible and actor.emergency_return_remaining < 0 and actor.visual.attack_clip != "QuitPilot","Z selects first, no animation or countdown")
 var actions = screen.emergency_page.get_node("Column/Actions")
 check(actions.get_children().map(func(b):return b.text)==["撤出战场","取消部署","紧急归投"],"three ordered actions below map")
 actions.get_node("Cancel").pressed.emit()
 check(not screen.emergency_page.visible and actor.emergency_return_remaining < 0,"cancel without recall")
 var event := InputEventJoypadButton.new()
 event.pressed=true
 event.button_index=JOY_BUTTON_DPAD_DOWN
 screen._input(event)
 check(screen.emergency_page.visible,"D-pad down opens recall")
 event.button_index=JOY_BUTTON_RIGHT_SHOULDER
 screen._input(event)
 check(screen.emergency_selected==0,"shoulder selects HQ")
 event.button_index=JOY_BUTTON_B
 screen._input(event)
 check(not screen.emergency_page.visible,"B cancels recall")
 root.get_node("Gamepad").reset()
 var point=world.control_points[0]
 point.owner=actor.team
 screen._input(z); screen._layout()
 var choices: Array = world.recall_bases(actor.team)
 check(not screen.emergency_choices.has(point) and world.deployment_choices(actor.team).has(point),"outpost only available in normal deployment")
 world._apply_command(actor,{"return_destination":str(point.id)})
 check(actor.emergency_return_remaining < 0,"authority rejects outpost recall")
 var dest:=str(choices[0].id)
 var return_map = screen.emergency_page.find_child("Map", true, false)
 var confirm: Button = screen.emergency_page.find_child("Confirm", true, false)
 check(screen.emergency_selected == -1 and confirm.disabled, "return requires map selection")
 check(return_map.markers != null and return_map.get_children().find(return_map.markers) > return_map.get_children().find(return_map.backdrop), "deployment markers and reticle render above map texture")
 check(screen.emergency_page.find_child("Hint", true, false) == null, "return panel omits retained-state explanation")
 var map_rect: Rect2 = return_map.map_rect()
 var marker: Vector2 = map_rect.position + Vector2(choices[0].x, choices[0].y) * map_rect.size / Vector2(return_map.map.width, return_map.map.height)
 var tap := InputEventScreenTouch.new(); tap.pressed = true; tap.position = marker
 return_map._gui_input(tap)
 check(screen.emergency_page.find_child("Spawn", true, false) == null, "return panel has no dropdown selector")
 check(screen.emergency_selected == 0 and not confirm.disabled and return_map.selected_base == 0, "map click selects destination and reticle")
 screen._confirm_emergency_return(); screen._physics_process(0.016)
 check(world.commands.get(actor.actor_id, {}).get("return_destination", "") == str(choices[0].id), "map destination survives the next input frame")
 world._apply_command(actor, world.commands[actor.actor_id]); world.commands.clear()
 check(actor.emergency_return_remaining == 10.0 and not screen.emergency_page.visible,"confirmed HQ starts timer")
 screen._physics_process(0.016)
 actor.cancel_emergency_return()
 check(world._begin_emergency_return(actor,dest) and actor.emergency_return_remaining == 10.0, "return countdown starts at ten seconds")
 actor.visual.advance_animation(1.0)
 check(actor.visual.attack_clip == "QuitPilot" and actor.visual.attack_time <= 0.51, "disembark crouch holds for entire countdown")
 actor.facing = 0.75
 actor.cancel_emergency_return()
 check(world._begin_emergency_return(actor,dest), "return restarts with fixed heading")
 world._apply_command(actor, {"aim": Vector2.LEFT, "target": actor.position + Vector2.LEFT * 1000})
 actor.tick(0.016)
 check(actor.emergency_return_remaining > 0 and absf(angle_difference(actor.facing, 0.75)) < 0.001, "aim input cannot turn body during return countdown")
 world._apply_command(actor, {"move": Vector2.RIGHT})
 check(actor.emergency_return_remaining < 0, "movement cancels return")
 check(world._begin_emergency_return(actor,dest), "return can restart")
 var enemy = null
 for other in world.actors:
  if other != actor and other.team != actor.team: enemy = other; break
 if enemy != null:
  actor.apply_weapon_hit({"type": "shell", "damageComponents": {"shell": 100.0}}, actor.position + Vector2.RIGHT * 100, enemy)
  check(actor.emergency_return_remaining < 0, "enemy hit cancels return")
 else: check(false, "enemy spawned")
 check(world._begin_emergency_return(actor,dest), "return restarts after hit")
 var old_hp: float = actor.hp
 var old_ammo: Array = actor.ammo.duplicate()
 actor.emergency_return_remaining = 0.6
 actor.tick(0.2)
 check(actor.visual.attack_clip == "QuitPilot", "last half-second plays disembark animation")
 actor.tick(0.41)
 check(not actor.awaiting_deployment and actor.emergency_return_remaining < 0 and actor.hp == old_hp and actor.ammo == old_ammo, "new spawn keeps current durability and ammo")
 check(actor.entry_remaining >= actor.Entry.DROP and actor.invulnerable > actor.Entry.DROP, "return redeploys by protected airdrop")
 screen._process(0.016)
 check(not screen.emergency_page.visible,"HQ selection closes immediately after landing")
 actor.entry_remaining=0
 var before:Vector2=actor.position
 var funds=world.economy.balance(actor.actor_id)
 check(world._begin_emergency_return(actor,dest),"new recall before HQ loss")
 world.city.buildings["hq-"+dest].hp=0
 actor.emergency_return_remaining=0.01
 actor.tick(0.02)
 check(actor.emergency_return_remaining<0 and not actor.awaiting_deployment and actor.position==before and actor.entry_remaining==0 and funds==world.economy.balance(actor.actor_id),"destroyed HQ cancels landing without moving player or transferring funds")
 screen.queue_free(); await process_frame; await process_frame
 print("EMERGENCY RETURN failures=", failures); quit(failures)
